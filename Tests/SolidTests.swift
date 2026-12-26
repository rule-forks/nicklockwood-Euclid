//
//  SolidTests.swift
//  EuclidTests
//

@testable import Euclid
import Foundation
import XCTest

#if canImport(CoreText)
import CoreText
#endif

/// Solids that rule.codes joins and cuts: laws that need no expected number from the original.
final class SolidTests: XCTestCase {
    private struct Chance: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private static func solid(_ kind: Int, _ chance: inout Chance) -> Mesh {
        func number(_ range: ClosedRange<Double>) -> Double { .random(in: range, using: &chance) }
        let mesh: Mesh = switch kind {
        case 0: .cube(size: number(0.5 ... 1.5))
        case 1: .sphere(radius: number(0.4 ... 0.9), slices: 12)
        case 2: .cylinder(radius: number(0.3 ... 0.8), height: number(0.5 ... 1.5), slices: 12)
        case 3: .cone(radius: number(0.3 ... 0.8), height: number(0.5 ... 1.5), slices: 12)
        default: .icosahedron(radius: number(0.4 ... 0.9))
        }
        let turn = Rotation(
            roll: .degrees(number(0 ... 360)), yaw: .degrees(number(0 ... 360)), pitch: .degrees(number(0 ... 360))
        )
        return mesh.rotated(by: turn)
            .translated(by: Vector(number(-0.4 ... 0.4), number(-0.4 ... 0.4), number(-0.4 ... 0.4)))
    }

    private static let pairs: [(Mesh, Mesh)] = {
        var chance = Chance(state: 20_261_224)
        return (0 ..< 60).map { i in (solid(i % 5, &chance), solid((i / 5) % 5, &chance)) }
    }()

    func testRandomSolidsKeepTheLawsOfVolume() {
        for (index, (a, b)) in Self.pairs.prefix(20).enumerated() {
            let union = a.union(b), difference = a.subtracting(b), intersection = a.intersection(b)
            let either = a.symmetricDifference(b)
            for mesh in [union, difference, intersection, either] {
                XCTAssertTrue(mesh.isWatertight, "pair \(index)")
            }
            let (first, second) = (a.signedVolume, b.signedVolume)
            XCTAssertEqual(union.signedVolume + intersection.signedVolume, first + second, accuracy: 1e-8)
            XCTAssertEqual(difference.signedVolume + intersection.signedVolume, first, accuracy: 1e-8)
            XCTAssertEqual(either.signedVolume, union.signedVolume - intersection.signedVolume, accuracy: 1e-8)
        }
    }

    func testPlanesDivideRandomSolidsWithoutLoss() throws {
        for (index, (a, _)) in Self.pairs.prefix(20).enumerated() {
            let plane = try XCTUnwrap(Plane(normal: Vector(0.3, -0.5, 0.8), pointOnPlane: a.bounds.center))
            let front = a.clipped(to: plane, fill: Color.red)
            let back = a.clipped(to: plane.inverted(), fill: Color.red)
            XCTAssertTrue(front.isWatertight && back.isWatertight, "solid \(index)")
            XCTAssertEqual(front.signedVolume + back.signedVolume, a.signedVolume, accuracy: 1e-8)
            let caps = front.polygons.filter { $0.material == Color.red as Mesh.Material }
            let section = Mesh.fill(a.intersection(with: plane), faces: .front)
            XCTAssertGreaterThan(caps.surfaceArea, 0)
            XCTAssertEqual(caps.surfaceArea, section.surfaceArea, accuracy: 1e-8)
            let open = a.split(along: plane)
            XCTAssertEqual(
                (open.front?.surfaceArea ?? 0) + (open.back?.surfaceArea ?? 0), a.surfaceArea, accuracy: 1e-8
            )
        }
    }

    func testADifferenceFarFromTheOriginIsClosed() {
        for (index, (a, b)) in Self.pairs.prefix(20).enumerated() {
            for place in [Vector(6000, 2000, 7000), Vector(-4500, 8000, 300)] {
                let (first, second) = (a.translated(by: place), b.translated(by: place))
                XCTAssertTrue(first.isWatertight && second.isWatertight, "pair \(index)")
                XCTAssertTrue(first.subtracting(second).isWatertight, "pair \(index)")
            }
        }
    }

