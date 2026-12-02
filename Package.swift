// swift-tools-version:5.9
import PackageDescription

// Info.plist is embedded in the binary, so `swift run` also gets
// access to http:// and the local network (Home Assistant).
let infoPlist = Context.packageDirectory + "/Resources/Info.plist"

let package = Package(
    name: "Dokko",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "Dokko", targets: ["Dokko"])],
    targets: [
        .executableTarget(
            name: "Dokko",
            path: "Sources/Dokko",
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
                              "-Xlinker", "__info_plist", "-Xlinker", infoPlist])
            ]
        )
    ]
)
