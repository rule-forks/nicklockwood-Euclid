@testable import Euclid
import XCTest

/// Tests of the fork's own, on outlines whose areas follow by hand.
final class OutlineTests: XCTestCase {
    func testMinkowskiSumOfOutlinesThatTouch() throws {
        // The diamond's corner lies on the side of the square, so the ring has no width there.
        let diamond = Path([.point(2, 0), .point(1, 1), .point(0, 0), .point(1, -1)]).closed()
        let ring = try XCTUnwrap(Path.square(size: 4).subtracting(diamond))
        XCTAssertEqual(Mesh.fill(ring, faces: .front).surfaceArea, 14, accuracy: 1e-8)
        let sum = try XCTUnwrap(ring.minkowskiSum(with: .square(size: 0.2)))
        // The square grows to 4.2, and the diamond's half diagonal shrinks from 1 to 0.8.
        XCTAssertEqual(Mesh.fill(sum, faces: .front).surfaceArea, 4.2 * 4.2 - 2 * 0.8 * 0.8, accuracy: 1e-8)
    }

    func testInsetUsesUpRingNarrowerThanTwiceTheDistance() {
        let ring = Path(subpaths: [.square(size: 4), .square(size: 3)])
        XCTAssertEqual(Mesh.fill(ring.inset(by: 0.2), faces: .front).surfaceArea, 3.6 * 3.6 - 3.4 * 3.4, accuracy: 1e-8)
        XCTAssertTrue(ring.inset(by: 0.3).isEmpty)
    }

    func testIntersectionWithEnclosingSquareLeavesCircleAsItWas() throws {
        // The square only touches the circle, in four corners of both.
        let circle = Path.circle(segments: 16)
        let shared = try XCTUnwrap(circle.intersection(.square()))
        XCTAssertEqual(Set(shared.points), Set(circle.points))
    }

    func testCombinedOutlinesInterpolateColorsAlongTheirSources() throws {
        let strip = Path([
            .point(0, 0, color: .red), .point(4, 0, color: .blue), .point(4, 1, color: .blue), .point(0, 1, color: .red),
        ]).closed()
        let blend = Vertex([0, 0, 0], nil, nil, .red).lerp(Vertex([4, 0, 0], nil, nil, .blue), 0.5).color
        for path in try [XCTUnwrap(strip.intersection(.square(size: 4))), XCTUnwrap(strip.union(.square(size: 4)))] {
            let cuts = path.points.filter { $0.position == [2, 0, 0] || $0.position == [2, 1, 0] }
            XCTAssertEqual(cuts.map(\.color), [blend, blend])
        }
    }

    func testSplitKeepsConcavePartWhole() throws {
        let shape = try XCTUnwrap(Polygon([[0, 0], [4, 0], [4, 1], [1, 1], [1, 3], [0, 3]] as [Vector]))
        let (front, back) = shape.split(along: Plane(unchecked: .unitX, w: 2))
        XCTAssertEqual(front.map(\.area), [2])
        XCTAssertEqual(back.map(\.area), [4])
    }

    func testRingKeepsItsAreaWhenTriangulated() throws {
        for segments in [4, 7, 24] {
            let ring = Path(subpaths: [.circle(radius: 1, segments: segments), .circle(radius: 0.5, segments: segments)])
            let mesh = Mesh.fill(ring, faces: .front)
            let triangles = mesh.triangulate()
            XCTAssertEqual(mesh.polygons.count, 1)
            XCTAssertEqual(triangles.polygons.count, 2 * segments)
            XCTAssertEqual(triangles.surfaceArea, mesh.surfaceArea, accuracy: 1e-9)
            XCTAssertTrue(triangles.polygons.allSatisfy { $0.plane.normal.dot(.unitZ) > 0 })
        }
    }

    func testTwistedHoleTakesAwayTheVolumeOfItsOwnLoft() {
        func sections(_ size: Double) -> [Path] {
            (0 ... 6).map {
                Path.square(size: size).rotated(by: .roll(.degrees(Double($0) * 8))).translated(by: [0, 0, Double($0)])
            }
        }
        let solid = Mesh.loft(sections(4)).signedVolume
        for size in [1.0, 1.7, 3] {
            let rings = zip(sections(4), sections(size)).map { Path(subpaths: [$0, $1]) }
            XCTAssertEqual(
                Mesh.loft(rings).signedVolume,
                solid - Mesh.loft(sections(size)).signedVolume,
                accuracy: 1e-9
            )
        }
    }

    func testInsetKeepsTheHoleWhereTheOutlineComesClose() {
        let shape = Path(subpaths: [
            Path([.point(0, 0), .point(4, 0), .point(5, 3), .point(6, 0), .point(10, 0), .point(10, 10), .point(0, 10)]).closed(),
            Path([.point(6, 4), .point(6, 6), .point(8, 6), .point(8, 4)]).closed(),
        ])
        for material in [nil, Color.red] {
            let mesh = Mesh.extrude(shape, material: material)
            for distance in [0.1, 0.25, -0.25] {
                let inset = mesh.inset(by: distance)
                let expected = Mesh.extrude(shape.inset(by: distance), depth: 1 - 2 * distance)
                XCTAssertTrue(inset.isWatertight)
                XCTAssertEqual(inset.polygons.count, mesh.polygons.count)
                XCTAssertEqual(inset.surfaceArea, expected.surfaceArea, accuracy: 1e-9)
                XCTAssertEqual(inset.signedVolume, expected.signedVolume, accuracy: 1e-9)
            }
        }
    }

    #if canImport(CoreText)
    func testTextFillAddsNoCorner() {
        for path in Path.text("hello8") {
            let corners = path.subpaths.reduce(0) { $0 + Set($1.points.map(\.position)).count }
            let triangles = Mesh.fill(path, faces: .front).triangulate().polygons.count
            XCTAssertEqual(triangles, corners + 2 * (path.subpaths.count - 1) - 2)
        }
    }
    #endif
}
