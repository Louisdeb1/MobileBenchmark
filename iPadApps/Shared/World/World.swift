import Metal
import simd

/// Swift twin of WorldGenParams (WorldCommon.h). 48 bytes.
struct WorldGenParams {
    var resolution: UInt32
    var seed: UInt32
    var worldSize: Float
    var cellSize: Float
    var style: UInt32          // 0 = archipelago, 1 = continent
    var seaFloor: Float
    var mountainHeight: Float
    var hillHeight: Float
    var islandRadius: Float
    var riverAmount: Float
    var lakeAmount: Float
    var pad: Float = 0

    static func archipelago(seed: UInt32) -> WorldGenParams {
        WorldGenParams(resolution: 2048, seed: seed, worldSize: 10240, cellSize: 10240 / 2047, style: 0,
                       seaFloor: 55, mountainHeight: 820, hillHeight: 95, islandRadius: 0.36,
                       riverAmount: 1, lakeAmount: 14)
    }

    static func continent(seed: UInt32) -> WorldGenParams {
        WorldGenParams(resolution: 2048, seed: seed, worldSize: 12288, cellSize: 12288 / 2047, style: 1,
                       seaFloor: 45, mountainHeight: 760, hillHeight: 110, islandRadius: 0.4,
                       riverAmount: 1, lakeAmount: 16)
    }
}

/// Swift twin of TerrainStyle (WorldCommon.h).
struct TerrainStyle {
    var sand: float4
    var sandWet: float4
    var grassLush: float4
    var grassDry: float4
    var forestFloor: float4
    var rock: float4
    var rockDark: float4
    var snow: float4
    var params: float4    // beach height, snow line, snow max slope, rock slope threshold
    var params2: float4   // grass density, flower amount, autumn tint, snow from temperature

    static let temperate = TerrainStyle(
        sand: rgb(0xE2D2A6), sandWet: rgb(0xA8946A), grassLush: rgb(0x5E9A3A), grassDry: rgb(0xA9A452),
        forestFloor: rgb(0x3C5A26), rock: rgb(0x8C8579), rockDark: rgb(0x5B564F), snow: rgb(0xF4F6FA),
        params: float4(2.6, 560, 0.55, 0.42), params2: float4(1, 0.05, 0, 0))

    static let wild = TerrainStyle(
        sand: rgb(0xC9BC97), sandWet: rgb(0x8A7E5E), grassLush: rgb(0x587F36), grassDry: rgb(0x9C8F4E),
        forestFloor: rgb(0x34482A), rock: rgb(0x7D7A74), rockDark: rgb(0x4C4A47), snow: rgb(0xEEF2F8),
        params: float4(1.8, 430, 0.6, 0.4), params2: float4(0.9, 0.02, 0.35, 1))
}

/// A generated world: heights, biome maps and the GPU textures derived from them.
/// Heights are sampled on a regular grid: sample (i, j) sits at world (i * cell, j * cell).
final class WorldData {
    let params: WorldGenParams
    let resolution: Int
    let size: Float
    let cell: Float
    let heightTexture: MTLTexture
    let biomeTexture: MTLTexture
    let normalTexture: MTLTexture
    let horizonShadow: MTLTexture
    private let heightBuffer: MTLBuffer
    private let biomeBuffer: MTLBuffer
    private let heights: UnsafeMutablePointer<Float>
    private let biomes: UnsafeMutablePointer<SIMD4<UInt8>>
    private let gpu: GPU

    static let chunkSize: Float = 256
    let chunksPerSide: Int
    /// Min / max height per terrain chunk (for culling).
    private(set) var chunkRange: [float2] = []
    private var lastShadowSun = float3(0, -1, 0)

    /// Generates the world on the GPU and waits for it (call off the main thread).
    init(gpu: GPU, params: WorldGenParams) {
        self.gpu = gpu
        self.params = params
        resolution = Int(params.resolution)
        size = params.worldSize
        cell = params.cellSize
        let count = resolution * resolution
        heightBuffer = gpu.buffer(length: count * 4, label: "Heights")
        biomeBuffer = gpu.buffer(length: count * 4, label: "Biomes")
        heights = heightBuffer.contents().bindMemory(to: Float.self, capacity: count)
        biomes = biomeBuffer.contents().bindMemory(to: SIMD4<UInt8>.self, capacity: count)
        heightTexture = gpu.texture(.r32Float, resolution, resolution, usage: [.shaderRead, .shaderWrite], label: "Height map")
        biomeTexture = gpu.texture(.rgba8Unorm, resolution, resolution, usage: [.shaderRead, .shaderWrite], label: "Biome map")
        normalTexture = gpu.texture(.rgba8Unorm, resolution, resolution, usage: [.shaderRead, .shaderWrite], label: "Normal map")
        horizonShadow = gpu.texture(.r16Float, 1024, 1024, usage: [.shaderRead, .shaderWrite], label: "Horizon shadow")
        chunksPerSide = Int((params.worldSize / WorldData.chunkSize).rounded(.up))

        guard let cb = gpu.queue.makeCommandBuffer(), let enc = cb.makeComputeCommandEncoder() else {
            fatalError("Cannot encode world generation")
        }
        var p = params
        enc.setBytes(&p, length: MemoryLayout<WorldGenParams>.stride, index: 0)
        enc.setBuffer(heightBuffer, offset: 0, index: 1)
        enc.setBuffer(biomeBuffer, offset: 0, index: 2)
        enc.setTexture(heightTexture, index: 0)
        enc.setTexture(biomeTexture, index: 1)
        gpu.dispatch2D(enc, gpu.compute("worldGenerate"), resolution, resolution)
        var c = cell
        enc.setTexture(heightTexture, index: 0)
        enc.setTexture(normalTexture, index: 1)
        enc.setBytes(&c, length: 4, index: 0)
        gpu.dispatch2D(enc, gpu.compute("worldNormals"), resolution, resolution)
        enc.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        computeChunkRanges()
    }

