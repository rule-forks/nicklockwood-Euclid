//
//  Mesh+OFF.swift
//  Euclid
//
//  Created by Nick Lockwood on 16/09/2025.
//  Copyright © 2025 Nick Lockwood. All rights reserved.
//

import Foundation
internal import Geomview_OFF

// MARK: Export

/// Configuration options for text OFF export.
public struct OFFTextOptions: Sendable {
    /// Include per-vertex normals using the N header prefix.
    public var vertexNormals: Bool
    /// Include per-vertex RGBA using the C header prefix.
    public var vertexColors: Bool
    /// Include two-dimensional texture coordinates using the ST header prefix.
    /// Texture images are not included.
    public var textureCoordinates: Bool
    /// Maps polygon materials to face colors.
    public var colorLookup: @Sendable (Mesh.Material?) -> Color?

    public init(
        vertexNormals: Bool = false,
        vertexColors: Bool = false,
        textureCoordinates: Bool = false,
        colorLookup: (@Sendable (Mesh.Material?) -> Color?)? = nil
    ) {
        self.vertexNormals = vertexNormals
        self.vertexColors = vertexColors
        self.textureCoordinates = textureCoordinates
        self.colorLookup = colorLookup ?? defaultColorMapping
    }
}

public extension Mesh {
    /// Returns OFF text with face colors. Vertex colors are omitted; use `coffString()` to preserve them.
    /// - Parameter colorLookup: Maps materials to face colors. Use `nil` for default color mapping.
    func offString(colorLookup: (@Sendable (Material?) -> Color?)? = nil) -> String {
        // This overload cannot cancel, so the throwing implementation cannot fail.
        try! offString(colorLookup: colorLookup, isCancelled: { false })
    }

    /// Returns OFF text with optional face-color mapping and cancellation. Vertex colors are omitted.
    ///
    /// Face colors are taken from polygon materials. RGB values use Euclid's sRGB convention,
    /// without gamma conversion. OFF does not declare a color space. Colors include alpha and
    /// are clamped to 0 ... 1. Normals, texture coordinates and texture images are not exported.
    /// - Parameters:
    ///   - colorLookup: Maps materials to face colors. Use `nil` for default color mapping.
    ///   - isCancelled: A closure that returns `true` to cancel export.
    /// - Throws: `CancellationError` if export is cancelled.
    func offString(
        colorLookup: (@Sendable (Material?) -> Color?)? = nil,
        isCancelled: CancellationHandler
    ) throws -> String {
        try offString(options: .init(colorLookup: colorLookup), isCancelled: isCancelled)
    }

    /// Returns COFF text with vertex RGBA and optional material-to-face-color mapping.
    /// - Parameter colorLookup: Maps materials to face colors. Use `nil` for default color mapping.
    func coffString(colorLookup: (@Sendable (Material?) -> Color?)? = nil) -> String {
        // This overload cannot cancel, so the throwing implementation cannot fail.
        try! coffString(colorLookup: colorLookup, isCancelled: { false })
    }

    /// Returns COFF text with vertex RGBA, throwing `CancellationError` when cancelled.
    /// Colors use the same convention and clamping as `offString()`.
    func coffString(
        colorLookup: (@Sendable (Material?) -> Color?)? = nil,
        isCancelled: CancellationHandler
    ) throws -> String {
        try offString(options: .init(vertexColors: true, colorLookup: colorLookup), isCancelled: isCancelled)
    }

    /// Returns OFF text with explicitly selected vertex attributes.
    /// The header reflects the selected attributes, for example NOFF or STCNOFF.
    func offString(options: OFFTextOptions) -> String {
        try! offString(options: options, isCancelled: { false })
    }

