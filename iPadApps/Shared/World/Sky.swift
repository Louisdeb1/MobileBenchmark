import Metal
import simd

/// Swift twin of SkyParams (Sky.metal).
struct SkyParams {
    var sunDir: float4
    var moonDir: float4
    var camera: float4
}

@inline(__always) func vexp(_ v: float3) -> float3 { float3(exp(v.x), exp(v.y), exp(v.z)) }

/// CPU version of the atmosphere model, used for the sun colour and the ambient light.
enum Atmosphere {
    static let rg: Float = 6360, rt: Float = 6420
    static let betaR = float3(5.802e-3, 13.558e-3, 33.1e-3)
    static let betaMs: Float = 3.996e-3, betaMe: Float = 4.40e-3
    static let ozone = float3(0.650e-3, 1.881e-3, 0.085e-3)

    static func densities(_ h: Float, haze: Float) -> float3 {
        float3(exp(-h / 8), exp(-h / 1.2) * haze, max(0, 1 - abs(h - 25) / 15))
    }

    static func exitDistance(_ ro: float3, _ rd: float3, _ r: Float) -> Float {
        let b = simd_dot(ro, rd), c = simd_dot(ro, ro) - r * r
        let d = b * b - c
        return d < 0 ? -1 : -b + sqrt(d)
    }

    static func hitDistance(_ ro: float3, _ rd: float3, _ r: Float) -> Float {
        let b = simd_dot(ro, rd), c = simd_dot(ro, ro) - r * r
        let d = b * b - c
        return d < 0 ? -1 : -b - sqrt(d)
    }

    static func transmittance(from p: float3, towards l: float3, haze: Float, steps: Int = 8) -> float3 {
        if hitDistance(p, l, rg) > 0 { return .zero }
        let t = exitDistance(p, l, rt)
        let ds = t / Float(steps)
        var od = float3.zero
        for i in 0..<steps {
            let q = p + l * ((Float(i) + 0.5) * ds)
            od += densities(simd_length(q) - rg, haze: haze) * ds
        }
        return vexp(-(betaR * od.x + float3(repeating: betaMe * od.y) + ozone * od.z))
    }

    static func radiance(dir: float3, light: float3, altitudeKm: Float, haze: Float) -> float3 {
        let ro = float3(0, rg + max(altitudeKm, 0.002), 0)
        let tTop = exitDistance(ro, dir, rt)
        let tGround = hitDistance(ro, dir, rg)
        var tMax = tGround > 0 ? tGround : tTop
        if tMax <= 0 { return .zero }
        tMax = min(tMax, 400)
        let steps = 12
        let ds = tMax / Float(steps)
        let mu = simd_dot(dir, light)
        let phaseR = 3 / (16 * Float.pi) * (1 + mu * mu)
        let g: Float = 0.8
        let phaseM = 3 / (8 * Float.pi) * ((1 - g * g) * (1 + mu * mu)) / ((2 + g * g) * pow(1 + g * g - 2 * g * mu, 1.5))
        var od = float3.zero
        var sum = float3.zero
        for i in 0..<steps {
            let p = ro + dir * ((Float(i) + 0.5) * ds)
            let d = densities(simd_length(p) - rg, haze: haze)
            od += d * ds
            let ts = transmittance(from: p, towards: light, haze: haze, steps: 4)
            let tv = vexp(-(betaR * od.x + float3(repeating: betaMe * od.y) + ozone * od.z))
            sum += tv * ts * (betaR * d.x * phaseR + float3(repeating: betaMs * d.y * phaseM)) * ds
        }
        return sum
    }
}

/// Lighting state derived from the time of day.
struct SkyState {
    var sunDir = float3(0, 1, 0)
    var moonDir = float3(0, -1, 0)
    var lightDir = float3(0, 1, 0)
    var lightColor = float3(1, 1, 1)
    var ambientTop = float3(0.3, 0.35, 0.45)
    var ambientBottom = float3(0.1, 0.1, 0.1)
    var night: Float = 0
    var exposure: Float = 1
    var shadowsEnabled = true
}

/// Computes sun, moon and ambient light, and renders the sky (LUT + full-screen pass).
final class SkyRenderer {
    static let sunIntensity: Float = 22
    static let moonIntensity: Float = 0.04
    let lut: MTLTexture
    private let gpu: GPU
    private let pipeline: MTLRenderPipelineState
    private(set) var params = SkyParams(sunDir: .zero, moonDir: .zero, camera: .zero)
    var haze: Float = 1
    var starBrightness: Float = 1
    var moonPhase: Float = 0.6
    /// Latitude-like tilt of the sun path (radians).
    var sunTilt: Float = 0.5
    private var adaptedExposure: Float = 0

    init(gpu: GPU) {
        self.gpu = gpu
        lut = gpu.texture(.rgba16Float, 192, 108, usage: [.shaderRead, .shaderWrite], label: "Sky LUT")
        pipeline = gpu.renderPipeline("Sky", vertex: "skyVertex", fragment: "skyFragment",
                                      colors: [PostProcessor.colorFormat], depth: PostProcessor.depthFormat,
                                      samples: PostProcessor.sampleCount)
    }

