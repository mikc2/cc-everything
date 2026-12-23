// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "spike",
  platforms: [.macOS("14.2")],
  dependencies: [
    .package(url: "https://github.com/moonshine-ai/moonshine-swift", exact: "0.1.6")
  ],
  targets: [
    .target(
      name: "CaptionKit",
      dependencies: [.product(name: "MoonshineVoice", package: "moonshine-swift")]
    ),
    .executableTarget(
      name: "captions",
      dependencies: ["CaptionKit"],
      linkerSettings: [
        // A bare command-line tool has no bundle, so the usage description that the
        // audio capture prompt needs is embedded in the binary.
        .unsafeFlags([
          "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
          "-Xlinker", "__info_plist",
          "-Xlinker", "\(Context.packageDirectory)/Info.plist",
        ])
      ]
    ),
    .testTarget(name: "CaptionKitTests", dependencies: ["CaptionKit"]),
  ]
)
