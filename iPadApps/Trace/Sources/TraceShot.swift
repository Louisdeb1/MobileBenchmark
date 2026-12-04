import Foundation

/// CI screenshots: the workflow launches the app with `-shot N`, waits for the `shot-ready` file
/// in Documents, then captures the simulator screen. 1 table of contents, 2 a marble in flight, 3 a sheet with its hint.
enum ShotMode {
    static let index: Int? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-shot"), i + 1 < args.count else { return nil }
        return Int(args[i + 1])
    }()

    static var isActive: Bool { index != nil }

    private static var url: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("shot-ready")
    }

    static func markReady(after delay: Double) {
        guard isActive, let url else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            try? "ready".write(to: url, atomically: true, encoding: .utf8)
        }
    }

    static func reset() {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// The sheet a screenshot opens on, if any.
    static var sheet: Int? {
        switch index {
        case 2: return 2
        case 3: return 21
        default: return nil
        }
    }

    /// A U-shaped stroke that solves "Remonter".
    static var stroke: [Vec] {
        let p0 = pt(15, 21), p1 = pt(25, 90), p2 = pt(100, 90), p3 = pt(117, 47)
        return (0...120).map { i in
            let t = Double(i) / 120, u = 1 - t
            let a: Vec = p0 * (u * u * u) + p1 * (3 * u * u * t)
            let b: Vec = p2 * (3 * u * t * t) + p3 * (t * t * t)
            return a + b
        }
    }
}
