internal import Mesh
internal import Mesh_Solid
internal import Plane
internal import Point
internal import Polygon

struct SolidCorner {
    var vertex: Vertex
    let source: Int
    let isReversed: Bool
    var isInside = false
}

struct SolidSurface {
    let polygons: [Polygon]
    let mesh: Mesh::Mesh<Vertex>
    let sources: [Int]

    init(_ polygons: [Polygon], isCancelled: CancellationHandler) {
        var faces = [Polygon::Polygon<Vertex>]()
        var sources = [Int]()
        for (index, polygon) in polygons.enumerated() {
            if index.isMultiple(of: cancellationCheckInterval), isCancelled() { break }
            for part in polygon.solidFaces(isCancelled: isCancelled) {
                let corners = part.vertices
                faces.append(.init(corners[0], corners[1], corners[2], remaining: Array(corners.dropFirst(3))))
                sources.append(index)
            }
        }
        self.polygons = polygons
        self.mesh = .init(faces)
        self.sources = sources
    }
}

extension SolidSurface {
    typealias Operation = Mesh::Mesh<Vertex>.Operation

    func combined(
        with other: SolidSurface,
        by operation: Operation,
        within tolerance: Double = planeEpsilon,
        isCancelled: CancellationHandler
    ) -> [Polygon]? {
        let blend = blend(with: other)
        guard
            let result = try? mesh.combined(
                with: other.mesh,
                by: operation,
                within: tolerance,
                position: \.place,
                vertex: blend,
                isCancelled: isCancelled
            )
        else { return nil }
        return result.solidParts(from: polygons + other.polygons, isCancelled: isCancelled).polygons
    }

    func inset(by distance: Double, isCancelled: CancellationHandler) -> Mesh? {
        guard
            let result = try? mesh.inset(
                by: distance,
                position: \.place,
                vertex: blend(with: nil),
                isCancelled: isCancelled
            )
        else { return nil }
        let moved = polygons.map { $0.translated(by: $0.plane.normal * -distance) }
        return Mesh(result.solidParts(from: moved, isCancelled: isCancelled).polygons)
    }

    func divided(
        by solid: SolidSurface,
        isCancelled: CancellationHandler
    ) -> (inside: [Polygon], outside: [Polygon])? {
        let blend = blend(with: solid)
        guard
            let parts = try? mesh.divided(
                by: solid.mesh,
                within: planeEpsilon,
                position: \.place,
                vertex: blend,
                isCancelled: isCancelled
            )
        else { return nil }
        let inside = parts.inside.map { corner in
            var corner = corner
            corner.isInside = true
            return corner
        }
        let both = inside.appending(parts.outside).solidParts(from: polygons, isCancelled: isCancelled)
        return (both.inside, both.polygons)
    }

    func cut(
        by plane: Plane,
        cap: (Vector) -> Vertex,
        isCancelled: CancellationHandler
    ) -> (polygons: [Polygon], caps: [[Vertex]])? {
        guard let cutter = Plane::Plane(plane) else { return nil }
        let blend = blend(with: nil)
        guard
            let front = try? mesh.cut(
                by: cutter,
                position: \.place,
                vertex: { value -> SolidCorner in
                    guard value.surface == .cap else { return blend(value) }
                    return SolidCorner(vertex: cap(Vector(value.position)), source: -1, isReversed: false)
                },
                isCancelled: isCancelled
            ).front
        else { return nil }
        let parts = front.solidParts(from: polygons, isCancelled: isCancelled)
        return (parts.polygons, parts.caps)
    }

    private func blend(with other: SolidSurface?) -> (Mesh::Mesh<Vertex>.Blend<Double>) -> SolidCorner {
        let offset = polygons.count
        return { value in
            let face = value.face.map { Int(bitPattern: $0) } ?? 0
            let source = value.surface == .second ? offset + (other?.sources[face] ?? 0) : sources[face]
            let vertex = Vertex(value.corners, weights: value.weights, at: Vector(value.position))
            return SolidCorner(
                vertex: value.isReversed ? vertex.inverted() : vertex,
                source: source,
                isReversed: value.isReversed
            )
        }
    }
}

