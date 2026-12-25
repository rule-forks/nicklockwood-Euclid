internal import Direction
internal import Geometry
internal import Hull
internal import Mesh
internal import Point
internal import Polygon
internal import Scale

struct Outline {
    typealias Space = Geometry::Geometry<Double, Void>
    typealias Region = Space.Path
    typealias Piece = Hull::Hull<Point::Point<2, Double>>

    let plane: Plane
    let flat: FlatteningPlane
    let isMirrored: Bool

    init(plane: Plane) {
        self.plane = plane
        self.flat = FlatteningPlane(normal: plane.normal)
        self.isMirrored =
            switch flat {
            case .xy: plane.normal.z < 0
            case .xz: plane.normal.y > 0
            case .yz: plane.normal.x < 0
            }
    }
}

extension Outline {
    static let tolerance = Space.Length.quantized(epsilon / 4)

    static func operation(_ body: () throws(Region.Error) -> Region) -> Region? {
        do {
            return try body()
        } catch {
            return nil
        }
    }

    static func ring(_ points: [Vector]) -> Region.Subpath? {
        Region.polygon(vertices: points.map { Space.Point([$0.x, $0.y]) })?.subpaths.first
    }

    static func corners(_ subpath: Region.Subpath) -> [Vector] {
        ([subpath.start] + subpath.segments.compactMap(\.end)).map { Vector($0.coordinates[0], $0.coordinates[1]) }
    }

    func region(_ path: Path, isCancelled: CancellationHandler) -> Region? {
        let contours = path.subpaths
        let isEvenOdd = path.windingRule == .evenOdd || (path.windingRule == .default && contours.count > 1)
        let region = Region(
            subpaths: contours.compactMap { contour in
                Self.ring(contour.points.dropLast().map { flat.flattenPoint($0.position) })
            }
        )
        return Self.operation { () throws(Region.Error) in
            try region.simplified(
                rule: isEvenOdd ? .evenodd : .nonzero,
                tolerance: Self.tolerance,
                isCancelled: isCancelled
            )
        }
    }

    func path(_ region: Region, corners sources: some Swift.Sequence<Vector>) -> Path {
        var known = PlaceIndex<Vector>()
        for source in sources { known.insert(source, at: flat.flattenPoint(source)) }
        let paths = region.subpaths.compactMap { subpath -> Path? in
            var points = [PathPoint]()
            for corner in Self.corners(subpath) {
                let point = PathPoint(known.nearest(corner) ?? flat.unflattenPoint(corner, onto: plane))
                if points.last?.position != point.position { points.append(point) }
            }
            if points.count > 1, points.first?.position == points.last?.position { points.removeLast() }
            guard points.count > 2 else { return nil }
            if isMirrored { points.reverse() }
            points.append(points[0])
            return Path(unchecked: .points(sanitizePoints(points.rotatedToCanonicalStart())), plane: nil)
        }
        return Path(
            unchecked: .subpaths(
                paths.sorted { lhs, rhs in
                    lhs.points.map(\.position).lexicographicallyPrecedes(rhs.points.map(\.position), by: <)
                }
            ),
            plane: plane
        )
    }
}

extension Outline {
    static func piece(_ points: [Vector]) -> Piece? {
        try? Piece(points.map { Point::Point(x: $0.x, y: $0.y) })
    }

    static func region(_ piece: Piece) -> Region? {
        var corners = piece.corners.map { Vector($0.x, $0.y) }
        var index = 0
        while corners.count > 3, index < corners.count {
            let before = corners[(index + corners.count - 1) % corners.count]
            let along = corners[(index + 1) % corners.count] - before
            if abs(along.cross(corners[index] - before).z) <= epsilon * along.length {
                corners.remove(at: index)
                index = max(0, index - 1)
            } else {
                index += 1
            }
        }
        return ring(corners).map { Region(subpaths: [$0]) }
    }

