//
//  Mesh+STL.swift
//  Euclid
//
//  Created by Nick Lockwood on 14/04/2023.
//  Copyright © 2023 Nick Lockwood. All rights reserved.
//

internal import Byte
import Foundation
internal import Point
internal import Vector
internal import _D_Systems_STL

private typealias STL = `3DSystems`.STL

// MARK: Export

/// Configuration options for text/ASCII STL export.
public struct STLTextOptions: Sendable {
    /// The name to be embedded in the file.
    public var name: String
    /// A whitespace string to use as the indent value.
    public var indent: String
    /// Should normal values be zeroed out?
    public var zeroNormals: Bool

    public init(
        name: String = "",
        indent: String = "\t",
        zeroNormals: Bool = false
    ) {
        self.name = name
        self.indent = indent
        self.zeroNormals = zeroNormals
    }
}

/// Configuration options for binary STL export.
public struct STLBinaryOptions: Sendable {
    /// Data to use for file header.
    /// - Note: Data will be padded to 80 bytes. If more than 80 bytes are provided, data will be truncated.
    public var header: Data
    /// Should normal values be zeroed out?
    public var zeroNormals: Bool
    /// A closure that maps each polygon's material to an STL facet color.
    public var colorLookup: Mesh.STLColorProvider

    public init(
        header: Data = .init(),
        zeroNormals: Bool = false,
        colorLookup: Mesh.STLColorProvider? = nil
    ) {
        self.header = header
        self.zeroNormals = zeroNormals
        self.colorLookup = colorLookup ?? defaultColorMapping
    }
}

/// Configuration for exported STL file.
public enum STLFormat: Sendable {
    /// Export in ASCII format.
    case text(STLTextOptions)
    /// Export in binary format.
    case binary(STLBinaryOptions)
}

public extension Mesh {
    /// Return ASCII STL string data for the mesh.
    func stlString(name: String = "") -> String {
        stlString(options: .init(name: name))
    }

    /// Return ASCII STL string data for the mesh.
    func stlString(options: STLTextOptions) -> String {
        try! stlString(options: options, isCancelled: { false })
    }

    /// Returns ASCII STL data, throwing `CancellationError` when cancelled.
    func stlString(name: String = "", isCancelled: CancellationHandler) throws -> String {
        try stlString(options: .init(name: name), isCancelled: isCancelled)
    }

    /// Returns ASCII STL data, throwing `CancellationError` when cancelled.
    func stlString(options: STLTextOptions, isCancelled: CancellationHandler) throws -> String {
        var cancellationCountdown = cancellationCheckInterval
        try checkCancellation(isCancelled)
        let triangles = triangulate(isCancelled: isCancelled).polygons
        let facets = try triangles.map { polygon in
            try checkCancellation(isCancelled, countdown: &cancellationCountdown)
            return polygon.facet(zeroNormal: options.zeroNormals, attribute: 0)
        }
        let empty = "solid\n"
        let end = "endsolid\n"
        let layout = STL.Layout(facet: "", loop: options.indent, vertex: options.indent + options.indent)
        let text = try readingModel {
            try STL(facets: facets).text(layout: layout, isCancelled: isCancelled, number: \.compactString)
        }
        let body = String(formatBytes: text.dropFirst(empty.utf8.count).dropLast(end.utf8.count))
        try checkCancellation(isCancelled)
        return "solid \(options.name)\n\(body)endsolid \(options.name)"
    }

    /// A closure that maps a Euclid material to an STL facet color.
    /// - Parameter m: A Euclid material to convert, or `nil` for the default material.
    /// - Returns: A Euclid `Color` value.
    typealias STLColorProvider = @Sendable (_ m: Material?) -> Color?

    /// Return binary STL data for the mesh.
    /// - Parameter colorLookup: A closure to map Euclid materials to STL facet colors. Use `nil` for default mapping.
    /// - Returns: A Euclid `Color` value.
    func stlData(colorLookup: STLColorProvider? = nil) -> Data {
        stlData(options: .init(colorLookup: colorLookup))
    }

    /// Return binary STL data for the mesh.
    /// - Parameter options: The output ooptions for the STL file
    /// - Returns: The encoded STL data.
    /// - Note: Facet RGB components are clamped to 0...1 and quantized to 5 bits using the VisCAM/SolidView
    ///   convention, without gamma conversion. STL color extensions do not declare a color space.
    ///   Use `colorLookup` to convert components when the destination requires another convention.
    func stlData(options: STLBinaryOptions) -> Data {
        try! stlData(options: options, isCancelled: { false })
    }

