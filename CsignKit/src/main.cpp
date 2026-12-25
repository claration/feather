#include "csign/appinfo.hpp"
#include "try.hpp"

#include <algorithm>
#include <cstring>
#include <filesystem>
#include <iostream>
#include <map>
#include <set>

using namespace csign;

static const char* USAGE = R"(Usage:

  csign sign <input> [options]
    input: .ipa, .app directory, or machO
  csign info <input> [--save-icon <png>]

Options:

  -o <FILE PATH>          Path to output modified contents
  -k <FILE PATH>          Path to private key PEM or P12
  -c <FILE PATH>          Path to Certificate PEM
  -p <PASSWORD>           Password for private key PEM or P12
  -m <FILE PATH>          Path to Provisioning profile (repeatable)
                            One profile is used for every bundle; with several, each .app/.appex/.xpc takes the profile whose
                            application ID equals its bundle ID exactly (wildcards never count), and if any bundle has no
                            exact match the first profile is used for all of them
                            without -m, the profile embedded in the main app is used
  -e <FILE PATH>          Path to entitlements
  -a                      Enable adhoc signing
  -b <ID>                 Force custom bundle identifier
  -n <NAME>               Force display name
  -v <VERSION>            Force version
  -i <ID>                 Force identifier for machO
  --icon <FILE PATH>      Force app icon (iOS)
  --remove-extensions     Force remove plugins and extensions
  --remove-watch          Force remove watch apps
  --no-embed-profile      Exclude provisioning profile from being embedded while signing
  --merge-entitlements    Merge existing keychain groups into each selected profile's entitlements
                            -e still replaces the main bundle's entitlements without merging
  --sdk <version>         Force the SDK version
  --fix-slices            Fix arm64e slices of fat binaries with CPU_SUBTYPE_LIB64
  -z <0-9>                Set zip compression level (default 6)
  -j <count>              Set signing thread count
  -M <MB>                 Set approximate memory for executables held at once (default 256)

Info.plist:

  --set PATH=VALUE        Set or add a value; PATH keys are separated by '/', numbers index arrays
                          VALUE is a boolean for true/false, otherwise a string; use PATH:TYPE=VALUE with
                          TYPE string, bool, int, real or json for anything else, e.g.
                            --set UIRequiresFullScreen=true
                            --set MinimumOSVersion:string=14.0
                            --set 'UISupportedInterfaceOrientations:json=["UIInterfaceOrientationPortrait"]'
  --remove PATH           Remove a value, e.g. --remove UISupportedDevices

Tweaks:

  --inject <FILE PATH>       Add a dylib, framework or resource bundle (repeatable)
  --inject-appex             Force injecting into app extensions
  --rewrite-dylib OLD=NEW    Rewrite another dylib path in binaries (repeatable)
  --remove-dylib OLD         Delete a load command (repeatable)
)";

struct Args {
	std::string cmd, input, output, key, cert, pass, ents, bundleId, name, version, ident;
	std::vector<std::string> profiles;
	std::vector<PlistEdit> edits;
	std::string iconPath, saveIcon, sdk;
	std::vector<std::string> inject, removeDylibs;
	std::map<std::string, std::string> rewrites;
	bool injectAppex = false;
	bool removeExtensions = false, removeWatch = false, fixSlices = false;
	bool adhoc = false;
	bool noEmbedProfile = false, mergeEntitlements = false;
	int level = 6;
	unsigned threads = 0;
	size_t memoryMB = 256;
};

static bool parseNumber(const std::string& text, unsigned long max, unsigned long& out) {
	if (text.empty()) 
		return false;
	
	unsigned long n = 0;
	
	for (char ch : text) {
		if (ch < '0' || ch > '9')
			return false;
		n = n * 10 + unsigned(ch - '0');
		if (n > max) 
			return false;
	}
	
	out = n;
	
	return true;
}

