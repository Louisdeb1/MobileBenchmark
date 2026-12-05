import Foundation

/// CI screenshots: the workflow launches the app with `-shot N`, waits for the `shot-ready` file
/// in Documents, then captures the simulator screen. 1 table of contents, 2 "Remonter" solved,
/// 3 a sheet with its hint, 4 "Zone interdite" solved by its reference strokes.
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
        case 4: return 23
        default: return nil
        }
    }

    /// Strokes put on the sheet before the marble is released, for the shots that play one.
    static var strokes: [[Vec]]? {
        switch index {
        case 2: return [stroke]
        case 4: return Reference.solutions[23].map(\.points)
        default: return nil
        }
    }

    /// Shot 4 is taken once the marble has reached the ring, whatever the time it takes.
    static var waitsForWin: Bool { index == 4 }

    /// A U-shaped stroke that solves "Remonter".
    static var stroke: [Vec] {
        let p0 = pt(16, 21), p1 = pt(35, 75), p2 = pt(90, 80), p3 = pt(117, 48)
        return (0...120).map { i in
            let t = Double(i) / 120, u = 1 - t
            let a: Vec = p0 * (u * u * u) + p1 * (3 * u * u * t)
            let b: Vec = p2 * (3 * u * t * t) + p3 * (t * t * t)
            return a + b
        }
    }
}