    func testAHullIsClosedWhereCornersLieAlmostOnAnEdge() {
        var chance = Chance(state: 6597)
        for index in 0 ..< 40 {
            let cone = Self.solid(3, &chance), other = Self.solid(index % 5, &chance)
            for size in [1, 10000.0] {
                let hull = cone.scaled(by: size).convexHull(with: other.scaled(by: size))
                XCTAssertTrue(hull.isWatertight, "hull \(index) at size \(size)")
            }
        }
    }

    func testABoxDividesSweptLettersWithoutLoss() {
        #if canImport(CoreText)
        let font = CTFontCreateWithName("comic sans ms" as CFString, 1, nil)
        let letters = Path.text("Hello\nWorld!", font: font, detail: 2)
        let circle = Path.circle(radius: 0.5, segments: 16)
        let box = Mesh.cube(size: 12).translated(by: [6, 0])
        for text in [
            Mesh.union(letters.map { .extrude($0, along: circle) }),
            Mesh.extrude(Path(subpaths: letters), along: circle),
        ] {
            let outside = text.subtracting(box), inside = text.intersection(box)
            XCTAssertTrue(outside.isWatertight && inside.isWatertight)
            XCTAssertGreaterThan(outside.signedVolume, 1)
            XCTAssertGreaterThan(inside.signedVolume, 1)
            XCTAssertEqual(outside.signedVolume + inside.signedVolume, text.signedVolume, accuracy: 1e-6)
        }
        #endif
    }

    func testAChainOfStepsOnEarlierResultsStaysClosedAndSmall() {
        let steps: [(Mesh, Mesh) -> Mesh] = [
            { $0.union($1) }, { $0.union($1) }, { $0.subtracting($1) }, { $0.symmetricDifference($1) }, { $0.intersection($1) },
        ]
        var chance = Chance(state: 9006)
        var (before, solid) = (Self.solid(0, &chance), Self.solid(2, &chance))
        for step in 0 ..< 10 {
            let other = step % 3 == 2 ? before : Self.solid(.random(in: 0 ... 4, using: &chance), &chance)
            let next = steps.randomElement(using: &chance)!(solid, other)
            (before, solid) = (solid, next)
            XCTAssertTrue(solid.isWatertight, "step \(step)")
            XCTAssertLessThan(solid.polygons.count, 400, "step \(step)")
        }
    }

    func testASolidLessWhatItWasMadeFromLeavesNothingThin() {
        for (index, (a, b)) in Self.pairs.prefix(20).enumerated() {
            let part = a.subtracting(b)
            XCTAssertTrue(part.subtracting(a).polygons.isEmpty, "pair \(index)")
            XCTAssertEqual(part.union(a).signedVolume, a.signedVolume, accuracy: 1e-8, "pair \(index)")
        }
    }

    /// Four faces meet in some corners of the ball, so the ring's copy of a face of the ball lies 1e-13 beside the ball's own.
    /// The areas are those that the library Manifold gives for the same solids.
    func testASolidLessWhatItWasMadeFromLeavesNoFilm() {
        func placed(_ mesh: Mesh, _ turn: [Double], at place: Vector) -> Mesh {
            mesh.rotated(by: Rotation(roll: .degrees(turn[0]), yaw: .degrees(turn[1]), pitch: .degrees(turn[2]))).translated(by: place)
        }
        let corners: [(Double, Double)] = [
            (0.9725755248291662, 0), (0.24518314650110495, 0.17813598308322154), (0.22667907735859844, 0.6976464646086341),
            (-0.08691170847331602, 0.26748673435609976), (-0.549815045455852, 0.3994640130608773),
            (-0.4673178085818066, 5.72299258464265e-17), (-0.6757706132540117, -0.4909760897053025),
            (-0.1038931583113856, -0.3197502629600936), (0.21214461740340673, -0.6529139964828081),
            (0.4367988826729169, -0.3173529644470982),
        ]
        let outline = Path(corners.map { .point($0.0, $0.1) }).closed()
        let ball = placed(
            .sphere(radius: 1.4570981400204446 / 2, slices: 6), [93.34242296804474, 129.54769637687042, 172.2986766753959],
            at: [-0.3566615544908178, -0.35802953417995076, -0.38974337440616225]
        )
        let ring = placed(
            .extrude(Path(subpaths: [outline, outline.scaled(by: 0.5)]), depth: 1.435924306333011),
            [182.24986413122093, 238.43483840798947, 4.929647591840469],
            at: [-0.3307426667388563, -0.31350607514797835, 0.2882611900415656]
        )
        let both = ball.union(ring)
        for rest in [both.subtracting(ball), both.symmetricDifference(ball)] {
            XCTAssertTrue(rest.isWatertight)
            XCTAssertEqual(rest.signedVolume, 0.704242832, accuracy: 1e-7)
            XCTAssertEqual(rest.surfaceArea, 10.651700149, accuracy: 1e-6)
        }
    }

