import Euclid
public func drilled(_ mesh: Mesh) -> Mesh { mesh.subtracting(.cylinder(radius: 0.2, height: 2)) }
