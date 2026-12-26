import Euclid

/// One solid as numbers, so that a report can show it and a cause can change it.
struct Solid {
    enum Kind: String, CaseIterable {
        case cube, sphere, cylinder, cone, icosahedron, star, ring, turned, apart, hollow
    }

    var kind: Kind
    var size: Vector
    var slices: Int
    var points: [Vector]
    var turn: [Double]
    var place: Vector

    /// A solid that is turned and moved at will.
    init(free random: inout Random) {
        self.init(kind: random.pick(Kind.allCases), &random)
        turn = (0..<3).map { _ in random.real(0, 360) }
        place = random.vector(-0.4, 0.4)
    }

    /// A box or a block on a grid of quarters, so that two of them often share a face, an edge or a corner.
    init(onGrid random: inout Random) {
        self.init(kind: random.pick([.cube, .cube, .cube, .cylinder, .hollow]), &random)
        slices = random.pick([4, 8])
        size = Vector(random.quarter(1, 4), random.quarter(1, 4), random.quarter(1, 4))
        turn = [0, 0, 0]
        place = Vector(random.quarter(-3, 3), random.quarter(-3, 3), random.quarter(-3, 3))
    }

    private init(kind: Kind, _ random: inout Random) {
        self.kind = kind
        size = random.vector(0.5, 1.5)
        slices = random.number(3...12)
        turn = [0, 0, 0]
        place = .zero
        let count = random.number(3...6)
        switch kind {
        case .turned:
            points = (0..<count).map { Vector(random.real(0.1, 0.8), 0.7 - 1.4 * Double($0) / Double(count - 1)) }
        case .star, .ring:
            points = Outline.star(corners: count, &random)
        default:
            points = []
        }
    }

    var text: String {
        "\(kind) size \(size.text) slices \(slices) points \(points.map(\.text)) turn \(turn) place \(place.text)"
    }

    var mesh: Mesh {
        shape.rotated(by: Rotation(roll: .degrees(turn[0]), yaw: .degrees(turn[1]), pitch: .degrees(turn[2]))).translated(by: place)
    }

    private var shape: Mesh {
        switch kind {
        case .cube: return .cube(size: size)
        case .sphere: return .sphere(radius: size.x / 2, slices: slices)
        case .cylinder: return .cylinder(radius: size.x / 2, height: size.y, slices: slices)
        case .cone: return .cone(radius: size.x / 2, height: size.y, slices: slices)
        case .icosahedron: return .icosahedron(radius: size.x / 2)
        case .star: return .extrude(Path(points.map { .point($0) }).closed(), depth: size.z)
        case .ring:
            let outline = Path(points.map { .point($0) }).closed()
            return .extrude(Path(subpaths: [outline, outline.scaled(by: 0.5)]), depth: size.z)
        case .turned:
            let ends: [PathPoint] = [.point(0, points[0].y), .point(0, points[points.count - 1].y)]
            return .lathe(Path([ends[0]] + points.map { .point($0) } + [ends[1]]), slices: slices)
        case .apart:
            let part = Mesh.cube(size: size * 0.4)
            return part.translated(by: [-0.4, 0, 0]).merge(part.translated(by: [0.4, 0.1, 0]))
        case .hollow:
            return Mesh.cube(size: size).merge(Mesh.cube(size: size * 0.5).inverted())
        }
    }
}
