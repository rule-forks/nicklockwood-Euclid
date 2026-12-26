import Euclid
import Foundation

/// What a set of faces measures, by formulas of its own and not by those of the package.
struct Measure {
    var volume = 0.0
    var area = 0.0
    var low = Vector(.infinity, .infinity, .infinity)
    var high = Vector(-.infinity, -.infinity, -.infinity)

    init(_ faces: [[Vector]]) {
        for face in faces {
            var across = Vector.zero
            for index in face.indices.dropFirst(2) {
                volume += face[0].dot(face[index - 1].cross(face[index])) / 6
                across += (face[index - 1] - face[0]).cross(face[index] - face[0])
            }
            area += across.length / 2
            for corner in face {
                low = Vector(min(low.x, corner.x), min(low.y, corner.y), min(low.z, corner.z))
                high = Vector(max(high.x, corner.x), max(high.y, corner.y), max(high.z, corner.z))
            }
        }
    }

    /// How often the faces go round a point, by the angle under which it sees them.
    static func turns(of faces: [[Vector]], round point: Vector) -> Double {
        var angle = 0.0
        for face in faces {
            let seen = face.map { $0 - point }
            for index in seen.indices.dropFirst(2) {
                let (a, b, c) = (seen[0], seen[index - 1], seen[index])
                let (x, y, z) = (a.length, b.length, c.length)
                angle += 2 * atan2(a.dot(b.cross(c)), x * y * z + a.dot(b) * z + b.dot(c) * x + c.dot(a) * y)
            }
        }
        return angle / (4 * .pi)
    }
}
