internal import Bounding
internal import Mesh
internal import Mesh_Solid
internal import Vector

struct BSP {
    let isComposite: Bool
    let isConvex: Bool
    private let polygons: [Polygon]
    private let parts: [Mesh]
    private let isPlanar: Bool
    private let hierarchy: Bounding.Hierarchy<Double>
    private let enclosure: Mesh::Mesh<Vertex>.Enclosure<Double>?
}

extension BSP {

    init(_ mesh: Mesh, _ isCancelled: CancellationHandler) {
        self = mesh.bsp(isCancelled: isCancelled)
    }

    init(
        unchecked polygons: [Polygon],
        parts: [Mesh],
        isPlanar: Bool,
        isKnownConvex: Bool,
        _ isCancelled: CancellationHandler
    ) {
        self.polygons = polygons
        self.parts = parts
        self.isComposite = !parts.isEmpty
        self.isPlanar = isPlanar
        self.hierarchy = .init(isCancelled() ? [] : polygons.map { .init($0.bounds) })
        let surface = SolidSurface(isPlanar || isCancelled() ? [] : polygons, isCancelled: isCancelled)
        self.enclosure = isPlanar ? nil : try? .init(surface.mesh, position: \.place)
        self.isConvex = parts.isEmpty && (isKnownConvex || polygons.enclosesConvexly(isCancelled: isCancelled))
    }

    var boundary: [Polygon] {
        parts.count > 1 ? Mesh.union(parts).polygons : polygons
    }
}

extension BSP {
    func side(of point: Vector, isCancelled: CancellationHandler = { false }) -> Side {
        let box = Bounding.Box(Bounds(min: point, max: point).inset(by: -planeEpsilon))
        for (index, candidate) in hierarchy.candidates(overlapping: box).enumerated() {
            if index.isMultiple(of: cancellationCheckInterval), isCancelled() { return .outside }
            if polygons[candidate].distance(from: point) <= epsilon { return .surface }
        }
        guard let enclosure else { return .outside }
        return enclosure.windings(around: .init(coordinates: point.storage)) > 0 ? .inside : .outside
    }

    func intersects(_ point: Vector) -> Bool {
        intersects(point, isCancelled: { false })
    }

    func intersects(_ point: Vector, isCancelled: CancellationHandler) -> Bool {
        !isCancelled() && side(of: point, isCancelled: isCancelled) != .outside
    }

    func nearestPoint(to point: Vector, isCancelled: CancellationHandler) -> Vector {
        guard !isCancelled(), side(of: point, isCancelled: isCancelled) == .outside else { return point }
        return polygons.nearestPoint(to: point, isCancelled: isCancelled)
    }
}

extension BSP {
    func spans(of line: LineSegment, isCancelled: CancellationHandler) -> [(range: ClosedRange<Double>, isInside: Bool)] {
        let along = line.end - line.start
        let length = along.length
        var cuts = [0.0, 1.0]
        let box = Bounding.Box(line.bounds.inset(by: -planeEpsilon))
        for (index, candidate) in hierarchy.candidates(overlapping: box).enumerated() {
            if index.isMultiple(of: cancellationCheckInterval), isCancelled() { return [] }
            let polygon = polygons[candidate]
            let isFlat = line.compare(with: polygon.plane) == .coplanar
            for plane in isFlat ? polygon.edgePlanes : [polygon.plane] {
                let (start, end) = (line.start.signedDistance(from: plane), line.end.signedDistance(from: plane))
                guard abs(start - end) > epsilon else { continue }
                let place = start / (start - end)
                if place > 0, place < 1 { cuts.append(place) }
            }
        }
        cuts.sort()
        var spans = [(range: ClosedRange<Double>, isInside: Bool)]()
        var start = 0.0
        for (index, end) in cuts.enumerated() {
            if index.isMultiple(of: cancellationCheckInterval), isCancelled() { return [] }
            guard (end - start) * length > epsilon || (end == 1 && spans.isEmpty) else { continue }
            let isInside = intersects(line.start + along * ((start + end) / 2))
            if let last = spans.last, last.isInside == isInside {
                spans[spans.count - 1].range = last.range.lowerBound...end
            } else {
                spans.append((start...end, isInside))
            }
            start = end
        }
        if let last = spans.last { spans[spans.count - 1].range = last.range.lowerBound...1 }
        return spans
    }

