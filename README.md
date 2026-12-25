# nicklockwood-Euclid

Building this package gives a work under the AGPL 3.0 (`LICENSE`) or under rule.codes' commercial licence, sold at https://rule.codes.

A fork of `nicklockwood/Euclid`. Not affiliated with `nicklockwood`.

The API of Nick Lockwood's [Euclid](https://github.com/nicklockwood/Euclid) 0.10.16, to be given over rule.codes' packages. This fork is in preparation. On rule.codes' packages stand its vectors, the trigonometry of its angles, the sRGB curve of its colours, the joining, cutting, hulls, sums and insets of its closed paths, the insets, triangles and convex pieces of its polygons, a polygon's split along a plane, the filling of closed paths, the inset of closed solids, and the reading and writing of STL, PLY, OBJ, MTL and OFF files. The rest is still the original's code.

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

Name the branch `main`: there are no version tags until rule.codes' packages have theirs. It builds with Swift 6.4. CocoaPods, Carthage and the Xcode project of the original are not part of this fork.

No rule.codes package depends on this one.

## What differs from Euclid

- test `EuclidTests.PathCSGTests.testPathBooleansPreserveCurvatureAndColors`: it cuts a circle of 16 corners with a square that only touches it, and asks for a corner that is not curved. The square takes nothing away, so the fork gives the circle back with its 16 curved corners. The original moves two of the corners by 1e-12 while it fills and cuts, and no longer sees that they are on the curve.
- test `EuclidTests.PLYImportTests.testCanonicalColorPropertiesTakePrecedenceOverDiffuseAliases`: its file declares a property as `uchar`, a whole number from 0 to 255, and gives it the values 0.9, 0.8 and 0.7. The PLY format has no such value, so the fork refuses the file.
- test `EuclidTests.RegressionTests.testMakeExtrudedTextWatertight` on macOS: it extrudes the word "Hello" along a curve, asks that the solid has open edges, and then repairs it. The fork's solid has none to begin with.
- test `EuclidTests.TextTests.testLowercaseTextFillDoesNotNeedDetessellation` on macOS: it asks for 206 triangles in the filled word "hello". The original adds corners on the outline of a letter with a hole. The fork uses only the letter's own corners and needs 202 for the same area.
- test `EuclidTests.TextTests.testLowercaseEFillHasNoScanlineArtifacts` on macOS: it asks for 88 triangles in both sides of a filled "e". The fork needs 86, for the same reason.

## License

This package's own code is under AGPL 3.0 only, in `LICENSE`. rule.codes sells a commercial licence for it at https://rule.codes. The sources, the tests and the documentation that come from the original are Nick Lockwood's and Euclid's contributors', under the MIT licence in `LICENSE-MIT`. Each file that comes from the original keeps its header.
