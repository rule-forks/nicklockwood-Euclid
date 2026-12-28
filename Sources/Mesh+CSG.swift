//
//  Mesh+CSG.swift
//  Euclid
//
//  Created by Nick Lockwood on 03/07/2018.
//  Copyright © 2018 Nick Lockwood. All rights reserved.
//
//  Distributed under the permissive MIT license
//  Get the latest version from here:
//
//  https://github.com/nicklockwood/Euclid
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//

internal import Hull
internal import Mesh
internal import Point

public extension Mesh {
    /// Callback used to cancel a long-running operation.
    /// - Returns: `true` if operation should be cancelled, or `false` otherwise.
    typealias CancellationHandler = Euclid.CancellationHandler

    /// Returns a new mesh representing the combined volume of the
    /// mesh parameter and the receiver, with inner faces removed.
    ///
    ///     +-------+            +-------+
    ///     |       |            |       |
    ///     |   A   |            |       |
    ///     |    +--+----+   =   |       +----+
    ///     +----+--+    |       +----+       |
    ///          |   B   |            |       |
    ///          |       |            |       |
    ///          +-------+            +-------+
    ///
    /// - Parameters:
    ///   - mesh: The mesh to form a union with.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A new mesh representing the union of the input meshes.
    func union(_ mesh: Mesh, isCancelled: CancellationHandler = { false }) -> Mesh {
        let intersection = bounds.intersection(mesh.bounds)
        if intersection.isEmpty {
            return Mesh(
                unchecked: polygons + mesh.polygons,
                bounds: bounds.union(mesh.bounds),
                bsp: nil, // TODO: Is there a cheap way to calculate this?
                isConvex: false,
                isWatertight: watertightIfSet.flatMap { isWatertight in
                    mesh.watertightIfSet.map { $0 && isWatertight }
                },
                isPlanar: nil,
                submeshes: submeshesIfEmpty.flatMap { _ in
                    mesh.submeshesIfEmpty.map { _ in [self, mesh] }
                }
            )
        }
        let polygons = combined(with: mesh, by: .union, isCancelled: isCancelled)
        guard !isCancelled() else { return .empty }
        return Mesh(
            unchecked: polygons,
            bounds: bounds.union(mesh.bounds),
            bsp: nil,
            isConvex: false,
            isWatertight: nil,
            isPlanar: nil,
            submeshes: nil
        )
    }

    /// Efficiently forms a union from multiple meshes.
    /// - Parameters:
    ///   - meshes: A collection of meshes to be unioned.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A new mesh representing the union of the input meshes.
    static func union(
        _ meshes: some Swift.Collection<Mesh>,
        isCancelled: CancellationHandler = { false }
    ) -> Mesh {
        let meshes = meshes.filter { !$0.isEmpty }
        guard !meshes.isEmpty, !isCancelled() else {
            return .empty
        }

        // Divide the inputs into groups whose bounds overlap, so disjoint meshes
        // can be preserved without building BSPs or clipping their polygons.
        var remaining = Array(meshes.indices)
        var groups = [[Mesh]]()
        while !remaining.isEmpty {
            var group = [remaining.removeFirst()]
            var i = 0
            while i < remaining.count {
                if isCancelled() {
                    return .empty
                }
                if group.contains(where: {
                    meshes[$0].bounds.intersects(meshes[remaining[i]].bounds)
                }) {
                    group.append(remaining.remove(at: i))
                    // The new mesh may overlap one that was previously skipped.
                    i = 0
                } else {
                    i += 1
                }
            }
            groups.append(group.sorted().map { meshes[$0] })
        }

        let unions = groups.map { meshes -> Mesh in
            if meshes.count > 2, !meshes.contains(where: { $0.isPlanar || !$0.isWatertight }) {
                let all = SolidSurface(meshes.flatMap(\.polygons), isCancelled: isCancelled)
                let none = SolidSurface([], isCancelled: isCancelled)
                if let polygons = all.combined(with: none, by: .union, within: 0, isCancelled: isCancelled) {
                    return Mesh(polygons)
                }
            }
            var meshes = meshes
            while meshes.count > 1, !isCancelled() {
                meshes = stride(from: 0, to: meshes.count, by: 2).map { i in
                    i + 1 < meshes.count ? meshes[i].union(meshes[i + 1], isCancelled: isCancelled) : meshes[i]
                }
            }
            return meshes[0]
        }
        return isCancelled() ? .empty : .merge(unions)
    }

    /// Returns a new mesh created by subtracting the volume of the
    /// mesh parameter from the receiver.
    ///
    ///     +-------+            +-------+
    ///     |       |            |       |
    ///     |   A   |            |       |
    ///     |    +--+----+   =   |    +--+
    ///     +----+--+    |       +----+
    ///          |   B   |
    ///          |       |
    ///          +-------+
    ///
    /// - Parameters:
    ///   - mesh: The mesh to subtract from this one.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A new mesh representing the result of the subtraction.
    func subtracting(_ mesh: Mesh, isCancelled: CancellationHandler = { false }) -> Mesh {
        let intersection = bounds.intersection(mesh.bounds)
        guard !intersection.isEmpty else {
            return self
        }
        return clippingSolids(with: mesh, isCancelled: isCancelled) { a, b in
            a.subtractingSolid(b, isCancelled: isCancelled)
        }
    }

    /// Efficiently gets the difference between multiple meshes.
    /// - Parameters:
    ///   - meshes: An ordered collection of meshes. All but the first will be subtracted from the first.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A new mesh representing the difference between the meshes.
    static func difference(
        _ meshes: some Swift.Collection<Mesh>,
        isCancelled: CancellationHandler = { false }
    ) -> Mesh {
        reduce(meshes, using: { $0.subtracting($1, isCancelled: $2) }, isCancelled)
    }

    /// Returns a new mesh reprenting only the volume exclusively occupied by
    /// one shape or the other, but not both.
    ///
    ///     +-------+            +-------+
    ///     |       |            |       |
    ///     |   A   |            |       |
    ///     |    +--+----+   =   |    ++++----+
    ///     +----+--+    |       +----++++    |
    ///          |   B   |            |       |
    ///          |       |            |       |
    ///          +-------+            +-------+
    ///
    /// - Parameters:
    ///   - mesh: The mesh to be XORed with this one.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A new mesh representing the XOR of the meshes.
    func symmetricDifference(_ mesh: Mesh, isCancelled: CancellationHandler = { false }) -> Mesh {
        let intersection = bounds.intersection(mesh.bounds)
        guard !intersection.isEmpty else {
            return merge(mesh)
        }
        let polygons = combined(with: mesh, by: .symmetricDifference, isCancelled: isCancelled)
        guard !isCancelled() else { return .empty }
        return Mesh(
            unchecked: polygons,
            bounds: nil, // TODO: is there a way to efficiently preserve this?
            bsp: nil,
            isConvex: false,
            isWatertight: nil,
            isPlanar: nil,
            submeshes: nil // TODO: can this be preserved?
        )
    }

