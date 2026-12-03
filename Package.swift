// swift-tools-version:5.9
// Builds the games' rules and bots without the iPhone parts, so they can be
// compiled and play-tested on any machine, including Linux.
import PackageDescription

let package = Package(
    name: "GameRoomCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "GameRoomCore", targets: ["GameRoomCore"])],
    targets: [
        .target(name: "GameRoomCore", path: "GameRoom/Core"),
        .executableTarget(name: "GameRoomSim", dependencies: ["GameRoomCore"], path: "Tests/GameRoomSim"),
    ]
)
