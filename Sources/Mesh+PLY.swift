//
//  Mesh+PLY.swift
//  Euclid
//
//  Created by Nick Lockwood on 09/11/2026.
//  Copyright © 2026 Nick Lockwood. All rights reserved.
//

import Foundation
internal import Stanford_PLY

// MARK: Export

public extension Mesh {
    /// Returns an ASCII PLY 1.0 representation of the mesh.
    /// - Parameter colorLookup: Maps materials to face colors. Use `nil` for default color mapping.
    func plyString(colorLookup: (@Sendable (Material?) -> Color?)? = nil) -> String {
        // This overload cannot cancel, so the throwing implementation cannot fail.
        try! plyString(colorLookup: colorLookup, isCancelled: { false })
    }

    /// Returns an ASCII PLY 1.0 representation of the mesh.
    ///
    /// Faces are triangulated. Positions, normals and UV coordinates are preserved.
    /// Vertex RGB is multiplied by the material tint in linear light, then encoded as
    /// rounded sRGB bytes. Alpha is multiplied without gamma conversion and stored as a byte.
    /// Texture images and other material properties are not embedded.
    /// - Parameters:
    ///   - colorLookup: Maps materials to tint colors. Use `nil` for default color mapping.
    ///   - isCancelled: A closure that returns `true` to cancel export.
    /// - Throws: `CancellationError` if export is cancelled.
    func plyString(
        colorLookup: (@Sendable (Material?) -> Color?)? = nil,
        isCancelled: CancellationHandler
    ) throws -> String {
        var cancellationCountdown = cancellationCheckInterval
        if isCancelled() { throw CancellationError() }
        let colorLookup = colorLookup ?? defaultColorMapping
        let triangles = triangulate(isCancelled: isCancelled).polygons
        try checkCancellation(isCancelled)
        func byte(_ value: Double) -> UInt8 {
            UInt8((value.clamped(to: 0...1) * 255).rounded())
        }
        func names(_ words: [String]) -> [Stanford.PLY.Name] { words.compactMap(Stanford.PLY.Name.init) }
        let count = triangles.count * 3
        var numbers = [[Double]](repeating: [], count: 8)
        var bytes = [[UInt8]](repeating: [], count: 4)
        for index in numbers.indices { numbers[index].reserveCapacity(count) }
        for index in bytes.indices { bytes[index].reserveCapacity(count) }
        for triangle in triangles {
            try checkCancellation(isCancelled, countdown: &cancellationCountdown)
            let tint = (colorLookup(triangle.material) ?? .white).toLinear()
            for vertex in triangle.vertices {
                let color = (vertex.color.toLinear() * tint).toSRGB()
                let p = vertex.position, n = vertex.normal, uv = vertex.texcoord
                numbers[0].append(p.x)
                numbers[1].append(p.y)
                numbers[2].append(p.z)
                numbers[3].append(n.x)
                numbers[4].append(n.y)
                numbers[5].append(n.z)
                numbers[6].append(uv.x)
                numbers[7].append(uv.y)
                bytes[0].append(byte(color.red))
                bytes[1].append(byte(color.green))
                bytes[2].append(byte(color.blue))
                bytes[3].append(byte(color.alpha))
            }
        }
        let text = try readingModel {
            let vertex = try Stanford.PLY.Element(
                .vertex,
                count: Cardinal(UInt(count)),
                properties: zip(names(["x", "y", "z", "nx", "ny", "nz", "s", "t"]), numbers).map {
                    Stanford.PLY.Property($0, .scalar(.double($1)))
                }
                    + zip(names(["red", "green", "blue", "alpha"]), bytes).map {
                        Stanford.PLY.Property($0, .scalar(.uchar($1)))
                    }
            )
            let corners = try Stanford.PLY.Lists(
                lengths: .uchar(Array(repeating: 3, count: triangles.count)),
                values: .int(Array(0..<Int32(count)))
            )
            let face = try Stanford.PLY.Element(
                .face,
                count: Cardinal(UInt(triangles.count)),
                properties: [Stanford.PLY.Property(.vertexIndices, .list(corners))]
            )
            return try Stanford.PLY(
                encoding: .ascii,
                comments: [Stanford.PLY.Line("RGB values are sRGB; alpha is linear")].compactMap { $0 },
                elements: [vertex, face]
            ).serialize(isCancelled: isCancelled, double: \.compactString)
        }
        try checkCancellation(isCancelled)
        return String(formatBytes: text[...])
    }
}

// MARK: Import

