# nicklockwood-Euclid

Building this package gives a work under the AGPL 3.0 (`LICENSE`) or under rule.codes' commercial licence, sold at https://rule.codes.

A fork of `nicklockwood/Euclid`. Not affiliated with `nicklockwood`.

The API of Nick Lockwood's [Euclid](https://github.com/nicklockwood/Euclid) 0.10.16, to be given over rule.codes' packages. This fork is in preparation. On rule.codes' packages stand its vectors, the trigonometry of its angles, the sRGB curve of its colours, the joining, cutting, hulls, sums and insets of its closed paths, the insets, triangles and convex pieces of its polygons, a polygon's split along a plane, the filling of closed paths, the inset of closed solids, the joining, cutting and intersecting of meshes, their parts in front of a plane or outside of another mesh, convex hulls and Minkowski sums, and the reading and writing of STL, PLY, OBJ, MTL and OFF files. The rest is still the original's code.

Code that is written against the original builds against this package when its manifest changes the lines below. The module is still `Euclid`, and the original's own tests pass against it on Linux and macOS, except those listed under What differs.

```swift
// The original
.package(url: "https://github.com/nicklockwood/Euclid.git", from: "0.10.16")
.product(name: "Euclid", package: "Euclid")

// This fork
.package(url: "https://github.com/rule-forks/nicklockwood-Euclid", branch: "main")
.product(name: "Euclid", package: "nicklockwood-Euclid")
```

On Apple platforms the manifest also declares at least version 27 for each platform it builds for, because this package does:

```swift
platforms: [.macOS("27.0"), .iOS("27.0")]
```

SwiftPM names a package by the last part of its URL, so the `package:` name changes in every product the manifest takes from it. A target that takes the original by the name `"Euclid"` alone also changes to `.product(…)` as above: SwiftPM accepts the short name only where the package has the product's name.

Where another dependency still takes the original, the root package also sets a mirror, with the original's URL exactly as that dependency writes it, `.git` included:

```sh
swift package config set-mirror --original https://github.com/nicklockwood/Euclid.git --mirror https://github.com/rule-forks/nicklockwood-Euclid
```

This works for a dependency that writes `.product(name: "Euclid", package: "Euclid")`. It does not work for one that writes `"Euclid"` alone, because SwiftPM then finds no package of that name; that dependency must change its manifest first. Without a mirror SwiftPM refuses two packages with the same module.

On Apple platforms a mirror helps only where the package that takes the original declares version 27 too: SwiftPM refuses a package that depends on one with a higher minimum version than its own. Most libraries declare a lower one, and such a library needs a fork of its own before it can stand beside this one there. Linux has no such limit.

Name the branch `main`: there are no version tags until rule.codes' packages have theirs. It builds with Swift 6.4. CocoaPods, Carthage and the Xcode project of the original are not part of this fork.

No rule.codes package depends on this one.

## What differs from Euclid

- test `EuclidTests.LineSegmentCSGTests.testClipAdjoiningSegmentsToSphere`: it asks for a line outside a sphere in three pieces, one of which is 1e-16 long. The fork gives the line in one piece, with the same ends.
- test `EuclidTests.MeshCSGTests.testIntersectionOfAdjacentBoxes`: two boxes that only touch share no volume. The original gives a flat face, and the comment in its test says that this should probably be empty. The fork's result is empty.
- test `EuclidTests.MeshCSGTests.testSubtractIsDeterministic`: it asks for 188 faces. The fork needs 176 for the same volume, and its solid is closed, where the original's has 408 open edges.
- test `EuclidTests.MeshCSGTests.testUnionIsDeterministic`: it asks for 236 faces. The fork needs 224 for the same volume, and its solid is closed, where the original's has 408 open edges.
- test `EuclidTests.MeshCSGTests.testXorIsDeterministic`: it asks for 322 faces. The fork needs 310 for the same volume, and its solid is closed, where the original's has 364 open edges.
- test `EuclidTests.MeshTests.testMakeWatertightIsDeterministic`: it asks that a cube without a sphere has open edges, and counts the triangles before and after their repair. The fork's solid is closed to begin with.
- test `EuclidTests.PathCSGTests.testPathBooleansPreserveCurvatureAndColors`: it cuts a circle of 16 corners with a square that only touches it, and asks for a corner that is not curved. The square takes nothing away, so the fork gives the circle back with its 16 curved corners. The original moves two of the corners by 1e-12 while it fills and cuts, and no longer sees that they are on the curve.
- test `EuclidTests.PLYImportTests.testCanonicalColorPropertiesTakePrecedenceOverDiffuseAliases`: its file declares a property as `uchar`, a whole number from 0 to 255, and gives it the values 0.9, 0.8 and 0.7. The PLY format has no such value, so the fork refuses the file.
- test `EuclidTests.PolygonTests.testWatertightMeshDetesselated`: it asks for 1330 faces in a cube without a sphere, and 939 after they are joined. The fork needs 1168 and 844 for the same volume.
- test `EuclidTests.RegressionTests.testMakeDifferenceWatertight`: it asks that a ring without a sphere has open edges, and then repairs it. The fork's solid is closed to begin with, with 2817 faces for 2886.
- test `EuclidTests.RegressionTests.testMakeDifferenceWatertight2`: it asks the same of a pot. The fork's solid is closed to begin with.
- test `EuclidTests.RegressionTests.testMakeExtrudedTextWatertight` on macOS: it extrudes the word "Hello" along a curve, asks that the solid has open edges, and then repairs it. The fork's solid has none to begin with.
- test `EuclidTests.RegressionTests.testMakeExtrudedTextWatertight2` on macOS: it sweeps the words "Hello World!" round a circle, takes a box away, asks that the rest has open edges, and then repairs it. The fork's solid is closed to begin with, and has the volume that the box leaves.
- test `EuclidTests.MeshTests.testMakeExtrudedTextWatertight` on macOS: it asks the same of letters that are swept one by one and then joined.
- test `EuclidTests.MeshTests.testMakeCompoundExtrudedTextWatertight` on macOS: it asks the same of letters that are swept as one path.
- test `EuclidTests.TextTests.testLowercaseTextFillDoesNotNeedDetessellation` on macOS: it asks for 206 triangles in the filled word "hello". The original adds corners on the outline of a letter with a hole. The fork uses only the letter's own corners and needs 202 for the same area.
- test `EuclidTests.TextTests.testLowercaseEFillHasNoScanlineArtifacts` on macOS: it asks for 88 triangles in both sides of a filled "e". The fork needs 86, for the same reason.