    func testTheInsideAndTheOutsideOfASurfaceMeetInEqualCorners() {
        for (index, (a, b)) in Self.pairs.prefix(20).enumerated() {
            let marked = a.stencil(b)
            XCTAssertTrue(marked.isWatertight, "pair \(index)")
            XCTAssertEqual(marked.signedVolume, a.signedVolume, accuracy: 1e-8, "pair \(index)")
        }
    }

    func testAChainOfJoinsDoesNotSplinterItsFaces() {
        let cylinder = Mesh.cylinder(radius: 0.225, height: 1.2, slices: 8)
            .rotated(by: Rotation(roll: .halfPi)).translated(by: [0.45, 0, 0])
        let source = Mesh.union([.cube(), cylinder]).inset(by: 0.06)
        let sphere = Mesh.sphere(radius: 0.06, slices: 8)
        let parts = [source] + source.polygons.prefix(12).map { sphere.minkowskiSum(with: $0) }
        let chain = parts.dropFirst().reduce(parts[0]) { $0.union($1) }
        let whole = Mesh.union(parts)
        XCTAssertTrue(chain.isWatertight && whole.isWatertight)
        XCTAssertEqual(chain.signedVolume, whole.signedVolume, accuracy: 1e-7)
        XCTAssertLessThan(chain.polygons.count, 400)
    }

    func testValuesOfTheCornersAreCarriedOver() {
        let floor = Mesh.cube(size: 2, material: Color.blue).mapVertexColors { _ in .green }
        let cut = floor.subtracting(Mesh.cube(size: 1, material: Color.red).translated(by: [1, 0, 0]))
        XCTAssertEqual(Set(cut.materials.compactMap { $0 as? Color }), [.red, .blue])
        for polygon in cut.polygons {
            for vertex in polygon.vertices {
                XCTAssertTrue(vertex.normal.isApproximatelyEqual(to: polygon.plane.normal))
                XCTAssertEqual(vertex.color, polygon.material == Color.blue as Mesh.Material ? .green : .white)
            }
        }
    }

    func testABubbleOfAnotherMaterialStaysWhereNothingCutsIt() {
        let ice = Mesh.cube(size: 4, material: Color.white)
        let bubble = Mesh.sphere(radius: 0.5, slices: 8, material: Color.blue)
        let cut = ice.merge(bubble).subtracting(Mesh.cube(size: 2).translated(by: [2, 2, 2]))
        XCTAssertEqual(cut.polygons.filter { $0.material == Color.blue as Mesh.Material }.count, bubble.polygons.count)
        XCTAssertEqual(cut.signedVolume, 63 + bubble.signedVolume, accuracy: 1e-8)
    }

    func testAnOpenSurfaceLosesOnlyWhatLiesInTheSolid() {
        let sheet = Mesh.fill(.square(size: 4), faces: .front)
        let hill = Mesh([sheet.polygons[0]] + Mesh.cube(size: 1).translated(by: [3, 0, 0]).polygons.dropLast())
        XCTAssertFalse(hill.isWatertight)
        let cut = hill.clipped(to: .cube(size: 2))
        XCTAssertEqual(cut.surfaceArea, hill.surfaceArea - 4, accuracy: 1e-8)
        XCTAssertEqual(hill.subtracting(.cube(size: 2)).surfaceArea, cut.surfaceArea, accuracy: 1e-8)
    }