extension Vertex {
    var place: Point::Point<3, Double> { .init(coordinates: position.storage) }

    fileprivate init(_ corners: [Vertex], weights: [Double], at position: Vector) {
        if let corner = corners.first(where: { $0.position == position }) {
            self = corner
            return
        }
        let rest = weights[0] + weights[1]
        let edge = rest == 0 ? corners[0] : corners[0].lerp(corners[1], weights[1] / rest)
        self = edge.lerp(corners[2], weights[2]).withPosition(position)
    }
}

extension Vector {
    init(_ point: Point::Point<3, Double>) {
        self.init(storage: point.coordinates)
    }
}

extension Mesh::Mesh where Vertex == SolidCorner {
    func solidParts(
        from sources: [Polygon],
        isCancelled: CancellationHandler
    ) -> (polygons: [Polygon], inside: [Polygon], caps: [[Euclid.Vertex]]) {
        guard !isCancelled() else { return ([], [], []) }
        let cleaned =
            (try? cleaned(within: epsilon, position: \.place) { start, end, share, position in
                SolidCorner(
                    vertex: start.vertex.lerp(end.vertex, share).withPosition(Vector(position)),
                    source: start.source,
                    isReversed: start.isReversed,
                    isInside: start.isInside
                )
            }) ?? self
        var groups = [SolidSource: [Polygon::Polygon<Index<SolidCorner>>]]()
        for face in cleaned.faces {
            groups[SolidSource(cleaned.vertices[Int(bitPattern: face.vertices[0])]), default: []].append(face)
        }
        var rings = [SolidSource: Polygon::Polygon<Index<SolidCorner>>]()
        var faces = [Polygon::Polygon<Index<SolidCorner>>]()
        for (index, key) in groups.keys.sorted().enumerated() {
            if index.isMultiple(of: cancellationCheckInterval), isCancelled() { return ([], [], []) }
            guard let group = groups[key] else { continue }
            if key.source >= 0 { rings[key] = cleaned.ring(of: group, as: sources[key.source]) } else { faces += group }
        }
        var whole = Set<SolidSource>()
        var cut = [[SolidSource]]()
        for sheet in groups.keys.filter({ $0.source >= 0 }).sheets(of: sources) {
            guard !isCancelled() else { return ([], [], []) }
            let divided = Set(sheet.filter { rings[$0] == nil }.flatMap { cleaned.sides(of: groups[$0] ?? []) })
            let kept = sheet.filter { source in
                rings[source].map { ring in cleaned.sides(of: [ring]).allSatisfy { !divided.contains($0.reversed) } } ?? false
            }
            whole.formUnion(kept)
            faces += kept.compactMap { rings[$0] }
            cut.append(sheet.filter { !whole.contains($0) })
        }
        var welded = [SolidPlace: Index<SolidCorner>]()
        for (number, sheet) in cut.enumerated() {
            guard !isCancelled() else { return ([], [], []) }
            for face in sheet.flatMap({ groups[$0] ?? [] }) {
                faces.append(
                    face.map { index in
                        let vertex = cleaned.vertices[Int(bitPattern: index)].vertex
                        let place = SolidPlace(sheet: number, position: vertex.position)
                        guard sheet.count > 1, let known = welded[place] else {
                            welded[place] = index
                            return index
                        }
                        return cleaned.vertices[Int(bitPattern: known)].vertex.isApproximatelyEqual(to: vertex) ? known : index
                    }
                )
            }
        }
        guard let restored = try? Self(vertices: cleaned.vertices, faces: faces) else { return ([], [], []) }
        let joined =
            (try? restored.joined(within: epsilon, position: \.place) { corner, others, weights in
                !whole.contains(SolidSource(corner))
                    && Euclid.Vertex(others.map(\.vertex), weights: weights, at: corner.vertex.position)
                        .isApproximatelyEqual(to: corner.vertex)
            }) ?? restored
        var (polygons, inside) = ([Polygon](), [Polygon]())
        var caps = [[Euclid.Vertex]]()
        for (index, face) in joined.faces.enumerated() {
            if index.isMultiple(of: cancellationCheckInterval), isCancelled() { return ([], [], []) }
            let corners = face.vertices.map { joined.vertices[Int(bitPattern: $0)] }
            let key = SolidSource(corners[0])
            guard key.source >= 0 else {
                caps.append(corners.map(\.vertex))
                continue
            }
            let source = key.isReversed ? sources[key.source].inverted() : sources[key.source]
            let parts =
                whole.contains(key)
                ? [source]
                : [Polygon](
                    solid: corners.map(\.vertex),
                    plane: source.plane,
                    material: source.material,
                    isCancelled: isCancelled
                )
            if key.isInside { inside += parts } else { polygons += parts }
        }
        return (polygons, inside, caps)
    }