    /// Efficiently XORs multiple meshes.
    /// - Parameters:
    ///   - meshes: A collection of meshes to be XORed.
    ///   - isCancelled: Callback used to cancel the operation
    /// - Returns: A new mesh representing the XOR of the meshes.
    static func symmetricDifference(
        _ meshes: some Swift.Collection<Mesh>,
        isCancelled: CancellationHandler = { false }
    ) -> Mesh {
        merge(meshes, using: { $0.symmetricDifference($1, isCancelled: $2) }, isCancelled)
    }

    /// Returns a new mesh representing the volume shared by both the mesh
    /// parameter and the receiver. If these do not intersect, an empty mesh will be returned.
    ///
    ///     +-------+
    ///     |       |
    ///     |   A   |
    ///     |    +--+----+   =   +--+
    ///     +----+--+    |       +--+
    ///          |   B   |
    ///          |       |
    ///          +-------+
    ///
    /// - Parameters:
    ///   - mesh: The mesh to be intersected with this one.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A new mesh representing the intersection of the meshes.
    func intersection(_ mesh: Mesh, isCancelled: CancellationHandler = { false }) -> Mesh {
        let intersection = bounds.intersection(mesh.bounds)
        guard !intersection.isEmpty else {
            return .empty
        }
        return clippingSolids(with: mesh, pairwise: true, isCancelled: isCancelled) { a, b in
            a.intersectingSolid(b, isCancelled: isCancelled)
        }
    }

    /// Efficiently computes the intersection of multiple meshes.
    /// - Parameters:
    ///   - meshes: A collection of meshes to be intersected.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A new mesh representing the intersection of the meshes.
    static func intersection(
        _ meshes: some Swift.Collection<Mesh>,
        isCancelled: CancellationHandler = { false }
    ) -> Mesh {
        let head = meshes.first ?? .empty, tail = meshes.dropFirst()
        let bounds = tail.reduce(into: head.bounds) { $0.formUnion($1.bounds) }
        if bounds.isEmpty {
            return .empty
        }
        return tail.reduce(into: head) {
            guard !isCancelled() else { return }
            $0 = $0.intersection($1, isCancelled: isCancelled)
        }
    }

    /// Returns a new mesh that retains the shape of the receiver, but with
    /// the intersecting area colored using material from the parameter.
    ///
    ///     +-------+            +-------+
    ///     |       |            |       |
    ///     |   A   |            |       |
    ///     |    +--+----+   =   |    +--+
    ///     +----+--+    |       +----+--+
    ///          |   B   |
    ///          |       |
    ///          +-------+
    ///
    /// - Parameters:
    ///   - mesh: The mesh to be stencilled onto this one.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A new mesh representing the result of stencilling.
    func stencil(_ mesh: Mesh, isCancelled: CancellationHandler = { false }) -> Mesh {
        let intersection = bounds.intersection(mesh.bounds)
        guard !intersection.isEmpty else {
            return self
        }
        var aout: [Polygon] = []
        let ap = boundsTest(bounds.intersection(mesh.bounds), polygons, &aout, isCancelled)
        let (inside, outside) = ap.divided(by: mesh, isCancelled: isCancelled)
        let material = mesh.polygons.first?.material
        return Mesh(
            unchecked: aout + outside + inside.mapMaterials { _ in material },
            bounds: bounds,
            bsp: nil, // TODO: Would it be safe to keep this?
            isConvex: isKnownConvex,
            isWatertight: nil, // TODO: figure out why stencil creates holes
            isPlanar: planarIfSet,
            submeshes: submeshesIfEmpty
        )
    }

    /// Efficiently performs a stencil with multiple meshes.
    /// - Parameters:
    ///   - meshes: An ordered collection of meshes. All but the first will be stencilled onto the first.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A new mesh representing the result of stencilling.
    static func stencil(
        _ meshes: some Swift.Collection<Mesh>,
        isCancelled: CancellationHandler = { false }
    ) -> Mesh {
        reduce(meshes, using: { $0.stencil($1, isCancelled: $2) }, isCancelled)
    }

    /// Returns a new mesh representing a convex hull around the
    /// mesh parameter and the receiver, with inner faces removed.
    ///
    ///     +-------+           +-------+
    ///     |       |           |        \
    ///     |   A   |           |         \
    ///     |   +---+---+   =   |          +
    ///     +---+---+   |       +          |
    ///         |   B   |        \         |
    ///         |       |         \        |
    ///         +-------+          +-------+
    ///
    /// - Parameters:
    ///   - mesh: The mesh to form a hull with.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A new mesh representing the convex hull around the inputs.
    func convexHull(with mesh: Mesh, isCancelled: CancellationHandler = { false }) -> Mesh {
        .convexHull(of: [self, mesh], isCancelled: isCancelled)
    }

    /// Efficiently computes the convex hull of one or more meshes.
    /// - Parameters:
    ///   - meshes: A collection of meshes to compute a hull around.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A new mesh representing the convex hull around the inputs.
    static func convexHull(
        of meshes: some Swift.Collection<Mesh>,
        isCancelled: CancellationHandler = { false }
    ) -> Mesh {
        let meshes = meshes.filter { !$0.isEmpty }
        if meshes.count == 1, let mesh = meshes.first,
           mesh.isKnownConvex, mesh.isWatertight
        {
            return mesh
        }
        var verticesByPosition = [Vector: [HullVertexMatch]]()
        for mesh in meshes {
            for (index, polygon) in mesh.polygons.enumerated() {
                if index.isMultiple(of: cancellationCheckInterval), isCancelled() {
                    return .empty
                }
                for vertex in polygon.vertices {
                    // Face normals distinguish UV seams even when vertex normals are smooth.
                    verticesByPosition[vertex.position, default: []].append(HullVertexMatch(
                        faceNormal: polygon.plane.normal,
                        material: polygon.material,
                        vertex: vertex,
                        weight: 1
                    ))
                }
            }
        }
        return convexHull(of: verticesByPosition, material: nil, isCancelled)
    }

