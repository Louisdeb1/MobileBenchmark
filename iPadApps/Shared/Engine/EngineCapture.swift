import Foundation

/// Support for the CI screenshots: the workflow launches the app with `-shot N`, waits for the
/// `shot-ready` file in the app's Documents folder, then captures the simulator screen.
enum ShotMode {
    /// The requested screenshot preset, if the app was launched with `-shot N`.
    static let index: Int? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-shot"), i + 1 < args.count else { return nil }
        return Int(args[i + 1])
    }()

    static var isActive: Bool { index != nil }

    private static var url: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("shot-ready")
    }

    private static var marked = false

    /// Writes the ready flag once (call when the scene is fully loaded and has rendered a few frames).
    static func markReady() {
        guard isActive, !marked, let url else { return }
        marked = true
        try? "ready".write(to: url, atomically: true, encoding: .utf8)
    }

    /// Removes a stale flag from a previous launch.
    static func reset() {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
