import Foundation
import Observation
import simd

enum Tool: Int, CaseIterable, Identifiable {
    case attract, repel, vortex, stir

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .attract: return "Attirer"
        case .repel: return "Repousser"
        case .vortex: return "Tourbillon"
        case .stir: return "Remuer"
        }
    }

    var symbol: String {
        switch self {
        case .attract: return "scope"
        case .repel: return "burst"
        case .vortex: return "tornado"
        case .stir: return "hand.draw"
        }
    }
}

enum Palette: Int, CaseIterable, Identifiable {
    case neon, fire, ocean, aurora, gold, rainbow

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .neon: return "Néon"
        case .fire: return "Feu"
        case .ocean: return "Océan"
        case .aurora: return "Aurore"
        case .gold: return "Or"
        case .rainbow: return "Arc-en-ciel"
        }
    }

    /// Slow → medium → fast colours (linear RGB).
    var colors: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) {
        switch self {
        case .neon: return (SIMD4<Float>(0.05, 0.15, 0.95, 1), SIMD4<Float>(0.85, 0.10, 0.85, 1), SIMD4<Float>(1.0, 0.85, 1.0, 1))
        case .fire: return (SIMD4<Float>(0.55, 0.04, 0.0, 1), SIMD4<Float>(1.0, 0.42, 0.04, 1), SIMD4<Float>(1.0, 0.95, 0.6, 1))
        case .ocean: return (SIMD4<Float>(0.0, 0.10, 0.45, 1), SIMD4<Float>(0.0, 0.60, 0.90, 1), SIMD4<Float>(0.80, 1.0, 1.0, 1))
        case .aurora: return (SIMD4<Float>(0.0, 0.45, 0.28, 1), SIMD4<Float>(0.10, 0.90, 0.70, 1), SIMD4<Float>(0.75, 0.50, 1.0, 1))
        case .gold: return (SIMD4<Float>(0.40, 0.22, 0.04, 1), SIMD4<Float>(0.95, 0.68, 0.18, 1), SIMD4<Float>(1.0, 1.0, 0.85, 1))
        case .rainbow: return (SIMD4<Float>(1, 0, 0, 1), SIMD4<Float>(0, 1, 0, 1), SIMD4<Float>(0, 0, 1, 1))
        }
    }

    var isRainbow: Bool { self == .rainbow }
}

enum StartShape: Int, CaseIterable, Identifiable {
    case rain, galaxy, bigBang, ring

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .rain: return "Pluie"
        case .galaxy: return "Galaxie"
        case .bigBang: return "Big Bang"
        case .ring: return "Anneau"
        }
    }

    var symbol: String {
        switch self {
        case .rain: return "sparkles"
        case .galaxy: return "hurricane"
        case .bigBang: return "sun.max"
        case .ring: return "circle.dotted"
        }
    }
}

enum EdgeMode: Int, CaseIterable, Identifiable {
    case bounce, wrap

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .bounce: return "Rebond"
        case .wrap: return "Traverser"
        }
    }
}

@Observable
final class SimulationSettings {
    var tool: Tool = .vortex
    var strength: Double = 1.0
    var particleCount: Int = 1_000_000
    var palette: Palette = .neon
    var trails: Bool = true
    var trailLength: Double = 0.55
    var gravityEnabled: Bool = false
    var damping: Double = 0.5
    var pointSize: Double = 1.5
    var brightness: Double = 1.0
    var edgeMode: EdgeMode = .bounce
    var shape: StartShape = .galaxy
    var paused: Bool = false
    var resetToken: Int = 0

    /// Written by the renderer.
    var fps: Double = 0

    static let countOptions = [250_000, 500_000, 1_000_000, 2_000_000]

    static func countLabel(_ count: Int) -> String {
        if count >= 1_000_000 {
            let millions = Double(count) / 1_000_000
            return millions == millions.rounded() ? "\(Int(millions)) M" : String(format: "%.1f M", millions)
        }
        return "\(count / 1000) k"
    }

    /// Fraction of the previous frame that disappears each frame.
    var fadeAmount: Float {
        let t = Float(min(max(trailLength, 0), 1))
        return 0.25 * powf(0.04, t)
    }

    func restart() {
        resetToken += 1
    }
}
