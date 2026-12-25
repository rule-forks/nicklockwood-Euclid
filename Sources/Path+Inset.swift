//
//  Path+Inset.swift
//  Euclid
//
//  Created by Nick Lockwood on 26/07/2026.
//  Copyright © 2026 Nick Lockwood. All rights reserved.
//

public extension Path {
    /// Applies a uniform inset to the edges of the path, with optional beveled joins.
    /// - Parameters:
    ///   - distance: The distance by which to inset the path edges. A negative value expands the path.
    ///   - miterLimit: The threshold beyond which expanding corners are beveled. Use `1` to bevel
    ///     every expanding corner, or `.infinity` to miter every corner.
    ///   - isCancelled: Callback used to cancel the operation.
    /// - Returns: A copy of the path, inset by the specified distance.
    func inset(
        by distance: Double,
        miterLimit: MiterLimit = .infinity,
        isCancelled: CancellationHandler = { false }
    ) -> Path {
        let contours = subpaths
        guard contours.count > 1 || !isClosed || plane == nil else {
            return outlineInset(by: distance, miterLimit: miterLimit, isCancelled: isCancelled)
        }
        guard contours.count > 1 else {
            return isCancelled() ? .empty : lineInset(by: distance, miterLimit: miterLimit)
        }
        if plane != nil, contours.allSatisfy(\.isClosed) {
            return outlineInset(by: distance, miterLimit: miterLimit, isCancelled: isCancelled)
        }
        var insets = [Path]()
        for contour in contours {
            guard !isCancelled() else { return .empty }
            insets.append(contour.inset(by: distance, miterLimit: miterLimit, isCancelled: isCancelled))
        }
        return Path(subpaths: insets, windingRule: windingRule)
    }
}

extension Path {
    fileprivate func outlineInset(by distance: Double, miterLimit: MiterLimit, isCancelled: CancellationHandler) -> Path {
        guard let plane else { return .empty }
        let contours = subpaths.map { Array($0.points.dropLast()) }
        let isEvenOdd = windingRule == .evenOdd || (windingRule == .default && contours.count > 1)
        let inset = OutlineInset(plane: plane, distance: distance, miterLimit: miterLimit)
        guard
            let outlines = inset.outlines(
                contours.map { $0.map(\.position) },
                rule: isEvenOdd ? .evenodd : .nonzero,
                isCancelled: isCancelled
            )
        else { return .empty }
        let paths = outlines.compactMap { corners -> Path? in
            var points = [PathPoint]()
            for corner in corners {
                let (from, to) = (contours[corner.outline][corner.from], contours[corner.outline][corner.to])
                let point = (corner.share == 0 ? from : from.lerp(to, corner.share)).withPosition(corner.position)
                if points.last?.position != point.position { points.append(point) }
            }
            if points.count > 1, points.first?.position == points.last?.position { points.removeLast() }
            guard points.count > 2 else { return nil }
            return Path(unchecked: .points(sanitizePoints(points + points.prefix(1))), plane: nil)
        }
        return Path(unchecked: .subpaths(paths), plane: plane, windingRule: windingRule)
    }

    fileprivate func lineInset(by distance: Double, miterLimit: MiterLimit) -> Path {
        guard points.count >= 2 else {
            return self
        }
        let source = points
        let count = source.count
        let bevelsCorners = miterLimit.angle < .pi && distance != 0
        let offsetCount = isClosed && bevelsCorners ? count - 1 : count
        var insetPoints = [PathPoint]()
        insetPoints.reserveCapacity(count)
        var p1 = isClosed ? source[count - 2] : (
            count > 2 ?
                extrapolate(source[2], source[1], source[0]) :
                extrapolate(source[1], source[0])
        )
        var p2 = source[0]
        var p1p2 = p2.position - p1.position
        var n1: Vector!
        for i in 0 ..< offsetCount {
            p1 = p2
            p2 = i < count - 1 ? source[i + 1] :
                (isClosed ? source[1] : (
                    count > 2 ?
                        extrapolate(source[i - 2], source[i - 1], source[i]) :
                        extrapolate(source[i - 1], source[i])
                ))
            let p0p1 = p1p2
            p1p2 = p2.position - p1.position
            let turn = p0p1.cross(p1p2)
            let faceNormal = plane?.normal ?? turn.normalized()
            let n0 = n1 ?? p0p1.cross(faceNormal).normalized()
            n1 = p1p2.cross(faceNormal).normalized()
            let isCorner = isClosed || (i > 0 && i < count - 1)
            let turnDirection = bevelsCorners && isCorner ? turn.dot(faceNormal) * distance : 0
            let angle = turnDirection < 0 ? angleBetweenNormalizedVectors(n0, n1) : .zero
            if angle > miterLimit.angle {
                // Cut the corner one offset distance along its bisector.
                let advance = abs(distance) * tan(angle / 4)
                insetPoints.append(p1.translated(by: p0p1.normalized() * advance - n0 * distance))
                insetPoints.append(p1.translated(by: -p1p2.normalized() * advance - n1 * distance))
            } else {
                // TODO: do we need to inset texcoord as well? If so, by how much?
                let normal = (n0 + n1).normalized()
                insetPoints.append(p1.translated(by: normal * -(distance / n0.dot(normal))))
            }
        }
        if offsetCount < count {
            insetPoints.append(insetPoints[0])
        }
        return Path(
            resolveInsetIntersections(
                in: insetPoints,
                isClosed: isClosed,
                normal: isClosed ? faceNormal : nil,
                collapsedDistance: abs(distance),
                position: { (point: PathPoint) in point.position },
                interpolate: { (a: PathPoint, b: PathPoint, t: Double) in a.lerp(b, t) }
            ),
            windingRule: windingRule
        )
    }
}
