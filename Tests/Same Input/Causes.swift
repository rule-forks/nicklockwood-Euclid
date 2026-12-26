import Euclid

extension Pair {
    static let causes: [(name: String, without: (Pair) -> Pair)] = [
        ("a solid of another size than about one", { $0.changed { $0.scale = 1 } }),
        ("a solid far from the origin", { $0.changed { $0.place = .zero } }),
        ("a solid with a cavity", { $0.changed { pair in
            pair.a.fill()
            pair.b.fill()
            for index in pair.chain.indices { pair.chain[index].fill() }
        } }),
        ("solids that touch", { pair in
            guard pair.relation == .onGrid else { return pair }
            return pair.changed { $0.b.place += Vector(0.0137, 0.0231, 0.0179) }
        }),
        ("a result combined with the solid it was made from", { $0.changed { $0.chain.append($0.b) } }),
        ("an inset that uses up a part of the outline", { $0.changed { $0.distance /= 1000 } }),
        ("a filled outline with an inward corner", { $0.changed { pair in
            if pair.a.kind == .star || pair.a.kind == .ring { pair.a.kind = .cube }
        } }),
    ]

    private func changed(_ change: (inout Pair) -> Void) -> Pair {
        var pair = self
        change(&pair)
        return pair
    }
}

extension Solid {
    fileprivate mutating func fill() { if kind == .hollow { kind = .cube } }
}
