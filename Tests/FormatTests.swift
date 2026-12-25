@testable import Euclid
import XCTest

/// Tests of the fork's own, on what Euclid reads beside the rules of each format.
final class FormatTests: XCTestCase {
    func testSevenNumbersOfAnOBJVertexAreAPositionWithRGBA() throws {
        let mesh = try XCTUnwrap(Mesh(objString: """
        v 0 0 0 1 0.5 0.25 0.75
        v 1 0 0 0.5 0.5 0.25 0.75
        v 0 1 0 1 1 1
        f 1 2 3
        """))
        XCTAssertEqual(mesh.polygons.first?.vertices.map(\.color), [
            Color(red: 1, green: 0.5, blue: 0.25, alpha: 0.75), Color(red: 0.5, green: 0.5, blue: 0.25, alpha: 0.75), .white,
        ])
    }

    func testSTLTextKeepsMoreDigitsThanTheBinaryForm() throws {
        let mesh = Mesh.cube(size: 0.1).translated(by: [1.0 / 3, 0, 0]).triangulate()
        let options = Mesh.ImportOptions(repairWinding: false)
        XCTAssertEqual(
            Mesh(stlString: mesh.stlString(), options: options)?.polygons.map { $0.vertices.map(\.position) },
            mesh.polygons.map { $0.vertices.map(\.position) }
        )
    }
}