    /// Returns binary STL data, throwing `CancellationError` when cancelled.
    func stlData(colorLookup: STLColorProvider? = nil, isCancelled: CancellationHandler) throws -> Data {
        try stlData(options: .init(colorLookup: colorLookup), isCancelled: isCancelled)
    }

    /// Returns binary STL data, throwing `CancellationError` when cancelled.
    func stlData(options: STLBinaryOptions, isCancelled: CancellationHandler) throws -> Data {
        var cancellationCountdown = cancellationCheckInterval
        try checkCancellation(isCancelled)
        let triangles = triangulate(isCancelled: isCancelled).polygons
        try checkCancellation(isCancelled)
        guard UInt32(exactly: triangles.count) != nil else { throw IOError("Too many triangles for binary STL") }
        let facets = try triangles.map { triangle in
            try checkCancellation(isCancelled, countdown: &cancellationCountdown)
            return triangle.facet(
                zeroNormal: options.zeroNormals,
                attribute: options.colorLookup(triangle.material)?.stlAttribute ?? 0
            )
        }
        let header = try STL.Header(options.header.prefix(80).map(Byte.init(bitPattern:)))
        let bytes = try STL(header: header, facets: facets).binary
        try checkCancellation(isCancelled)
        return bytes.withUnsafeBytes { Data($0) }
    }

    /// Return STL data for the mesh.
    func stlData(format: STLFormat) -> Data {
        try! stlData(format: format, isCancelled: { false })
    }

    /// Returns STL data in the selected format, throwing `CancellationError` when cancelled.
    func stlData(format: STLFormat, isCancelled: CancellationHandler) throws -> Data {
        switch format {
        case let .binary(options):
            try stlData(options: options, isCancelled: isCancelled)
        case let .text(options):
            try Data(stlString(options: options, isCancelled: isCancelled).utf8)
        }
    }
}

private extension Polygon {
    func facet(zeroNormal: Bool, attribute: UInt16) -> STL.Facet {
        let normal = zeroNormal ? .zero : plane.normal
        func point(_ index: Int) -> Point::Point<3, Double> {
            let position = vertices[index].position
            return Point::Point(x: position.x, y: position.y, z: position.z)
        }
        return STL.Facet(
            normal: Vector::Vector(x: normal.x, y: normal.y, z: normal.z),
            point(0),
            point(1),
            point(2),
            attribute: attribute
        )
    }
}

extension Color {
    fileprivate var stlAttribute: UInt16 {
        let red = UInt16(round(red.clamped(to: 0...1) * 31))
        let green = UInt16(round(green.clamped(to: 0...1) * 31))
        let blue = UInt16(round(blue.clamped(to: 0...1) * 31))
        return 0x8000 | red << 10 | green << 5 | blue
    }

    fileprivate init?(solidViewAttribute color: UInt16) {
        guard color & 0x8000 != 0 else { return nil }
        self.init(
            red: Double(color >> 10 & 31) / 31,
            green: Double(color >> 5 & 31) / 31,
            blue: Double(color & 31) / 31
        )
    }

    fileprivate init?(materialiseMagicsAttribute color: UInt16) {
        guard color & 0x8000 == 0 else { return nil }
        self.init(
            red: Double(color & 31) / 31,
            green: Double(color >> 5 & 31) / 31,
            blue: Double(color >> 10 & 31) / 31
        )
    }
}

#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

#if canImport(ModelIO)
import ModelIO
#endif

#if canImport(SceneKit)
import SceneKit
#endif

@Sendable
func defaultColorMapping(_ material: Polygon.Material?) -> Color? {
    if let color = material as? Color {
        return color
    }
    #if canImport(AppKit) || canImport(UIKit)
    if let cfType = material as? CFTypeRef, CFGetTypeID(cfType) == CGColor.typeID {
        return Color(material as! CGColor)
    } else if let color = material as? OSColor {
        return Color(color)
    }
    #endif
    #if canImport(ModelIO)
    if let mdlMaterial = material as? MDLMaterial,
       let color = mdlMaterial.property(with: .baseColor).flatMap({ Color($0) })
    {
        let opacity = mdlMaterial.property(with: .opacity)
        let alpha = opacity?.type == .float ? Double(opacity?.floatValue ?? 1) : 1
        return color.withAlphaComponent(color.alpha * alpha)
    }
    #endif
    #if canImport(SceneKit)
    if let scnMaterial = material as? SCNMaterial {
        return defaultColorMapping(scnMaterial.diffuse.contents as? AnyHashable)
    }
    #endif
    return nil
}