    private func sides(of faces: [Polygon::Polygon<Index<SolidCorner>>]) -> [SolidEdge] {
        faces.flatMap(\.edges).map { edge in
            SolidEdge(
                start: vertices[Int(bitPattern: edge.start)].vertex.position,
                end: vertices[Int(bitPattern: edge.end)].vertex.position
            )
        }
    }

    private func ring(
        of faces: [Polygon::Polygon<Index<SolidCorner>>],
        as polygon: Polygon
    ) -> Polygon::Polygon<Index<SolidCorner>>? {
        var corners = [Vector: Index<SolidCorner>]()
        var edges = Set<SolidEdge>()
        for face in faces {
            let ring = face.vertices.map { index in
                let position = vertices[Int(bitPattern: index)].vertex.position
                corners[position] = index
                return position
            }
            edges.toggle(ring)
        }
        guard edges.count == polygon.vertices.count, let first = faces.first?.vertices.first else { return nil }
        let isReversed = vertices[Int(bitPattern: first)].isReversed
        let outline = isReversed ? polygon.vertices.reversed() : polygon.vertices
        for (start, end) in zip(outline, outline.dropFirst() + outline.prefix(1))
        where !edges.contains(SolidEdge(start: start.position, end: end.position)) {
            return nil
        }
        let ring = outline.compactMap { corners[$0.position] }
        guard ring.count == outline.count else { return nil }
        return .init(ring[0], ring[1], ring[2], remaining: Array(ring.dropFirst(3)))
    }
}

extension Polygon {
    fileprivate func solidFaces(isCancelled: CancellationHandler) -> [Polygon] {
        guard !isConvex else { return [self] }
        for pieces in [tessellate(isCancelled: isCancelled), triangulate(isCancelled: isCancelled)]
        where pieces.solidOutline == [self].solidOutline {
            return pieces
        }
        return [self]
    }
}

extension [Polygon] {
    fileprivate var solidOutline: Set<SolidEdge> {
        var edges = Set<SolidEdge>()
        for polygon in self {
            edges.toggle(polygon.vertices.map(\.position))
        }
        return edges
    }
}

extension [Polygon] {
    init(solid vertices: [Vertex], plane: Plane, material: Polygon.Material?, isCancelled: CancellationHandler) {
        guard verticesAreDegenerate(vertices) else {
            self = [
                Polygon(
                    unchecked: vertices,
                    plane: plane,
                    isConvex: nil,
                    sanitizeNormals: false,
                    material: material
                )
            ]
            return
        }
        self.init(vertices, plane: plane, material: material, isCancelled: isCancelled)
    }
}

extension [[Vertex]] {
    var solidOutlines: [Path] {
        var edges = Set<SolidEdge>()
        for face in self {
            edges.toggle(face.map(\.position))
        }
        var ends = Dictionary(grouping: edges.sorted { $0.start < $1.start }, by: \.start).mapValues { $0.map(\.end) }
        var paths = [Path]()
        for start in ends.keys.sorted() {
            while var end = ends[start]?.popLast() {
                var points = [start, end]
                while end != start, let next = ends[end]?.popLast() {
                    points.append(next)
                    end = next
                }
                paths.append(Path(points.map { .point($0) }))
            }
        }
        return paths.filter(\.isClosed)
    }
}

