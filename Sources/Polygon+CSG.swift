//
//  Polygon+CSG.swift
//  Euclid
//
//  Created by Nick Lockwood on 09/01/2023.
//  Copyright © 2023 Nick Lockwood. All rights reserved.
//

internal import Magnitude
internal import Plane
internal import Point
internal import Polygon

public extension Polygon {
    /// Callback used to cancel a long-running operation.
    /// - Returns: `true` if operation should be cancelled, or `false` otherwise.
    typealias CancellationHandler = Euclid.CancellationHandler

    /// Split the polygon along a plane.
    /// - Parameters:
    ///   - plane: The ``Plane`` to split the polygon along.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A pair of arrays representing the polygon fragments in front of and behind the plane respectively.
    /// - Note: If the plane and polygon do not intersect, one of the returned arrays will be empty.
    func split(
        along plane: Plane,
        _ isCancelled: CancellationHandler = { false }
    ) -> (front: [Polygon], back: [Polygon]) {
        guard !isCancelled() else { return ([], []) }
        switch compare(with: plane) {
        case .front: return ([self], [])
        case .back: return ([], [self])
        case .coplanar: return plane.normal.dot(self.plane.normal) > 0 ? ([self], []) : ([], [self])
        case .spanning: break
        }
        guard let cutter = Plane::Plane(plane), let tolerance = try? Magnitude::Magnitude(validating: planeEpsilon) else {
            return ([], [])
        }
        let corners = vertices.map { Point::Point(coordinates: $0.position.storage) }
        let parts = cutter.split(
            Polygon::Polygon(
                corners[0],
                corners[1],
                corners[2],
                remaining: Array(corners.dropFirst(3))
            ),
            within: tolerance
        )
        let known = Dictionary(vertices.map { ($0.position, $0) }, uniquingKeysWith: { first, _ in first })
        var cuts = [Vertex]()
        for (a, b) in zip(vertices, vertices.dropFirst() + vertices.prefix(1)) {
            let (above, below) = (a.position.signedDistance(from: plane), b.position.signedDistance(from: plane))
            if PlaneComparison(signedDistance: above).union(.init(signedDistance: below)) == .spanning {
                cuts.append(a.lerp(b, above / (above - below)))
            }
        }
        func polygons(_ parts: [Polygon::Polygon<Point::Point<3, Double>>]) -> [Polygon] {
            parts.compactMap { part in
                let vertices = part.vertices.compactMap { corner -> Vertex? in
                    let position = Vector(storage: corner.coordinates)
                    return known[position]
                        ?? cuts.min {
                            ($0.position - position).lengthSquared < ($1.position - position).lengthSquared
                        }
                }
                guard !verticesAreDegenerate(vertices) else { return nil }
                return Polygon(
                    unchecked: vertices,
                    plane: self.plane,
                    isConvex: isConvex ? true : nil,
                    sanitizeNormals: false,
                    material: material,
                    id: id
                )
            }
        }
        return (polygons(parts.front), polygons(parts.behind))
    }

    /// Clip polygon to the specified plane
    /// - Parameter plane: The ``Plane``  to clip the polygon to.
    /// - Returns: An array of the polygon fragments that lie in front of the plane.
    func clipped(to plane: Plane) -> [Polygon] {
        split(along: plane).front
    }

    /// Clip polygon to the specified mesh
    /// - Parameters:
    ///   - mesh: The ``Mesh``  to clip the polygon to.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: An array of polygon fragments that lie outside the Mesh.
    func clipped(to mesh: Mesh, isCancelled: CancellationHandler = { false }) -> [Polygon] {
        guard bounds.intersects(mesh.bounds) else {
            return [self]
        }
        return [self].divided(by: mesh, isCancelled: isCancelled).outside
    }

    /// Projects the polygon orthogonally onto a plane.
    /// - Parameters:
    ///   - plane: The plane on which the returned path lies in world coordinates.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: The outline of the covered area, or a line segment for an edge-on projection.
    ///   Returns an empty path on cancellation.
    func projected(onto plane: Plane, isCancelled: CancellationHandler = { false }) -> Path {
        [self].projected(onto: plane, isCancelled: isCancelled)
    }

    /// Returns the intersection of the polygon and a plane.
    /// - Parameters:
    ///   - plane: The plane to intersect with.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A closed outline for a coplanar intersection, or the segments and isolated
    ///   points where the plane meets the polygon. A miss or cancellation returns an empty path.
    func intersection(with plane: Plane, isCancelled: CancellationHandler = { false }) -> Path {
        guard !isCancelled() else { return .empty }
        if compare(with: plane) == .coplanar {
            return projected(onto: plane, isCancelled: isCancelled)
        }

        let project = plane.makePointProjection()
        let hasColor = hasVertexColors
        let paths = intersectionVertices(with: plane, isCancelled: isCancelled).map { vertices in
            let vertices = vertices.count > 2 && !hasColor ? [vertices[0], vertices[vertices.count - 1]] : vertices
            let points = vertices.map {
                PathPoint.point(project($0.position), color: hasColor ? $0.color : nil)
            }
            return Path(points)
        }
        return isCancelled() ? .empty : Path(subpaths: paths)
    }