// MARK: Import

public extension Mesh {
    /// Create a mesh from an STL string.
    /// - Parameters:
    ///   - stlString: ASCII STL string data.
    ///   - options: The import options.
    init?(stlString: String, options: ImportOptions = .init()) {
        try? self.init(stlString: stlString, options: options, isCancelled: { false })
    }

    /// Creates a mesh from STL text, throwing `CancellationError` if the callback returns `true`.
    init?(
        stlString: String,
        options: ImportOptions = .init(),
        isCancelled: CancellationHandler
    ) throws {
        var cancellationCountdown = cancellationCheckInterval
        try checkCancellation(isCancelled)
        guard
            let solids = try readModel({
                try STL.solids(text: stlString.formatBytes(), isCancelled: isCancelled)
            })
        else { return nil }
        var triangles = [Polygon]()
        for facet in solids.lazy.flatMap(\.facets) {
            try checkCancellation(isCancelled, countdown: &cancellationCountdown)
            if let triangle = Polygon(facet.corners) { triangles.append(triangle) }
        }
        let mesh = Mesh(triangles)
        self = (options.repairWinding ?? true) ? mesh.withConsistentWinding(isCancelled: isCancelled) : mesh
        try checkCancellation(isCancelled)
    }

    /// A closure that maps an STL facet color to a Euclid material.
    /// - Parameter c: A Euclid `Color` to convert, or `nil` for the default color.
    /// - Returns: A Euclid `Material` value, or `nil` for the default material.
    typealias STLMaterialProvider = @Sendable (_ c: Color?) -> Material?

    /// Create a mesh from STL data.
    /// - Parameters:
    ///   - stlData: binary or ASCII STL file data
    ///   - options: The import options.
    ///   - materialLookup: A closure to map STL facet colors to Euclid materials. Use `nil` for default mapping.
    /// - Note: Binary facet and header color components are normalized without gamma conversion.
    ///   STL color extensions do not declare a color space. Colors use Euclid's sRGB convention
    ///   unless `materialLookup` supplies a source-specific conversion.
    init?(
        stlData: Data,
        options: ImportOptions = .init(),
        materialLookup: STLMaterialProvider? = nil
    ) {
        try? self.init(
            stlData: stlData,
            options: options,
            materialLookup: materialLookup,
            isCancelled: { false }
        )
    }

    /// Creates a mesh from STL data, throwing `CancellationError` when cancelled.
    init?(
        stlData: Data,
        options: ImportOptions = .init(),
        materialLookup: STLMaterialProvider? = nil,
        isCancelled: CancellationHandler
    ) throws {
        var cancellationCountdown = cancellationCheckInterval
        try checkCancellation(isCancelled)
        let bytes = stlData.withUnsafeBytes { $0.map(Byte.init(bitPattern:)) }
        if STL.isText(bytes) {
            guard let string = String(data: stlData, encoding: .utf8) else { return nil }
            try self.init(stlString: string, options: options, isCancelled: isCancelled)
            return
        }
        guard let document = try readModel({ try STL(binary: bytes, isCancelled: isCancelled) }) else { return nil }
        let header = Data(document.header.bytes.lazy.map(\.bitPattern))
        var baseColor: Color?
        if let range = header.range(of: Data("COLOR=".utf8)), range.upperBound <= header.count - 4 {
            baseColor = Color(header[range.upperBound...].prefix(4).map { Double($0) / 255 })
        }
        let materialLookup = materialLookup ?? { $0 }
        var triangles = [Polygon]()
        triangles.reserveCapacity(document.facets.count)
        for facet in document.facets {
            try checkCancellation(isCancelled, countdown: &cancellationCountdown)
            let vertices = facet.corners
            guard facet.normal.x.isFinite, facet.normal.y.isFinite, facet.normal.z.isFinite,
                vertices.allSatisfy(\.isFinite)
            else { return nil }
            let color = baseColor.map { Color(materialiseMagicsAttribute: facet.attribute) ?? $0 } ?? Color(solidViewAttribute: facet.attribute)
            if let triangle = Polygon(vertices, material: materialLookup(color)) {
                triangles.append(triangle)
            }
        }
        var mesh = Mesh(triangles)
        if options.repairWinding ?? true {
            mesh = mesh.withConsistentWinding(isCancelled: isCancelled)
        }
        try checkCancellation(isCancelled)
        self = mesh
    }
}

extension `3DSystems`.STL.Facet {
    fileprivate var corners: [Vector] {
        [first, second, third].map { Vector($0.x, $0.y, $0.z) }
    }
}
