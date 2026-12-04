import Metal
import simd

/// Swift twin of TerrainInstance (Terrain.metal): 16 bytes.
struct TerrainInstance {
    var origin: float2
    var size: Float
    var skirt: Float
}

/// Chunked height-field renderer: one shared grid mesh per level of detail, instanced over
/// visible 256 m chunks; heights come from the height texture in the vertex shader.
final class TerrainRenderer {
    static let lodQuads = [64, 32, 16, 8, 4]
    var lodDistances: [Float] = [520, 1150, 2500, 5200]

    private let gpu: GPU
    private let world: WorldData
    private var grids: [(vertices: MTLBuffer, indices: MTLBuffer, count: Int)] = []
    private let pipeline: MTLRenderPipelineState
    private let ring: FrameBufferRing
    private var lists: [[TerrainInstance]] = Array(repeating: [], count: 5)
    private var offsets: [Int] = Array(repeating: 0, count: 5)
    private var currentBuffer: MTLBuffer?
    var style: TerrainStyle

    init(gpu: GPU, world: WorldData, style: TerrainStyle) {
        self.gpu = gpu
        self.world = world
        self.style = style
        pipeline = gpu.renderPipeline("Terrain", vertex: "terrainVertex", fragment: "terrainFragment",
                                      colors: [PostProcessor.colorFormat], depth: PostProcessor.depthFormat,
                                      samples: PostProcessor.sampleCount)
        ring = FrameBufferRing(gpu: gpu, initialLength: 64 * 1024, label: "Terrain instances")
        for n in Self.lodQuads {
            let g = Self.makeGrid(n)
            grids.append((gpu.buffer(g.0, label: "Terrain grid \(n)"), gpu.buffer(g.1, label: "Terrain grid idx \(n)"), g.1.count))
        }
    }

    /// Grid of (n+1)^2 vertices in [0,1]^2 plus a skirt around the border (z = 1).
    static func makeGrid(_ n: Int) -> ([float4], [UInt32]) {
        var v: [float4] = []
        for j in 0...n {
            for i in 0...n { v.append(float4(Float(i) / Float(n), Float(j) / Float(n), 0, 0)) }
        }
        func id(_ i: Int, _ j: Int) -> UInt32 { UInt32(j * (n + 1) + i) }
        var idx: [UInt32] = []
        for j in 0..<n {
            for i in 0..<n {
                let a = id(i, j), b = id(i + 1, j), c = id(i, j + 1), d = id(i + 1, j + 1)
                if (i + j) % 2 == 0 {
                    idx += [a, c, b, b, c, d]
                } else {
                    idx += [a, c, d, a, d, b]
                }
            }
        }
        // Border loop.
        var loop: [UInt32] = []
        for i in 0...n { loop.append(id(i, 0)) }
        for j in 1...n { loop.append(id(n, j)) }
        for i in stride(from: n - 1, through: 0, by: -1) { loop.append(id(i, n)) }
        for j in stride(from: n - 1, through: 1, by: -1) { loop.append(id(0, j)) }
        loop.append(id(0, 0))
        var skirtIndex: [UInt32: UInt32] = [:]
        for k in loop where skirtIndex[k] == nil {
            let base = v[Int(k)]
            v.append(float4(base.x, base.y, 1, 0))
            skirtIndex[k] = UInt32(v.count - 1)
        }
        for k in 0..<(loop.count - 1) {
            let a = loop[k], b = loop[k + 1]
            let sa = skirtIndex[a]!, sb = skirtIndex[b]!
            idx += [a, b, sb, a, sb, sa]
        }
        return (v, idx)
    }

    func lod(forDistance d: Float) -> Int {
        for (i, limit) in lodDistances.enumerated() where d < limit { return i }
        return lodDistances.count
    }

    /// Selects visible chunks and their level of detail for this frame.
    func prepare(frustum: Frustum, camera: float3, frame: Int) {
        for i in lists.indices { lists[i].removeAll(keepingCapacity: true) }
        let n = world.chunksPerSide
        let cs = WorldData.chunkSize
        for cz in 0..<n {
            for cx in 0..<n {
                let range = world.chunkHeightRange(cx, cz)
                let lo = float3(Float(cx) * cs, range.x - 20, Float(cz) * cs)
                let hi = float3(Float(cx + 1) * cs, range.y, Float(cz + 1) * cs)
                guard frustum.intersects(min: lo, max: hi) else { continue }
                let closest = simd_clamp(camera, lo, hi)
                let level = lod(forDistance: simd_distance(closest, camera))
                let spacing = cs / Float(Self.lodQuads[level])
                lists[level].append(TerrainInstance(origin: float2(Float(cx) * cs, Float(cz) * cs), size: cs, skirt: spacing * 1.5 + 3))
            }
        }
        let total = lists.reduce(0) { $0 + $1.count }
        let stride = MemoryLayout<TerrainInstance>.stride
        let buffer = ring.buffer(frame: frame, minimumLength: max(total, 1) * stride)
        var cursor = 0
        for i in lists.indices {
            offsets[i] = cursor * stride
            if !lists[i].isEmpty {
                lists[i].withUnsafeBytes { src in
                    (buffer.contents() + cursor * stride).copyMemory(from: src.baseAddress!, byteCount: src.count)
                }
            }
            cursor += lists[i].count
        }
        currentBuffer = buffer
    }

    func draw(_ enc: MTLRenderCommandEncoder, frameUniforms: MTLBuffer, offset: Int, skyLUT: MTLTexture,
              shadow0: MTLTexture, shadow1: MTLTexture) {
        guard let buffer = currentBuffer else { return }
        enc.setRenderPipelineState(pipeline)
        enc.setDepthStencilState(gpu.depthState(write: true, compare: .greater))
        enc.setCullMode(.none)
        enc.setVertexBuffer(frameUniforms, offset: offset, index: 2)
        enc.setVertexTexture(world.heightTexture, index: 0)
        enc.setFragmentBuffer(frameUniforms, offset: offset, index: 0)
        var s = style
        enc.setFragmentBytes(&s, length: MemoryLayout<TerrainStyle>.stride, index: 1)
        enc.setFragmentTexture(world.normalTexture, index: 0)
        enc.setFragmentTexture(world.biomeTexture, index: 1)
        enc.setFragmentTexture(skyLUT, index: 2)
        enc.setFragmentTexture(shadow0, index: 3)
        enc.setFragmentTexture(shadow1, index: 4)
        enc.setFragmentTexture(world.horizonShadow, index: 5)
        for (i, list) in lists.enumerated() where !list.isEmpty {
            let g = grids[i]
            enc.setVertexBuffer(g.vertices, offset: 0, index: 0)
            enc.setVertexBuffer(buffer, offset: offsets[i], index: 1)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: g.count, indexType: .uint32,
                                      indexBuffer: g.indices, indexBufferOffset: 0, instanceCount: list.count)
        }
    }

    var visibleChunkCount: Int { lists.reduce(0) { $0 + $1.count } }
}