    func testPointsAndLinesInRandomSolids() {
        var chance = Chance(state: 6596)
        for (a, b) in Self.pairs.prefix(20) {
            let solid = a.union(b)
            for _ in 0 ..< 50 {
                func place() -> Vector {
                    Vector(
                        .random(in: -1.5 ... 1.5, using: &chance), .random(in: -1.5 ... 1.5, using: &chance),
                        .random(in: -1.5 ... 1.5, using: &chance)
                    )
                }
                let (start, end) = (place(), place())
                XCTAssertEqual(solid.intersects(start), a.intersects(start) || b.intersects(start))
                guard let line = LineSegment(start: start, end: end) else { continue }
                let outside = line.clipped(to: solid)
                XCTAssertEqual(
                    Path.line(start, end).clipped(to: solid).length, outside.reduce(0) { $0 + $1.length }, accuracy: 1e-8
                )
                for part in outside {
                    XCTAssertFalse(solid.intersects(part.start.lerp(part.end, 0.5)))
                }
            }
        }
    }

    func testEachOperationAsksWhetherItIsCancelled() {
        let a = Mesh.sphere(slices: 16), b = Mesh.cube(size: 0.8)
        let operations: [(String, (@escaping CancellationHandler) -> Mesh)] = [
            ("union", { a.union(b, isCancelled: $0) }),
            ("subtracting", { a.subtracting(b, isCancelled: $0) }),
            ("intersection", { a.intersection(b, isCancelled: $0) }),
            ("symmetricDifference", { a.symmetricDifference(b, isCancelled: $0) }),
            ("stencil", { a.stencil(b, isCancelled: $0) }),
            ("clipped to a mesh", { a.clipped(to: b, isCancelled: $0) }),
            ("clipped to a plane", { a.clipped(to: .yz, fill: Color.red, isCancelled: $0) }),
            ("convexHull", { a.convexHull(with: b, isCancelled: $0) }),
        ]
        for (name, operation) in operations {
            nonisolated(unsafe) var whole = 0
            let result = operation {
                whole += 1
                return false
            }
            XCTAssertGreaterThan(whole, name == "convexHull" ? 0 : 10, name)
            nonisolated(unsafe) var asked = 0
            let stopped = operation {
                asked += 1
                return asked > whole / 2
            }
            XCTAssertLessThan(asked, whole, name)
            XCTAssertNotEqual(stopped, result, name)
        }
    }

    /// Two rings of star shape whose inset uses up a part of the wall. The volumes are the area that GEOS 3 gives for the
    /// outline and its hole moved by the distance, with mitred corners, times the height that is left.
    func testInsetOfARingLeavesTheWallThatIsThickEnough() {
        let rings: [(outline: [(Double, Double)], height: Double, distance: Double, volume: Double)] = [
            ([(0.7, 0), (0.25, 0.43), (-0.32, 0.56), (-0.41, 0), (-0.39, -0.67), (0.15, -0.26)], 1.04, 0.078, 0.10569846896842477),
            (
                [(0.8, 0), (0.37, 0.37), (0, 0.85), (-0.29, 0.29), (-0.68, 0), (-0.29, -0.29), (0, -0.78), (0.2, -0.2)],
                0.91, 0.074, 0.13766145758004722
            ),
        ]
        for (corners, height, distance, volume) in rings {
            let outline = Path(corners.map { .point($0.0, $0.1) }).closed()
            let ring = Mesh.extrude(Path(subpaths: [outline, outline.scaled(by: 0.5)]), depth: height)
            for solid in [ring, ring.triangulate(), ring.rotated(by: Rotation(roll: .degrees(31), yaw: .degrees(17)))] {
                let inset = solid.inset(by: distance)
                XCTAssertTrue(inset.isWatertight)
                XCTAssertEqual(inset.signedVolume, volume, accuracy: 1e-8)
            }
        }
    }

    func testInsetPastTheWallOfARingIsEmpty() {
        let outline = Path.square(size: 4)
        let ring = Mesh.extrude(Path(subpaths: [outline, outline.scaled(by: 0.5)]), depth: 9)
        XCTAssertEqual(ring.inset(by: 0.25).signedVolume, (3.5 * 3.5 - 2.5 * 2.5) * 8.5, accuracy: 1e-8)
        for distance in [0.6, 0.75, 1.5] { XCTAssertTrue(ring.inset(by: distance).isEmpty) }
    }
}