private struct SolidSource: Hashable, Comparable {
    let source: Int
    let isReversed: Bool
    let isInside: Bool

    init(_ corner: SolidCorner) {
        self.source = corner.source
        self.isReversed = corner.isReversed
        self.isInside = corner.isInside
    }
}

private struct SolidEdge: Hashable {
    let start, end: Vector
}

extension Mesh {
    func closedSurface(isCancelled: CancellationHandler) -> SolidSurface {
        if isWatertight {
            return SolidSurface(polygons, isCancelled: isCancelled)
        }
        let holes = polygons.holeEdges(isCancelled: isCancelled)
        let closed = polygons.insertingEdgeVertices(with: holes, isCancelled: isCancelled)
            .mergingVertices(withPrecision: epsilon, isCancelled: isCancelled)
        return SolidSurface(closed.areWatertight ? closed : polygons, isCancelled: isCancelled)
    }

    func combined(
        with mesh: Mesh,
        by operation: SolidSurface.Operation,
        isCancelled: CancellationHandler
    ) -> [Polygon] {
        if isPlanar, mesh.isPlanar {
            return polygons.combinedAreas(with: mesh.polygons, by: operation, isCancelled: isCancelled)
        }
        let (first, second) = (closedSurface(isCancelled: isCancelled), mesh.closedSurface(isCancelled: isCancelled))
        guard !isCancelled() else { return [] }
        if let result = first.combined(with: second, by: operation, isCancelled: isCancelled) {
            return result
        }
        let a = first.divided(by: second, isCancelled: isCancelled) ?? ([], polygons)
        let b = second.divided(by: first, isCancelled: isCancelled) ?? ([], mesh.polygons)
        guard !isCancelled() else { return [] }
        switch operation {
        case .union: return a.outside + b.outside
        case .difference: return a.outside
        case .intersection: return a.inside + b.inside
        case .symmetricDifference: return a.outside + a.inside.inverted() + b.outside + b.inside.inverted()
        }
    }
}

extension [Polygon] {
    func divided(by mesh: Mesh, isCancelled: CancellationHandler) -> (inside: [Polygon], outside: [Polygon]) {
        guard !isEmpty, !isCancelled() else { return ([], []) }
        guard mesh.isPlanar, let plane = mesh.polygons.first?.plane else {
            return SolidSurface(self, isCancelled: isCancelled)
                .divided(by: mesh.closedSurface(isCancelled: isCancelled), isCancelled: isCancelled) ?? ([], self)
        }
        let flat = filter { $0.compare(with: plane) == .coplanar }
        guard !flat.isEmpty else { return ([], self) }
        return (
            flat.combinedAreas(with: mesh.polygons, by: .intersection, isCancelled: isCancelled),
            filter { $0.compare(with: plane) != .coplanar } + flat.combinedAreas(with: mesh.polygons, by: .difference, isCancelled: isCancelled)
        )
    }

    func combinedAreas(
        with other: [Polygon],
        by operation: SolidSurface.Operation,
        isCancelled: CancellationHandler
    ) -> [Polygon] {
        guard let plane = first?.plane else {
            return operation == .union || operation == .symmetricDifference ? other : []
        }
        guard other.contains(where: { $0.compare(with: plane) == .coplanar }) else {
            return operation == .intersection ? [] : operation == .difference ? self : self + other
        }
        return [plane.normal, -plane.normal].flatMap { normal -> [Polygon] in
            func side(_ polygons: [Polygon]) -> [Polygon] { polygons.filter { $0.plane.normal.dot(normal) > 0 } }
            func sheet(_ polygons: [Polygon]) -> SolidSurface {
                SolidSurface(polygons + polygons.inverted(), isCancelled: isCancelled)
            }
            func area(_ polygons: [Polygon]) -> SolidSurface {
                sheet(polygons.map { $0.plane.normal.dot(normal) > 0 ? $0 : $0.inverted() })
            }
            let (mine, theirs) = (side(self), side(other))
            let result: [Polygon]?
            switch operation {
            case .union, .symmetricDifference:
                if mine.isEmpty { return theirs }
                if theirs.isEmpty { return mine }
                result = sheet(mine).combined(with: sheet(theirs), by: operation, isCancelled: isCancelled)

            case .difference, .intersection:
                if mine.isEmpty { return [] }
                result = sheet(mine).combined(with: area(other), by: operation, isCancelled: isCancelled)
            }
            return result.map(side) ?? mine
        }
    }
}