    static func sum(_ one: Region, _ two: Region, isCancelled: CancellationHandler) -> Region? {
        func united(_ rings: [Region.Subpath]) -> Region? {
            operation { () throws(Region.Error) in
                try Region(subpaths: rings).simplified(rule: .nonzero, tolerance: tolerance, isCancelled: isCancelled)
            }
        }
        if let lhs = pieces(one), let rhs = pieces(two) {
            var sums = [Region.Subpath]()
            for a in lhs {
                for b in rhs {
                    guard !isCancelled() else { return nil }
                    if let sum = try? a.sum(b), let region = region(sum) { sums += region.subpaths }
                }
            }
            return united(sums)
        }
        let rings = (one.subpaths.map(corners), two.subpaths.map(corners))
        var sums = [Region.Subpath]()
        for (a, b) in rings.0.flatMap(edges) {
            for (c, d) in rings.1.flatMap(edges) {
                guard !isCancelled() else { return nil }
                if let sum = piece([a + c, a + d, b + c, b + d]), let region = region(sum) { sums += region.subpaths }
            }
        }
        guard var whole = united(sums) else { return nil }
        for (region, others) in [(rings.0, rings.1), (rings.1, rings.0)] {
            for other in others {
                let moved = Region(subpaths: region.compactMap { ring($0.map { $0 + other[0] }) })
                guard
                    let next = operation({ () throws(Region.Error) in
                        try whole.union(moved, rule: .nonzero, tolerance: tolerance, isCancelled: isCancelled)
                    })
                else { return nil }
                whole = next
            }
        }
        return whole
    }

    private static func edges(_ ring: [Vector]) -> [(Vector, Vector)] {
        Array(zip(ring, ring.dropFirst() + ring.prefix(1)))
    }

    private static func pieces(_ region: Region) -> [Piece]? {
        let rings = region.subpaths.map(corners)
        let outers = rings.filter { $0.vectorArea.z > 0 }
        var holes = [[[Vector]]](repeating: [], count: outers.count)
        for ring in rings where ring.vectorArea.z <= 0 {
            let owner = outers.indices.filter { contains(outers[$0], ring) }
                .min { outers[$0].vectorArea.z < outers[$1].vectorArea.z }
            if let owner { holes[owner].append(ring) }
        }
        func polygon(_ ring: [Vector]) -> Polygon::Polygon<Point::Point<3, Double>> {
            let corners = ring.map { Point::Point(x: $0.x, y: $0.y, z: 0) }
            return Polygon::Polygon(corners[0], corners[1], corners[2], remaining: Array(corners.dropFirst(3)))
        }
        var pieces = [Piece]()
        for (outer, holes) in zip(outers, holes) {
            if holes.isEmpty, pointsAreConvex(outer) {
                piece(outer).map { pieces.append($0) }
                continue
            }
            guard
                let mesh = try? Mesh::Mesh(filling: polygon(outer), holes: holes.map(polygon), within: epsilon)
                    .joined(within: epsilon)
            else { return nil }
            for face in mesh.faces {
                let corners = face.vertices.map { mesh.vertices[Int(bitPattern: $0)] }
                piece(corners.map { Vector($0.x, $0.y) }).map { pieces.append($0) }
            }
        }
        return pieces
    }

    private static func contains(_ ring: [Vector], _ other: [Vector]) -> Bool {
        guard let region = self.ring(ring).map({ Region(subpaths: [$0]) }) else { return false }
        let inside = other.filter { region.contains(Space.Point([$0.x, $0.y]), rule: .nonzero) }.count
        return inside * 2 > other.count
    }
}

struct PlaceIndex<Value> {
    private var entries = [(place: Vector, value: Value)]()
    private var cells = [SIMD2<Double>: [Int]]()

    private static var fewest: Int { 64 }

    init() {}

    private func cell(_ place: Vector) -> SIMD2<Double> {
        SIMD2((place.x / epsilon).rounded(.down), (place.y / epsilon).rounded(.down))
    }

    mutating func insert(_ value: Value, at place: Vector) {
        entries.append((place, value))
        if entries.count == Self.fewest {
            for index in entries.indices { cells[cell(entries[index].place), default: []].append(index) }
        } else if entries.count > Self.fewest {
            cells[cell(place), default: []].append(entries.count - 1)
        }
    }

    func nearest(_ place: Vector) -> Value? {
        var best: Int?
        var least = epsilon * epsilon
        func compare(_ index: Int) {
            let distance = (entries[index].place - place).lengthSquared
            if distance < least { (best, least) = (index, distance) }
        }
        if cells.isEmpty {
            entries.indices.forEach(compare)
        } else {
            let middle = cell(place)
            for x in -1...1 {
                for y in -1...1 { cells[middle + SIMD2(Double(x), Double(y))]?.forEach(compare) }
            }
        }
        return best.map { entries[$0].value }
    }
}

struct OutlineInset {
    struct Corner {
        let position: Vector
        let outline: Int
        let from, to: Int
        let share: Double
    }

    private struct Edge {
        let start, end: Vector
        let source: Source
        let next: Int

        func nearest(to place: Vector) -> (share: Double, distance: Double) {
            let along = end - start
            let share = along.isZero ? 0 : ((place - start).dot(along) / along.lengthSquared).clamped(to: 0...1)
            return (share, place.distance(from: start + along * share))
        }
    }

