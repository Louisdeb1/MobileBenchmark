import Metal
import simd

/// Swift twin of PropInstance (EngineCommon.h): 32 bytes.
struct PropInstance {
    var posScale: float4    // xyz position, w uniform scale
    var params: float4      // x yaw, y tint variation, z wind sway, w emissive boost

    init(position: float3, scale: Float, yaw: Float, tint: Float = 0, sway: Float = 0, emissive: Float = 0) {
        posScale = float4(position, scale)
        params = float4(yaw, tint, sway, emissive)
    }

    var position: float3 { posScale.xyz }
    var scale: Float { posScale.w }
}

/// Swift twin of ObjectInstance (EngineCommon.h): 96 bytes.
struct ObjectInstance {
    var model: float4x4
    var tint: float4
    var extra: float4
}

enum PropShape {
    case none
    case cylinder(radius: Float)
    case box(halfX: Float, halfZ: Float)
}

/// A kind of static prop with its meshes per level of detail.
final class PropKind {
    let name: String
    let meshes: [GPUMesh]
    /// Maximum distance of each level of detail (same count as meshes).
    let distances: [Float]
    let castsShadow: Bool
    let shape: PropShape
    let height: Float

    init(name: String, meshes: [GPUMesh], distances: [Float], castsShadow: Bool = true, shape: PropShape = .none, height: Float = 2) {
        precondition(meshes.count == distances.count && !meshes.isEmpty)
        self.name = name
        self.meshes = meshes
        self.distances = distances
        self.castsShadow = castsShadow
        self.shape = shape
        self.height = height
    }
}

struct PlacedProp {
    var kind: Int
    var instance: PropInstance
}

/// Decides which props a chunk contains. Called on a background queue: must be pure.
protocol PropPlacer: AnyObject {
    func placeProps(chunkX: Int, chunkZ: Int, world: WorldData) -> [PlacedProp]
}

final class PropChunk {
    let key: Int
    let cx: Int
    let cz: Int
    var byKind: [[PropInstance]]
    var ids: [[UInt32]]
    var maxY: Float
    var minY: Float

    init(key: Int, cx: Int, cz: Int, kinds: Int, props: [PlacedProp]) {
        self.key = key
        self.cx = cx
        self.cz = cz
        byKind = Array(repeating: [], count: kinds)
        ids = Array(repeating: [], count: kinds)
        var lo = Float.greatestFiniteMagnitude, hi = -Float.greatestFiniteMagnitude
        for (i, p) in props.enumerated() where p.kind < kinds {
            byKind[p.kind].append(p.instance)
            ids[p.kind].append(UInt32(i))
            lo = min(lo, p.instance.posScale.y)
            hi = max(hi, p.instance.posScale.y + p.instance.posScale.w * 30)
        }
        minY = lo == .greatestFiniteMagnitude ? 0 : lo - 2
        maxY = hi == -.greatestFiniteMagnitude ? 0 : hi
    }
}

struct PropHit {
    var chunk: Int
    var kind: Int
    var index: Int
    var instance: PropInstance
    var distance: Float
}

/// Streams props around the camera in chunks, builds instanced draw lists each frame
/// (with level of detail and shadow-caster selection) and answers collision queries.
final class PropSystem {
    private let gpu: GPU
    private let world: WorldData
    let kinds: [PropKind]
    weak var placer: PropPlacer?
    private(set) var chunks: [Int: PropChunk] = [:]
    private var pending: Set<Int> = []
    private let queue = DispatchQueue(label: "props.placement", qos: .userInitiated, attributes: .concurrent)
    /// Removed prop ids (chunk << 32 | kind << 20 | local id), applied when chunks (re)load.
    var removed: Set<UInt64> = []
    var loadRadius: Float = 2700
    var distanceScale: Float = 1

    private let pipeline: MTLRenderPipelineState
    private let shadowPipeline: MTLRenderPipelineState
    private let ring: FrameBufferRing