    /// Computes the convex hull of a set of polygons.
    /// - Parameters:
    ///   - polygons: A collection of polygons to compute a hull around.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A new mesh representing the convex hull around the inputs.
    static func convexHull(
        of polygons: some Swift.Collection<Polygon>,
        isCancelled: CancellationHandler = { false }
    ) -> Mesh {
        let polygons = Array(polygons)
        let verticesByPosition = polygons.needsHullNormalReconstruction ?
            polygons.hullVertexMatchesByPosition() :
            polygons.hullVertexMatchesByPositionWithoutReconstruction()
        return convexHull(of: verticesByPosition, material: nil, isCancelled)
    }

    /// Computes the convex hull of a set of paths.
    /// - Parameters:
    ///   - paths: A set of paths to compute the hull around.
    ///   - material: An optional material to apply to the mesh.
    ///   - isCancelled: Callback used to cancel the operation.
    static func convexHull(
        of paths: some Swift.Collection<Path>,
        material: Material? = nil,
        isCancelled: CancellationHandler = { false }
    ) -> Mesh {
        convexHull(of: paths.map { (path: $0, material: material) }, isCancelled: isCancelled)
    }

    /// Computes the convex hull of paths with individual materials.
    /// - Parameters:
    ///   - paths: A collection of paths paired with their optional materials.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A new mesh representing the convex hull around the inputs.
    static func convexHull(
        of paths: some Swift.Collection<(path: Path, material: Material?)>,
        isCancelled: CancellationHandler = { false }
    ) -> Mesh {
        let vertices = paths.lazy.flatMap { operand in
            operand.path.edgeVertices.lazy.map { (vertex: $0, material: operand.material) }
        }
        let hull = convexHull(of: vertices, isCancelled)
        guard !hull.isEmpty, paths.count > 1,
              let profile = paths.first(where: {
                  $0.path.isClosed && $0.path.points.count > 3 && $0.path.subpaths.count == 1
              }),
              let plane = profile.path.plane
        else {
            return hull
        }
        let points = paths.filter { $0.path.points.count == 1 }
        guard points.count == paths.count - 1 else {
            return hull
        }
        let pointsBySide = Dictionary(grouping: points) { $0.path.points[0].compare(with: plane) }
        guard pointsBySide[.coplanar] == nil else {
            return hull
        }
        let sideMaterials: [PlaneComparison: Material?] = pointsBySide.compactMapValues { points in
            let material = points[0].material
            return points.dropFirst().allSatisfy { $0.material == material } ? .some(material) : nil
        }
        return hull.withProfileHullShading(
            profile: profile.path, plane: plane,
            capMaterial: profile.material, sideMaterials: sideMaterials, isCancelled: isCancelled
        )
    }

    /// Computes the convex hull of a set of path points.
    /// - Parameters:
    ///   - points: A set of path points to compute the hull around.
    ///   - material: An optional material to apply to the mesh.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Note: The curvature of the point is currently ignored when calculating hull surface normals.
    static func convexHull(
        of points: some Swift.Collection<PathPoint>,
        material: Material? = nil,
        isCancelled: CancellationHandler = { false }
    ) -> Mesh {
        convexHull(of: points.map(Vertex.init), material: material, isCancelled: isCancelled)
    }

    /// Computes the convex hull of a set of vertices.
    /// - Parameters:
    ///   - vertices: A set of vertices to compute the hull around.
    ///   - material: An optional material to apply to the mesh.
    ///   - isCancelled: Callback used to cancel the operation.
    static func convexHull(
        of vertices: some Swift.Collection<Vertex>,
        material: Material? = nil,
        isCancelled: CancellationHandler = { false }
    ) -> Mesh {
        convexHull(of: vertices.lazy.map { (vertex: $0, material: material) }, fallbackMaterial: material, isCancelled)
    }

    /// Computes the convex hull of a set of points.
    /// - Parameters:
    ///   - points: An set of points to compute the hull around.
    ///   - material: An optional material to apply to the mesh.
    ///   - isCancelled: Callback used to cancel the operation.
    static func convexHull(
        of points: some Swift.Collection<Vector>,
        material: Material? = nil,
        isCancelled: CancellationHandler = { false }
    ) -> Mesh {
        convexHull(
            of: Dictionary(points.map { ($0, []) }, uniquingKeysWith: { $1 }),
            material: material,
            isCancelled
        )
    }

    /// Computes the convex hull of a set of line segments.
    /// - Parameters:
    ///   - edges: A set of line segments to compute the hull around.
    ///   - material: An optional material to apply to the mesh.
    ///   - isCancelled: Callback used to cancel the operation.
    static func convexHull(
        of edges: some Swift.Collection<LineSegment>,
        material: Material? = nil,
        isCancelled: CancellationHandler = { false }
    ) -> Mesh {
        convexHull(of: edges.flatMap { [$0.start, $0.end] }, material: material, isCancelled: isCancelled)
    }

    /// Returns a new mesh representing the Minkowski sum of the
    /// mesh parameter and the receiver.
    ///
    ///     __                     ________
    ///    /A \                   /        \
    ///    \__/  +-------+   =   +          +
    ///          |       |       |          |
    ///          |   B   |       |          |
    ///          |       |       |          |
    ///          +-------+       +          +
    ///                           \________/
    ///
    /// - Parameters:
    ///   - mesh: The mesh to form a sum with.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A new mesh representing the Minkowski sum of the input meshes.
    func minkowskiSum(with mesh: Mesh, isCancelled: CancellationHandler = { false }) -> Mesh {
        if isEmpty {
            return mesh
        } else if mesh.isEmpty {
            return self
        }
        if mesh.isConvex(isCancelled: isCancelled) {
            guard isConvex(isCancelled: isCancelled) else {
                // Preserve concavity
                return mesh.minkowskiSum(with: self, isCancelled: isCancelled)
            }
            if polygons.count < mesh.polygons.count {
                return mesh.minkowskiSum(with: self, isCancelled: isCancelled)
            }
            let vertices = Set(mesh.polygons.flatMap {
                $0.vertices.map { Vertex($0.position, color: $0.color) }
            }).sorted(by: { $0.position < $1.position })
            let meshes = vertices.compactMap { vertex -> Mesh? in
                guard !isCancelled() else { return nil }
                return translated(by: vertex.position).mapVertexColors { $0 * vertex.color }
            }
            return .convexHull(of: meshes, isCancelled: isCancelled)
        }
        return .union([mesh.translated(by: bounds.center)] + mesh.polygons.map {
            isCancelled() ? .empty : minkowskiSum(with: $0, isCancelled: isCancelled)
        }, isCancelled: isCancelled)
    }