    /// Sun direction for a time of day in [0, 1) (0 = midnight, 0.5 = noon).
    func sunDirection(timeOfDay t: Float) -> float3 {
        let a = (t - 0.25) * 2 * Float.pi
        return simd_normalize(float3(cos(a), sin(a) * cos(sunTilt), sin(a) * sin(sunTilt)))
    }

    /// Updates the lighting for the time of day, weather and camera altitude.
    func update(timeOfDay: Float, cloudCover: Float, rain: Float, cameraAltitude: Float, dt: Float) -> SkyState {
        var s = SkyState()
        s.sunDir = sunDirection(timeOfDay: timeOfDay)
        let moonRaw = -s.sunDir + float3(0.15, 0.25, -0.2)
        s.moonDir = simd_normalize(moonRaw)
        let sunY = s.sunDir.y
        s.night = 1 - smoothstepf(-0.12, 0.06, sunY)

        let altKm = max(cameraAltitude, 1) / 1000
        let ground = float3(0, Atmosphere.rg + altKm, 0)
        let sunT = Atmosphere.transmittance(from: ground, towards: s.sunDir, haze: haze)
        let horizon = smoothstepf(-0.03, 0.04, sunY)
        let weather = 1 - cloudCover * 0.55 - rain * 0.3
        let sunLight = sunT * Self.sunIntensity * horizon * weather

        let moonVis = smoothstepf(-0.05, 0.1, s.moonDir.y)
        let moonLight = float3(0.55, 0.65, 0.95) * Self.moonIntensity * 9 * moonVis * (0.4 + 0.6 * moonPhase) * (1 - cloudCover * 0.6)

        if sunY > -0.02 {
            s.lightDir = s.sunDir
            s.lightColor = sunLight
            s.shadowsEnabled = sunY > 0.0
        } else {
            s.lightDir = s.moonDir
            s.lightColor = moonLight
            s.shadowsEnabled = moonVis > 0.3
        }

        // Ambient from a few sky directions (sun + moon contributions).
        var sky = float3.zero
        let dirs: [float3] = [float3(0, 1, 0), simd_normalize(float3(1, 0.35, 0)), simd_normalize(float3(-1, 0.35, 0)),
                              simd_normalize(float3(0, 0.35, 1)), simd_normalize(float3(0, 0.35, -1))]
        for d in dirs {
            sky += Atmosphere.radiance(dir: d, light: s.sunDir, altitudeKm: altKm, haze: haze) * Self.sunIntensity
        }
        sky /= Float(dirs.count)
        let nightSky = float3(0.010, 0.014, 0.026) + moonLight * 0.15
        var top = sky * Float.pi * 0.85 + nightSky
        // Overcast: ambient becomes grey and relatively stronger.
        let grey = float3(repeating: luminance(top))
        top = top + (grey * 1.15 - top) * cloudCover * 0.7
        s.ambientTop = top
        let bounce = s.lightColor * max(s.lightDir.y, 0) * 0.07 * float3(0.85, 1.0, 0.7)
        s.ambientBottom = top * 0.28 + bounce

        // Auto exposure from the light hitting a horizontal surface.
        let sceneLight = luminance(s.lightColor) * max(s.lightDir.y, 0) + luminance(top)
        let target = clampf(1.7 / (sceneLight + 0.25), 0.03, 7)
        if adaptedExposure == 0 { adaptedExposure = target }
        adaptedExposure += (target - adaptedExposure) * damp(1.5, dt)
        s.exposure = adaptedExposure

        params = SkyParams(sunDir: float4(s.sunDir, Self.sunIntensity),
                           moonDir: float4(s.moonDir, Self.moonIntensity * moonVis * (0.4 + 0.6 * moonPhase)),
                           camera: float4(altKm, haze * (1 + rain * 2), starBrightness, moonPhase))
        return s
    }

    func computeLUT(commandBuffer: MTLCommandBuffer) {
        guard let enc = commandBuffer.makeComputeCommandEncoder() else { return }
        enc.label = "Sky LUT"
        var p = params
        enc.setTexture(lut, index: 0)
        enc.setBytes(&p, length: MemoryLayout<SkyParams>.stride, index: 0)
        gpu.dispatch2D(enc, gpu.compute("skyViewLUT"), lut.width, lut.height)
        enc.endEncoding()
    }

    /// Draws the sky behind everything (reversed depth: only where depth is still 0).
    func draw(_ enc: MTLRenderCommandEncoder, frameUniforms: MTLBuffer, offset: Int) {
        var p = params
        enc.setRenderPipelineState(pipeline)
        enc.setDepthStencilState(gpu.depthState(write: false, compare: .greaterEqual))
        enc.setVertexBuffer(frameUniforms, offset: offset, index: 0)
        enc.setFragmentBuffer(frameUniforms, offset: offset, index: 0)
        enc.setFragmentBytes(&p, length: MemoryLayout<SkyParams>.stride, index: 1)
        enc.setFragmentTexture(lut, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }
}
