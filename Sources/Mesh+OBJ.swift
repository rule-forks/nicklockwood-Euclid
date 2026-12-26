//
//  Mesh+OBJ.swift
//  Euclid
//
//  Created by Nick Lockwood on 21/08/2023.
//  Copyright © 2023 Nick Lockwood. All rights reserved.
//

import Foundation
internal import Wavefront_OBJ

// MARK: Export

public extension Mesh {
    /// Return Wavefront OBJ string data for the mesh.
    func objString() -> String {
        // This overload cannot cancel, so the throwing implementation cannot fail.
        try! objString(isCancelled: { false })
    }

    /// Returns OBJ text, throwing `CancellationError` when cancelled.
    func objString(isCancelled: CancellationHandler) throws -> String {
        var cancellationCountdown = cancellationCheckInterval
        try checkCancellation(isCancelled)
        var vertices = [Vertex](), indicesByVertex = [Vertex: Int]()
        var texcoords = [Vector](), indicesByTexcoord = [Vector: Int]()
        var normals = [Vector](), indicesByNormal = [Vector: Int]()
        let hasTexcoords = hasTexcoords, hasVertexNormals = hasVertexNormals
        let hasVertexColors = hasVertexColors

        let indices = try polygons.tessellate(isCancelled: isCancelled).map { polygon -> [OBJVertex] in
            try checkCancellation(isCancelled, countdown: &cancellationCountdown)
            return try polygon.vertices.map { vertex -> OBJVertex in
                try checkCancellation(isCancelled, countdown: &cancellationCountdown)
                let texcoordIndex = hasTexcoords ? indicesByTexcoord[vertex.texcoord] ?? {
                    let index = indicesByTexcoord.count + 1
                    indicesByTexcoord[vertex.texcoord] = index
                    texcoords.append(vertex.texcoord)
                    return index
                }() : 0
                let normalIndex = hasVertexNormals ? indicesByNormal[vertex.normal] ?? {
                    let index = indicesByNormal.count + 1
                    indicesByNormal[vertex.normal] = index
                    normals.append(vertex.normal)
                    return index
                }() : 0
                let vertex = Vertex(vertex.position, color: vertex.color)
                let vertexIndex = indicesByVertex[vertex] ?? {
                    let index = indicesByVertex.count + 1
                    indicesByVertex[vertex] = index
                    vertices.append(vertex)
                    return index
                }()
                return (vertexIndex, texcoordIndex, normalIndex)
            }
        }

        func lines(_ statements: [Wavefront.OBJ.Statement]) throws -> String {
            var text = ""
            for statement in statements {
                try checkCancellation(isCancelled, countdown: &cancellationCountdown)
                if !text.isEmpty { text += "\n" }
                text += statement.line(number: \.compactString)
            }
            return text
        }
        func index<Element>(_ number: Int) -> Index<Element> {
            Index(_unchecked: Ordinal(UInt(number - 1)))
        }
        let faces = try indices.map { corners in
            try checkCancellation(isCancelled, countdown: &cancellationCountdown)
            let corners = corners.map { corner in
                Wavefront.OBJ.Corner(
                    vertex: index(corner.vertex),
                    texture: hasTexcoords ? index(corner.texcoord) : nil,
                    normal: hasVertexNormals ? index(corner.normal) : nil
                )
            }
            return try Wavefront.OBJ.Statement.face(Wavefront.OBJ.Face(Polygon::Polygon(vertices: corners)))
        }
        let sections = try [
            lines(
                vertices.map { vertex in
                    let p = vertex.position
                    let color = vertex.color
                    return .vertex(
                        Wavefront.OBJ.Vertex(
                            x: p.x,
                            y: p.y,
                            z: p.z,
                            weight: nil,
                            color: hasVertexColors
                                ? Wavefront.OBJ.Vertex.Color(red: color.red, green: color.green, blue: color.blue) : nil
                        )
                    )
                }
            ),
            hasTexcoords
                ? lines(
                    texcoords.map {
                        .texture(Wavefront.OBJ.Texture(u: $0.x, v: $0.y, w: $0.z))
                    }
                ) : nil,
            hasVertexNormals
                ? lines(
                    normals.map {
                        .normal(Wavefront.OBJ.Normal(i: $0.x, j: $0.y, k: $0.z))
                    }
                ) : nil,
            lines(faces),
        ]
        try checkCancellation(isCancelled)
        return sections.compactMap { $0 }.joined(separator: "\n\n")
    }
}

