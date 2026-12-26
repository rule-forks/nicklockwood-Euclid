@testable import Euclid
import XCTest

/// Tests of the fork's own, on files that break the rules of their format.
final class FaultyFileTests: XCTestCase {
    private static let corners = "v 0 0 0\nv 1 0 0\nv 0 1 0\nvt 0 0\nvt 1 0\nvt 0 1\nvn 0 0 1\n"

    func testAFaceKeepsItsShapeWhereItsTextureOrNormalsCannotBeUsed() throws {
        for face in ["f 1/9 2/2 3/3", "f 1/ 2/ 3/", "f 1/1 2 3/3", "f 1/1/1 2//1 3/3", "f 1//9 2//1 3//1", "f 1/1/9 2/2/9 3/3/9"] {
            let mesh = try XCTUnwrap(Mesh(objString: Self.corners + face + "\nf 1/1/1 2/2/1 3/3/1"), face)
            XCTAssertEqual(mesh.polygons.count, 2, face)
            XCTAssertEqual(mesh.polygons.first?.area ?? 0, 0.5, accuracy: 1e-12, face)
            XCTAssertFalse(mesh.polygons.first?.hasTexcoords ?? true, face)
            XCTAssertTrue(mesh.polygons.last?.hasTexcoords ?? false, face)
        }
    }

    func testAFaceKeepsItsNormalsWhereOnlyItsTextureCannotBeUsed() throws {
        let mesh = try XCTUnwrap(Mesh(objString: Self.corners + "vn 0 0.6 0.8\nf 1/9/2 2/2/2 3/3/2"))
        XCTAssertEqual(mesh.polygons.first?.vertices.map(\.normal), Array(repeating: [0, 0.6, 0.8], count: 3))
    }

    func testAFaceWithoutAPlaceIsLeftOut() throws {
        let mesh = try XCTUnwrap(Mesh(objString: Self.corners + "f 1/1 2/2 9/3\nf 1 2 3"))
        XCTAssertEqual(mesh.polygons.count, 1)
    }
}