    /// Efficiently computes the Minkowski sum of two or more meshes.
    /// - Parameters:
    ///   - meshes: A collection of meshes to compute the sum of.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A new mesh representing the Minkowski sum of all the inputs.
    static func minkowskiSum(
        of meshes: some Swift.Collection<Mesh>,
        isCancelled: CancellationHandler = { false }
    ) -> Mesh {
        let meshes = meshes.sorted {
            if $0.polygons.count != $1.polygons.count {
                return $0.polygons.count > $1.polygons.count
            }
            return $0.bounds.size < $1.bounds.size
        }
        guard let first = meshes.first else {
            return .empty
        }
        return first.minkowskiSum(
            with: .minkowskiSum(of: meshes.dropFirst(), isCancelled: isCancelled),
            isCancelled: isCancelled
        )
    }

    /// Computes the minkowskiSum sum of the receiver with the specified path.
    /// - Parameters:
    ///   - path: A ``Path`` with which to sum the mesh.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A new mesh representing the Minkowski sum of all the inputs.
    func minkowskiSum(with path: Path, isCancelled: CancellationHandler = { false }) -> Mesh {
        guard let point = path.points.first else {
            return .empty
        }
        let subpaths = path.subpaths
        if subpaths.count > 1 {
            return .union(subpaths.map {
                minkowskiSum(with: $0, isCancelled: isCancelled)
            }, isCancelled: isCancelled)
        }
        let color = point.color ?? .white
        var a = translated(by: point.position).mapVertexColors { $0 * color }
        guard path.points.count > 1 else {
            return a
        }
        return .union(path.points.dropFirst().map { point in
            if isCancelled() { return .empty }
            let color = point.color ?? .white
            let b = translated(by: point.position).mapVertexColors { $0 * color }
            defer { a = b }
            return .convexHull(of: [a, b], isCancelled: isCancelled)
        }, isCancelled: isCancelled)
    }

    /// Computes the Minkowski sum of the receiver and a polygon.
    /// - Parameters:
    ///   - polygon: The polygon with which to sum the mesh.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A new mesh representing the Minkowski sum of the inputs.
    func minkowskiSum(
        with polygon: Polygon,
        isCancelled: CancellationHandler = { false }
    ) -> Mesh {
        guard !isCancelled() else {
            return .empty
        }
        guard polygon.isConvex else {
            return .union(polygon.tessellate(isCancelled: isCancelled).map {
                minkowskiSum(with: $0, isCancelled: isCancelled)
            }, isCancelled: isCancelled)
        }
        return .convexHull(of: polygon.vertices.map { vertex in
            translated(by: vertex.position).mapVertexColors { $0 * vertex.color }
        }, isCancelled: isCancelled)
    }

    /// Computes the minkowskiSum sum of the receiver with the specified edge.
    /// - Parameters:
    ///   - edge: A ``LineSegment`` with which to sum the mesh.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A new mesh representing the Minkowski sum of the inputs.
    func minkowskiSum(
        with edge: LineSegment,
        isCancelled: CancellationHandler = { false }
    ) -> Mesh {
        .convexHull(of: [
            translated(by: edge.start),
            translated(by: edge.end),
        ], isCancelled: isCancelled)
    }

    /// Returns a new mesh representing the Minkowski difference of the
    /// mesh parameter and the receiver.
    ///
    ///     __
    ///    /A \
    ///    \__/  +-------+        ____
    ///          |       |       |    |
    ///          |   B   |   =   |    |
    ///          |       |       |____|
    ///          +-------+
    ///
    /// - Parameters:
    ///   - mesh: The mesh to subtract the receiver from.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A new mesh representing the Minkowski difference of the input meshes.
    func minkowskiDifference(from mesh: Mesh, isCancelled: CancellationHandler = { false }) -> Mesh {
        if isEmpty {
            return mesh
        } else if mesh.isEmpty {
            return .empty
        }
        return .difference([mesh.translated(by: -bounds.center)] + mesh.polygons.map {
            isCancelled() ? .empty : minkowskiSum(with: $0, isCancelled: isCancelled)
        }, isCancelled: isCancelled)
    }

    /// Split the mesh along a plane.
    /// - Parameters:
    ///   - plane: The ``Plane`` to split the mesh along.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A pair of meshes representing the parts in front of and behind the plane respectively.
    /// - Note: If the plane and mesh do not intersect, one of the returned meshes will be `nil`.
    func split(
        along plane: Plane,
        isCancelled: CancellationHandler = { false }
    ) -> (front: Mesh?, back: Mesh?) {
        switch bounds.compare(with: plane) {
        case .front:
            return (self, nil)
        case .back:
            return (nil, self)
        case .spanning, .coplanar:
            var front = [Polygon]()
            var back = [Polygon]()
            for (index, polygon) in polygons.enumerated() {
                if index.isMultiple(of: cancellationCheckInterval), isCancelled() { break }
                let parts = polygon.split(along: plane)
                front += parts.front
                back += parts.back
            }
            if front.isEmpty {
                return (nil, self)
            } else if back.isEmpty {
                return (self, nil)
            }
            return (
                Mesh(
                    unchecked: front,
                    bounds: nil,
                    bsp: nil, // TODO: can we compute this cheaply?
                    isConvex: isKnownConvex,
                    isWatertight: nil,
                    isPlanar: planarIfSet == true ? true : nil,
                    submeshes: nil
                ),
                Mesh(
                    unchecked: back,
                    bounds: nil,
                    bsp: nil, // TODO: can we compute this cheaply?
                    isConvex: isKnownConvex,
                    isWatertight: nil,
                    isPlanar: planarIfSet == true ? true : nil,
                    submeshes: nil
                )
            )
        }
    }