    private struct Source {
        let outline, index: Int
    }

    private static let longestMiter = 1000.0

    let plane: Plane
    let distance: Double
    let miterLimit: MiterLimit
    private let across, up: Vector

    init(plane: Plane, distance: Double, miterLimit: MiterLimit = .infinity) {
        let rotation = rotationBetweenNormalizedVectors(.unitZ, plane.normal)
        self.plane = plane
        self.distance = distance
        self.miterLimit = miterLimit
        self.across = Vector.unitX.rotated(by: rotation)
        self.up = plane.normal.cross(across)
    }
}

extension OutlineInset {
    func outlines(
        _ sources: [[Vector]],
        rule: Direction::Direction.Winding.Rule,
        isCancelled: CancellationHandler
    ) -> [[Corner]]? {
        guard !isCancelled() else { return nil }
        let rings = sources.map { $0.map { Vector($0.dot(across), $0.dot(up)) } }
        let whole = Outline.Region(subpaths: rings.compactMap(Outline.ring))
        let limit = Scale::Scale<1, Double>(min(miterLimit.ratio, Self.longestMiter) * (1 + epsilon))
        guard
            let region = Outline.operation({ () throws(Outline.Region.Error) in
                try whole.inset(
                    by: .quantized(distance),
                    join: .miter(limit: limit),
                    cut: .tangent,
                    rule: rule,
                    tolerance: Outline.tolerance,
                    isCancelled: isCancelled
                )
            })
        else { return nil }

        var edges = [Edge]()
        var known = PlaceIndex<(position: Vector, source: Source)>()
        for (outline, ring) in rings.enumerated() where ring.count > 2 {
            for shift in [distance, -distance] {
                let moved = ring.indices.map { corner(of: ring, at: $0, shift: shift) }
                for index in ring.indices {
                    let source = Source(outline: outline, index: index)
                    let next = (index + 1) % ring.count
                    known.insert((moved[index].arriving, source), at: moved[index].arriving)
                    known.insert((moved[index].leaving, source), at: moved[index].leaving)
                    edges.append(
                        Edge(
                            start: moved[index].leaving,
                            end: moved[next].arriving,
                            source: source,
                            next: next
                        )
                    )
                }
            }
        }

        return region.subpaths.compactMap { subpath -> [Corner]? in
            let places = Outline.corners(subpath)
            var corners = places.compactMap { place -> Corner? in
                if let (position, source) = known.nearest(place) {
                    return Corner(
                        position: raised(position),
                        outline: source.outline,
                        from: source.index,
                        to: source.index,
                        share: 0
                    )
                }
                let nearest = edges.lazy.map { (edge: $0, at: $0.nearest(to: place)) }
                    .min { $0.at.distance < $1.at.distance }
                guard let nearest else { return nil }
                return Corner(
                    position: raised(place),
                    outline: nearest.edge.source.outline,
                    from: nearest.edge.source.index,
                    to: nearest.edge.next,
                    share: nearest.at.share
                )
            }
            guard let first = corners.indices.min(by: { corners[$0].place < corners[$1].place }) else { return nil }
            let source = rings[corners[first].outline]
            guard source.vectorArea.z * places.vectorArea.z < 0 else {
                return Array(corners[first...] + corners[..<first])
            }
            corners.reverse()
            let last = corners.count - 1 - first
            return Array(corners[last...] + corners[..<last])
        }
        .sorted { $0[0].place < $1[0].place }
    }

    private func raised(_ place: Vector) -> Vector {
        across * place.x + up * place.y + plane.normal * plane.w
    }

    private func corner(of ring: [Vector], at index: Int, shift: Double) -> (arriving: Vector, leaving: Vector) {
        let corner = ring[index]
        let before = (corner - ring[(index + ring.count - 1) % ring.count]).normalized()
        let after = (ring[(index + 1) % ring.count] - corner).normalized()
        let (one, two) = (Vector(-before.y, before.x), Vector(-after.y, after.x))
        let angle = angleBetweenNormalizedVectors(before, after)
        if before.cross(after).z * shift < 0, angle > miterLimit.angle {
            let advance = abs(shift) * tan(angle / 4)
            return (corner + one * shift + before * advance, corner + two * shift - after * advance)
        }
        let miter = corner + (one + two) * (shift / (1 + one.dot(two)))
        return (miter, miter)
    }
}

extension OutlineInset.Corner {
    fileprivate var place: (Int, Int, Double) { (outline, from, share) }
}