    private struct DrawRange { var kind: Int; var lod: Int; var offset: Int; var count: Int }
    private var ranges: [DrawRange] = []
    private var shadowRanges: [[DrawRange]] = [[], []]
    private var lists: [[[PropInstance]]]
    private var shadowLists: [[[PropInstance]]]
    private var buffer: MTLBuffer?
    private(set) var drawnInstances = 0

    init(gpu: GPU, world: WorldData, kinds: [PropKind]) {
        self.gpu = gpu
        self.world = world
        self.kinds = kinds
        pipeline = gpu.renderPipeline("Props", vertex: "propVertex", fragment: "litFragment",
                                      colors: [PostProcessor.colorFormat], depth: PostProcessor.depthFormat,
                                      samples: PostProcessor.sampleCount)
        shadowPipeline = gpu.renderPipeline("Props shadow", vertex: "propShadowVertex", fragment: nil,
                                            colors: [], depth: ShadowRenderer.format)
        ring = FrameBufferRing(gpu: gpu, initialLength: 2 * 1024 * 1024, label: "Prop instances")
        lists = kinds.map { k in Array(repeating: [], count: k.meshes.count) }
        shadowLists = [Array(repeating: [], count: kinds.count), Array(repeating: [], count: kinds.count)]
    }

    static func key(_ cx: Int, _ cz: Int, _ n: Int) -> Int { cz * n + cx }

    static func propID(chunk: Int, kind: Int, local: UInt32) -> UInt64 {
        UInt64(chunk) << 32 | UInt64(kind) << 20 | UInt64(local)
    }

    // MARK: Streaming

