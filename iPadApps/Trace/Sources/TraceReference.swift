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

/// One solution per sheet. Each wins as drawn here, and still wins in most tries when its strokes are
/// nudged by half a unit, so every par is within reach of a steady hand. Checked on CI by `TraceVerify`.
enum Reference {
    static let solutions: [[RefStroke]] = [
        // 1 Une pente, 35
        [.quad(pt(20.5, 39.2), pt(35.7, 64.0), pt(46.0, 59.4))],
        // 2 Le mur, 64
        [.line([pt(18.1, 28.8), pt(81.4, 40.0)])],
        // 3 Remonter, 64
        [.quad(pt(16.2, 21.4), pt(58.2, 66.0), pt(66.4, 55.6))],
        // 4 La fenêtre, 46
        [.quad(pt(11.7, 33.0), pt(30.9, 63.1), pt(47.1, 56.9))],
        // 5 Sous le toit, 82
        [.line([pt(15.8, 26.5), pt(62.7, 29.9)]), .cubic(pt(123.2, 47.0), pt(118.7, 42.0), pt(121.4, 79.5), pt(105.0, 68.7))],
        // 6 Le pilier, 56
        [.quad(pt(10.8, 19.8), pt(47.0, 51.0), pt(59.0, 44.0))],
        // 7 Deux étages, 107
        [.line([pt(13.6, 36.2), pt(67.9, 40.5)]), .line([pt(103.4, 46.1), pt(53.0, 60.9)])],
        // 8 Le couloir, 24
        [.line([pt(13.2, 21.3), pt(34.2, 32.4)])],
        // 9 Lancée, 15
        [.quad(pt(98.1, 39.5), pt(103.3, 42.6), pt(111.9, 36.9))],
        // 10 Le puits, 47
        [.quad(pt(16.6, 24.7), pt(50.5, 52.8), pt(56.4, 47.0))],
        // 11 Premier ressort, 100
        [.cubic(pt(16.6, 22.2), pt(36.9, 49.9), pt(94.3, 55.8), pt(106.0, 38.1))],
        // 12 Sol piégé, 63
        [.line([pt(18.7, 28.1), pt(80.3, 41.5)])],
        // 13 Entre les pointes, 64
        [.line([pt(19.2, 37.4), pt(80.9, 54.9)])],
        // 14 Trois ressorts, 63
        [.quad(pt(12.1, 20.1), pt(61.0, 40.5), pt(72.1, 35.4))],
        // 15 Plafond hérissé, 106
        [.line([pt(13.1, 50.2), pt(118.6, 59.8)])],
        // 16 Le tremplin, 54
        [.line([pt(12.5, 35.2), pt(65.3, 45.0)])],
        // 17 Par-dessus, 147
        [.line([pt(17.0, 15.0), pt(82.0, 22.0)]), .line([pt(94.0, 66.0), pt(104.0, 88.0), pt(116.0, 92.2), pt(128.0, 88.0), pt(138.0, 58.0)])],
        // 18 Plus haut que soi, 86
        [.line([pt(18.0, 25.0), pt(91.6, 70.3)])],
        // 19 Zigzag, 133
        [.line([pt(12.4, 26.9), pt(76.5, 32.3)]), .line([pt(115.6, 37.5), pt(49.4, 57.0)])],
        // 20 La cage, 126
        [.quad(pt(30.5, 64.0), pt(40.7, 84.4), pt(69.1, 89.7)), .line([pt(9.6, 53.3), pt(2.9, 66.5)]), .line([pt(14.6, 22.0), pt(76.9, 31.2)])],
        // 21 Le souffle, 86
        [.line([pt(15.7, 29.2), pt(70.0, 33.2)]), .line([pt(95.3, 40.7), pt(109.9, 68.6)])],
        // 22 Vent de face, 100
        [.cubic(pt(11.4, 29.2), pt(29.8, 60.2), pt(85.0, 67.6), pt(100.4, 60.2))],
        // 23 Le passage, 59
        [.line([pt(12.0, 21.0), pt(34.0, 76.0)])],
        // 24 Zone interdite, 108
        [.quad(pt(12.0, 21.0), pt(30.0, 56.0), pt(44.0, 48.0)), .line([pt(97.0, 76.0), pt(112.0, 84.0), pt(125.0, 86.2), pt(131.0, 85.0), pt(136.0, 60.0)])],
        // 25 L'hélice, 44
        [.quad(pt(18.5, 21.5), pt(52.9, 41.0), pt(58.0, 39.4))],
        // 26 Deux portes, 120
        [.line([pt(12.0, 21.0), pt(28.0, 78.0)]), .line([pt(58.0, 20.0), pt(76.0, 78.0)])],
        // 27 Ascendance, 149
        [.line([pt(17.0, 47.0), pt(100.0, 58.0)]), .line([pt(125.0, 95.0), pt(125.0, 30.0)])],
        // 28 Les pales, 99
        [.line([pt(12.0, 23.0), pt(110.0, 36.0)])],
        // 29 Sans filet, 64
        [.quad(pt(22.2, 23.3), pt(12.7, 19.6), pt(13.1, 20.9)), .quad(pt(25.9, 29.0), pt(57.0, 60.3), pt(71.8, 49.0))],
        // 30 Dernière page, 131
        [.quad(pt(23.9, 20.4), pt(27.8, 20.1), pt(43.5, 19.4)), .line([pt(6.8, 56.1), pt(50.2, 65.1)]), .quad(pt(58.6, 73.7), pt(67.7, 93.5), pt(120.8, 82.9))],
    ]
}