    private func computeChunkRanges() {
        let n = chunksPerSide
        var ranges = [float2](repeating: float2(Float.greatestFiniteMagnitude, -Float.greatestFiniteMagnitude), count: n * n)
        let samplesPerChunk = WorldData.chunkSize / cell
        for j in 0..<resolution {
            let cz = min(Int(Float(j) / samplesPerChunk), n - 1)
            let row = j * resolution
            for i in 0..<resolution {
                let cx = min(Int(Float(i) / samplesPerChunk), n - 1)
                let h = heights[row + i]
                let k = cz * n + cx
                ranges[k] = float2(min(ranges[k].x, h), max(ranges[k].y, h))
            }
        }
        // Chunks share their border samples with neighbours.
        chunkRange = ranges.map { float2($0.x - 2, $0.y + 2) }
    }

    func chunkHeightRange(_ cx: Int, _ cz: Int) -> float2 {
        guard cx >= 0, cz >= 0, cx < chunksPerSide, cz < chunksPerSide else { return float2(-60, 0) }
        return chunkRange[cz * chunksPerSide + cx]
    }

    // MARK: Queries (CPU)

    @inline(__always) private func sample(_ i: Int, _ j: Int) -> Float {
        heights[min(max(j, 0), resolution - 1) * resolution + min(max(i, 0), resolution - 1)]
    }

    func height(x: Float, z: Float) -> Float {
        let fx = clampf(x / cell, 0, Float(resolution - 1) - 0.001)
        let fz = clampf(z / cell, 0, Float(resolution - 1) - 0.001)
        let i = Int(fx), j = Int(fz)
        let tx = fx - Float(i), tz = fz - Float(j)
        let a = sample(i, j), b = sample(i + 1, j), c = sample(i, j + 1), d = sample(i + 1, j + 1)
        return mixf(mixf(a, b, tx), mixf(c, d, tx), tz)
    }

    func height(_ p: float2) -> Float { height(x: p.x, z: p.y) }

    func normal(x: Float, z: Float) -> float3 {
        let e = cell
        let hl = height(x: x - e, z: z), hr = height(x: x + e, z: z)
        let hd = height(x: x, z: z - e), hu = height(x: x, z: z + e)
        return simd_normalize(float3(hl - hr, 2 * e, hd - hu))
    }

    /// 0 = flat, 1 = vertical.
    func slope(x: Float, z: Float) -> Float { 1 - normal(x: x, z: z).y }

    /// Biome at a point: x moisture, y temperature, z forest density, w variation (all 0..1).
    func biome(x: Float, z: Float) -> float4 {
        let i = min(max(Int((x / cell).rounded()), 0), resolution - 1)
        let j = min(max(Int((z / cell).rounded()), 0), resolution - 1)
        let b = biomes[j * resolution + i]
        return float4(Float(b.x), Float(b.y), Float(b.z), Float(b.w)) / 255
    }

    func contains(x: Float, z: Float, margin: Float = 0) -> Bool {
        x >= margin && z >= margin && x <= size - margin && z <= size - margin
    }

    /// Marches a ray against the height field; returns the hit distance.
    func raycast(origin: float3, direction: float3, maxDistance: Float, step: Float = 2) -> Float? {
        var t: Float = 0
        var prevAbove = origin.y - height(x: origin.x, z: origin.z)
        while t < maxDistance {
            t += step
            let p = origin + direction * t
            let above = p.y - height(x: p.x, z: p.z)
            if above < 0 {
                // Refine between the last two samples.
                let k = prevAbove / max(prevAbove - above, 1e-4)
                return t - step + step * k
            }
            prevAbove = above
        }
        return nil
    }

    /// Recomputes the soft terrain shadows when the sun has moved enough.
    func updateHorizonShadow(commandBuffer: MTLCommandBuffer, sunDir: float3, force: Bool = false) {
        guard force || simd_dot(sunDir, lastShadowSun) < 0.99995 else { return }
        lastShadowSun = sunDir
        guard let enc = commandBuffer.makeComputeCommandEncoder() else { return }
        var s = float4(sunDir, size)
        enc.setTexture(heightTexture, index: 0)
        enc.setTexture(horizonShadow, index: 1)
        enc.setBytes(&s, length: MemoryLayout<float4>.stride, index: 0)
        gpu.dispatch2D(enc, gpu.compute("worldHorizonShadow"), horizonShadow.width, horizonShadow.height)
        enc.endEncoding()
    }
}