    func update(camera: float3) {
        let cs = WorldData.chunkSize
        let n = world.chunksPerSide
        let r = loadRadius
        let minX = max(Int((camera.x - r) / cs), 0), maxX = min(Int((camera.x + r) / cs), n - 1)
        let minZ = max(Int((camera.z - r) / cs), 0), maxZ = min(Int((camera.z + r) / cs), n - 1)
        var wanted: [(Int, Int, Float)] = []
        if minX <= maxX && minZ <= maxZ {
            for cz in minZ...maxZ {
                for cx in minX...maxX {
                    let center = float2((Float(cx) + 0.5) * cs, (Float(cz) + 0.5) * cs)
                    let d = simd_distance(center, camera.xz)
                    if d < r + cs * 0.71 {
                        let key = Self.key(cx, cz, n)
                        if chunks[key] == nil && !pending.contains(key) { wanted.append((cx, cz, d)) }
                    }
                }
            }
        }
        wanted.sort { $0.2 < $1.2 }
        let budget = max(0, 8 - pending.count)
        for (cx, cz, _) in wanted.prefix(budget) {
            let key = Self.key(cx, cz, n)
            pending.insert(key)
            let world = self.world
            let kindCount = kinds.count
            guard let placer else { continue }
            queue.async { [weak self] in
                let props = placer.placeProps(chunkX: cx, chunkZ: cz, world: world)
                let chunk = PropChunk(key: key, cx: cx, cz: cz, kinds: kindCount, props: props)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.pending.remove(key)
                    self.applyRemovals(chunk)
                    self.chunks[key] = chunk
                }
            }
        }
        // Unload far chunks.
        let unload = r + cs * 1.6
        for (key, c) in chunks {
            let center = float2((Float(c.cx) + 0.5) * cs, (Float(c.cz) + 0.5) * cs)
            if simd_distance(center, camera.xz) > unload { chunks.removeValue(forKey: key) }
        }
    }

    var isIdle: Bool { pending.isEmpty }

    private func applyRemovals(_ chunk: PropChunk) {
        guard !removed.isEmpty else { return }
        for k in 0..<chunk.byKind.count {
            var i = chunk.ids[k].count - 1
            while i >= 0 {
                if removed.contains(Self.propID(chunk: chunk.key, kind: k, local: chunk.ids[k][i])) {
                    chunk.byKind[k].remove(at: i)
                    chunk.ids[k].remove(at: i)
                }
                i -= 1
            }
        }
    }

    /// Reloads every chunk (after the placer's rules changed).
    func reloadAll() { chunks.removeAll() }

    // MARK: Queries

    /// Props of the given kinds within `radius` of a point, nearest first.
    func query(near p: float3, radius: Float, kinds filter: Set<Int>? = nil) -> [PropHit] {
        let cs = WorldData.chunkSize
        let n = world.chunksPerSide
        var hits: [PropHit] = []
        let minX = max(Int((p.x - radius - 20) / cs), 0), maxX = min(Int((p.x + radius + 20) / cs), n - 1)
        let minZ = max(Int((p.z - radius - 20) / cs), 0), maxZ = min(Int((p.z + radius + 20) / cs), n - 1)
        guard minX <= maxX, minZ <= maxZ else { return [] }
        for cz in minZ...maxZ {
            for cx in minX...maxX {
                guard let c = chunks[Self.key(cx, cz, n)] else { continue }
                for k in 0..<c.byKind.count {
                    if let filter, !filter.contains(k) { continue }
                    for (i, inst) in c.byKind[k].enumerated() {
                        let d = simd_distance(inst.posScale.xyz.xz, p.xz)
                        if d < radius { hits.append(PropHit(chunk: c.key, kind: k, index: i, instance: inst, distance: d)) }
                    }
                }
            }
        }
        return hits.sorted { $0.distance < $1.distance }
    }

    /// Removes a prop permanently (harvesting); returns its id.
    @discardableResult
    func remove(_ hit: PropHit) -> UInt64? {
        guard let c = chunks[hit.chunk], hit.kind < c.byKind.count, hit.index < c.byKind[hit.kind].count else { return nil }
        let id = Self.propID(chunk: c.key, kind: hit.kind, local: c.ids[hit.kind][hit.index])
        c.byKind[hit.kind].remove(at: hit.index)
        c.ids[hit.kind].remove(at: hit.index)
        removed.insert(id)
        return id
    }

    /// Pushes a circle (character) out of solid props. Returns the corrected position.
    func resolveCollisions(position: float3, radius: Float, height: Float) -> float3 {
        var p = position
        for hit in query(near: p, radius: radius + 12) {
            let kind = kinds[hit.kind]
            let inst = hit.instance
            let s = inst.scale
            let base = inst.position
            if p.y > base.y + kind.height * s || p.y + height < base.y - 0.5 { continue }
            switch kind.shape {
            case .none:
                continue
            case .cylinder(let r):
                let rr = r * s + radius
                var d = p.xz - base.xz
                let len = simd_length(d)
                if len < rr {
                    if len < 1e-4 { d = float2(1, 0) } else { d /= len }
                    let q = base.xz + d * rr
                    p.x = q.x
                    p.z = q.y
                }
            case .box(let hx, let hz):
                // Into the box's local frame.
                let yaw = inst.params.x
                let c = cos(yaw), sn = sin(yaw)
                let rel = p.xz - base.xz
                // Inverse of rotateY: local = R(-yaw) * rel.
                var lx = c * rel.x - sn * rel.y
                var lz = sn * rel.x + c * rel.y
                let ex = hx * s + radius, ez = hz * s + radius
                if abs(lx) < ex && abs(lz) < ez {
                    let px = ex - abs(lx), pz = ez - abs(lz)
                    if px < pz { lx = lx < 0 ? -ex : ex } else { lz = lz < 0 ? -ez : ez }
                    let wx = c * lx + sn * lz
                    let wz = -sn * lx + c * lz
                    p.x = base.x + wx
                    p.z = base.z + wz
                }
            }
        }
        return p
    }

    // MARK: Rendering

    private func lodIndex(_ kind: PropKind, _ d: Float) -> Int {
        for (i, limit) in kind.distances.enumerated() where d < limit * distanceScale { return i }
        return kind.distances.count
    }

    func prepare(frustum: Frustum, camera: float3, frame: Int, cascades: [(center: float2, radius: Float)]) {
        for k in lists.indices { for l in lists[k].indices { lists[k][l].removeAll(keepingCapacity: true) } }
        for c in shadowLists.indices { for k in shadowLists[c].indices { shadowLists[c][k].removeAll(keepingCapacity: true) } }
        let cs = WorldData.chunkSize
        for chunk in chunks.values {
            let lo = float3(Float(chunk.cx) * cs, chunk.minY, Float(chunk.cz) * cs)
            let hi = float3(Float(chunk.cx + 1) * cs, chunk.maxY, Float(chunk.cz + 1) * cs)
            let closest = simd_clamp(camera, lo, hi)
            let dmin = simd_distance(closest, camera)
            let far = float3(camera.x < (lo.x + hi.x) / 2 ? hi.x : lo.x, camera.y < (lo.y + hi.y) / 2 ? hi.y : lo.y,
                             camera.z < (lo.z + hi.z) / 2 ? hi.z : lo.z)
            let dmax = simd_distance(far, camera)
            let visible = frustum.intersects(min: lo, max: hi)

            // Shadow casters.
            for (ci, cascade) in cascades.enumerated() where ci < 2 {
                let cc = simd_clamp(cascade.center, lo.xz, hi.xz)
                guard simd_distance(cc, cascade.center) < cascade.radius + 20 else { continue }
                for (k, kind) in kinds.enumerated() where kind.castsShadow {
                    for inst in chunk.byKind[k] {
                        let d = simd_distance(inst.posScale.xyz.xz, cascade.center)
                        if d < cascade.radius + inst.posScale.w * 6 { shadowLists[ci][k].append(inst) }
                    }
                }
            }

            guard visible else { continue }
            for (k, kind) in kinds.enumerated() {
                let items = chunk.byKind[k]
                if items.isEmpty { continue }
                let maxDist = (kind.distances.last ?? 0) * distanceScale
                if dmin > maxDist { continue }
                let l0 = lodIndex(kind, dmin), l1 = lodIndex(kind, dmax)
                if l0 == l1 && l0 < kind.meshes.count {
                    lists[k][l0].append(contentsOf: items)
                } else {
                    for inst in items {
                        let p = inst.posScale.xyz
                        let l = lodIndex(kind, simd_distance(p, camera))
                        if l < kind.meshes.count { lists[k][l].append(inst) }
                    }
                }
            }
        }
        // Upload.
        let stride = MemoryLayout<PropInstance>.stride
        var total = 0
        for k in lists.indices { for l in lists[k].indices { total += lists[k][l].count } }
        for c in shadowLists.indices { for k in shadowLists[c].indices { total += shadowLists[c][k].count } }
        let buf = ring.buffer(frame: frame, minimumLength: max(total, 1) * stride)
        var cursor = 0
        ranges.removeAll(keepingCapacity: true)
        for c in shadowRanges.indices { shadowRanges[c].removeAll(keepingCapacity: true) }
        func write(_ items: [PropInstance]) -> Int {
            let start = cursor
            items.withUnsafeBytes { src in
                (buf.contents() + cursor * stride).copyMemory(from: src.baseAddress!, byteCount: src.count)
            }
            cursor += items.count
            return start * stride
        }
        drawnInstances = 0
        for k in lists.indices {
            for l in lists[k].indices where !lists[k][l].isEmpty {
                let off = write(lists[k][l])
                ranges.append(DrawRange(kind: k, lod: l, offset: off, count: lists[k][l].count))
                drawnInstances += lists[k][l].count
            }
        }
        for c in shadowLists.indices {
            for k in shadowLists[c].indices where !shadowLists[c][k].isEmpty {
                let off = write(shadowLists[c][k])
                let lod = min(c == 0 ? 0 : 1, kinds[k].meshes.count - 1)
                shadowRanges[c].append(DrawRange(kind: k, lod: lod, offset: off, count: shadowLists[c][k].count))
            }
        }
        buffer = buf
    }

    func draw(_ enc: MTLRenderCommandEncoder, frameUniforms: MTLBuffer, offset: Int, skyLUT: MTLTexture,
              shadow0: MTLTexture, shadow1: MTLTexture) {
        guard let buffer, !ranges.isEmpty else { return }
        enc.setRenderPipelineState(pipeline)
        enc.setDepthStencilState(gpu.depthState(write: true, compare: .greater))
        enc.setCullMode(.none)
        enc.setVertexBuffer(frameUniforms, offset: offset, index: 2)
        enc.setFragmentBuffer(frameUniforms, offset: offset, index: 0)
        enc.setFragmentTexture(skyLUT, index: 0)
        enc.setFragmentTexture(shadow0, index: 1)
        enc.setFragmentTexture(shadow1, index: 2)
        enc.setFragmentTexture(world.horizonShadow, index: 3)
        for r in ranges {
            let mesh = kinds[r.kind].meshes[r.lod]
            enc.setVertexBuffer(mesh.vertexBuffer, offset: 0, index: 0)
            enc.setVertexBuffer(buffer, offset: r.offset, index: 1)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: mesh.indexCount, indexType: .uint32,
                                      indexBuffer: mesh.indexBuffer, indexBufferOffset: 0, instanceCount: r.count)
        }
    }

    func drawShadows(_ enc: MTLRenderCommandEncoder, cascade: Int, frameUniforms: MTLBuffer, offset: Int, lightVP: float4x4) {
        guard let buffer, cascade < shadowRanges.count, !shadowRanges[cascade].isEmpty else { return }
        var vp = lightVP
        enc.setRenderPipelineState(shadowPipeline)
        enc.setVertexBuffer(frameUniforms, offset: offset, index: 2)
        enc.setVertexBytes(&vp, length: MemoryLayout<float4x4>.stride, index: 3)
        for r in shadowRanges[cascade] {
            let mesh = kinds[r.kind].meshes[r.lod]
            enc.setVertexBuffer(mesh.vertexBuffer, offset: 0, index: 0)
            enc.setVertexBuffer(buffer, offset: r.offset, index: 1)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: mesh.indexCount, indexType: .uint32,
                                      indexBuffer: mesh.indexBuffer, indexBufferOffset: 0, instanceCount: r.count)
        }
    }
}

