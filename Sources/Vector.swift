//
//  Vector.swift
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

public import Vector

/// A distance or position in 3D space.
/// - Note: Euclid doesn't have a 2D vector type. When working with primarily 2D shapes, such as
///   ``Path``s, you can omit the ``z`` component when constructing vector and it will default to zero.
public struct Vector: Hashable, Sendable, AdditiveArithmetic {
    @usableFromInline
    var storage: Vector::Vector<3, Double>

    /// The X component of the vector.
    public var x: Double {
        @inlinable @inline(always) get { storage.x }
        @inlinable @inline(always) set { storage.x = newValue }
    }

    /// The Y component of the vector.
    public var y: Double {
        @inlinable @inline(always) get { storage.y }
        @inlinable @inline(always) set { storage.y = newValue }
    }

    /// The Z component of the vector.
    public var z: Double {
        @inlinable @inline(always) get { storage.z }
        @inlinable @inline(always) set { storage.z = newValue }
    }

    /// Creates a vector from the values you provide.
    /// - Parameters:
    ///   - x: The X component of the vector.
    ///   - y: The Y component of the vector.
    ///   - z: The Z component of the vector.
    @inlinable
    @inline(always)
    public init(_ x: Double, _ y: Double, _ z: Double = 0) {
        self.storage = .init(x: x, y: y, z: z)
    }
}

extension Vector: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: Double...) {
        assert(elements.count < 4, """
        Vector components array must contain between 0 and 3 values
        """)
        self.init(elements)
    }
}

extension Vector: CustomDebugStringConvertible, CustomReflectable {
    public var debugDescription: String {
        "Vector(\(x), \(y), \(z))"
    }

    public var customMirror: Mirror {
        Mirror(self, children: [:], displayStyle: .struct)
    }
}

extension Vector: Codable {
    private enum CodingKeys: CodingKey {
        case x, y, z
    }

    /// Creates a new vector by decoding from the given decoder.
    /// - Parameter decoder: The decoder to read data from.
    public init(from decoder: Decoder) throws {
        if var container = try? decoder.unkeyedContainer() {
            try self.init(from: &container)
        } else {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let x = try container.decodeIfPresent(Double.self, forKey: .x) ?? 0
            let y = try container.decodeIfPresent(Double.self, forKey: .y) ?? 0
            let z = try container.decodeIfPresent(Double.self, forKey: .z) ?? 0
            self.init(x, y, z)
        }
    }

    /// Encodes the vector into the given encoder.
    /// - Parameter encoder: The encoder to write data to.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        try encode(to: &container, skipZ: z == 0)
    }
}

extension Vector: Comparable {
    /// Returns whether the leftmost vector has the lower value.
    /// This provides a stable order when sorting collections of vectors.
    @inlinable
    public static func < (lhs: Vector, rhs: Vector) -> Bool {
        if lhs.x < rhs.x {
            return true
        } else if lhs.x > rhs.x {
            return false
        }
        if lhs.y < rhs.y {
            return true
        } else if lhs.y > rhs.y {
            return false
        }
        return lhs.z < rhs.z
    }
}

/// Returns a new vector that represents the minimum of the components of the two vectors.
@inlinable
public func min(_ lhs: Vector, _ rhs: Vector) -> Vector {
    .init(min(lhs.x, rhs.x), min(lhs.y, rhs.y), min(lhs.z, rhs.z))
}

/// Returns a new vector representing the maximum of the components of the two vectors.
@inlinable
public func max(_ lhs: Vector, _ rhs: Vector) -> Vector {
    .init(max(lhs.x, rhs.x), max(lhs.y, rhs.y), max(lhs.z, rhs.z))
}

public extension Range<Vector> {
    func contains(_ vector: Vector) -> Bool {
        vector.x >= lowerBound.x &&
            vector.y >= lowerBound.y &&
            vector.z >= lowerBound.z &&
            vector.x < upperBound.x &&
            vector.y < upperBound.y &&
            vector.z < upperBound.z
    }
}

public extension ClosedRange<Vector> {
    func contains(_ vector: Vector) -> Bool {
        vector.x >= lowerBound.x &&
            vector.y >= lowerBound.y &&
            vector.z >= lowerBound.z &&
            vector.x <= upperBound.x &&
            vector.y <= upperBound.y &&
            vector.z <= upperBound.z
    }
}

public extension PartialRangeFrom where Bound == Vector {
    func contains(_ vector: Vector) -> Bool {
        vector.x >= lowerBound.x &&
            vector.y >= lowerBound.y &&
            vector.z >= lowerBound.z
    }
}

public extension PartialRangeThrough where Bound == Vector {
    func contains(_ vector: Vector) -> Bool {
        vector.x <= upperBound.x &&
            vector.y <= upperBound.y &&
            vector.z <= upperBound.z
    }
}