extension Set<SolidEdge> {
    fileprivate mutating func toggle(_ ring: [Vector]) {
        for (start, end) in zip(ring, ring.dropFirst() + ring.prefix(1))
        where remove(SolidEdge(start: end, end: start)) == nil {
            insert(SolidEdge(start: start, end: end))
        }
    }
}

private struct SolidPlace: Hashable {
    let sheet: Int
    let position: Vector
}

extension [SolidSource] {
    fileprivate func sheets(of polygons: [Polygon]) -> [[SolidSource]] {
        var sheets = [(plane: Plane, material: Polygon.Material?, sources: [SolidSource])]()
        var first = 0
        let sorted = map { source -> (source: SolidSource, polygon: Polygon) in
            (source, source.isReversed ? polygons[source.source].inverted() : polygons[source.source])
        }.sorted { $0.polygon.plane.w < $1.polygon.plane.w }
        for (source, polygon) in sorted {
            while first < sheets.count, sheets[first].plane.w < polygon.plane.w - planeEpsilon { first += 1 }
            if let index = sheets.indices[first...].first(where: {
                sheets[$0].plane.isApproximatelyEqual(to: polygon.plane) && sheets[$0].material == polygon.material
                    && sheets[$0].sources[0].isInside == source.isInside
            }) {
                sheets[index].sources.append(source)
            } else {
                sheets.append((polygon.plane, polygon.material, [source]))
            }
        }
        return sheets.map { $0.sources.sorted() }.sorted { $0[0] < $1[0] }
    }
}

extension SolidCorner {

    var place: Point::Point<3, Double> { vertex.place }
}

extension SolidSource {

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.source, lhs.isReversed ? 1 : 0, lhs.isInside ? 1 : 0) < (rhs.source, rhs.isReversed ? 1 : 0, rhs.isInside ? 1 : 0)
    }
}

extension Mesh {
    func reaches(into solid: Mesh, within bounds: Bounds, isCancelled: CancellationHandler) -> Bool {
        let index = solid.bsp(isCancelled: isCancelled)
        for polygon in polygons where polygon.bounds.intersects(bounds) {
            guard !isCancelled() else { return false }
            let middle = polygon.tessellate()[0].vertices.map(\.position).centroid
            if index.side(of: middle - polygon.plane.normal * (planeEpsilon * 4)) == .inside { return true }
            for edge in polygon.undirectedEdges where edge.bounds.intersects(bounds) {
                let isWithin = index.spans(of: edge, isCancelled: isCancelled).contains {
                    let place = ($0.range.lowerBound + $0.range.upperBound) / 2
                    return $0.isInside && index.side(of: edge.start.lerp(edge.end, place)) == .inside
                }
                if isWithin { return true }
            }
        }
        return false
    }
}

extension Mesh {
    func caps(on plane: Plane, isCancelled: CancellationHandler) -> (polygons: [Polygon], caps: [[Vertex]])? {
        closedSurface(isCancelled: isCancelled)
            .cut(by: plane, cap: { Vertex($0, -plane.normal) }, isCancelled: isCancelled)
    }
}

extension SolidEdge {

    var reversed: SolidEdge { SolidEdge(start: end, end: start) }
}