/// Per-frame list of dynamic objects (characters, animals, items), drawn instanced per mesh.
final class ObjectBatch {
    private let gpu: GPU
    private(set) var meshes: [GPUMesh] = []
    private var items: [[ObjectInstance]] = []
    private var glowItems: [[ObjectInstance]] = []
    private var shadowless: [[ObjectInstance]] = []
    private let pipeline: MTLRenderPipelineState
    private let glowPipeline: MTLRenderPipelineState
    private let shadowPipeline: MTLRenderPipelineState
    private let ring: FrameBufferRing
    private var offsets: [(Int, Int, Int, Int)] = []   // mesh, kind (0 lit, 1 glow, 2 shadowless), offset, count
    private var buffer: MTLBuffer?

    init(gpu: GPU) {
        self.gpu = gpu
        pipeline = gpu.renderPipeline("Objects", vertex: "objectVertex", fragment: "litFragment",
                                      colors: [PostProcessor.colorFormat], depth: PostProcessor.depthFormat,
                                      samples: PostProcessor.sampleCount)
        glowPipeline = gpu.renderPipeline("Glow objects", vertex: "objectVertex", fragment: "glowFragment",
                                          colors: [PostProcessor.colorFormat], depth: PostProcessor.depthFormat,
                                          samples: PostProcessor.sampleCount, blend: .additive)
        shadowPipeline = gpu.renderPipeline("Objects shadow", vertex: "objectShadowVertex", fragment: nil,
                                            colors: [], depth: ShadowRenderer.format)
        ring = FrameBufferRing(gpu: gpu, initialLength: 256 * 1024, label: "Object instances")
    }