    /// Clip mesh to the specified plane and optionally fill sheared faces with specified material.
    /// - Parameters:
    ///   - plane: The plane to clip the mesh to
    ///   - fill: The material to fill the sheared face(s) with.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Note: Specifying nil for the fill material will leave the sheared face unfilled.
    func clipped(
        to plane: Plane,
        fill: Material? = nil,
        isCancelled: CancellationHandler = { false }
    ) -> Mesh {
        guard !polygons.isEmpty else {
            return self
        }
        switch bounds.compare(with: plane) {
        case .front:
            return self
        case .back:
            return .empty
        case .spanning, .coplanar:
            guard !isCancelled() else { return .empty }
            if fill != nil {
                let solids = overlappingSolids(isCancelled: isCancelled)
                if solids.count > 1 {
                    return .merge(solids.map { $0.clipped(to: plane, fill: fill, isCancelled: isCancelled) })
                }
            }
            if let fill, isPlanar, compare(with: plane) == .coplanar {
                let front = polygons.filter { plane.normal.dot($0.plane.normal) > 0 }
                let cap = front.isEmpty ? polygons.inverted() : front
                return Mesh(front + cap.inverted().mapMaterials { _ in fill })
            }
            let cut = fill == nil ? nil : caps(on: plane, isCancelled: isCancelled)
            var front = cut?.polygons ?? []
            if cut == nil {
                for (index, polygon) in polygons.enumerated() {
                    if index.isMultiple(of: cancellationCheckInterval), isCancelled() { return .empty }
                    front += polygon.split(along: plane).front
                }
            }
            guard !isCancelled() else { return .empty }
            if let caps = cut?.caps, !caps.isEmpty {
                let radius = Bounds(front).corners.reduce(0) {
                    max($0, plane.nearestPoint(to: $1).lengthSquared)
                }.squareRoot()
                let rotation = rotationBetweenNormalizedVectors(-plane.normal, .unitZ)
                let cap = plane.inverted()
                front += caps.flatMap { vertices -> [Polygon] in
                    let vertices = vertices.map { vertex -> Vertex in
                        let place = (vertex.position - plane.normal * plane.w).rotated(by: rotation) / (radius * 2)
                        return vertex.withTexcoord([place.x + 0.5, 0.5 - place.y])
                    }
                    return [Polygon](solid: vertices, plane: cap, material: fill, isCancelled: isCancelled)
                }
            }
            return Mesh(
                unchecked: front,
                bounds: nil,
                bsp: nil,
                isConvex: isKnownConvex,
                isWatertight: nil,
                isPlanar: planarIfSet == true ? true : nil,
                submeshes: isKnownConvex ? submeshesIfEmpty : nil
            )
        }
    }

    /// Projects the mesh onto a plane and returns the outline of the covered area.
    /// - Parameters:
    ///   - plane: The plane on which the returned path lies in world coordinates.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: Closed outlines of the covered area, or line segments if the projection
    ///   collapses edge-on. Returns an empty path on cancellation.
    func projected(onto plane: Plane, isCancelled: CancellationHandler = { false }) -> Path {
        polygons.projected(onto: plane, isCancelled: isCancelled)
    }

    /// Returns the intersection of a solid mesh with a plane.
    /// - Parameters:
    ///   - plane: The plane on which the returned path lies in world coordinates.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: Closed outlines when the section has area. An intersection with no area
    ///   returns its segments and isolated points. A miss or cancellation returns an empty path.
    func intersection(with plane: Plane, isCancelled: CancellationHandler = { false }) -> Path {
        guard !isEmpty, !isCancelled(), bounds.distance(from: plane) <= planeEpsilon else { return .empty }
        let caps = caps(on: plane, isCancelled: isCancelled)?.caps ?? []
        let filled = Path(unchecked: .subpaths(caps.solidOutlines), plane: plane, windingRule: .nonZero)
            .filledPolygons(material: nil, isCancelled: isCancelled)
        let section = (filled + polygons.filter { $0.compare(with: plane) == .coplanar })
            .projected(onto: plane, isCancelled: isCancelled)
        guard !isCancelled() else { return .empty }
        let preserveAttributes = hasVertexColors || hasVertexNormals
        guard section.isEmpty || preserveAttributes else { return section }

        let project = plane.makePointProjection()
        var segments = Set<LineSegment>()
        var points = Set<Vector>()
        var edges = [Path.BoundaryEdge]()
        for polygon in polygons {
            guard !isCancelled() else { return .empty }
            let hasColor = preserveAttributes && polygon.hasVertexColors
            for vertices in polygon.intersectionVertices(with: plane, isCancelled: isCancelled) {
                guard let first = vertices.first, let last = vertices.last else { continue }
                let start = project(first.position)._quantized()
                if section.isEmpty {
                    if vertices.count == 1 {
                        points.insert(start)
                    } else if let segment = LineSegment(undirected: start, project(last.position)._quantized()) {
                        segments.insert(segment)
                    }
                }
                if preserveAttributes {
                    var previous = first, position = start
                    for vertex in vertices.count == 1 ? vertices[...] : vertices.dropFirst() {
                        guard !isCancelled() else { return .empty }
                        let end = project(vertex.position)._quantized()
                        edges.append(.init(
                            start: position, end: end, sourceStart: previous, sourceEnd: vertex,
                            faceNormal: polygon.plane.normal, hasColor: hasColor
                        ))
                        previous = vertex
                        position = end
                    }
                }
            }
        }
        let outline = section.isEmpty ?
            Path(segments: segments, isolatedPoints: points, plane: plane, isCancelled: isCancelled) : section
        return outline.applyingBoundaryAttributes(from: edges, normal: plane.normal, isCancelled: isCancelled)
    }

    /// Computes a set of edges where the mesh intersects a plane.
    /// - Parameter plane: A ``Plane`` to test against the mesh.
    /// - Returns: A `Set` of ``LineSegment`` representing the polygon edges intersections.
    func edges(intersecting plane: Plane) -> Set<LineSegment> {
        var edges = Set<LineSegment>()
        for polygon in polygons {
            polygon.intersect(with: plane, segments: &edges)
        }
        return edges
    }

    /// Clip receiver to the specified mesh.
    /// - Parameters:
    ///   - mesh: The mesh to clip the receiver to.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Note: Unlike `subtracting()`, this method does not require the receiver to be watertight,
    ///   but also does not fill the hole(s) left behind by the clipping operation, and may expose backfaces.
    func clipped(to mesh: Mesh, isCancelled: CancellationHandler = { false }) -> Mesh {
        let intersection = bounds.intersection(mesh.bounds)
        guard !intersection.isEmpty else {
            return self
        }
        var aout: [Polygon] = []
        let ap = boundsTest(intersection, polygons, &aout, isCancelled)
            .divided(by: mesh, isCancelled: isCancelled).outside
        guard !isCancelled() else { return .empty }
        return Mesh(
            unchecked: aout + ap,
            bounds: nil,
            bsp: nil, // TODO: Is there a cheaper way to calculate this?
            isConvex: false,
            isWatertight: nil,
            isPlanar: planarIfSet == true ? true : nil,
            submeshes: nil
        )
    }