    /// Returns OFF text with explicitly selected vertex attributes and cancellation.
    /// Colors follow the same convention as `offString()`. Texture images are not exported.
    /// - Throws: `CancellationError` if export is cancelled.
    func offString(options: OFFTextOptions, isCancelled: CancellationHandler) throws -> String {
        var cancellationCountdown = cancellationCheckInterval
        try checkCancellation(isCancelled)
        let colorLookup = options.colorLookup
        let polygons = polygons.tessellate(isCancelled: isCancelled)
        var vertices = [Vertex](), indicesByVertex = [Vertex: Int]()
        var colors = [Color?]()
        let indices = try polygons.map { polygon -> [Int] in
            try checkCancellation(isCancelled, countdown: &cancellationCountdown)
            colors.append(colorLookup(polygon.material))
            return try polygon.vertices.map { vertex -> Int in
                try checkCancellation(isCancelled, countdown: &cancellationCountdown)
                // Retain seams only for the attributes included in the file.
                let vertex = Vertex(
                    unchecked: vertex.position,
                    options.vertexNormals ? vertex.normal : nil,
                    options.textureCoordinates ? Vector(vertex.texcoord.x, vertex.texcoord.y) : nil,
                    options.vertexColors ? vertex.color : nil
                )
                if let index = indicesByVertex[vertex] {
                    return index
                }
                let index = indicesByVertex.count
                indicesByVertex[vertex] = index
                vertices.append(vertex)
                return index
            }
        }
        let hasFaceColors = colors.contains { $0 != nil }
        var prefixes = Set<Geomview.OFF.Prefix>()
        if options.textureCoordinates { prefixes.insert(.texture) }
        if options.vertexColors { prefixes.insert(.color) }
        if options.vertexNormals { prefixes.insert(.normal) }
        let corners = try vertices.map { vertex in
            try checkCancellation(isCancelled, countdown: &cancellationCountdown)
            let p = vertex.position
            let n = vertex.normal
            let uv = vertex.texcoord
            let rgba = vertex.color.components.map { $0.clamped(to: 0...1) }
            return Geomview.OFF.Vertex(
                [p.x, p.y, p.z],
                normal: options.vertexNormals ? Vector::Vector(x: n.x, y: n.y, z: n.z) : nil,
                color: options.vertexColors
                    ? Geomview.OFF.Vertex.Color(red: rgba[0], green: rgba[1], blue: rgba[2], alpha: rgba[3]) : nil,
                texture: options.textureCoordinates
                    ? Point::Point(x: uv.x.isFinite ? uv.x : 0, y: uv.y.isFinite ? uv.y : 0) : nil
            )
        }
        let faces = try zip(indices, colors).map { indices, color in
            try checkCancellation(isCancelled, countdown: &cancellationCountdown)
            // Explicit white prevents uncolored faces becoming Geomview's gray fallback
            // when other faces in the same mesh have colors.
            let rgba = hasFaceColors ? (color ?? .white).components.map { $0.clamped(to: 0...1) } : nil
            return Geomview.OFF.Face(
                indices.map { Index(_unchecked: Ordinal(UInt($0))) },
                color: rgba.map { .reals(red: $0[0], green: $0[1], blue: $0[2], alpha: $0[3]) }
            )
        }
        let text = try readingModel {
            try Geomview.OFF(header: Geomview.OFF.Header(prefixes), vertices: corners, faces: faces)
                .serialize(isCancelled: isCancelled, number: \.compactString)
        }
        try checkCancellation(isCancelled)
        return String(formatBytes: text.dropLast())
    }
}

// MARK: Import

public extension Mesh {
    /// Create a mesh from an Object File Format string.
    /// - Parameters:
    ///   - offString: OFF string data, including C, N and ST header variants for vertex colors,
    ///     normals and two-dimensional texture coordinates. Face RGB(A) accepts integers in 0 ... 255
    ///     or floating-point values in 0 ... 1; COFF vertices use floating-point RGBA in 0 ... 1.
    ///     RGB values are treated as sRGB without gamma conversion. Palette indices are ignored.
    ///   - options: The import options.
    ///   - materialLookup: Maps face colors to materials. If omitted, face colors become materials.
    init?(
        offString: String,
        options: ImportOptions = .init(),
        materialLookup: (@Sendable (Color?) -> Material?)? = nil
    ) {
        try? self.init(offString: offString, options: options, materialLookup: materialLookup, isCancelled: { false })
    }

    /// Creates a mesh from OFF text, throwing `CancellationError` if the callback returns `true`.
    init?(
        offString: String,
        options: ImportOptions = .init(),
        materialLookup: (@Sendable (Color?) -> Material?)? = nil,
        isCancelled: CancellationHandler
    ) throws {
        var cancellationCountdown = cancellationCheckInterval
        try checkCancellation(isCancelled)
        guard
            let document = try readModel({
                try Geomview.OFF.parse(offString.formatBytes(), isCancelled: isCancelled)
            }), document.header.dimension == nil, document.header.encoding == .ascii,
            !document.header.prefixes.contains(.homogeneous)
        else { return nil }
        var vertices = [Vertex]()
        vertices.reserveCapacity(document.vertices.count)
        for vertex in document.vertices {
            try checkCancellation(isCancelled, countdown: &cancellationCountdown)
            let rgba = vertex.color.map { [$0.red, $0.green, $0.blue, $0.alpha] }
            guard rgba?.allSatisfy((0...1).contains) ?? true else { return nil }
            vertices.append(
                Vertex(
                    Vector(vertex.position),
                    vertex.normal.map { Vector($0.x, $0.y, $0.z) },
                    vertex.texture.map { Vector($0.x, $0.y) },
                    rgba.flatMap { Color($0) }
                )
            )
        }
        let materialLookup = materialLookup ?? { $0 }
        var faces = [Polygon]()
        for face in document.faces {
            try checkCancellation(isCancelled, countdown: &cancellationCountdown)
            let color: Color?
            switch face.color {
            case nil, .index: color = nil

            case .integers(let red, let green, let blue, let alpha):
                color = Color([red, green, blue, alpha ?? 255].map { Double($0) / 255 })

            case .reals(let red, let green, let blue, let alpha):
                let rgba = [red, green, blue, alpha ?? 1]
                guard rgba.allSatisfy((0...1).contains) else { return nil }
                color = Color(rgba)
            }
            faces += [Polygon](
                face.vertices.map { vertices[Int(bitPattern: $0)] },
                material: materialLookup(color),
                isCancelled: isCancelled
            )
        }
        var mesh = Mesh(faces)
        if options.repairWinding ?? true {
            mesh = mesh.withConsistentWinding(isCancelled: isCancelled)
        }
        try checkCancellation(isCancelled)
        self = mesh
    }
}
