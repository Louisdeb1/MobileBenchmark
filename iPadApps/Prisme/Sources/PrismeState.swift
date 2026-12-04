import Foundation
import SwiftUI

enum PrismeOverlay: Equatable {
    case title, playing, paused, gameOver
}

struct PrismeToast: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var text: String
    var color: Color
}

struct PrismeResult: Equatable {
    var mode: ArenaMode
    var score: Int
    var kills: Int
    var seconds: Int
    var multiplier: Int
    var best: Int
    var record: Bool
}

/// What SwiftUI shows over the arena.
final class PrismeHUDState: ObservableObject {
    @Published var overlay: PrismeOverlay = .title
    @Published var score = 0
    @Published var multiplier = 1
    @Published var lives = 3
    @Published var bombs = 3
    @Published var timeLeft = 180
    @Published var mode: ArenaMode = .classic
    @Published var toast: PrismeToast?
    @Published var result: PrismeResult?
    @Published var bestClassic = UserDefaults.standard.integer(forKey: "prisme.best.classic")
    @Published var bestTimed = UserDefaults.standard.integer(forKey: "prisme.best.timed")
    @Published var fps = 0

    func best(_ mode: ArenaMode) -> Int { mode == .classic ? bestClassic : bestTimed }

    /// Stores a score; returns true for a new record.
    func record(_ score: Int, mode: ArenaMode) -> Bool {
        guard score > best(mode) else { return false }
        if mode == .classic {
            bestClassic = score
            UserDefaults.standard.set(score, forKey: "prisme.best.classic")
        } else {
            bestTimed = score
            UserDefaults.standard.set(score, forKey: "prisme.best.timed")
        }
        return true
    }
}

final class PrismeSettings: ObservableObject {
    static let shared = PrismeSettings()
    private let d = UserDefaults.standard

    @Published var music: Double { didSet { d.set(music, forKey: "music") } }
    @Published var effects: Double { didSet { d.set(effects, forKey: "effects") } }
    @Published var bloom: Double { didSet { d.set(bloom, forKey: "bloom") } }
    @Published var shake: Bool { didSet { d.set(shake, forKey: "shake") } }
    @Published var autoAim: Bool { didSet { d.set(autoAim, forKey: "autoAim") } }
    @Published var renderScale: Double { didSet { d.set(renderScale, forKey: "renderScale") } }
    @Published var fps: Int { didSet { d.set(fps, forKey: "fps") } }
    @Published var showFPS: Bool { didSet { d.set(showFPS, forKey: "showFPS") } }

    private init() {
        d.register(defaults: [
            "music": 0.7, "effects": 0.9, "bloom": 1.0, "shake": true, "autoAim": false,
            "renderScale": 1.0, "fps": 120, "showFPS": false,
        ])
        music = d.double(forKey: "music")
        effects = d.double(forKey: "effects")
        bloom = d.double(forKey: "bloom")
        shake = d.bool(forKey: "shake")
        autoAim = d.bool(forKey: "autoAim")
        renderScale = d.double(forKey: "renderScale")
        fps = d.integer(forKey: "fps")
        showFPS = d.bool(forKey: "showFPS")
    }
}

extension EnemyKind {
    var uiColor: Color { Color(red: Double(color.x), green: Double(color.y), blue: Double(color.z)) }
}
