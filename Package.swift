// swift-tools-version:5.9
import PackageDescription

// Info.plist is embedded in the binary, so `swift run` also gets
// access to http:// and the local network (Home Assistant).
let infoPlist = Context.packageDirectory + "/Resources/Info.plist"

let package = Package(
    name: "DockStudio",
    platforms: [.macOS(.v13)],
    // The program is called Dokko; the folder/target is still named DockStudio.
    products: [.executable(name: "Dokko", targets: ["DockStudio"])],
    targets: [
        .executableTarget(
            name: "DockStudio",
            path: "Sources/DockStudio",
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
                              "-Xlinker", "__info_plist", "-Xlinker", infoPlist])
            ]
        )
    ]
)