The folder `Tests/Same Input` gives the original and the fork the same 10,000 inputs, made from a seed: solids that are joined, cut, intersected and hulled, outlines, chains of three steps, and files. Volume, area, bounds and the text of the files are compared. These causes make a difference:

- input `a solid of another size than about one`: solids of a thousandth or of ten thousand units. What two solids share and what they fill together must add up to the two. In 1,500 random pairs the original missed that by more than a millionth 7 times, by up to 0.34 of a volume of about one, each time at ten thousand units. The fork missed it once, by 0.0003, with a solid that was not closed itself.
- input `a solid far from the origin`: the same, for solids thousands of their own size away.
- input `a solid with a cavity`: the symmetric difference must hold what two solids fill together less what they share. The original misses that in 19 of the 1,500 pairs, 17 of them with a hollow solid. The fork missed it in none.
- input `solids that touch`: they share no volume where they only touch. The original gives the flat face between them as part of the result, the fork does not.
- input `a result combined with the solid it was made from`: a solid that is cut and then joined with itself is itself again, and so on. Of 175 such steps with a known answer, with the same solids for both, the original missed it in 33 and the fork in none.
- input `an inset that uses up a part of the outline`: the original moves each corner by itself, and gives a wrong area once sides cross. Against the geometry library GEOS it was wrong in 298 of 1,500 insets, and the fork in none.
- input `a filled outline with an inward corner`: the face has the same corners, listed from another one, and a ring is cut open in another place. So the lines of a file stand in another order.

In 100,000 inputs, 16 more differ for none of these causes: sums of outlines, thin tips where two outlines meet, and solids that are combined by symmetric difference. In 15 of them the fork gives what the libraries GEOS and Manifold give, and the original is off by up to 0.12. The last one differs by one millionth, the step to which the test rounds.

What is not compared there, because it is never the same:

- In 120 random chains of ten steps, every third on the result before the last one, each of the fork's 1,200 results is closed. None has more than twice the faces of the original's, and the longest step took half a second.
- The fork's results are closed: 8,997 of 9,000 joins, cuts, hulls and other results of solids, where the original has 5,994. The three others come from a solid that was not closed itself.
- The number of faces of a result is another in most cases, and about one percent larger in all together. A hull has 13 percent fewer. An outline has fewer corners, because a corner on a straight side is left out unless it has a colour of its own.
- A polygon with an inward corner stays whole when a plane cuts it. The original gives convex pieces. `tessellate()` gives another number of pieces, mostly a smaller one.
- An outline without a colour does not take away the colours of the outline it is combined with.
- An inset of a closed solid by more than half the thickness of a wall is the part that is left, or empty. The original gives a wrong volume for some: for 19 of 161 random rings, against GEOS. The fork gave the right one for 170 of 170 stars and rings.
- A corner of an inset outline that would reach further than 1,000 times the distance is cut off.
- Files are read as their formats say. An OFF file whose keyword is in lowercase or that states no number of edges is refused, and so is a PLY file with an unknown line in its header. An OBJ face that gives a texture place or a normal to some of its corners only, or one that does not exist, keeps its shape and loses these for all its corners. An empty mesh is written with fewer empty lines.

Where the fork is worse, and a repair is planned:

- Joining or cutting two small solids takes about 25 to 35 times as long, 3 to 6 milliseconds for 0.1 to 0.2. The fork cuts with exact numbers, so that its results are closed.
- An inset by more than half the thickness of a wall takes longer. Of 1,199 random solids the slowest took 28 seconds, a turned one with a waist, and most took less than a tenth of a second.

## License

This package's own code is under AGPL 3.0 only, in `LICENSE`. rule.codes sells a commercial licence for it at https://rule.codes. The sources, the tests and the documentation that come from the original are Nick Lockwood's and Euclid's contributors', under the MIT licence in `LICENSE-MIT`. Each file that comes from the original keeps its header.