static Result<Args> parseArgs(int argc, char** argv) {
	static const std::set<std::string> valued = {
		"-o", "-k", "-c", "-p", "-m", "-e", "-b", "-n", "-v", "-i", "-z", "-M", "-j",
		"--set", "--remove", "--icon", "--save-icon", "--sdk", "--inject",
		"--remove-dylib", "--rewrite-dylib"
	};
	Args a;
	a.cmd = argv[1];
	a.input = argv[2];
	for (int i = 3; i < argc; i++) {
		std::string f = argv[i], v;
		if (valued.count(f)) {
			if (++i >= argc) return fail("missing value for " + f);
			v = argv[i];
		}
		unsigned long n = 0;
		if (f == "-o") a.output = v;
		else if (f == "-k") 
			a.key = v;
		else if (f == "-c") 
			a.cert = v;
		else if (f == "-p") 
			a.pass = v;
		else if (f == "-m") 
			a.profiles.push_back(v);
		else if (f == "-e") 
			a.ents = v;
		else if (f == "-b") 
			a.bundleId = v;
		else if (f == "-n") 
			a.name = v;
		else if (f == "-v") 
			a.version = v;
		else if (f == "-i") 
			a.ident = v;
		else if (f == "-z") {
			if (!parseNumber(v, 9, n)) 
				return fail("invalid compression level: " + v);
			a.level = int(n);
		}
		else if (f == "-M") {
			if (!parseNumber(v, 1ul << 30, n) || n == 0) 
				return fail("invalid memory limit: " + v);
			a.memoryMB = n;
		}
		else if (f == "-j") {
			if (!parseNumber(v, 1024, n) || n == 0) 
				return fail("invalid thread count: " + v);
			a.threads = static_cast<unsigned>(n);
		}
		else if (f == "-a") a.adhoc = true;
		else if (f == "--no-embed-profile") a.noEmbedProfile = true;
		else if (f == "--merge-entitlements") a.mergeEntitlements = true;
		else if (f == "--set") {
			CS_ASSIGN(PlistEdit edit, PlistEdit::parse(v));
			a.edits.push_back(std::move(edit));
		}
		else if (f == "--remove") 
			a.edits.push_back(PlistEdit::del(v));
		else if (f == "--icon") 
			a.iconPath = v;
		else if (f == "--save-icon") 
			a.saveIcon = v;
		else if (f == "--remove-extensions") 
			a.removeExtensions = true;
		else if (f == "--remove-watch") 
			a.removeWatch = true;
		else if (f == "--sdk") 
			a.sdk = v;
		else if (f == "--fix-slices") 
			a.fixSlices = true;
		else if (f == "--inject") 
			a.inject.push_back(v);
		else if (f == "--inject-appex") 
			a.injectAppex = true;
		else if (f == "--remove-dylib") 
			a.removeDylibs.push_back(v);
		else if (f == "--rewrite-dylib") {
			size_t eq = v.find('=');
			if (eq == std::string::npos || eq == 0) return fail("expected OLD=NEW: " + v);
			a.rewrites[v.substr(0, eq)] = v.substr(eq + 1);
		}
		else return fail("unknown option " + f);
	}
	return a;
}

static Result<Identity> loadIdentity(const Args& a) {
	CS_ASSIGN(Bytes key, readFile(a.key));
	
	bool pem = std::string(key.begin(), key.end()).find("-----BEGIN") != std::string::npos;
	if (!pem)
		return Identity::fromP12(key, a.pass);
	
	if (a.cert.empty())
		return Identity::fromPem(key, key, a.pass);
	
	CS_ASSIGN(Bytes cert, readFile(a.cert));
	return Identity::fromPem(cert, key, a.pass);
}

static Status doSign(const Args& a) {
	SignOptions o;
	
	if (!a.adhoc && !a.key.empty()) {
		CS_ASSIGN(Identity identity, loadIdentity(a));
		o.identity = std::move(identity);
	}
	
	for (const std::string& path : a.profiles) {
		CS_ASSIGN(Bytes raw, readFile(path));
		CS_ASSIGN(Profile profile, Profile::load(raw));
		o.profiles.push_back(std::move(profile));
	}
	
	if (!a.ents.empty()) {
		CS_ASSIGN(Bytes raw, readFile(a.ents));
		CS_ASSIGN(Value entitlements, parsePlist(raw));
		o.entitlements = std::move(entitlements);
	}
	
	o.bundleId = a.bundleId;
	o.bundleName = a.name;
	o.bundleVersion = a.version;
	o.identifier = a.ident;
	o.threads = a.threads;
	o.memoryLimit = a.memoryMB << 20;
	o.embedProfiles = !a.noEmbedProfile;
	o.mergeEntitlements = a.mergeEntitlements;
	o.infoEdits = a.edits;
	
	if (!a.iconPath.empty()) {
		CS_ASSIGN(Bytes icon, readFile(a.iconPath));
		o.iconPng = std::move(icon);
	}
	
	o.removeExtensions = a.removeExtensions;
	o.removeWatch = a.removeWatch;
	
	if (!a.sdk.empty()) {
		CS_ASSIGN(uint32_t sdk, parseVersion(a.sdk));
		o.sdkVersion = sdk;
	}
	
	o.fixSlices = a.fixSlices;
	o.injectPaths = a.inject;
	o.injectExtensions = a.injectAppex;
	o.removeDylibs = a.removeDylibs;
	o.dylibRewrites = a.rewrites;
	o.log = [](const std::string& m) { std::cerr << m << "\n"; };
	
	const std::string output = a.output.empty() ? a.input : a.output;
	CS_ASSIGN(Package pkg, Package::open(a.input));
	
	if (pkg.kind == Package::Ipa) {
		ZipStream zip(output, a.level, a.threads);
		o.stream = &zip;
		CS_TRY(sign(pkg, o));
		CS_TRY(zip.finish());
		std::cerr << "wrote " << output << "\n";
	} else {
		CS_TRY(sign(pkg, o));
		CS_TRY(pkg.save(output, a.level, a.threads));
		std::cerr << "wrote " << output << "\n";
	}
	
	return Status();
}

