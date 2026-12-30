#pragma once
#include "sign.hpp"

namespace csign {

struct AppInfo {
	std::string name;				// CFBundleDisplayName, else CFBundleName, else the executable name
	std::string bundleId;			// CFBundleIdentifier
	std::string version;			// CFBundleShortVersionString
	std::string build;				// CFBundleVersion
	std::string executable;			// CFBundleExecutable
	std::string minOS;				// MinimumOSVersion (iOS) or LSMinimumSystemVersion (macOS)
	std::string bundlePath;			// path within the package
	Value info;						// Info.plist
	std::vector<MachOInfo> slices;
	std::vector<AppInfo> embeddedBundles;
	Bytes icon;
};

// .app
Result<AppInfo> readAppInfo(Bundle& app, bool withIcon = true, bool withEmbeddedBundles = true);
// .ipa, machO
Result<AppInfo> readAppInfo(Package& pkg, bool withIcon = true, bool withEmbeddedBundles = true);

Bytes findIcon(Bundle& app);

// Converts weird PNG bytes to a better format that Apple doesn't like using
Bytes normalizePng(const Bytes& png);
bool pngSize(const Bytes& png, uint32_t& width, uint32_t& height);

} // namespace csign