public extension PartialRangeUpTo where Bound == Vector {
    func contains(_ vector: Vector) -> Bool {
        vector.x < upperBound.x &&
            vector.y < upperBound.y &&
            vector.z < upperBound.z
    }
}

public extension Vector {
    /// A zero-length vector.
    static let zero = Vector(0, 0, 0)
    /// A vector with all coordinates set to `1`.
    static let one = Vector(1, 1, 1)
    /// A vector of length `1` along the X axis.
    static let unitX = Vector(1, 0, 0)
    /// A vector of length `1` along the Y axis.
    static let unitY = Vector(0, 1, 0)
    /// A vector of length `1` along the Z axis.
    static let unitZ = Vector(0, 0, 1)

    /// Creates a vector from an array of coordinates.
    /// - Parameter components: An array of vector components.
    ///
    /// Omitted values default to `0` and extra components are ignored.
    init<T: Swift.Collection>(_ components: T) where T.Element == Double, T.Index == Int {
        let i = components.startIndex
        switch components.count {
        case 0: self = .zero
        case 1: self.init(components[i], 0)
        case 2: self.init(components[i], components[i + 1])
        default: self.init(components[i], components[i + 1], components[i + 2])
        }
    }

    /// Creates a size/scale vector from an array of two coordinates.
    /// - Parameter components: An array of vector components.
    ///
    /// Omitted values are set equal to the first value specified.
    /// If no values are specified, the size defaults to ``one``.
    init<T: Swift.Collection>(size components: T) where T.Element == Double, T.Index == Int {
        let i = components.startIndex
        switch components.count {
        case 0: self = .one
        case 1: self.init(components[i], components[i], components[i])
        case 2: self.init(components[i], components[i + 1], components[i])
        default: self.init(components)
        }
    }

    /// Creates a vector of uniform size.
    /// - Parameter size: The value to use for all components.
    init(size: Double) {
        self.init(size, size, size)
    }

    /// An array containing the X, Y, and Z components of the vector.
    var components: [Double] {
        [x, y, z]
    }

    /// Returns a vector with all components inverted.
    @inlinable
    @inline(always)
    static prefix func - (rhs: Vector) -> Vector {
        .init(storage: -rhs.storage)
    }

    /// Returns the componentwise sum of two vectors.
    @inlinable
    @inline(always)
    static func + (lhs: Vector, rhs: Vector) -> Vector {
        .init(storage: lhs.storage + rhs.storage)
    }

    /// Returns the componentwise difference between two vectors.
    @inlinable
    @inline(always)
    static func - (lhs: Vector, rhs: Vector) -> Vector {
        .init(storage: lhs.storage - rhs.storage)
    }

    /// Returns a vector with its components multiplied by the specified value.
    @inlinable
    @inline(always)
    static func * (lhs: Vector, rhs: Double) -> Vector {
        .init(storage: lhs.storage.scaled(by: rhs))
    }

    /// Returns a vector with its components multiplied by the specified value.
    @inlinable
    @inline(always)
    static func * (lhs: Double, rhs: Vector) -> Vector {
        rhs * lhs
    }

    /// Multiplies the components of the vector by the specified value.
    @inlinable
    @inline(always)
    static func *= (lhs: inout Vector, rhs: Double) {
        lhs = lhs * rhs
    }

    /// Returns a vector with its components divided by the specified value.
    @inlinable
    @inline(always)
    static func / (lhs: Vector, rhs: Double) -> Vector {
        .init(storage: lhs.storage.divided(by: rhs))
    }

    /// Divides the components of the vector by the value you provide.
    @inlinable
    @inline(always)
    static func /= (lhs: inout Vector, rhs: Double) {
        lhs = lhs / rhs
    }

    /// The magnitude of the vector.
    @inlinable
    var length: Double {
        @inline(always) get { storage.length }
    }

    /// The square of the length of the vector. This is less expensive to compute than the length itself.
    @inlinable
    var lengthSquared: Double {
        @inline(always) get { dot(self) }
    }

    /// Computes the dot-product of this vector and another.
    /// - Parameter other: The vector with which to compute the dot product.
    /// - Returns: The dot product of the two vectors.
    @inlinable
    @inline(always)
    func dot(_ other: Vector) -> Double {
        storage.dot(other.storage)
    }

    /// Computes the cross-product of this vector and another.
    /// - Parameter other: The vector with which to compute the cross product.
    /// - Returns: Returns a vector that is orthogonal to the two vectors used to compute the cross product.
    @inlinable
    @inline(always)
    func cross(_ other: Vector) -> Vector {
        .init(storage: storage.cross(other.storage))
    }

