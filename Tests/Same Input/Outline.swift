import Euclid
import Foundation

/// One closed outline in the plane z = 0, with or without a hole.
struct Outline {
    var corners: [Vector]
    var hole: [Vector]

    init(_ random: inout Random) {
        let place = random.vector(-0.6, 0.6)
        func placed(_ corners: [Vector]) -> [Vector] { corners.map { Vector($0.x + place.x, $0.y + place.y) } }
        switch random.number(0...4) {
        case 0:
            let half = Vector(random.quarter(1, 4), random.quarter(1, 4)) / 2
            let middle = Vector(random.quarter(-2, 2), random.quarter(-2, 2))
            corners = [Vector(-half.x, -half.y), Vector(half.x, -half.y), half, Vector(-half.x, half.y)].map { $0 + middle }
            hole = []
        case 1:
            corners = placed(Self.round(count: random.number(3...32), radius: random.real(0.3, 1)))
            hole = []
        case 2:
            let star = Self.star(corners: random.number(3...7), &random)
            corners = placed(star)
            hole = placed(star.map { $0 * 0.5 })
        default:
            corners = placed(Self.star(corners: random.number(3...12), &random))
            hole = []
        }
    }

    static func star(corners: Int, _ random: inout Random) -> [Vector] {
        let outer = (0..<corners).map { _ in random.real(0.6, 1) }
        let inner = (0..<corners).map { _ in random.real(0.25, 0.55) }
        return (0..<(corners * 2)).map { index in
            let angle = Double(index) / Double(corners * 2) * 2 * Double.pi
            let radius = index.isMultiple(of: 2) ? outer[index / 2] : inner[index / 2]
            return Vector(cos(angle) * radius, sin(angle) * radius)
        }
    }

    static func round(count: Int, radius: Double) -> [Vector] {
        (0..<count).map { index in
            let angle = Double(index) / Double(count) * 2 * Double.pi
            return Vector(cos(angle) * radius, sin(angle) * radius)
        }
    }

    var text: String { "corners \(corners.map(\.text)) hole \(hole.map(\.text))" }

    var path: Path {
        let outline = Path(corners.map { .point($0) }).closed()
        return hole.isEmpty ? outline : Path(subpaths: [outline, Path(hole.map { .point($0) }).closed()])
    }

    /// Whether a point of the plane lies inside, counted by the sides it crosses.
    func holds(_ point: Vector) -> Bool { Self.crosses(corners, point) != Self.crosses(hole, point) }

    static func crosses(_ corners: [Vector], _ point: Vector) -> Bool {
        var inside = false
        for (index, a) in corners.enumerated() {
            let b = corners[(index + 1) % corners.count]
            if (a.y > point.y) != (b.y > point.y), point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
        }
        return inside
    }
}