    /// Computes a set of edges where the mesh intersects another mesh.
    /// - Parameters:
    ///   - mesh: A ``Mesh`` to find the edge intersections with.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A `Set` of ``LineSegment`` representing the polygon edge intersections.
    func edges(
        intersecting mesh: Mesh,
        isCancelled: CancellationHandler = { false }
    ) -> Set<LineSegment> {
        let intersection = bounds.intersection(mesh.bounds)
        guard !intersection.isEmpty else {
            return []
        }
        var a = self, b = mesh
        if a.polygons.count > b.polygons.count {
            (a, b) = (b, a)
        }
        let bsp = BSP(a, isCancelled)
        let inside = boundsTest(intersection, b.polygons, isCancelled).divided(by: a, isCancelled: isCancelled).inside
        let boundary = inside.filter(bsp.isEntered).holeEdges(isCancelled: isCancelled)
        return boundary.reconcilingIntersectionEdges(isCancelled: isCancelled)
    }

    /// Reflects each polygon of the mesh along a plane.
    /// - Parameter plane: The ``Plane`` against which the vertices are to be reflected.
    /// - Returns: A ``Mesh`` representing the reflected mesh.
    func reflected(along plane: Plane) -> Mesh {
        mapPolygons { $0.reflected(along: plane) }
    }
}

private extension Set<LineSegment> {
    /// Cancels internal edges left by cracks and T-junctions between clipped polygons.
    func reconcilingIntersectionEdges(isCancelled: CancellationHandler) -> Self {
        func toggleEdge(from start: Vector, to end: Vector, in edges: inout Set<LineSegment>) {
            guard let edge = LineSegment(undirected: start, end) else { return }
            if !edges.insert(edge).inserted { edges.remove(edge) }
        }

        guard !isCancelled() else { return [] }
        guard count > 1 else { return self }
        var positions = Set<Vector>()
        for (index, edge) in enumerated() {
            if index.isMultiple(of: cancellationCheckInterval), isCancelled() { return [] }
            positions.insert(edge.start)
            positions.insert(edge.end)
        }
        var vertices = VertexSet(precision: epsilon)
        var snapped = [Vector: Vector]()
        // Choose a stable representative when several endpoints lie within the tolerance.
        for (index, point) in positions.sorted().enumerated() {
            if index.isMultiple(of: cancellationCheckInterval), isCancelled() { return [] }
            snapped[point] = vertices.insert(Vertex(point)).position
        }
        var edges = Set<LineSegment>()
        var endpoints = Set<Vector>()
        for (index, edge) in enumerated() {
            if index.isMultiple(of: cancellationCheckInterval), isCancelled() { return [] }
            let start = snapped[edge.start]!, end = snapped[edge.end]!
            toggleEdge(from: start, to: end, in: &edges)
        }
        for edge in edges {
            endpoints.insert(edge.start)
            endpoints.insert(edge.end)
        }
        let byX = endpoints.sorted { $0.x < $1.x }
        let byY = endpoints.sorted { $0.y < $1.y }
        let byZ = endpoints.sorted { $0.z < $1.z }
        var result = Set<LineSegment>()
        for edge in edges {
            guard !isCancelled() else { return [] }
            let size = edge.bounds.size
            let bounds = edge.bounds.inset(by: -epsilon)
            let (ordered, axis): ([Vector], KeyPath<Vector, Double>) = if size.x >= size.y, size.x >= size.z {
                (byX, \.x)
            } else if size.y >= size.z {
                (byY, \.y)
            } else {
                (byZ, \.z)
            }
            let minimum = bounds.min[keyPath: axis], maximum = bounds.max[keyPath: axis]
            var lower = 0, upper = ordered.count
            while lower < upper {
                let middle = lower + (upper - lower) / 2
                if ordered[middle][keyPath: axis] < minimum {
                    lower = middle + 1
                } else {
                    upper = middle
                }
            }
            var cuts = [Vector]()
            for (index, point) in ordered[lower...].enumerated() {
                if index.isMultiple(of: cancellationCheckInterval), isCancelled() { return [] }
                if point[keyPath: axis] > maximum { break }
                if bounds.intersects(point), edge.intersects(point, includingEndpoints: false) {
                    cuts.append(point)
                }
            }
            let direction = edge.direction
            cuts.sort { ($0 - edge.start).dot(direction) < ($1 - edge.start).dot(direction) }
            var start = edge.start
            for cut in cuts {
                toggleEdge(from: start, to: cut, in: &result)
                start = cut
            }
            toggleEdge(from: start, to: edge.end, in: &result)
        }
        return isCancelled() ? [] : result
    }
}

private func boundsTest(
    _ bounds: Bounds,
    _ polygons: [Polygon],
    _ isCancelled: CancellationHandler
) -> [Polygon] {
    var result = [Polygon]()
    for (index, polygon) in polygons.enumerated() {
        if index.isMultiple(of: cancellationCheckInterval), isCancelled() {
            return []
        }
        if polygon.bounds.intersects(bounds) {
            result.append(polygon)
        }
    }
    return result
}

private func boundsTest(
    _ bounds: Bounds,
    _ polygons: [Polygon],
    _ out: inout [Polygon],
    _ isCancelled: CancellationHandler
) -> [Polygon] {
    var result = [Polygon]()
    for (index, polygon) in polygons.enumerated() {
        if index.isMultiple(of: cancellationCheckInterval), isCancelled() {
            return []
        }
        if polygon.bounds.intersects(bounds) {
            result.append(polygon)
        } else {
            out.append(polygon)
        }
    }
    return result
}

private extension Mesh {
    /// A cut needs a separate cap on each independent shell. A cutter, however,
    /// removes its occupied volume only once, even where two of its shells overlap.
    func clippingSolids(
        with mesh: Mesh,
        pairwise: Bool = false,
        isCancelled: CancellationHandler,
        _ operation: (Mesh, Mesh) -> Mesh
    ) -> Mesh {
        let lhs = overlappingSolids(isCancelled: isCancelled)
        let rhs = mesh.overlappingSolids(isCancelled: isCancelled)
        guard !isCancelled() else { return .empty }
        if lhs.isEmpty, rhs.isEmpty { return operation(self, mesh) }
        if pairwise, self == mesh { return self }
        var results = [Mesh]()
        var seen = Set<Mesh>()
        for a in lhs.isEmpty ? [self] : lhs {
            for b in pairwise && !rhs.isEmpty ? rhs : [mesh] {
                guard !isCancelled() else { return .empty }
                let result = operation(a, b)
                guard !result.isEmpty else { continue }
                // An operand fully inside two shells can produce the same intersection twice.
                if pairwise, !seen.insert(result).inserted { continue }
                results.append(result)
            }
        }
        return isCancelled() ? .empty : .merge(results)
    }

