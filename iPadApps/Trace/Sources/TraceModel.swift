import Foundation

typealias Vec = SIMD2<Double>

extension Vec {
    var length: Double { (x * x + y * y).squareRoot() }
    var normalized: Vec { let l = length; return l > 1e-9 ? self / l : Vec(1, 0) }
    var perp: Vec { Vec(-y, x) }
    func dot(_ o: Vec) -> Double { x * o.x + y * o.y }
}

/// The sheet is 140 × 100 units, y pointing down.
enum Sheet {
    static let width = 140.0
    static let height = 100.0
    static let ballRadius = 2.2
    static let goalRadius = 3.6
    static let portalRadius = 4.0
}

struct Segment {
    var a: Vec
    var b: Vec

    init(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) {
        a = Vec(ax, ay)
        b = Vec(bx, by)
    }

    /// Closest point on the segment to p.
    func closest(to p: Vec) -> Vec {
        let d = b - a
        let l2 = d.dot(d)
        guard l2 > 1e-9 else { return a }
        let t = min(max((p - a).dot(d) / l2, 0), 1)
        return a + d * t
    }
}

struct Bumper {
    var center: Vec
    var radius: Double

    init(_ x: Double, _ y: Double, _ r: Double) {
        center = Vec(x, y)
        radius = r
    }
}

struct Box {
    var min: Vec
    var max: Vec

    init(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) {
        min = Vec(x0, y0)
        max = Vec(x1, y1)
    }

    func contains(_ p: Vec, margin: Double = 0) -> Bool {
        p.x >= min.x - margin && p.x <= max.x + margin && p.y >= min.y - margin && p.y <= max.y + margin
    }
}

/// A region where air pushes the marble.
struct Fan {
    var box: Box
    var force: Vec
}

/// Entering `entry` sends the marble out of `exit` at the same speed.
struct Portal {
    var entry: Vec
    var exit: Vec

    init(_ ex: Double, _ ey: Double, _ ox: Double, _ oy: Double) {
        entry = Vec(ex, ey)
        exit = Vec(ox, oy)
    }
}

/// A bar spinning around its middle.
struct Rotor {
    var pivot: Vec
    var halfLength: Double
    var speed: Double

    init(_ x: Double, _ y: Double, halfLength: Double, speed: Double) {
        pivot = Vec(x, y)
        self.halfLength = halfLength
        self.speed = speed
    }

    func bar(at time: Double) -> Segment {
        let a = time * speed
        let d = Vec(cos(a), sin(a)) * halfLength
        return Segment(pivot.x - d.x, pivot.y - d.y, pivot.x + d.x, pivot.y + d.y)
    }
}

struct Level {
    var title: String
    var hint: String
    var start: Vec
    var launch = Vec.zero
    var goal: Vec
    var ink: Double
    var par: Double
    var walls: [Segment] = []
    var spikes: [Segment] = []
    var bumpers: [Bumper] = []
    var fans: [Fan] = []
    var portals: [Portal] = []
    var rotors: [Rotor] = []
    var noDraw: [Box] = []
}

struct Chapter {
    var title: String
    var subtitle: String
    var levels: [Level]
}
