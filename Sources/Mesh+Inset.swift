//
//  Mesh+Inset.swift
//  Euclid
//
//  Created by Nick Lockwood on 26/07/2026.
//  Copyright © 2026 Nick Lockwood. All rights reserved.
//

internal import Mesh
internal import Point
internal import Polygon

public extension Mesh {
    /// Applies a uniform inset to the faces of the mesh.
    /// - Parameters:
    ///   - distance: The distance by which to inset the polygon faces.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A copy of the mesh, inset by the specified distance.
    /// - Note: Passing a negative `distance` will expand the mesh instead of shrinking it.
    func inset(by distance: Double, isCancelled: CancellationHandler = { false }) -> Mesh {
        guard !isCancelled() else { return .empty }
        if distance > 0, isPlanar, let plane = polygons.first?.plane, materials.count <= 1 {
            // If mesh is planar, inset edges only rather than making it vanish
            let facingPolygons = polygons.filter {
                $0.plane.normal.dot(plane.normal) > 0
            }
            let outlinePaths = facingPolygons.outlinePaths
            guard !outlinePaths.isEmpty else {
                return .empty
            }
            let hasOpposingFaces = polygons.contains {
                $0.plane.normal.dot(plane.normal) < 0
            }
            let path = Path(unchecked: .subpaths(outlinePaths), plane: plane)
                .inset(by: distance, isCancelled: isCancelled)
            let faces: Faces = hasOpposingFaces ? .frontAndBack : .front
            return Mesh.fill(
                path,
                faces: faces,
                material: materials.first ?? nil,
                isCancelled: isCancelled
            )
        }
        if let moved = offsetSurface(by: distance, isCancelled: isCancelled) { return moved }
        guard !isCancelled() else { return .empty }
        var hasFoldedFaces = false
        var mesh = Mesh(polygons.insetFaces(
            by: distance,
            hasFoldedFaces: &hasFoldedFaces,
            isCancelled: isCancelled
        ))
        let signedVolume = signedVolume
        guard !isCancelled(), distance > 0, signedVolume > epsilon else {
            return mesh
        }
        // A positive inset of a solid should shrink toward zero volume, not flip it.
        guard signedVolume * mesh.signedVolume > 0 else {
            return .empty
        }
        var holeEdges = mesh.polygons.holeEdges(isCancelled: isCancelled)
        if !isCancelled(), !holeEdges.isEmpty {
            mesh = mesh.makeWatertight(isCancelled: isCancelled)
            holeEdges = mesh.polygons.holeEdges(isCancelled: isCancelled)
            var precision = epsilon * 10
            while !isCancelled(),
                  !holeEdges.isEmpty,
                  precision <= distance * 0.25
            {
                let holePoints = holeEdges.endPoints
                let polygons = mesh.polygons.mergingVertices(
                    holePoints,
                    withPrecision: precision,
                    isCancelled: isCancelled
                )
                let merged = Mesh(polygons).makeWatertight(isCancelled: isCancelled)
                let mergedHoleEdges = merged.polygons.holeEdges(isCancelled: isCancelled)
                guard mergedHoleEdges.count < holeEdges.count else {
                    precision *= 10
                    continue
                }
                mesh = Mesh(merged.polygons.mergingSmoothVertexNormals())
                holeEdges = mergedHoleEdges
                precision *= 10
            }
        }
        return signedVolume * mesh.signedVolume > 0 ? mesh : .empty
    }
}

private extension Mesh {
    func offsetSurface(by distance: Double, isCancelled: CancellationHandler) -> Mesh? {
        let faces = polygons.map { polygon in
            let corners = polygon.vertices.map { Point::Point(x: $0.position.x, y: $0.position.y, z: $0.position.z) }
            return Polygon::Polygon(corners[0], corners[1], corners[2], remaining: Array(corners.dropFirst(3)))
        }
        let surface = Mesh::Mesh(faces).welded
        let moved: Mesh::Mesh<Point::Point<3, Double>>
        do throws(Mesh::Mesh<Point::Point<3, Double>>.Error) {
            moved = try surface.offset(by: -distance, isCancelled: isCancelled)
        } catch .crossesItself {
            return SolidSurface(polygons, isCancelled: isCancelled).inset(by: distance, isCancelled: isCancelled)
        } catch {
            return nil
        }
        guard moved.faces.count == polygons.count else {
            return SolidSurface(polygons, isCancelled: isCancelled).inset(by: distance, isCancelled: isCancelled)
        }
        var result = [Polygon]()
        for ((polygon, before), after) in zip(zip(polygons, surface.faces), moved.faces) {
            let corners = Dictionary(zip(before.vertices, polygon.vertices)) { first, _ in first }
            let vertices = zip(polygon.vertices, zip(before.vertices, after.vertices)).map { vertex, indices in
                let point = moved.vertices[Int(bitPattern: indices.1)]
                let vertex = indices.0 == indices.1 ? vertex : corners[indices.1] ?? vertex
                return vertex.withPosition(Vector(point.x, point.y, point.z))
            }
            guard let polygon = Polygon(vertices, material: polygon.material) else { return nil }
            result.append(polygon)
        }
        return Mesh(result)
    }
}