    func register(_ mesh: GPUMesh) -> Int {
        meshes.append(mesh)
        items.append([])
        glowItems.append([])
        shadowless.append([])
        return meshes.count - 1
    }

    func clear() {
        for i in items.indices {
            items[i].removeAll(keepingCapacity: true)
            glowItems[i].removeAll(keepingCapacity: true)
            shadowless[i].removeAll(keepingCapacity: true)
        }
    }

    func add(_ mesh: Int, _ model: float4x4, tint: float4 = float4(1, 1, 1, 0), sway: Float = 0, castsShadow: Bool = true) {
        let inst = ObjectInstance(model: model, tint: tint, extra: float4(sway, 0, 0, 0))
        if castsShadow { items[mesh].append(inst) } else { shadowless[mesh].append(inst) }
    }

    /// Additive, unlit glow (fireflies, magic, markers).
    func addGlow(_ mesh: Int, _ model: float4x4, color: float4, alpha: Float = 1) {
        glowItems[mesh].append(ObjectInstance(model: model, tint: color, extra: float4(0, 0, alpha, 0)))
    }

    func upload(frame: Int) {
        let stride = MemoryLayout<ObjectInstance>.stride
        var total = 0
        for i in items.indices { total += items[i].count + glowItems[i].count + shadowless[i].count }
        let buf = ring.buffer(frame: frame, minimumLength: max(total, 1) * stride)
        var cursor = 0
        offsets.removeAll(keepingCapacity: true)
        for (kind, lists) in [items, glowItems, shadowless].enumerated() {
            for (m, list) in lists.enumerated() where !list.isEmpty {
                list.withUnsafeBytes { src in
                    (buf.contents() + cursor * stride).copyMemory(from: src.baseAddress!, byteCount: src.count)
                }
                offsets.append((m, kind, cursor * stride, list.count))
                cursor += list.count
            }
        }
        buffer = buf
    }

