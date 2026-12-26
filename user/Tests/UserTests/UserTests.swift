import Euclid
import Second
import XCTest

final class UserTests: XCTestCase {
    func testTheForkAnswersBothPackages() throws {
        let cube = Mesh.cube(size: 1)
        let sphere = Mesh.sphere(radius: 0.6, slices: 16)
        let difference = cube.withMaterial(Color.red).subtracting(sphere)
        XCTAssertEqual(difference.signedVolume, 0.232907, accuracy: 1e-5)
        // The original leaves these two open: closed solids show that the fork's code ran.
        XCTAssertTrue(difference.isWatertight)
        XCTAssertTrue(drilled(cube).isWatertight)
        XCTAssertEqual(drilled(cube).signedVolume, 0.877541, accuracy: 1e-5)
    }
}
