#pragma once
#include "node.hpp"
#include <functional>
#include <map>
#include <memory>
#include <optional>

namespace csign {

// type 1 = SHA-1, 2 = SHA-256
Result<Bytes> digest(int type, const uint8_t* p, size_t n);
// SHA-1 and SHA-256 of a node's contents, computed while streaming it (the node is not loaded into memory).
Status digestNode(Node& n, Bytes& sha1, Bytes& sha256);

inline Result<Bytes> digest(int type, const Bytes& b) {
	return digest(type, b.data(), b.size()); 
}

// Signing certificate + private key. A default-constructed Identity is ad-hoc.
class Identity {
public:
	static Identity adhoc() { 
		return Identity(); 
	}
	
	static Result<Identity> fromP12(const Bytes& p12, const std::string& password);
	static Result<Identity> fromPem(const Bytes& cert, const Bytes& key, const std::string& password);
	
	bool isAdhoc() const { 
		return !impl_; 
	}
	
	std::string teamId() const;
	Bytes certDer() const;

	Result<Bytes> cms(const Bytes& content, const std::vector<Bytes>& cdHashes, const Bytes& sha256CdHash) const;
	
	struct Impl;
private:
	std::shared_ptr<Impl> impl_;
};

struct Profile {
	Bytes raw;
	Value plist;
	
	static Result<Profile> load(const Bytes& mobileprovision);
	
	std::string teamId() const { 
		const Value& t = plist["TeamIdentifier"]; 
		return t.a.empty() ? "" : t.a[0].s; 
	}
	
	const Value& entitlements() const { 
		return plist["Entitlements"]; 
	}
	
	// against the profile's application-identifier, wildcards allowed
	bool matches(const std::string& bundleId) const;
	
	// the application-identifier names exactly this bundle id
	bool matchesExactly(const std::string& bundleId) const;
	
	// is the certificate listed in the profile
	bool allows(const Bytes& certDer) const;
};

struct LoadEdits {
	std::vector<std::string> remove;
	std::function<std::string(const std::string&)> rewrite;
	std::vector<std::string> addWeak;
};

Result<size_t> editLoadCommands(Bytes& file, const LoadEdits& edits);

// "/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate"
// vvv
// "@rpath/CydiaSubstrate.framework/CydiaSubstrate"
std::string rpathForLibraryFrameworks(const std::string& path);

struct MachOSign {
	const Identity* id = nullptr;
	std::string identifier, teamId;
	Value entitlements;
	Bytes infoPlist, codeResources;
	const LoadEdits* loads = nullptr;
	uint32_t sdkVersion = 0;
	bool fixSlices = false;
	unsigned threads = 1;

	struct Unchanged { size_t head = 0, tail = 0; };
	Unchanged* unchanged = nullptr;
};

bool isMachO(const Bytes& file);

struct MachOInfo {
	std::string arch;					// arm64, arm64e, armv7, x86_64
	std::string platform;				// iOS, macOS
	std::string minOS, sdk;				// e.g. "14.0", "17.4"
	std::vector<std::string> dylibs;	// LC_LOAD_DYLIB entries
	std::vector<std::string> rpaths;	// LC_RPATH entries
	std::string signerIdentity;		// signer certificate common name, when present
	Value entitlements;				// entitlements from this slice
};


Result<std::vector<MachOInfo>> inspectMachO(const Bytes& file);

Result<uint32_t> parseVersion(const std::string& text);

std::string versionString(uint32_t packed);

Result<size_t> patchSdkVersion(Bytes& file, uint32_t packedVersion);

Result<bool> fixArm64eSlices(Bytes& file);

Result<Bytes> signMachO(const Bytes& file, const MachOSign& p, Bytes* cdHash = nullptr);

Status signMachOInPlace(Bytes& file, const MachOSign& p, Bytes* cdHash = nullptr);

Result<Value> readEntitlements(const Bytes& file, bool strict = false);

struct SignOptions {
	Identity identity;
	std::vector<Profile> profiles;
	std::optional<Value> entitlements;
	bool embedProfiles = true;
	bool mergeEntitlements = false;
	std::string bundleId, bundleName, bundleVersion;
	std::string identifier;
	unsigned threads = 0;

	ZipStream* stream = nullptr;
	size_t memoryLimit = size_t(256) << 20;

	std::vector<PlistEdit> infoEdits;
	Bytes iconPng;
	std::string iconName = "CSIcon";
	bool removeExtensions = false;
	bool removeWatch = false;

	std::vector<std::string> injectPaths;
	bool injectExtensions = false;
	std::map<std::string, std::string> dylibRewrites;
	std::vector<std::string> removeDylibs;

	uint32_t sdkVersion = 0;
	bool fixSlices = false;
	std::function<void(const std::string&)> log;
	std::function<void(double)> progress;

	void setLogCallback(void (*callback)(std::string)) {
		log = callback;
	}

	void setProgressCallback(void (*callback)(double)) {
		progress = callback;
	}
};

Status sign(Package& pkg, const SignOptions& opts);

#ifdef __BLOCKS__
inline Status sign(Package& pkg, SignOptions opts, void (^progress)(double)) {
	opts.progress = [progress](double value) { progress(value); };
	return sign(pkg, opts);
}
#endif

}  // namespace csign
