import Euclid
import Foundation

extension Pair {
    typealias Operation = (name: String, run: (Pair) throws -> String)

    static let combinations: [(name: String, run: (Mesh, Mesh) -> Mesh)] = [
        ("join", { $0.union($1) }),
        ("cut away", { $0.subtracting($1) }),
        ("intersect", { $0.intersection($1) }),
        ("symmetric difference", { $0.symmetricDifference($1) }),
    ]

    static let outlines: [(name: String, run: (Path, Path) -> Path?)] = [
        ("join outlines", { $0.union($1) }),
        ("cut an outline away", { $0.subtracting($1) }),
        ("intersect outlines", { $0.intersection($1) }),
        ("symmetric difference of outlines", { $0.symmetricDifference($1) }),
        ("hull of outlines", { $0.convexHull(with: $1) }),
    ]

    static var operations: [Operation] {
        [
            (Subject.solids, combined + cut), (.steps, [("three steps", { $0.chained })]), (.files, [("write files", { $0.files })]),
            (.outlines, flat),
        ].flatMap { subject, operations in
            operations.map { name, run in (name, { $0.subject == subject ? try run($0) : "" }) }
        }
    }

    private static var combined: [Operation] {
        combinations.map { name, run in
            (name, { pair in
                let (a, b) = pair.solids
                return pair.measured(run(a, b))
            })
        }
    }

    private static let cut: [Operation] = [
        ("cut along a plane", { $0.measured($0.solids.0.clipped(to: $0.cut, fill: Color.red)) }),
        ("hull", { $0.measured($0.solids.0.convexHull(with: $0.solids.1)) }),
        ("cut a surface by a solid", { $0.measured($0.solids.0.clipped(to: $0.solids.1)) }),
    ]

    private static var flat: [Operation] {
        let two: [Operation] = outlines.map { name, run in
            (name, { pair in measured(run(pair.first.path, pair.second.path)) })
        }
        return two + [
            ("inset an outline", { measured($0.first.path.inset(by: $0.distance)) }),
            ("add outlines", { measured($0.first.path.minkowskiSum(with: .square(size: 0.2))) }),
        ]
    }

    /// Three steps, each on the result before it. The last one takes that result and the one before it.
    private var chained: String {
        var results = [chain[0].mesh]
        for (index, step) in steps.enumerated() {
            let other = index + 1 < chain.count ? chain[index + 1].mesh : results[results.count - 2]
            results.append(Self.combinations[step].run(results[results.count - 1], other))
        }
        return results.map { Self.text(Measure($0.polygons.map { $0.vertices.map(\.position) })) }.joined(separator: "\n")
    }

    private var files: String {
        let mesh = a.mesh
        return [mesh.objString(), mesh.stlString(name: "a"), mesh.plyString(), mesh.offString()].joined(separator: "\n")
    }

    func measured(_ mesh: Mesh) -> String { Self.text(Measure(reset(mesh))) }

    /// The area that an outline fills, and its bounds: how many corners it has is not compared.
    static func measured(_ path: Path?) -> String {
        guard let path else { return "nothing" }
        return text(Measure(Mesh.fill(path, faces: .front).polygons.map { $0.vertices.map(\.position) }))
    }

    static func text(_ measure: Measure) -> String {
        let bounds = measure.area == 0 ? [] : [measure.low, measure.high].flatMap { [$0.x, $0.y, $0.z] }
        return ([measure.volume, measure.area] + bounds).map(rounded).joined(separator: " ")
    }

    /// A number in steps of a millionth. The steps are moved by an odd part, for sizes on the grid of quarters end on a step.
    static func rounded(_ value: Double) -> String { String(Int((value * 1e6 + 0.381966).rounded(.down))) }
}