public extension Mesh {
    /// Creates a mesh from an ASCII PLY string.
    ///
    /// Preserves vertex positions, normals, UV coordinates and sRGB vertex colors.
    /// Byte RGB and alpha components are normalized to 0...1. Floating-point components
    /// are used directly. Common `diffuse_red`, `diffuse_green`, `diffuse_blue` and
    /// `diffuse_alpha` properties are also supported. Unknown elements and properties are skipped.
    /// - Parameters:
    ///   - plyString: ASCII PLY 1.0 data. Binary PLY is not supported by this initializer.
    ///   - options: The import options. Winding is preserved unless repair is explicitly enabled.
    init?(plyString: String, options: ImportOptions = .init()) {
        try? self.init(plyString: plyString, options: options, isCancelled: { false })
    }

    /// Creates a mesh from PLY text, throwing `CancellationError` if the callback returns `true`.
    init?(
        plyString: String,
        options: ImportOptions = .init(),
        isCancelled: CancellationHandler
    ) throws {
        try checkCancellation(isCancelled)
        let document = try readModel {
            try Stanford.PLY.parse(plyString.formatBytes(), isCancelled: isCancelled)
        }
        guard var mesh = try document?.mesh(isCancelled: isCancelled) else { return nil }
        if options.repairWinding == true { mesh = mesh.withConsistentWinding(isCancelled: isCancelled) }
        try checkCancellation(isCancelled)
        self = mesh
    }
}

extension Stanford.PLY {
    fileprivate func mesh(isCancelled: CancellationHandler) throws -> Mesh? {
        var cancellationCountdown = cancellationCheckInterval
        guard encoding == .ascii else { return nil }
        var vertices = [Vertex]()
        for element in elements where element.name == .vertex {
            guard let read = try element.vertices(isCancelled: isCancelled) else { return nil }
            vertices += read
        }
        var polygons = [Polygon]()
        for element in elements where element.name == .face {
            for property in element.properties where [.vertexIndices, .vertexIndex].contains(property.name) {
                guard case .list(let lists) = property.column else { continue }
                guard let corners = lists.values.ordinals else { return nil }
                for range in lists.ranges where !range.isEmpty {
                    try checkCancellation(isCancelled, countdown: &cancellationCountdown)
                    let indices = corners[range].map { Int(bitPattern: $0) }
                    guard indices.allSatisfy(vertices.indices.contains) else { return nil }
                    polygons += [Polygon](indices.map { vertices[$0] }, material: nil, isCancelled: isCancelled)
                }
            }
        }
        return polygons.isEmpty ? nil : Mesh(polygons)
    }
}

extension Stanford.PLY.Element {
    fileprivate func numbers(_ name: String, isColor: Bool = false) -> [Double]? {
        for name in isColor ? [name, "diffuse_" + name] : [name] {
            guard let values = properties.last(where: { $0.name.text == name && $0.column.values != nil })?.column.values
            else { continue }
            let numbers: [Double] = values.converted()
            return isColor && values.scalar == .uchar ? numbers.map { $0 / 255 } : numbers
        }
        return nil
    }

    fileprivate func vertices(isCancelled: CancellationHandler) throws -> [Vertex]? {
        var cancellationCountdown = cancellationCheckInterval
        let count = Int(bitPattern: count)
        guard count > 0 else { return [] }
        guard let x = numbers("x"), let y = numbers("y"), let z = numbers("z") else { return nil }
        let normal = ["nx", "ny", "nz"].map { numbers($0) }
        let texcoord = [numbers("s") ?? numbers("u"), numbers("t") ?? numbers("v")]
        let color = ["red", "green", "blue", "alpha"].map { numbers($0, isColor: true) }
        guard ([x, y, z] + (normal + texcoord + color).compactMap { $0 }).allSatisfy({ $0.allSatisfy(\.isFinite) })
        else { return nil }
        var vertices = [Vertex]()
        vertices.reserveCapacity(count)
        for i in 0..<count {
            try checkCancellation(isCancelled, countdown: &cancellationCountdown)
            vertices.append(
                Vertex(
                    Vector(x[i], y[i], z[i]),
                    normal: Vector(normal[0]?[i] ?? 0, normal[1]?[i] ?? 0, normal[2]?[i] ?? 0),
                    texcoord: Vector(texcoord[0]?[i] ?? 0, texcoord[1]?[i] ?? 0),
                    color: Color(
                        red: color[0]?[i] ?? 1,
                        green: color[1]?[i] ?? 1,
                        blue: color[2]?[i] ?? 1,
                        alpha: color[3]?[i] ?? 1
                    )
                )
            )
        }
        return vertices
    }
}

extension Stanford.PLY.Property.Column {
    fileprivate var values: Stanford.PLY.Values? {
        if case .scalar(let values) = self { values } else { nil }
    }
}
