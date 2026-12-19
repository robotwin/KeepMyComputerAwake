// swift-tools-version: 6.0

import PackageDescription

let package = Package(
	name: "KeepAwake",
	platforms: [
		.macOS(.v13)
	],
	products: [
		.library(name: "KeepAwakeKit", targets: ["KeepAwakeKit"]),
		.executable(name: "keepawake", targets: ["keepawake"])
	],
	targets: [
		// 纯逻辑层：不依赖 AppKit，可在无 GUI 环境下完整测试。
		.target(
			name: "KeepAwakeKit",
			swiftSettings: [.swiftLanguageMode(.v6)]
		),
		// AppKit 外壳：仅负责渲染与系统集成。
		.executableTarget(
			name: "keepawake",
			dependencies: ["KeepAwakeKit"],
			swiftSettings: [.swiftLanguageMode(.v6)]
		),
		.testTarget(
			name: "KeepAwakeKitTests",
			dependencies: ["KeepAwakeKit"],
			swiftSettings: [.swiftLanguageMode(.v6)]
		)
	]
)