    func subtractingSolid(_ mesh: Mesh, isCancelled: CancellationHandler) -> Mesh {
        let intersection = bounds.intersection(mesh.bounds)
        guard !intersection.isEmpty else { return self }
        let polygons = combined(with: mesh, by: .difference, isCancelled: isCancelled)
        guard !isCancelled() else { return .empty }
        return Mesh(
            unchecked: polygons,
            bounds: nil, // TODO: is there a way to preserve this efficiently?
            bsp: nil,
            isConvex: false,
            isWatertight: nil,
            isPlanar: planarIfSet == true ? true : nil,
            submeshes: nil // TODO: can this be preserved?
        )
    }

    func intersectingSolid(_ mesh: Mesh, isCancelled: CancellationHandler) -> Mesh {
        let intersection = bounds.intersection(mesh.bounds)
        guard !intersection.isEmpty else { return .empty }
        let polygons = combined(with: mesh, by: .intersection, isCancelled: isCancelled)
        guard !isCancelled() else { return .empty }
        return Mesh(
            unchecked: polygons,
            bounds: nil, // TODO: is there a way to efficiently preserve this?
            bsp: nil, // TODO: Is there a cheap way to calculate this?
            isConvex: isKnownConvex && mesh.isKnownConvex,
            isWatertight: nil,
            isPlanar: planarIfSet.flatMap { lhs in
                mesh.planarIfSet.map { rhs in lhs || rhs }
            },
            submeshes: nil // TODO: can this be preserved?
        )
    }

    /// Merge all the meshes into a single mesh using fn
    static func merge(
        _ meshes: some Swift.Collection<Mesh>,
        using fn: (Mesh, Mesh, CancellationHandler) -> Mesh,
        _ isCancelled: CancellationHandler
    ) -> Mesh {
        var meshes = Array(meshes)
        var i = 0
        while i < meshes.count, !isCancelled() {
            _ = reduce(&meshes, at: i, using: fn, isCancelled)
            i += 1
        }
        return .merge(meshes)
    }

    /// Merge each intersecting mesh after i into the mesh at index i using fn
    static func reduce(
        _ meshes: some Swift.Collection<Mesh>,
        using fn: (Mesh, Mesh, CancellationHandler) -> Mesh,
        _ isCancelled: CancellationHandler
    ) -> Mesh {
        var meshes = Array(meshes)
        return meshes.isEmpty ? .empty : reduce(&meshes, at: 0, using: fn, isCancelled)
    }

    static func reduce(
        _ meshes: inout [Mesh],
        at i: Int,
        using fn: (Mesh, Mesh, CancellationHandler) -> Mesh,
        _ isCancelled: CancellationHandler
    ) -> Mesh {
        var m = meshes[i]
        var j = i + 1
        while j < meshes.count, !isCancelled() {
            let n = meshes[j]
            if m.bounds.intersects(n.bounds) {
                withoutActuallyEscaping(isCancelled) { isCancelled in
                    m = fn(m, n, isCancelled)
                }
                meshes[i] = m
                meshes.remove(at: j)
                j = i
            }
            j += 1
        }
        return m
    }

    static func convexHull(
        of verticesByPosition: [Vector: [HullVertexMatch]],
        material: Material?,
        _ isCancelled: CancellationHandler
    ) -> Mesh {
        if verticesByPosition.isEmpty { return .empty }
        guard !isCancelled() else { return .empty }
        let points = verticesByPosition.keys.sorted().map { Point::Point(coordinates: $0.storage) }
        guard let hull = try? Hull::Hull<Point::Point<3, Double>>.Solid(points, within: epsilon) else { return .empty }
        var polygons = [Polygon]()
        func append(_ corners: [Point::Point<3, Double>], faceNormal: Vector? = nil) {
            let face = Polygon(
                points: corners.map(Vector.init),
                verticesByPosition: verticesByPosition,
                faceNormal: faceNormal,
                material: material
            )
            if let face { polygons.append(face) }
        }
        switch hull.shape {
        case .flat(let outline):
            append(outline.corners)
            if let normal = polygons.first?.plane.normal {
                append(outline.corners.reversed(), faceNormal: -normal)
            }
        case .mesh(let surface):
            for (index, face) in surface.faces.enumerated() {
                if index.isMultiple(of: cancellationCheckInterval), isCancelled() { return .empty }
                append(face.vertices.map { surface.vertices[Int(bitPattern: $0)] })
            }
        }
        return Mesh(
            unchecked: polygons.correctingHullNormals(),
            bounds: nil,
            bsp: nil,
            isConvex: true,
            isWatertight: nil,
            isPlanar: nil,
            submeshes: []
        )
    }
}

private extension Mesh {
    static func convexHull(
        of vertices: some Swift.Sequence<(vertex: Vertex, material: Material?)>,
        fallbackMaterial: Material? = nil,
        _ isCancelled: CancellationHandler
    ) -> Mesh {
        var verticesByPosition = [Vector: [HullVertexMatch]]()
        for (vertex, material) in vertices {
            verticesByPosition[vertex.position, default: []].append(HullVertexMatch(
                faceNormal: vertex.normal,
                material: material,
                vertex: vertex,
                weight: 1
            ))
        }
        return convexHull(of: verticesByPosition, material: fallbackMaterial, isCancelled)
    }

