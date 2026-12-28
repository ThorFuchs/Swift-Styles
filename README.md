# Swift-Styles

**Swift-Styles is now [Swift-Style-Engine](https://github.com/ThorFuchs/Swift-Style-Engine).** Development, documentation and issues continue there.

This repository stays for packages that still ask for the old name. From 1.3.0 on it holds no code of its own. It passes on the products of Swift-Style-Engine 2.x under the same names, including the trait `FontResolution`.

## Moving to the new name

```swift
.package(url: "https://github.com/ThorFuchs/Swift-Style-Engine.git", from: "2.0.0"),

.product(name: "DocumentStyles", package: "Swift-Style-Engine"),
```

Your `import` lines, your code and your style files stay as they are.

## If SwiftPM reports `multiple similar targets`

One package in your graph asks for Swift-Styles and another for Swift-Style-Engine, and Swift-Styles is still at 1.2.0 or older. Update it to 1.3.0 with `swift package update`. If a package holds it below 1.3.0, that package needs an update first.

The versions up to 1.2.0 stay available with their [release notes](Docs/Releases) and documentation at their tags.

## Xcode

Building with Xcode needs Xcode 27 or newer while a project resolves Swift-Styles 1.3 and Swift-Style-Engine. Xcode 26.6 stops with `PIFLoader: GUID … has already been registered`, because both packages offer products with the same names. `swift build` and `swift test` work with older versions too. Once no package in your project asks for Swift-Styles, the limit is gone.
