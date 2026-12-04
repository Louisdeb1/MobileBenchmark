import Foundation

/// One reference stroke, as control points. Sampled the same way as the level-design tools.
enum RefStroke {
    case line([Vec])
    case quad(Vec, Vec, Vec)
    case cubic(Vec, Vec, Vec, Vec)

    var points: [Vec] {
        switch self {
        case .line(let corners):
            var out = [corners[0]]
            for (a, b) in zip(corners, corners.dropFirst()) {
                let n = max(1, Int((b - a).length / 0.95))
                for i in 1...n { out.append(a + (b - a) * (Double(i) / Double(n))) }
            }
            return out
        case .quad(let p0, let m, let p2):
            let n = max(10, Int((p2 - p0).length))
            return (0...n).map { i in
                let t = Double(i) / Double(n), u = 1 - t
                let a: Vec = p0 * (u * u) + m * (2 * u * t)
                return a + p2 * (t * t)
            }
        case .cubic(let p0, let p1, let p2, let p3):
            return (0...120).map { i in
                let t = Double(i) / 120, u = 1 - t
                let a: Vec = p0 * (u * u * u) + p1 * (3 * u * u * t)
                let b: Vec = p2 * (3 * u * t * t) + p3 * (t * t * t)
                return a + b
            }
        }
    }
}

/// A solution per sheet that still wins when its strokes are nudged by a fraction of a unit.
/// Checked on CI by `TraceVerify`; also proves every par is reachable without luck.
enum Reference {
    static let solutions: [[RefStroke]] = [
        // 1 Une pente, 28
        [.quad(pt(21.5, 36.9), pt(33.3, 58.7), pt(40.3, 54.1))],
        // 2 (aucune)
        [],
        // 3 Remonter, 72
        [.line([pt(19.9, 19.7), pt(90.9, 31.4)])],
        // 4 La fenêtre, 27
        [.quad(pt(14.4, 45.5), pt(24.3, 61.4), pt(36.1, 56.7))],
        // 5 Sous le toit, 82
        [.line([pt(19.0, 19.8), pt(67.8, 23.3)]), .cubic(pt(120.5, 50.3), pt(125.6, 51.9), pt(102.3, 71.0), pt(94.7, 63.5))],
        // 6 Le pilier, 49
        [.quad(pt(14.9, 19.9), pt(48.5, 48.2), pt(55.9, 43.0))],
        // 7 Deux étages, 129
        [.line([pt(8.8, 36.5), pt(56.1, 38.9)]), .line([pt(121.8, 57.2), pt(42.7, 76.9)])],
        // 8 Le couloir, 21
        [.line([pt(13.4, 22.7), pt(31.0, 33.9)])],
        // 9 Lancée, 5
        [.quad(pt(100.6, 40.0), pt(100.9, 42.2), pt(104.8, 38.3))],
        // 10 Le puits, 53
        [.line([pt(19.2, 22.7), pt(70.9, 33.3)])],
        // 11 Premier ressort, 90
        [.cubic(pt(19.5, 19.5), pt(56.3, 57.1), pt(92.7, 62.8), pt(96.8, 52.4))],
        // 12 Sol piégé, 59
        [.line([pt(19.1, 25.1), pt(76.4, 39.1)])],
        // 13 Entre les pointes, 60
        [.line([pt(19.7, 38.1), pt(78.0, 52.4)])],
        // 14 (aucune)
        [],
        // 15 Plafond hérissé, 100
        [.line([pt(13.7, 49.9), pt(113.6, 56.6)])],
        // 16 Le tremplin, 49
        [.line([pt(14.9, 35.8), pt(62.9, 46.4)])],
        // 17 (aucune)
        [],
        // 18 (aucune)
        [],
        // 19 Zigzag, 148
        [.line([pt(13.4, 21.7), pt(84.4, 25.1)]), .line([pt(120.2, 43.8), pt(45.8, 61.4)])],
        // 20 La cage, 43
        [.quad(pt(18.0, 19.5), pt(48.3, 41.9), pt(55.3, 36.9))],
        // 21 Le souffle, 42
        [.line([pt(19.2, 35.5), pt(61.0, 38.9)])],
        // 22 Vent de face, 70
        [.cubic(pt(12.6, 41.0), pt(38.1, 61.9), pt(61.2, 75.7), pt(73.8, 68.4))],
        // 23 Le passage, 0
        [.line([pt(12.7, 38.1), pt(12.7, 38.1)])],
        // 24 (aucune)
        [],
        // 25 L'hélice, 21
        [.quad(pt(19.2, 28.5), pt(41.7, 32.9), pt(39.3, 33.0))],
        // 26 Deux portes, 1
        [.quad(pt(12.5, 47.1), pt(12.3, 47.2), pt(11.9, 47.0))],
        // 27 (aucune)
        [],
        // 28 (aucune)
        [],
        // 29 Sans filet, 60
        [.quad(pt(14.1, 20.4), pt(11.5, 19.6), pt(18.6, 23.3)), .quad(pt(23.6, 29.9), pt(62.8, 57.2), pt(71.4, 50.2))],
        // 30 (aucune)
        [],
    ]
}