    func withProfileHullShading(
        profile: Path,
        plane: Plane,
        capMaterial: Material?,
        sideMaterials: [PlaneComparison: Material?],
        isCancelled: CancellationHandler
    ) -> Mesh {
        let curvedPositions = Set(profile.points.lazy.filter(\.isCurved).map(\.position))
        var normalsBySide = [PlaneComparison: [Vector: [Vector]]]()
        for (index, face) in polygons.enumerated() {
            if index.isMultiple(of: cancellationCheckInterval), isCancelled() {
                return .empty
            }
            let side = face.compare(with: plane)
            // Faces crossing the profile do not have a ridge to shade separately.
            guard side != .spanning else { return self }
            guard side != .coplanar else { continue }
            let normal = face.plane.normal
            for vertex in face.vertices where curvedPositions.contains(vertex.position) {
                // A coplanar surface contributes once regardless of its triangulation.
                let normals = normalsBySide[side]?[vertex.position] ?? []
                if !normals.contains(where: { $0.isApproximatelyEqual(to: normal) }) {
                    normalsBySide[side, default: [:]][vertex.position, default: []].append(normal)
                }
            }
        }
        let sideNormals = normalsBySide.mapValues { $0.mapValues { $0.reduce(.zero, +) } }
        let hull = mapPolygons { face in
            let side = face.compare(with: plane)
            guard side != .coplanar else {
                return face.flatteningNormals().withMaterial(capMaterial)
            }
            let normals = sideNormals[side] ?? [:]
            return Polygon(
                unchecked: face.vertices.map {
                    $0.withNormal(normals[$0.position] ?? face.plane.normal)
                },
                plane: face.plane,
                isConvex: face.isConvex,
                sanitizeNormals: false,
                material: sideMaterials[side] ?? face.material,
                id: face.id
            )
        }
        return isCancelled() ? .empty : hull
    }
}

private extension Polygon {
    /// Create polygon from points with nearest matches in a vertex collection
    init?(
        points: some Swift.Collection<Vector>,
        verticesByPosition: [Vector: [HullVertexMatch]],
        faceNormal: Vector?,
        material: Polygon.Material?
    ) {
        let faceNormal = faceNormal ?? faceNormalForPoints(Array(points))
        var bestMaterial: (dot: Double, value: Polygon.Material?)?
        let vertices = points.map { p -> Vertex in
            let matches = verticesByPosition[p] ?? []
            guard !matches.isEmpty else {
                return Vertex(p)
            }
            var bestDot = -Double.infinity
            var best = matches[0].vertex
            for match in matches {
                let dot = match.faceNormal.dot(faceNormal)
                if dot > bestMaterial?.dot ?? -.infinity {
                    bestMaterial = (dot, match.material)
                }
                if dot > bestDot {
                    bestDot = dot
                    best = match.vertex
                }
            }
            var normal = Vector.zero
            for match in matches {
                let dot = match.faceNormal.dot(faceNormal)
                if bestDot > 0 ? dot > 0 : dot == bestDot {
                    normal += match.vertex.normal * match.weight
                }
            }
            return normal == .zero ? best : best.withNormal(normal)
        }
        guard !verticesAreDegenerate(vertices) else { return nil }
        self.init(
            unchecked: vertices,
            plane: Plane(points: vertices.map(\.position)) ?? Plane(unchecked: faceNormal, pointOnPlane: vertices[0].position),
            isConvex: nil,
            sanitizeNormals: true,
            material: bestMaterial.map(\.value) ?? material
        )
    }
}

private struct HullVertexMatch {
    let faceNormal: Vector
    let material: Polygon.Material?
    let vertex: Vertex
    let weight: Double
}

private extension Swift.Collection<Polygon> {
    func correctingHullNormals() -> [Polygon] {
        arePlanar ? Array(self) : map { polygon in
            let normal = polygon.plane.normal
            guard polygon.vertices.contains(where: { $0.normal.dot(normal) <= epsilon }) else {
                return polygon
            }
            return Polygon(
                unchecked: polygon.vertices.map {
                    $0.normal.dot(normal) <= epsilon ? $0.withNormal(normal) : $0
                },
                plane: polygon.plane,
                isConvex: polygon.isConvex,
                sanitizeNormals: false,
                material: polygon.material,
                id: polygon.id
            )
        }
    }

    var needsHullNormalReconstruction: Bool {
        contains { polygon in
            polygon.vertices.allSatisfy {
                $0.normal.isApproximatelyEqual(to: polygon.plane.normal)
            }
        }
    }

    func hullVertexMatchesByPositionWithoutReconstruction() -> [Vector: [HullVertexMatch]] {
        var result = [Vector: [HullVertexMatch]]()
        for polygon in self {
            for vertex in polygon.vertices {
                result[vertex.position, default: []].append(HullVertexMatch(
                    faceNormal: polygon.plane.normal,
                    material: polygon.material,
                    vertex: vertex,
                    weight: 1
                ))
            }
        }
        return result
    }

    func hullVertexMatchesByPosition() -> [Vector: [HullVertexMatch]] {
        let polygons = Array(self)
        var edgesToPolygons = [LineSegment: [Int]]()
        for (index, polygon) in polygons.enumerated() {
            for edge in polygon.undirectedEdges.sorted() {
                edgesToPolygons[edge, default: []].append(index)
            }
        }

        var polygonGroups = Array(repeating: -1, count: polygons.count)
        var groupPolygons = [[Int]]()
        for start in polygons.indices where polygonGroups[start] < 0 {
            let group = groupPolygons.count
            var members = [Int]()
            var queue = [start]
            polygonGroups[start] = group
            while let index = queue.popLast() {
                members.append(index)
                for edge in polygons[index].undirectedEdges.sorted() {
                    for neighbor in edgesToPolygons[edge] ?? [] where polygonGroups[neighbor] < 0 {
                        guard polygons[index].material == polygons[neighbor].material,
                              polygons[index].plane.isApproximatelyEqual(to: polygons[neighbor].plane)
                        else {
                            continue
                        }
                        polygonGroups[neighbor] = group
                        queue.append(neighbor)
                    }
                }
            }
            groupPolygons.append(members)
        }

        var result = [Vector: [HullVertexMatch]]()
        for group in groupPolygons {
            let faceNormal = polygons[group[0]].plane.normal
            let weight = Swift.max(group.reduce(0) { $0 + polygons[$1].area }, 1)
            var verticesByPosition = [Vector: [Vertex]]()
            for index in group {
                for vertex in polygons[index].vertices {
                    verticesByPosition[vertex.position, default: []].append(vertex)
                }
            }
            for position in verticesByPosition.keys.sorted() {
                let vertices = verticesByPosition[position]!
                let first = vertices[0]
                let normal = vertices.reduce(Vector.zero) { $0 + $1.normal }
                let vertex = normal == .zero ? first : first.withNormal(normal)
                result[position, default: []].append(HullVertexMatch(
                    faceNormal: faceNormal,
                    material: polygons[group[0]].material,
                    vertex: vertex,
                    weight: weight
                ))
            }
        }
        return result
    }
}