    /// Computes a set of edges where the polygon intersects a plane.
    /// - Parameter plane: The ``Plane`` to test against the polygon.
    /// - Returns: A `Set` of ``LineSegment`` representing the polygon edges intersecting the plane.
    func edges(intersecting plane: Plane) -> Set<LineSegment> {
        var edges = Set<LineSegment>()
        intersect(with: plane, segments: &edges)
        return edges
    }

    /// Reflects each vertex of the polygon along a plane.
    /// - Parameter plane: The ``Plane`` against which the vertices are to be reflected.
    /// - Returns: A ``Polygon`` representing the reflected vertices.
    func reflected(along plane: Plane) -> Polygon {
        Polygon(
            unchecked: vertices.inverted().map { $0.reflected(along: plane) },
            plane: nil, // TODO: can we compute this cheaply?
            isConvex: isConvex,
            sanitizeNormals: false,
            material: material,
            id: id
        )
    }
}

extension Polygon {
    /// Returns contacts as runs of source vertices, interpolating along crossed edges.
    func intersectionVertices(with plane: Plane, isCancelled: CancellationHandler) -> [[Vertex]] {
        guard !isCancelled(), let first = vertices.first, var previous = vertices.last else { return [] }
        if compare(with: plane) == .coplanar {
            return [vertices + [first]]
        }
        var previousDistance = previous.position.signedDistance(from: plane)
        var contacts = [Vertex]()
        for vertex in vertices {
            guard !isCancelled() else { return [] }
            let distance = vertex.position.signedDistance(from: plane)
            let side = PlaneComparison(signedDistance: distance)
            if side == .coplanar {
                contacts.append(vertex)
            } else if side.union(.init(signedDistance: previousDistance)) == .spanning {
                contacts.append(previous.lerp(vertex, previousDistance / (previousDistance - distance)))
            }
            previous = vertex
            previousDistance = distance
        }
        guard let origin = contacts.first?.position else { return [] }
        let direction = self.plane.normal.cross(plane.normal)
        contacts.sort { ($0.position - origin).dot(direction) < ($1.position - origin).dot(direction) }

        // A concave polygon can cover several separate intervals of the intersection line.
        var runs = [[Vertex]]()
        var start = 0
        for (index, vertex) in contacts.enumerated() {
            guard !isCancelled() else { return [] }
            let next = index + 1
            if next == contacts.count || distanceFromCoplanarPoint(
                vertex.position.lerp(contacts[next].position, 0.5)
            ) > epsilon {
                runs.append(Array(contacts[start ... index]))
                start = next
            }
        }
        return runs
    }
}

extension Polygon {
    /// Get all edges intersecting the plane
    func intersect(with plane: Plane, segments: inout Set<LineSegment>) {
        var wasFront = false, wasBack = false
        for segment in undirectedEdges {
            switch segment.compare(with: plane) {
            case .front where wasBack, .back where wasFront, .spanning:
                intersect(spanning: plane, segments: &segments)
                return
            case .coplanar:
                segments.insert(segment)
            case .front:
                wasFront = true
            case .back:
                wasBack = true
            }
        }
    }

    func intersect(spanning plane: Plane, segments: inout Set<LineSegment>) {
        guard isConvex else {
            for polygon in tessellate() {
                polygon.intersect(spanning: plane, segments: &segments)
            }
            return
        }
        var start: Vector?
        var p0 = vertices.last!.position, t0 = p0.compare(with: plane)
        for v in vertices {
            let p1 = v.position, t1 = p1.compare(with: plane)
            if t0 == .coplanar || t0.union(t1) == .spanning {
                let t = (plane.w - plane.normal.dot(p0)) / plane.normal.dot(p1 - p0)
                let p = p0.lerp(p1, t)
                if let start {
                    LineSegment(undirected: start, p).map { _ = segments.insert($0) }
                    return
                }
                start = p
            }
            p0 = p1
            t0 = t1
        }
        assertionFailure()
    }
}

extension Plane::Plane<Double> {
    init?(_ plane: Plane) {
        guard let normal = try? plane.normal.storage.unit, let made = try? Self(normal: normal, offset: plane.w) else {
            return nil
        }
        self = made
    }
}