private typealias OBJVertex = (
    vertex: Int,
    texcoord: Int,
    normal: Int
)

// MARK: Import

public extension Mesh {
    /// Create a mesh from a Wavefront OBJ string.
    /// - Parameters:
    ///   - objString: OBJ string data.
    ///   - options: The import options.
    init?(objString: String, options: ImportOptions = .init()) {
        try? self.init(objString: objString, options: options, isCancelled: { false })
    }

    /// Creates a mesh from OBJ text, throwing `CancellationError` if the callback returns `true`.
    init?(objString: String, options: ImportOptions = .init(), isCancelled: CancellationHandler) throws {
        var cancellationCountdown = cancellationCheckInterval
        try checkCancellation(isCancelled)
        var text = String(formatBytes: objString.formatBytes(lowercasingKeywords: true)[...])
        func read(_ text: String) throws -> (file: Wavefront.OBJ.File, faulty: Set<Int>)? {
            var faulty = Set<Int>()
            let file = try readModel {
                try Wavefront.OBJ.File(
                    parsing: text,
                    isCancelled: isCancelled,
                    skipping: { error in
                        switch error.reason {
                        case .number, .argumentCount, .cancelled, .unwritable: return false
                        case .cornerCount, .smoothing, .name: return true

                        case .corner, .index, .mixedCorners:
                            faulty.insert(error.line)
                            return true
                        }
                    }
                )
            }
            return file.map { ($0, faulty) }
        }
        guard var (file, faulty) = try read(text) else { return nil }
        while let reduced = text.reducingFaces(at: faulty) {
            text = reduced
            guard let next = try read(text) else { return nil }
            (file, faulty) = next
        }
        var vertices = [Vertex]()
        var normals = [Vector]()
        var texcoords = [Vector]()
        var faces = [Polygon::Polygon<Wavefront.OBJ.Corner>]()
        for statement in file.statements {
            try checkCancellation(isCancelled, countdown: &cancellationCountdown)
            switch statement {
            case let .vertex(vertex):
                let color = vertex.color.map { color in
                    vertex.weight.map { Color(red: $0, green: color.red, blue: color.green, alpha: color.blue) } ?? Color(red: color.red, green: color.green, blue: color.blue)
                }
                vertices.append(Vertex(Vector(vertex.x, vertex.y, vertex.z), color: color))

            case .texture(let texture): texcoords.append(Vector(texture.u, texture.v, texture.w))
            case .normal(let normal): normals.append(Vector(normal.i, normal.j, normal.k))
            case .face(let face): faces.append(face.corners)
            default: break
            }
        }
        let polygons = try faces.flatMap { face in
            try checkCancellation(isCancelled, countdown: &cancellationCountdown)
            let corners = face.vertices.map { corner in
                var vertex = vertices[Int(bitPattern: corner.vertex)]
                if let texture = corner.texture { vertex.texcoord = texcoords[Int(bitPattern: texture)] }
                if let normal = corner.normal { vertex.normal = normals[Int(bitPattern: normal)] }
                return vertex
            }
            return [Polygon](corners, material: nil, isCancelled: isCancelled)
        }
        var mesh = Mesh(polygons)
        if options.repairWinding ?? false {
            mesh = mesh.withConsistentWinding(isCancelled: isCancelled)
        }
        try checkCancellation(isCancelled)
        self = mesh
    }
}

extension String {
    fileprivate func reducingFaces(at numbers: Set<Int>) -> String? {
        guard !numbers.isEmpty else { return nil }
        var isReduced = false
        let lines = split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated().map { offset, line -> String in
            let words = line.split(whereSeparator: \.isWhitespace)
            guard numbers.contains(offset + 1), words.first == "f", words.contains(where: { $0.contains("/") }) else {
                return String(line)
            }
            isReduced = true
            let corners = words.dropFirst().map { $0.split(separator: "/", omittingEmptySubsequences: false) }
            let hasTexture = corners.contains { $0.count > 1 && !$0[1].isEmpty }
            let hasNormals = corners.allSatisfy { $0.count == 3 && !$0[2].isEmpty }
            return (["f"] + corners.map { hasTexture && hasNormals ? "\($0[0])//\($0[2])" : String($0[0]) }).joined(separator: " ")
        }
        return isReduced ? lines.joined(separator: "\n") : nil
    }
}
