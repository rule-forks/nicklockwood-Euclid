import Euclid

/// Two solids and two outlines, and where and how large the solids are.
struct Pair {
    enum Relation: String { case free, onGrid = "on a grid", same = "the same twice" }

    /// What an input is for: an operation answers nothing for an input of another subject, so that 10,000 inputs take minutes.
    enum Subject { case solids, outlines, steps, files }

    var subject: Subject
    var relation: Relation
    var a: Solid
    var b: Solid
    var scale: Double
    var place: Vector
    var first: Outline
    var second: Outline
    var distance: Double
    var plane: Plane
    var points: [Vector]
    var chain: [Solid]
    var steps: [Int]

    init(_ random: inout Random) {
        let part = random.number(1...100)
        subject = part <= 12 ? .solids : part <= 18 ? .steps : part <= 28 ? .files : .outlines
        relation = random.pick([.free, .free, .free, .free, .free, .free, .onGrid, .onGrid, .onGrid, .same])
        a = relation == .onGrid ? Solid(onGrid: &random) : Solid(free: &random)
        b = relation == .onGrid ? Solid(onGrid: &random) : Solid(free: &random)
        if relation == .same { b = a }
        scale = random.pick([1, 1, 1, 1, 1, 0.001, 0.01, 100, 10000])
        place = random.chance(20) ? random.vector(-1, 1) * random.pick([100, 10000]) * scale : .zero
        first = Outline(&random)
        second = Outline(&random)
        distance = random.real(0.02, 0.2) * random.pick([1, -1])
        plane = Plane(normal: random.vector(-1, 1), pointOnPlane: random.vector(-0.2, 0.2)) ?? .xy
        points = (0..<24).map { _ in random.vector(-1.2, 1.2) }
        chain = (0..<3).map { _ in Solid(free: &random) }
        steps = (0..<3).map { _ in random.number(0...3) }
    }

    var text: String {
        """
        \(subject), \(relation.rawValue), scale \(scale), place \(place.text)
        a: \(a.text)
        b: \(b.text)
        first: \(first.text)
        second: \(second.text)
        distance \(distance), plane \(plane.normal.text) \(plane.w)
        chain of \(steps): \(chain.map(\.text))
        """
    }

    /// Where the plane lies among the solids after they are scaled and moved.
    var cut: Plane { Plane(normal: plane.normal, pointOnPlane: plane.normal * plane.w * scale + place) ?? .xy }

    var solids: (Mesh, Mesh) { (set(a.mesh), set(b.mesh)) }

    func set(_ mesh: Mesh) -> Mesh { mesh.scaled(by: scale).translated(by: place) }

    /// The result in the size and place in which the solids were made, so that all results are measured alike.
    func reset(_ mesh: Mesh) -> [[Vector]] {
        mesh.polygons.map { $0.vertices.map { ($0.position - place) / scale } }
    }
}

extension Random {
    mutating func real(_ low: Double, _ high: Double) -> Double {
        low + (high - low) * Double(next() >> 11) / Double(1 << 53 as UInt64)
    }

    mutating func quarter(_ low: Int, _ high: Int) -> Double { Double(number(low...high)) / 4 }

    mutating func vector(_ low: Double, _ high: Double) -> Vector {
        Vector(real(low, high), real(low, high), real(low, high))
    }
}

extension Vector {
    var text: String { "(\(x), \(y), \(z))" }
}