    private func drawRanges(_ enc: MTLRenderCommandEncoder, kinds: Set<Int>) {
        guard let buffer else { return }
        for (m, kind, off, count) in offsets where kinds.contains(kind) {
            let mesh = meshes[m]
            enc.setVertexBuffer(mesh.vertexBuffer, offset: 0, index: 0)
            enc.setVertexBuffer(buffer, offset: off, index: 1)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: mesh.indexCount, indexType: .uint32,
                                      indexBuffer: mesh.indexBuffer, indexBufferOffset: 0, instanceCount: count)
        }
    }

    func draw(_ enc: MTLRenderCommandEncoder, frameUniforms: MTLBuffer, offset: Int, skyLUT: MTLTexture,
              shadow0: MTLTexture, shadow1: MTLTexture, horizon: MTLTexture) {
        enc.setRenderPipelineState(pipeline)
        enc.setDepthStencilState(gpu.depthState(write: true, compare: .greater))
        enc.setCullMode(.none)
        enc.setVertexBuffer(frameUniforms, offset: offset, index: 2)
        enc.setFragmentBuffer(frameUniforms, offset: offset, index: 0)
        enc.setFragmentTexture(skyLUT, index: 0)
        enc.setFragmentTexture(shadow0, index: 1)
        enc.setFragmentTexture(shadow1, index: 2)
        enc.setFragmentTexture(horizon, index: 3)
        drawRanges(enc, kinds: [0, 2])
    }

    func drawGlow(_ enc: MTLRenderCommandEncoder, frameUniforms: MTLBuffer, offset: Int) {
        enc.setRenderPipelineState(glowPipeline)
        enc.setDepthStencilState(gpu.depthState(write: false, compare: .greater))
        enc.setVertexBuffer(frameUniforms, offset: offset, index: 2)
        enc.setFragmentBuffer(frameUniforms, offset: offset, index: 0)
        drawRanges(enc, kinds: [1])
    }

    func drawShadows(_ enc: MTLRenderCommandEncoder, frameUniforms: MTLBuffer, offset: Int, lightVP: float4x4) {
        var vp = lightVP
        enc.setRenderPipelineState(shadowPipeline)
        enc.setVertexBuffer(frameUniforms, offset: offset, index: 2)
        enc.setVertexBytes(&vp, length: MemoryLayout<float4x4>.stride, index: 3)
        drawRanges(enc, kinds: [0])
    }
}
