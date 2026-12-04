// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.
import PackageDescription

let package = Package(
	name: "CsignKit",
	platforms: [
		.iOS(.v13),
		.macOS(.v10_15),
		.tvOS(.v13),
		.watchOS(.v6),
	],
	products: [
		.library(
			name: "CsignKit",
			targets: ["CsignKit"]
		)
	],
	dependencies: [
		.package(url: "https://github.com/krzyzanowskim/OpenSSL", from: "3.3.3001")
	],
	targets: [
		.target(
			name: "CsignKit",
			dependencies: [
				.product(name: "OpenSSL", package: "OpenSSL")
			],
			path: ".",
			exclude: [
				"src/main.cpp",
				"CMakeLists.txt",
				"embedded"
			],
			sources: [
				"src/appinfo.cpp",
				"src/crypto.cpp",
				"src/macho.cpp",
				"src/node.cpp",
				"src/plist.cpp",
				"src/png.cpp",
				"src/signer.cpp"
			],
			publicHeadersPath: "include",
			cxxSettings: [
				.headerSearchPath("include"),
				.unsafeFlags([
					"-std=c++17",
					"-stdlib=libc++",
					"-xc++",
					"-fno-exceptions",
				]),
			],
			linkerSettings: [
				.linkedFramework("OpenSSL")
			]
		)
	],
	cxxLanguageStandard: .cxx17
)
