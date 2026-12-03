import Foundation
import Metal

struct ShaderDiagnostic: Identifiable, Hashable {
    let id = UUID()
    /// 1-based line in the user's code, nil when the problem is in the template.
    let line: Int?
    let column: Int?
    let message: String
}

enum CompileOutcome {
    case success(MTLRenderPipelineState, milliseconds: Double)
    case failure([ShaderDiagnostic])
}

final class ShaderCompiler {
    let device: MTLDevice
    let pixelFormat: MTLPixelFormat

    init(device: MTLDevice, pixelFormat: MTLPixelFormat) {
        self.device = device
        self.pixelFormat = pixelFormat
    }

    func compile(_ userSource: String) async -> CompileOutcome {
        let fullSource = ShaderTemplate.assemble(userSource)
        let offset = ShaderTemplate.userLineOffset
        let userLineCount = userSource.components(separatedBy: "\n").count
        let device = self.device
        let pixelFormat = self.pixelFormat

        return await Task.detached(priority: .userInitiated) { () -> CompileOutcome in
            let start = CFAbsoluteTimeGetCurrent()
            do {
                let options = MTLCompileOptions()
                options.mathMode = .fast
                let library = try device.makeLibrary(source: fullSource, options: options)
                guard let vertex = library.makeFunction(name: "sl_vertex"),
                      let fragment = library.makeFunction(name: "sl_fragment")
                else {
                    return .failure([ShaderDiagnostic(line: nil, column: nil,
                                                      message: "Fonctions du modèle introuvables.")])
                }
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = vertex
                descriptor.fragmentFunction = fragment
                descriptor.colorAttachments[0].pixelFormat = pixelFormat
                let pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
                let elapsed = (CFAbsoluteTimeGetCurrent() - start) * 1000
                return .success(pipeline, milliseconds: elapsed)
            } catch {
                return .failure(ShaderCompiler.diagnostics(from: error, offset: offset, userLineCount: userLineCount))
            }
        }.value
    }

    /// Turns "program_source:12:5: error: …" lines into diagnostics on the user's lines.
    static func diagnostics(from error: Error, offset: Int, userLineCount: Int) -> [ShaderDiagnostic] {
        let nsError = error as NSError
        let log = (nsError.userInfo[NSLocalizedDescriptionKey] as? String) ?? nsError.localizedDescription
        let pattern = #"program_source:(\d+):(\d+):\s*(?:fatal )?error:\s*(.*)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return [ShaderDiagnostic(line: nil, column: nil, message: log)]
        }

        var result: [ShaderDiagnostic] = []
        var seen = Set<String>()
        let ns = log as NSString
        for match in regex.matches(in: log, range: NSRange(location: 0, length: ns.length)) {
            let fullLine = Int(ns.substring(with: match.range(at: 1))) ?? 0
            let column = Int(ns.substring(with: match.range(at: 2)))
            var message = ns.substring(with: match.range(at: 3))
            let userLine = fullLine - offset
            let inUserCode = userLine >= 1 && userLine <= userLineCount
            if !inUserCode {
                if message.contains("shade") {
                    message = "La fonction float4 shade(float2 uv, float2 p, constant Uniforms &u) est introuvable ou n'a pas la bonne signature."
                } else {
                    message = "(modèle) " + message
                }
            }
            let key = "\(inUserCode ? userLine : -1):\(message)"
            if seen.insert(key).inserted {
                result.append(ShaderDiagnostic(line: inUserCode ? userLine : nil,
                                               column: inUserCode ? column : nil,
                                               message: message))
            }
        }
        if result.isEmpty {
            result.append(ShaderDiagnostic(line: nil, column: nil, message: log))
        }
        return result
    }
}
