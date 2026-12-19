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
	targets: [
		.target(
			name: "CsignKit",
			path: ".",
			exclude: [
				"src/main.cpp",
				"CMakeLists.txt",
				"embedded",
				"tests"
			],
			sources: [
				"src/appinfo.cpp",
				"src/crypto.cpp",
				"src/crypto/x509.cpp",
				"src/crypto/pkcs12.cpp",
				"src/crypto/backend_apple.cpp",
				"src/crypto/backend_openssl.cpp",
				"src/macho.cpp",
				"src/node.cpp",
				"src/plist.cpp",
				"src/png.cpp",
				"src/signer.cpp"
			],
			publicHeadersPath: "include",
			cxxSettings: [
				.define("CSIGN_USE_OPENSSL", .when(platforms: [.linux, .android, .windows])),
				.unsafeFlags(["-fno-exceptions"])
			],
			linkerSettings: [
				.linkedFramework("Security", .when(platforms: [.iOS, .macOS, .tvOS, .watchOS])),
				.linkedFramework("CoreFoundation", .when(platforms: [.iOS, .macOS, .tvOS, .watchOS])),
				.linkedLibrary("crypto", .when(platforms: [.linux, .android, .windows])),
				.linkedLibrary("z")
			]
		)
	],
	cxxLanguageStandard: .cxx17
)
