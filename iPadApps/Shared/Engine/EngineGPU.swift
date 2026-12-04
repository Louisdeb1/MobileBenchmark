import Metal
import MetalKit
import simd

/// Shared Metal objects and small factory helpers used by every renderer of the games.
final class GPU {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let library: MTLLibrary

    /// The iOS Simulator has no memoryless storage and a few other limits.
    let isSimulator: Bool = {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }()

    private var computeCache: [String: MTLComputePipelineState] = [:]
    private var depthCache: [String: MTLDepthStencilState] = [:]

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary() else { return nil }
        self.device = device
        self.queue = queue
        self.library = library
    }

    var transientStorage: MTLStorageMode { isSimulator ? .private : .memoryless }

    enum Blend { case none, alpha, additive, premultiplied }

    func renderPipeline(_ label: String, vertex: String, fragment: String?,
                        colors: [MTLPixelFormat], depth: MTLPixelFormat = .invalid,
                        samples: Int = 1, blend: Blend = .none) -> MTLRenderPipelineState {
        let d = MTLRenderPipelineDescriptor()
        d.label = label
        guard let vf = library.makeFunction(name: vertex) else { fatalError("Missing vertex function \(vertex)") }
        d.vertexFunction = vf
        if let fragment {
            guard let ff = library.makeFunction(name: fragment) else { fatalError("Missing fragment function \(fragment)") }
            d.fragmentFunction = ff
        }
        for (i, format) in colors.enumerated() {
            let a = d.colorAttachments[i]!
            a.pixelFormat = format
            switch blend {
            case .none:
                a.isBlendingEnabled = false
            case .alpha:
                a.isBlendingEnabled = true
                a.rgbBlendOperation = .add
                a.alphaBlendOperation = .add
                a.sourceRGBBlendFactor = .sourceAlpha
                a.destinationRGBBlendFactor = .oneMinusSourceAlpha
                a.sourceAlphaBlendFactor = .one
                a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            case .additive:
                a.isBlendingEnabled = true
                a.rgbBlendOperation = .add
                a.alphaBlendOperation = .add
                a.sourceRGBBlendFactor = .one
                a.destinationRGBBlendFactor = .one
                a.sourceAlphaBlendFactor = .one
                a.destinationAlphaBlendFactor = .one
            case .premultiplied:
                a.isBlendingEnabled = true
                a.rgbBlendOperation = .add
                a.alphaBlendOperation = .add
                a.sourceRGBBlendFactor = .one
                a.destinationRGBBlendFactor = .oneMinusSourceAlpha
                a.sourceAlphaBlendFactor = .one
                a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
        }
        d.depthAttachmentPixelFormat = depth
        d.rasterSampleCount = samples
        do {
            return try device.makeRenderPipelineState(descriptor: d)
        } catch {
            fatalError("Pipeline \(label) failed: \(error)")
        }
    }

    func compute(_ name: String) -> MTLComputePipelineState {
        if let cached = computeCache[name] { return cached }
        guard let f = library.makeFunction(name: name) else { fatalError("Missing kernel \(name)") }
        do {
            let p = try device.makeComputePipelineState(function: f)
            computeCache[name] = p
            return p
        } catch {
            fatalError("Kernel \(name) failed: \(error)")
        }
    }

    func depthState(write: Bool, compare: MTLCompareFunction) -> MTLDepthStencilState {
        let key = "\(write)-\(compare.rawValue)"
        if let cached = depthCache[key] { return cached }
        let d = MTLDepthStencilDescriptor()
        d.isDepthWriteEnabled = write
        d.depthCompareFunction = compare
        let s = device.makeDepthStencilState(descriptor: d)!
        depthCache[key] = s
        return s
    }

    func texture(_ format: MTLPixelFormat, _ width: Int, _ height: Int,
                 usage: MTLTextureUsage, storage: MTLStorageMode = .private,
                 samples: Int = 1, label: String? = nil) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: max(width, 1), height: max(height, 1), mipmapped: false)
        d.usage = usage
        d.storageMode = storage
        if samples > 1 {
            d.textureType = .type2DMultisample
            d.sampleCount = samples
        }
        let t = device.makeTexture(descriptor: d)!
        t.label = label
        return t
    }

    func buffer<T>(_ array: [T], label: String? = nil) -> MTLBuffer {
        let length = max(MemoryLayout<T>.stride * array.count, 16)
        let b: MTLBuffer
        if array.isEmpty {
            b = device.makeBuffer(length: length, options: .storageModeShared)!
        } else {
            b = array.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)! }
        }
        b.label = label
        return b
    }

    func buffer(length: Int, label: String? = nil) -> MTLBuffer {
        let b = device.makeBuffer(length: max(length, 16), options: .storageModeShared)!
        b.label = label
        return b
    }

    /// Dispatches a 2D grid of threads (kernels must bounds-check their gid).
    func dispatch2D(_ encoder: MTLComputeCommandEncoder, _ pipeline: MTLComputePipelineState, _ width: Int, _ height: Int) {
        encoder.setComputePipelineState(pipeline)
        let tg = MTLSize(width: 16, height: 16, depth: 1)
        encoder.dispatchThreadgroups(MTLSize(width: (width + 15) / 16, height: (height + 15) / 16, depth: 1), threadsPerThreadgroup: tg)
    }

    func dispatch1D(_ encoder: MTLComputeCommandEncoder, _ pipeline: MTLComputePipelineState, _ count: Int) {
        encoder.setComputePipelineState(pipeline)
        let w = 64
        encoder.dispatchThreadgroups(MTLSize(width: (count + w - 1) / w, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: w, height: 1, depth: 1))
    }
}

/// Ring of per-frame buffers that grow when needed (triple buffering).
final class FrameBufferRing {
    private let gpu: GPU
    private var buffers: [MTLBuffer]
    private let label: String

    init(gpu: GPU, initialLength: Int, label: String) {
        self.gpu = gpu
        self.label = label
        buffers = (0..<3).map { _ in gpu.buffer(length: initialLength, label: label) }
    }

    func buffer(frame: Int, minimumLength: Int) -> MTLBuffer {
        let i = frame % 3
        if buffers[i].length < minimumLength {
            buffers[i] = gpu.buffer(length: minimumLength + minimumLength / 2, label: label)
        }
        return buffers[i]
    }
}