    func clip(
        _ edges: [LineSegment],
        _ keeping: ClipRule,
        _ isCancelled: CancellationHandler
    ) -> [LineSegment] {
        batch(edges, stride: 50) { edges in
            var result = [LineSegment]()
            for edge in edges {
                guard !isCancelled() else { break }
                for span in spans(of: edge, isCancelled: isCancelled) where span.isInside == (keeping == .lessThan) {
                    let (lower, upper) = (span.range.lowerBound, span.range.upperBound)
                    LineSegment(
                        start: lower == 0 ? edge.start : edge.start.lerp(edge.end, lower),
                        end: upper == 1 ? edge.end : edge.start.lerp(edge.end, upper)
                    ).map { result.append($0) }
                }
            }
            return result
        }
    }

    func clip(
        _ path: Path,
        _ keeping: ClipRule,
        _ isCancelled: CancellationHandler
    ) -> Path {
        var out: [Path]?
        var subpaths = [Path]()
        for subpath in path.subpaths {
            guard !isCancelled() else { return .empty }
            let fragments = clip(subpath, keeping, &out, isCancelled)
            subpaths += Path(subpaths: fragments).subpaths.filter { !$0.isEmpty }
        }
        return isCancelled() ? .empty : Path(unchecked: .subpaths(subpaths), plane: nil, windingRule: path.windingRule)
    }

    func clip(
        _ path: Path,
        _ keeping: ClipRule,
        _ out: inout [Path]?,
        _ isCancelled: CancellationHandler
    ) -> [Path] {
        assert(path.subpaths.count == 1)
        var kept = [Path]()
        var run = [PathPoint]()
        var wasInside: Bool?
        func finish() {
            guard run.count > 1, let wasInside else { return }
            let fragment = run.count == path.points.count && run == path.points ? path : Path(run)
            if wasInside == (keeping == .lessThan) {
                kept.append(fragment)
            } else {
                out?.append(fragment)
            }
        }
        for (start, end) in zip(path.points, path.points.dropFirst()) {
            guard !isCancelled() else { return [] }
            guard let line = LineSegment(start: start.position, end: end.position) else { continue }
            for span in spans(of: line, isCancelled: isCancelled) {
                let (lower, upper) = (span.range.lowerBound, span.range.upperBound)
                if wasInside != span.isInside {
                    finish()
                    run = [lower == 0 ? start : start.lerp(end, lower)]
                    wasInside = span.isInside
                }
                run.append(upper == 1 ? end : start.lerp(end, upper))
            }
        }
        finish()
        return kept
    }
}

extension Bounding.Box<Double> {
    init(_ bounds: Bounds) {
        self.init(lower: bounds.min.storage, upper: bounds.max.storage)
    }
}

extension [Polygon] {
    func enclosesConvexly(isCancelled: Euclid.CancellationHandler) -> Bool {
        guard !isCancelled() else { return false }
        var facesByEdge = [LineSegment: Int]()
        for (index, polygon) in enumerated() {
            if index.isMultiple(of: cancellationCheckInterval), isCancelled() { return false }
            for edge in polygon.undirectedEdges {
                guard let other = facesByEdge.updateValue(index, forKey: edge) else { continue }
                if polygon.vertices.contains(where: { $0.position.compare(with: self[other].plane) == .front })
                    || self[other].vertices.contains(where: { $0.position.compare(with: polygon.plane) == .front })
                {
                    return false
                }
            }
        }
        let faces = groupedByPlane(isCancelled: isCancelled)
        let positions = Set(flatMap { $0.vertices.map(\.position) })
        for face in faces {
            guard !isCancelled() else { return false }
            if positions.contains(where: { $0.compare(with: face.plane) == .front }) { return false }
        }
        return faces.count > 2 || faces.allSatisfy(\.polygons.coplanarPolygonsAreConvex)
    }
}

extension BSP {
    func isEntered(by polygon: Polygon) -> Bool {
        let middle = polygon.tessellate()[0].vertices.map(\.position).centroid
        let step = polygon.plane.normal * (planeEpsilon * 4)
        if side(of: middle + step) == .inside || side(of: middle) == .inside { return true }
        return side(of: middle - step) != .inside
    }
}
