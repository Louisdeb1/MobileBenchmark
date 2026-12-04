import Foundation

/// Best stars per sheet, kept in UserDefaults.
final class TraceProgress: ObservableObject {
    private let key = "trace.stars"
    @Published private(set) var stars: [Int]
    @Published var sound: Bool { didSet { UserDefaults.standard.set(sound, forKey: "trace.sound") } }

    init() {
        let saved = UserDefaults.standard.array(forKey: key) as? [Int] ?? []
        stars = (0..<Levels.all.count).map { $0 < saved.count ? saved[$0] : 0 }
        UserDefaults.standard.register(defaults: ["trace.sound": true])
        sound = UserDefaults.standard.bool(forKey: "trace.sound")
    }

    var total: Int { stars.reduce(0, +) }
    var solved: Int { stars.filter { $0 > 0 }.count }

    /// A sheet opens once one of the two before it is solved, so a stuck player can skip one.
    func isUnlocked(_ i: Int) -> Bool {
        if i == 0 { return true }
        if stars[i - 1] > 0 { return true }
        return i >= 2 && stars[i - 2] > 0
    }

    func record(level i: Int, stars s: Int) {
        guard i < stars.count, s > stars[i] else { return }
        stars[i] = s
        UserDefaults.standard.set(stars, forKey: key)
    }
}