    /// Returns whether two nonzero vectors are parallel, including opposite directions.
    /// The vectors do not need to be normalized. Returns `false` for zero vectors.
    func isParallel(to vector: Vector) -> Bool {
        abs(normalized().dot(vector.normalized())) > 1 - epsilon
    }

    /// A Boolean value that indicates whether the vector has a length of `1`.
    var isNormalized: Bool {
        abs(lengthSquared - 1) < epsilon.squareRoot()
    }

    /// Returns a normalized vector.
    /// - Returns: The normalized vector (with a length of `1`) or the ``zero`` vector if the length is `0`.
    @inlinable
    func normalized() -> Vector {
        direction ?? .zero
    }

    /// All vector components are finite.
    var isFinite: Bool {
        x.isFinite && y.isFinite && z.isFinite
    }

    /// All vector components are zero (or  close to zero) in length.
    var isZero: Bool {
        isApproximatelyEqual(to: .zero)
    }

    /// All vector components are one (or  close to one) in length.
    var isOne: Bool {
        isApproximatelyEqual(to: .one)
    }

    /// Linearly interpolate between this vector and another.
    /// - Parameters:
    ///   - other: The vector to interpolate towards.
    ///   - t: The normalized extent of interpolation, from 0 to 1.
    @inlinable
    @inline(always)
    func lerp(_ other: Vector, _ t: Double) -> Vector {
        interpolated(with: other, by: t)
    }

    /// Returns the angle between this vector and another.
    /// - Parameter other: The vector to compare with.
    func angle(with other: Vector) -> Angle {
        angleBetweenNormalizedVectors(normalized(), other.normalized())
    }

    /// Returns the angle between this vector and the specified plane.
    /// - Parameter plane: The plane to compare with.
    func angle(with plane: Plane) -> Angle {
        angleBetweenNormalizedVectorAndPlane(normalized(), plane)
    }

    /// Returns the nearest point on the specified plane to the vector (representing a position in space).
    /// - Parameter plane: The plane to project onto.
    /// - Returns: The nearest point in 3D space that lies on the plane.
    @inlinable
    func projected(onto plane: Plane) -> Vector {
        plane.nearestPoint(to: self)
    }

    /// Returns the distance between the vector (representing a position in space) and the specified object.
    /// - Parameter object: The object to compare with.
    /// - Returns: The absolute perpendicular distance between the point and object.
    func distance(from object: some PointComparable) -> Double {
        object.distance(from: self)
    }

    /// Returns true if the vector (representing a position in space) intersects the specified object.
    /// - Parameter object: The object to compare with.
    /// - Returns:`true` if the bounds intersect, and `false` otherwise.
    func intersects(_ object: some PointComparable) -> Bool {
        object.intersects(self)
    }

    /// Returns the nearest point on the specified line to the vector (representing a position in space).
    /// - Parameter line: The line to project onto.
    /// - Returns: The nearest point in 3D space that lies on the line.
    @inlinable
    func projected(onto line: Line) -> Vector {
        line.nearestPoint(to: self)
    }
}

public extension [Vector] {
    /// Creates an array of vectors from an array of coordinates.
    /// - Parameter components: An array of vector component triplets.
    init(_ components: [Double]) {
        assert(components.count.isMultiple(of: 3))
        self = stride(from: 0, to: components.count, by: 3).map {
            Vector(components[$0...])
        }
    }
}

extension Vector: UnkeyedCodable {
    func encode(to container: inout UnkeyedEncodingContainer) throws {
        try encode(to: &container, skipZ: false)
    }

    func encode(to container: inout UnkeyedEncodingContainer, skipZ: Bool) throws {
        try container.encode(x)
        try container.encode(y)
        try skipZ ? () : container.encode(z)
    }

    init(from container: inout UnkeyedDecodingContainer) throws {
        try self.init(
            container.decode(Double.self),
            container.decode(Double.self),
            container.decodeIfPresent(Double.self) ?? 0
        )
    }
}

extension Vector {
    @inlinable
    @inline(always)
    init(storage: Vector::Vector<3, Double>) {
        self.storage = storage
    }

    func _quantized() -> Vector {
        .init(quantize(x), quantize(y), quantize(z))
    }

    @inlinable
    var direction: Vector? {
        lengthAndDirection.direction
    }

    /// The length and direction of the vector
    @inlinable
    var lengthAndDirection: (length: Double, direction: Vector?) {
        let length = length
        // TODO: is finite check actually needed?
        return (length, length > 0 && length.isFinite ? self / length : nil)
    }

    /// Are all components equal
    var isUniform: Bool {
        x.isApproximatelyEqual(to: y) && y.isApproximatelyEqual(to: z)
    }

    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }

    mutating func clamp(to range: ClosedRange<Self>) {
        self = clamped(to: range)
    }
}