static void printSlices(const std::vector<MachOInfo>& slices, const std::string& indent);

static Status printBundle(Bundle b, const AppInfo& info, const std::string& indent, bool embedded = false) {
	std::cout << indent << (b.dir.parent ? b.dir.path() : b.dir.name) << "  " << b.identifier() << "  " << b.version()
	<< "  exe=" << b.get("CFBundleExecutable")
	<< (b.root().find("_CodeSignature/CodeResources") ? "  [signed]" : "  [unsigned]") << "\n";
	
	if (Node* p = b.root().child(b.profileName())) {
		CS_TRY(p->load());
		CS_ASSIGN(Profile prof, Profile::load(p->data()));
		std::cout << indent << "  profile: " << prof.plist["Name"].str() << "  team=" << prof.teamId()
		<< "  expires=" << prof.plist["ExpirationDate"].str() << "\n";
	}
	
	if (embedded) printSlices(info.slices, indent + "  ");
	auto child = info.embeddedBundles.begin();
	for (Node* node : b.nested(true)) {
		if (child == info.embeddedBundles.end()) break;
		if (node->path() != child->bundlePath) continue;
		CS_TRY(printBundle(Bundle(*node), *child, indent + "  ", true));
		++child;
	}
	return Status();
}

static std::string describe(const Value& v) {
	switch (v.type) {
		case Value::Bool: 
			return v.i ? "true" : "false";
		case Value::Int: 
			return std::to_string(v.i);
		case Value::Real:
			return std::to_string(v.r);
		case Value::String:
		case Value::Date:
			return v.s;
		case Value::Data: 
			return "<" + std::to_string(v.d.size()) + " bytes>";
		case Value::Array: {
			std::string s = "[";
			for (size_t i = 0; i < v.a.size(); i++) s += (i ? ", " : "") + describe(v.a[i]);
			return s + "]";
		}
		case Value::Dict:
			return "{" + std::to_string(v.m.size()) + " keys}";
		default:
			return "";
	}
}

static void printSlices(const std::vector<MachOInfo>& slices, const std::string& indent) {
	for (const auto& s : slices) {
		std::cout << indent << s.arch << "  " << s.platform << " min " << s.minOS << " sdk " << s.sdk << "\n";
		if (!s.signerIdentity.empty()) std::cout << indent << "  signer  " << s.signerIdentity << "\n";
		for (const auto& kv : s.entitlements.m)
			std::cout << indent << "  entitlement " << kv.first << " = " << describe(kv.second) << "\n";
		for (const auto& d : s.dylibs) std::cout << indent << "  links   " << d << "\n";
		for (const auto& r : s.rpaths) std::cout << indent << "  rpath   " << r << "\n";
	}
}

static Status doInfo(const Args& a) {
	CS_ASSIGN(Package pkg, Package::open(a.input));
	CS_ASSIGN(AppInfo info, readAppInfo(pkg));
	
	Node* app = pkg.mainBundle();
	if (!app) {
		std::cout << pkg.root().name << ": " << (info.slices.empty() ? "not a bundle or Mach-O file" : "Mach-O binary") << "\n";
		printSlices(info.slices, "  ");
		return Status();
	}
	
	std::cout << "name:        " << info.name << "\n"
	<< "bundle id:   " << info.bundleId << "\n"
	<< "version:     " << info.version << (info.build.empty() ? "" : " (" + info.build + ")") << "\n"
	<< "executable:  " << info.executable << "\n"
	<< "min OS:      " << info.minOS << "\n"
	<< "icon:        " << (info.icon.empty() ? "none found" : std::to_string(info.icon.size()) + " bytes PNG") << "\n";
	
	std::cout << "architectures:\n";
	printSlices(info.slices, "  ");
	
	std::cout << "bundles:\n";
	CS_TRY(printBundle(Bundle(*app), info, "  "));
	if (!a.saveIcon.empty()) {
		if (info.icon.empty()) return fail("no loose icon PNG found (it may only exist in Assets.car)");
		CS_TRY(writeFile(a.saveIcon, info.icon));
		std::cout << "saved icon to " << a.saveIcon << "\n";
	}
	
	return Status();
}

int main(int argc, char** argv) {
	if (argc < 3) {
		std::cerr << USAGE;
		return 1;
	}
	
	Result<Args> parsed = parseArgs(argc, argv);
	
	if (!parsed.ok()) {
		std::cerr << "error: " << parsed.error << "\n";
		return 1;
	}
	
	const Args& a = parsed.value;
	Status status;
	
	if (a.cmd == "sign") {
		status = doSign(a);
	} else if (a.cmd == "info") {
		status = doInfo(a);
	} else {
		std::cerr << USAGE;
		return 1;
	}
	
	if (!status.ok()) {
		std::cerr << "error: " << status.error << "\n";
		return 1;
	}
	
	return 0;
}
