#include "csign/appinfo.hpp"
#include "try.hpp"

#include <algorithm>
#include <atomic>
#include <condition_variable>
#include <ctime>
#include <cstring>
#include <filesystem>
#include <functional>
#include <mutex>
#include <system_error>
#include <thread>

namespace csign {

namespace {

bool endsWith(const std::string& s, const std::string& x) {
	return s.size() >= x.size() && s.compare(s.size() - x.size(), x.size(), x) == 0;
}

bool startsWith(const std::string& s, const std::string& x) {
	return s.size() >= x.size() && s.compare(0, x.size(), x) == 0;
}

// Limits how many bytes of executables are held in memory at once. One oversized item is always admitted.
struct Budget {
	size_t limit = size_t(256) << 20;
	void acquire(size_t n) {
		std::unique_lock<std::mutex> lock(m);
		cv.wait(lock, [&] { return used == 0 || used + n <= limit; });
		used += n;
	}
	void release(size_t n) {
		{ std::lock_guard<std::mutex> lock(m); used -= n; }
		cv.notify_all();
	}
private:
	std::mutex m;
	std::condition_variable cv;
	size_t used = 0;
};

struct Lease {
	Budget& b;
	size_t n;
	Lease(Budget& b, size_t n) : b(b), n(n) { b.acquire(n); }
	~Lease() { b.release(n); }
};

struct Ctx {
	const SignOptions& o;
	Budget budget;
	LoadEdits mainLoads, extLoads; // removals / injected dylibs for the main executable and for app extensions
	std::mutex callbackMutex;
	size_t completed = 0, total = 0;
	
	void say(const std::string& m) {
		std::lock_guard<std::mutex> lock(callbackMutex);
		if (o.log) o.log(m);
	}
	
	// The node's contents are final; the output stream may write it now.
	Status finalized(Node& n) {
		if (o.stream) CS_TRY(o.stream->ready(n));
		if (o.progress) {
			std::lock_guard<std::mutex> lock(callbackMutex);
			o.progress(double(++completed) / total);
		}
		return Status();
	}
};

Status parallelFor(size_t count, unsigned threads, const std::function<Status(size_t)>& work) {
	if (!count) return Status();
	unsigned workers = std::min<size_t>(std::max(1u, threads), count);
	std::atomic<size_t> next{0};
	std::atomic<bool> failed{false};
	std::string error;
	std::mutex errorMutex;
	auto run = [&] {
		while (!failed) {
			size_t i = next.fetch_add(1);
			if (i >= count) break;
			Status result = work(i);
			if (!result.ok()) {
				std::lock_guard<std::mutex> lock(errorMutex);
				if (error.empty()) error = result.error;
				failed = true;
			}
		}
	};
	std::vector<std::thread> pool;
	for (unsigned i = 1; i < workers; ++i) pool.emplace_back(run);
	run();
	for (auto& t : pool) t.join();
	if (!error.empty()) return fail(error);
	return Status();
}

// iOS profiles name the app in "application-identifier", macOS profiles in "com.apple.application-identifier".
const char* const APPLICATION_IDENTIFIERS[] = {"application-identifier", "com.apple.application-identifier"};

// Wildcard profiles carry "TEAM.*" ids, but the signed entitlements need the concrete bundle id.
Value concretize(Value e, const std::string& bundleId) {
	for (const char* key : APPLICATION_IDENTIFIERS) {
		auto app = e.m.find(key);
		if (app != e.m.end() && endsWith(app->second.s, "*"))
			app->second.s = app->second.s.substr(0, app->second.s.find('.') + 1) + bundleId;
	}
	
	auto kc = e.m.find("keychain-access-groups");
	if (kc != e.m.end())
		for (auto& g : kc->second.a)
			if (endsWith(g.s, "*")) {
				g.s.pop_back();
				size_t dot = g.s.find('.');
				std::string prefix = dot == std::string::npos ? "" : g.s.substr(dot + 1);
				g.s += bundleId.rfind(prefix, 0) == 0 ? bundleId.substr(prefix.size()) : bundleId;
			}
	
	return e;
}

void replaceWildcards(Value& value, const std::string& bundleId) {
	if (value.type == Value::String) {
		size_t pos = 0;
		while ((pos = value.s.find('*', pos)) != std::string::npos) {
			value.s.replace(pos, 1, bundleId);
			pos += bundleId.size();
		}
	} else if (value.type == Value::Array) {
		for (auto& item : value.a) replaceWildcards(item, bundleId);
	} else if (value.type == Value::Dict) {
		for (auto& item : value.m) replaceWildcards(item.second, bundleId);
	}
}

Result<Value> mergeEntitlements(const Profile& profile, const std::string& bundleId, const Value& existing) {
	if (existing.type != Value::Null && existing.type != Value::Dict)
		return fail("existing entitlements are not a dictionary");
	
	Value merged = profile.entitlements();
	for (auto& item : merged.m)
		if (item.first != "com.apple.developer.associated-domains" && item.first != "application.identifier")
			replaceWildcards(item.second, bundleId);
	
	const Value& oldGroups = existing["keychain-access-groups"];
	if (oldGroups.type != Value::Null) {
		if (oldGroups.type != Value::Array) 
			return fail("existing keychain access groups are not an array");
		
		merged["keychain-access-groups"] = oldGroups;
	}
	
	auto groups = merged.m.find("keychain-access-groups");
	if (groups != merged.m.end()) {
		if (groups->second.type != Value::Array)
			return fail("keychain access groups are not an array");
		
		std::vector<Value> valid;
		for (const Value& group : groups->second.a) {
			if (group.type != Value::String) 
				return fail("keychain access group is not a string");
			
			const std::string& s = group.s;
			if (s.size() < 11 || s[10] != '.') continue;
			bool prefix = true;
			for (size_t i = 0; i < 10; ++i)
				if (!((s[i] >= 'A' && s[i] <= 'Z') || (s[i] >= '0' && s[i] <= '9'))) prefix = false;
			if (prefix) valid.emplace_back(profile.teamId() + "." + s.substr(11));
		}
		
		groups->second.a = std::move(valid);
	}
	
	return merged;
}

Value rule(double weight = 0, bool omit = false, bool optional = false, bool nested = false) {
	Value v = Value::dict();
	if (omit) v["omit"] = true;
	if (optional) v["optional"] = true;
	if (nested) v["nested"] = true;
	if (weight) v["weight"] = weight;
	return v;
}

Result<std::string> identifierRequirement(const std::string& identifier) {
	std::string result = "identifier \"";
	for (unsigned char ch : identifier) {
		if (ch < 32 || ch == 127) return fail("invalid control character in code identifier");
		if (ch == '"' || ch == '\\') result += '\\';
		result += char(ch);
	}
	return result + "\"";
}

// Nested code is only sealed by cdhash where the nested rule matches; anywhere else (e.g. Extensions/) the
// verifier walks into the bundle and expects every file to be listed, so such locations get their own rule.
bool inDefaultNestedDir(const std::string& path) {
	static const char* dirs[] = {"Frameworks/", "SharedFrameworks/", "PlugIns/", "Plug-ins/", "XPCServices/", "Helpers/",
		"MacOS/", "Library/Automator/", "Library/Spotlight/", "Library/LoginItems/"};
	for (auto d : dirs)
		if (path.compare(0, strlen(d), d) == 0) return true;
	return false;
}

std::string regexEscape(const std::string& s) {
	std::string o;
	for (char c : s) {
		if (strchr(".^$*+?()[]{}|\\", c)) o += '\\';
		o += c;
	}
	return o;
}

// `dir` is the bundle's resource root (see Bundle::root) and `exe` the executable's path below it. `macOS` selects the
// seal Apple's tools produce for macOS bundles; its rules differ from the ones of iOS bundles, and codesign refuses
// macOS bundles whose version 1 rules are not the standard "^Resources/" ones.
Result<Bytes> codeResources(Node& dir, 
							const std::string& exe,
							const std::map<std::string, 
							std::pair<Bytes, std::string>>& sealed, 
							unsigned threads, 
							bool macOS) 
{
	Value files = Value::dict(), files2 = Value::dict();
	struct Resource { std::string path; Node* node; Bytes sha1, sha256; };
	std::vector<Resource> resources;

	auto inV1Seal = [&](const std::string& r) { 
		return !macOS || startsWith(r, "Resources/") || r == "version.plist"; 
	};
	
	auto optionalLocalization = [&](const std::string& r) {
		return macOS && startsWith(r, "Resources/") && r.find(".lproj/") != std::string::npos && !startsWith(r, "Resources/Base.lproj/");
	};
	
	std::function<Status(Node&, const std::string&)> walk = [&](Node& d, const std::string& rel) -> Status {
		for (auto& c : d.children) {
			std::string r = rel + c->name;
			
			auto s = sealed.find(r);
			if (s != sealed.end()) {
				CS_ASSIGN(std::string requirement, identifierRequirement(s->second.second));
				files2[r]["cdhash"] = Value::data(s->second.first);
				files2[r]["requirement"] = std::move(requirement);
				continue;
			}
			
			if (c->isDir()) {
				// _MASReceipt is added by the Mac App Store after signing.
				const bool unsealed = rel.empty() && (c->name == "_CodeSignature" || (macOS && c->name == "_MASReceipt"));
				if (!unsealed) CS_TRY(walk(*c, r + "/"));
				continue;
			}
			
			// CodeResources at the root is the legacy copy of the seal that older macOS tools leave next to it.
			if (c->name == ".DS_Store" || r == exe || r == "Info.plist" || r == "PkgInfo" || endsWith(r, ".lproj/locversion.plist") ||
				(macOS && r == "CodeResources")) 
				continue;
			
			if (c->isLink()) {
				CS_TRY(c->load());
				const Bytes& t = c->data();
				Value link = Value::dict();
				link["symlink"] = std::string(t.begin(), t.end());
				if (inV1Seal(r)) files[r] = link;
				files2[r] = link;
				continue;
			}
			resources.push_back({r, c.get(), {}, {}});
		}
		return Status();
	};
	
	CS_TRY(walk(dir, ""));
	CS_TRY(parallelFor(resources.size(), threads, [&](size_t i) -> Status {
		Resource& resource = resources[i];
		return digestNode(*resource.node, resource.sha1, resource.sha256);
	}));
	
	for (auto& resource : resources) {
		const bool optional = optionalLocalization(resource.path);
		if (inV1Seal(resource.path)) {
			if (optional) {
				Value entry = Value::dict();
				entry["hash"] = Value::data(resource.sha1);
				entry["optional"] = true;
				files[resource.path] = entry;
			} else {
				files[resource.path] = Value::data(resource.sha1);
			}
		}
		files2[resource.path]["hash"] = Value::data(std::move(resource.sha1));
		files2[resource.path]["hash2"] = Value::data(std::move(resource.sha256));
		if (optional) files2[resource.path]["optional"] = true;
	}
	
	Value res = Value::dict();
	res["files"] = files;
	res["files2"] = files2;
	
	Value& r1 = res["rules"];
	Value& r2 = res["rules2"];
	if (macOS) {
		r1["^Resources/"] = true;
		r1["^Resources/.*\\.lproj/"] = rule(1000, false, true);
		r1["^Resources/.*\\.lproj/locversion.plist$"] = rule(1100, true);
		r1["^Resources/Base\\.lproj/"] = rule(1010);
		r1["^version.plist$"] = true;
		
		r2[".*\\.dSYM($|/)"] = rule(11);
		r2["^(.*/)?\\.DS_Store$"] = rule(2000, true);
		r2["^(Frameworks|SharedFrameworks|PlugIns|Plug-ins|XPCServices|Helpers|MacOS|Library/(Automator|Spotlight|LoginItems))/"] = rule(10, false, false, true);
		for (auto& kv : sealed)
			if (!inDefaultNestedDir(kv.first)) r2["^" + regexEscape(kv.first) + "(/|$)"] = rule(10000, false, false, true);
		r2["^.*"] = true;
		r2["^Info\\.plist$"] = rule(20, true);
		r2["^PkgInfo$"] = rule(20, true);
		r2["^Resources/"] = rule(20);
		r2["^Resources/.*\\.lproj/"] = rule(1000, false, true);
		r2["^Resources/.*\\.lproj/locversion.plist$"] = rule(1100, true);
		r2["^Resources/Base\\.lproj/"] = rule(1010);
		r2["^[^/]+$"] = rule(10, false, false, true);  // loose code next to the main executable
		r2["^embedded\\.provisionprofile$"] = rule(20);
		r2["^version\\.plist$"] = rule(20);
	} else {
		r1["^.*"] = true;
		r1["^.*\\.lproj/"] = rule(1000, false, true);
		r1["^.*\\.lproj/locversion.plist$"] = rule(1100, true);
		r1["^Base\\.lproj/"] = rule(1010);
		r1["^version.plist$"] = true;
		
		r2[".*\\.dSYM($|/)"] = rule(11);
		r2["^(.*/)?\\.DS_Store$"] = rule(2000, true);
		r2["^(Frameworks|SharedFrameworks|PlugIns|Plug-ins|XPCServices|Helpers|MacOS|Library/(Automator|Spotlight|LoginItems))/"] = rule(10000, false, false, true);
		for (auto& kv : sealed)
			if (!inDefaultNestedDir(kv.first)) r2["^" + regexEscape(kv.first) + "(/|$)"] = rule(10000, false, false, true);
		r2["^.*"] = true;
		r2["^Info\\.plist$"] = rule(20, true);
		r2["^PkgInfo$"] = rule(20, true);
		r2["^embedded\\.provisionprofile$"] = rule(20);
		r2["^version\\.plist$"] = rule(20);
		r2["^.*\\.lproj/"] = rule(1000, false, true);
		r2["^.*\\.lproj/locversion.plist$"] = rule(1100, true);
		r2["^Base\\.lproj/"] = rule(1010);
	}
	
	std::string xml = toXml(res);
	return Bytes(xml.begin(), xml.end());
}

Result<Bytes> signBinary(Ctx& c, Node& f, const std::string& identifier, const Value& ents,
						 const std::string& team, unsigned threads) {
	MachOSign ms;
	ms.id = &c.o.identity;
	ms.identifier = identifier;
	ms.teamId = team;
	ms.entitlements = ents;
	ms.threads = threads;
	ms.sdkVersion = c.o.sdkVersion;
	ms.fixSlices = c.o.fixSlices;
	MachOSign::Unchanged keep;
	ms.unchanged = &keep;
	Bytes cdhash;
	CS_ASSIGN(Bytes buf, f.take());  // signed in place; no second copy of the binary
	CS_TRY(signMachOInPlace(buf, ms, &cdhash));
	f.set(std::move(buf));
	f.spliceHead = keep.head;
	f.spliceTail = keep.tail;
	return cdhash;
}

// Copies a directory tree loaded from disk into the package. File contents stay on disk until they are needed.
Status copyTree(Node& from, Node& to) {
	for (auto& c : from.children) {
		Node* n = to.make(c->name, c->isDir());
		n->mode = c->mode;
		if (c->isDir()) {
			CS_TRY(copyTree(*c, *n));
		} else if (c->isLink()) {
			CS_TRY(c->load());
			n->set(c->data());
		} else {
			n->srcPath = c->srcPath;
			n->dirty = true;
		}
	}
	return Status();
}

// Applies the install-name / dependency rewrites to every Mach-O file below `dir`.
Status rewriteTree(Node& dir, const LoadEdits& edits) {
	for (auto& c : dir.children) {
		if (c->isDir()) { CS_TRY(rewriteTree(*c, edits)); continue; }
		if (c->isLink() || !isMachO(c->peek(8))) continue;
		Bytes data;
		if (c->srcPath.empty() || c->inMemory()) {
			CS_TRY(c->load());
			data = c->data();
		} else {
			CS_ASSIGN(Bytes contents, readFile(c->srcPath));
			data = std::move(contents);
		}
		Result<size_t> edited = editLoadCommands(data, edits);
		if (!edited.ok()) return fail(c->path() + ": " + edited.error);
		if (edited.value) c->set(std::move(data));
	}
	return Status();
}

Result<std::vector<std::string>> injectPaths(Ctx& c, Bundle& app) {
	if (c.o.injectPaths.empty()) return std::vector<std::string>();
	LoadEdits rewrite;
	rewrite.rewrite = [&](const std::string& path) {
		auto it = c.o.dylibRewrites.find(path);
		return it != c.o.dylibRewrites.end() ? it->second : rpathForLibraryFrameworks(path);
	};
	Node& appRoot = app.root();
	Node* frameworks = appRoot.child("Frameworks");
	
	std::vector<std::string> links;
	for (const std::string& input : c.o.injectPaths) {
		std::filesystem::path src = std::filesystem::path(input).lexically_normal();
		if (src.filename().empty()) src = src.parent_path();
		const std::string name = src.filename().string();
		c.say("injecting " + name);
		
		std::error_code ec;
		bool directory = std::filesystem::is_directory(src, ec);
		if (endsWith(name, ".bundle")) {
			if (!directory) return fail("expected a .bundle directory: " + input);
			CS_ASSIGN(Package source, Package::open(src.string()));
			if (appRoot.child(name)) CS_TRY(appRoot.removeDir(name));
			CS_TRY(copyTree(source.root(), *appRoot.make(name, true)));
			continue;
		}

		if (!frameworks) frameworks = appRoot.make("Frameworks", true);
		if (!frameworks->isDir()) return fail(appRoot.path() + "/Frameworks is not a directory");
		if (directory) {
			if (!endsWith(name, ".framework")) return fail("expected a .framework or .bundle directory: " + input);
			CS_ASSIGN(Package source, Package::open(src.string()));
			Bundle framework(source.root());
			if (!framework.infoNode()) return fail(name + " has no Info.plist");
			CS_ASSIGN(Value infoPlist, framework.info());
			const Value& infoValues = infoPlist;
			std::string exe = infoValues["CFBundleExecutable"].str();
			if (exe.empty()) exe = name.substr(0, name.size() - 10);
			Node* exeNode = framework.executable(exe);
			if (!exeNode || exeNode->isDir()) return fail(name + ": executable '" + exe + "' not found");
			if (frameworks->child(name)) CS_TRY(frameworks->removeDir(name));
			Node* dst = frameworks->make(name, true);
			CS_TRY(copyTree(source.root(), *dst));
			CS_TRY(rewriteTree(*dst, rewrite));
			links.push_back(framework.layout == Bundle::Versioned ? name + "/Versions/" + framework.root().name + "/" + exe
							: name + "/" + exe);
		} else {
			if (!endsWith(name, ".dylib")) return fail("expected a .dylib file, .framework or .bundle directory: " + input);
			CS_ASSIGN(Bytes data, readFile(src.string()));
			if (!isMachO(data)) return fail(name + " is not a Mach-O file");
			Result<size_t> edited = editLoadCommands(data, rewrite);
			if (!edited.ok()) return fail(name + ": " + edited.error);
			if (Node* old = frameworks->child(name)) {
				if (old->isDir()) CS_TRY(frameworks->removeDir(name));
				else CS_TRY(frameworks->removeFile(name));
			}
			Node* n = frameworks->make(name);
			n->mode = 0100755;
			n->set(std::move(data));
			links.push_back(name);
		}
	}
	return links;
}

struct Job {
	Node* node = nullptr;     // the bundle directory, or the binary itself for loose code
	Node* resRoot = nullptr;  // where the bundle's sealed files, _CodeSignature and profile live (see Bundle::root)
	Node* infoNode = nullptr;
	Node* exe = nullptr;
	Value info;
	bool edited = false, root = false;
	const Profile* profile = nullptr;
	std::string bundleId, exeName, exePath, profileName, team;  // exePath is relative to resRoot
	Bundle::Layout layout = Bundle::Flat;
	std::map<std::string, Job*> children;
	Bytes hash;
	unsigned level = 0;
};

bool acceptsProfile(const Node& dir) {
	return endsWith(dir.name, ".app") || endsWith(dir.name, ".appex") || endsWith(dir.name, ".xpc");
}

Status signJob(Ctx& c, Job& job, unsigned threads) {
	Node& dir = *job.node;
	c.say("signing " + (job.root ? dir.name : dir.path()));
	if (!job.infoNode) {
		Lease lease(c.budget, dir.size());
		CS_ASSIGN(Bytes hash, signBinary(c, dir, dir.name, Value(), job.team, threads));
		job.hash = std::move(hash);
		return c.finalized(dir);
	}
	std::map<std::string, std::pair<Bytes, std::string>> sealed;
	for (const auto& child : job.children)
		sealed[child.first] = {child.second->hash,
			child.second->infoNode ? child.second->bundleId : child.second->node->name};
	
	c.say("sealing " + dir.name);
	CS_ASSIGN(Bytes resources, codeResources(*job.resRoot, job.exePath, sealed, threads, job.layout != Bundle::Flat));
	Node* seal = job.resRoot->find("_CodeSignature/CodeResources"); // created by sign() before the work starts
	if (!seal) return fail(dir.path() + ": missing _CodeSignature/CodeResources");
	seal->set(resources);
	CS_TRY(c.finalized(*seal));
	
	// The executable is only needed in memory from here on; hashing the resources above never touches it.
	Lease lease(c.budget, job.exe->size());
	CS_TRY(job.exe->load());
	
	Value ents;
	if (job.profile) {
		if (c.o.mergeEntitlements && !(job.root && c.o.entitlements)) {
			CS_ASSIGN(Value existing, readEntitlements(job.exe->data(), true));
			CS_ASSIGN(Value merged, mergeEntitlements(*job.profile, job.bundleId, existing));
			ents = std::move(merged);
		} else {
			ents = concretize(job.profile->entitlements(), job.bundleId);
		}
	}
	
	if (job.root && c.o.entitlements) ents = *c.o.entitlements;
	if (ents.type != Value::Dict) {
		CS_ASSIGN(Value existing, readEntitlements(job.exe->data()));
		ents = std::move(existing);
	}
	
	CS_TRY(job.infoNode->load());
	
	MachOSign ms;
	ms.id = &c.o.identity;
	ms.identifier = job.bundleId;
	ms.teamId = job.team;
	ms.entitlements = ents;
	ms.infoPlist = job.infoNode->data();
	ms.codeResources = resources;
	if (job.root) ms.loads = &c.mainLoads;
	else if (c.o.injectExtensions && endsWith(dir.name, ".appex")) ms.loads = &c.extLoads;
	ms.threads = threads;
	ms.sdkVersion = c.o.sdkVersion;
	ms.fixSlices = c.o.fixSlices;
	MachOSign::Unchanged keep;
	ms.unchanged = &keep;
	c.say("signing " + dir.name + "/" + job.exePath);
	
	CS_ASSIGN(Bytes buf, job.exe->take()); // signed in place; no second copy of the binary
	
	Status signedBinary = signMachOInPlace(buf, ms, &job.hash);
	if (!signedBinary.ok()) 
		return fail(job.exe->path() + ": " + signedBinary.error);
	
	job.exe->set(std::move(buf));
	job.exe->spliceHead = keep.head;
	job.exe->spliceTail = keep.tail;
	
	return c.finalized(*job.exe);
}

Status runLevel(Ctx& c, const std::vector<Job*>& jobs, unsigned threads) {
	if (jobs.empty()) return Status();
	unsigned workers = std::min<unsigned>(std::max(1u, threads), static_cast<unsigned>(jobs.size()));
	unsigned perJob = std::max(1u, threads / workers);
	return parallelFor(jobs.size(), workers, [&](size_t i) { return signJob(c, *jobs[i], perJob); });
}

} // namespace

Result<Profile> Profile::load(const Bytes& raw) {
	std::string s(raw.begin(), raw.end());
	
	size_t a = s.find("<?xml"), b = s.rfind("</plist>");
	if (a == std::string::npos || b == std::string::npos || b < a) 
		return fail("not a provisioning profile");
	
	std::string xml = s.substr(a, b + 8 - a);
	Profile p;
	p.raw = raw;
	CS_ASSIGN(Value plist, parsePlist(Bytes(xml.begin(), xml.end())));
	p.plist = std::move(plist);
	return p;
}

namespace {

const Value& applicationIdentifier(const Value& entitlements) {
	const Value& ios = entitlements[APPLICATION_IDENTIFIERS[0]];
	return ios.type == Value::String ? ios : entitlements[APPLICATION_IDENTIFIERS[1]];
}

}  // namespace

bool Profile::matches(const std::string& bundleId) const {
	const Value& value = applicationIdentifier(entitlements());
	
	if (value.type != Value::String) 
		return false;
	
	const std::string& app = value.s;
	
	size_t dot = app.find('.');
	if (dot == std::string::npos || dot == 0 || dot + 1 == app.size())
		return false;
	
	std::string pat = app.substr(dot + 1);
	if (!pat.empty() && pat.back() == '*') 
		return bundleId.compare(0, pat.size() - 1, pat, 0, pat.size() - 1) == 0;
	
	return bundleId == pat;
}

bool Profile::matchesExactly(const std::string& bundleId) const {
	const Value& value = applicationIdentifier(entitlements());
	if (value.type != Value::String) 
		return false;
	
	size_t dot = value.s.find('.');
	if (dot == std::string::npos || dot == 0 || dot + 1 == value.s.size()) 
		return false;
	
	std::string id = value.s.substr(dot + 1);
	return id.find('*') == std::string::npos && id == bundleId;
}

bool Profile::allows(const Bytes& certDer) const {
	for (auto& c : plist["DeveloperCertificates"].a)
		if (c.d == certDer) return true;
	
	return false;
}

Status sign(Package& pkg, const SignOptions& o) {
	Ctx c{o};
	if (o.progress) o.progress(0.0);
	unsigned threads = o.threads ? o.threads : std::min(32u, std::max(1u, std::thread::hardware_concurrency()));
	
	if (pkg.kind == Package::File) {
		if (!o.profiles.empty()) 
			return fail("provisioning profiles require a bundle");
		if (!o.embedProfiles || o.mergeEntitlements) 
			return fail("profile options require a bundle");
		if (!o.injectPaths.empty() || !o.removeDylibs.empty()) 
			return fail("injection and load command removal require a bundle");
		
		Node& f = pkg.root();
		CS_TRY(f.load());
		
		if (!isMachO(f.data())) 
			return fail(f.name + " is not a Mach-O file");
		
		Value ents;
		if (o.entitlements) {
			ents = *o.entitlements;
		} else {
			CS_ASSIGN(Value existing, readEntitlements(f.data()));
			ents = std::move(existing);
		}
		
		c.say("signing " + f.name);
		CS_TRY(signBinary(c, f, o.identifier.empty() ? f.name : o.identifier, ents, o.identity.teamId(), threads));
		if (o.progress) o.progress(1.0);
		
		return Status();
	}
	
	Node* app = pkg.mainBundle();
	if (!app) 
		return fail("no .app bundle found");
	
	Bundle mainBundle(*app);
	Node& appRoot = mainBundle.root();

	if (o.removeExtensions) {
		for (const char* dir : {"PlugIns", "Extensions"})
			if (appRoot.child(dir)) { CS_TRY(appRoot.removeDir(dir)); c.say(std::string("removed ") + dir); }
	}
	
	if (o.removeWatch) {
		for (const char* dir : {"Watch", "com.apple.WatchPlaceholder"})
			if (appRoot.child(dir)) { CS_TRY(appRoot.removeDir(dir)); c.say(std::string("removed ") + dir); }
	}
	
	for (const std::string& path : o.removeDylibs) {
		c.mainLoads.remove.push_back(path);
		if (o.injectExtensions) c.extLoads.remove.push_back(path);
	}
	
	CS_ASSIGN(std::vector<std::string> injected, injectPaths(c, mainBundle));  // placed and rewritten before anything is signed
	// The executable sits in Contents/MacOS on macOS, so Frameworks/ is one level up, and four for an extension in PlugIns/.
	const bool macOS = mainBundle.layout == Bundle::Contents;
	for (const std::string& link : injected) {
		c.mainLoads.addWeak.push_back((macOS ? "@executable_path/../Frameworks/" : "@executable_path/Frameworks/") + link);
		c.extLoads.addWeak.push_back((macOS ? "@executable_path/../../../../Frameworks/" : "@executable_path/../../Frameworks/") + link);
	}
	
	Node* rootInfo = mainBundle.infoNode();
	if (!rootInfo) 
		return fail(app->name + ": missing Info.plist");
	
	std::vector<const Profile*> given;
	for (const Profile& p : o.profiles) given.push_back(&p);
	std::optional<Profile> embeddedProfile;
	
	if (given.empty()) {
		if (Node* embedded = appRoot.child(mainBundle.profileName())) {
			if (embedded->isDir() || embedded->isLink())
				return fail(embedded->path() + " is not a regular file");
			
			CS_TRY(embedded->load());
			CS_ASSIGN(Profile loaded, Profile::load(embedded->data()));
			
			embeddedProfile = std::move(loaded);
			given.push_back(&*embeddedProfile);
		}
	}
	
	if (o.mergeEntitlements && given.empty())
		return fail("merging entitlements requires a provisioning profile");
	
	CS_ASSIGN(Value rootPlist, rootInfo->plist());
	const std::string oldId = static_cast<const Value&>(rootPlist)["CFBundleIdentifier"].str();
	const Bytes cert = o.identity.certDer();
	std::vector<std::unique_ptr<Job>> jobs;
	
	std::function<Result<Job*>(Node&, bool)> prepare = [&](Node& dir, bool root) -> Result<Job*> {
		auto job = std::make_unique<Job>();
		Job* j = job.get();
		jobs.push_back(std::move(job));
		j->node = &dir;
		j->root = root;
		Bundle bundle(dir);
		j->layout = bundle.layout;
		j->resRoot = &bundle.root();
		j->profileName = bundle.profileName();
		j->infoNode = bundle.infoNode();
		if (!j->infoNode || j->infoNode->isDir() || j->infoNode->isLink())
			return fail(dir.path() + ": missing or invalid Info.plist");
		
		CS_ASSIGN(Value infoPlist, j->infoNode->plist());
		
		j->info = std::move(infoPlist);
		
		auto setKey = [&](const char* key, const std::string& value) {
			if (!value.empty()) { j->info[key] = value; j->edited = true; }
		};
		
		std::string id = j->info["CFBundleIdentifier"].str();
		if (root) {
			setKey("CFBundleIdentifier", o.bundleId);
			setKey("CFBundleDisplayName", o.bundleName);
			setKey("CFBundleName", o.bundleName);
			setKey("CFBundleShortVersionString", o.bundleVersion);
			setKey("CFBundleVersion", o.bundleVersion);
			for (const auto& edit : o.infoEdits) {
				CS_TRY(applyEdit(j->info, edit));
				j->edited = true;
			}
			if (!o.iconPng.empty()) {
				if (bundle.layout != Bundle::Flat) 
					return fail("replacing the icon is only supported for iOS apps (macOS uses .icns files)");
				
				uint32_t w = 0, h = 0;
				if (!pngSize(o.iconPng, w, h)) 
					return fail("the icon is not a PNG image");
				dir.make(o.iconName + "60x60.png")->set(o.iconPng);
				dir.make(o.iconName + "76x76.png")->set(o.iconPng);
				
				Value primary = Value::dict();
				primary["CFBundleIconFiles"] = Value::array();
				primary["CFBundleIconFiles"].push(Value(o.iconName + "60x60"));
				primary["CFBundleIconFiles"].push(Value(o.iconName + "76x76"));
				primary["CFBundleIconName"] = o.iconName;
				
				Value icons = Value::dict();
				icons["CFBundlePrimaryIcon"] = primary;
				j->info["CFBundleIcons"] = icons;
				j->info["CFBundleIcons~ipad"] = icons;
				
				for (const char* stale : {"CFBundleIconFile", "CFBundleIconFiles", "CFBundleIconName"}) j->info.m.erase(stale);
				j->edited = true;
			}
		} else if (!o.bundleId.empty() && !oldId.empty() && id.rfind(oldId + ".", 0) == 0) {
			setKey("CFBundleIdentifier", o.bundleId + id.substr(oldId.size()));
		}
		
		j->bundleId = j->info["CFBundleIdentifier"].str();
		j->exeName = j->info["CFBundleExecutable"].str();
		j->exePath = bundle.executablePath(j->exeName);
		j->exe = bundle.executable(j->exeName);
		
		if (j->bundleId.empty())
			return fail(dir.path() + ": missing bundle identifier");
		if (!j->exe || j->exe->isDir() || j->exe->isLink())
			return fail(dir.path() + ": executable '" + j->exeName + "' not found or invalid");
		
		// Mach-O files that are code in their own right and get their own signature, sealed by the bundle.
		// Everywhere: .dylib. In macOS bundles also plug-in libraries, helper tools in MacOS/ and Helpers/, and the
		// tools next to the main executable of a framework (which the "^[^/]+$" rule of Apple's seals treats as code).
		auto isLooseCode = [&](const std::string& r, const Node& file) {
			if (file.isLink()) return false;
			if (endsWith(file.name, ".dylib")) return true;
			if (j->layout == Bundle::Flat || r == j->exePath) return false;
			return endsWith(file.name, ".so") || endsWith(file.name, ".node") || r.find('/') == std::string::npos ||
			r.compare(0, 6, "MacOS/") == 0 || r.compare(0, 8, "Helpers/") == 0;
		};
		
		std::function<Status(Node&, const std::string&)> scan = [&](Node& d, const std::string& rel) -> Status {
			for (auto& ch : d.children) {
				std::string r = rel + ch->name;
				Job* child = nullptr;
				if (ch->isDir()) {
					if (rel.empty() && ch->name == "_CodeSignature") continue;
					if (Bundle::isBundle(*ch)) {
						CS_ASSIGN(Job* nested, prepare(*ch, false));
						child = nested;
					} else {
						CS_TRY(scan(*ch, r + "/"));
					}
				} else if (isLooseCode(r, *ch) && isMachO(ch->peek(8))) {
					auto binary = std::make_unique<Job>();
					binary->node = ch.get();
					child = binary.get();
					jobs.push_back(std::move(binary));
				}
				if (child) {
					j->children[r] = child;
					j->level = std::max(j->level, child->level + 1);
				}
			}
			return Status();
		};
		
		CS_TRY(scan(*j->resRoot, ""));
		return j;
	};
	
	CS_ASSIGN(Job* rootJob, prepare(*app, true));
	
	// Pick the profile of every bundle that takes one. The bundle ids are final here (renames are applied).
	std::vector<Job*> bundles;
	for (const auto& job : jobs)
		if (job->infoNode && acceptsProfile(*job->node)) bundles.push_back(job.get());
	for (Job* b : bundles) b->profile = given.empty() ? nullptr : given.front();
	if (given.size() > 1) {
		std::map<Job*, const Profile*> exact;
		const Job* unmatched = nullptr;
		for (Job* b : bundles) {
			for (const Profile* p : given)
				if (p->matchesExactly(b->bundleId)) { exact[b] = p; break; }
			if (!exact.count(b)) { unmatched = b; break; }
		}
		if (unmatched) {
			c.say("warning: no profile matches " + unmatched->bundleId + " exactly, using the first profile for every bundle");
		} else {
			for (auto& entry : exact) {
				entry.first->profile = entry.second;
				c.say(entry.first->bundleId + ": profile " + entry.second->plist["Name"].str());
			}
		}
	}
	
	std::function<void(Job&, const std::string&)> inheritTeam = [&](Job& j, const std::string& inherited) {
		j.team = j.profile ? j.profile->teamId() : inherited;
		for (auto& child : j.children) inheritTeam(*child.second, j.team);
	};
	inheritTeam(*rootJob, o.identity.teamId());
	
	for (Job* b : bundles) {
		const Node& dir = *b->node;
		if (!b->profile) 
			continue;
		
		if (b->profile->entitlements().type != Value::Dict || b->profile->teamId().empty())
			return fail(dir.path() + ": provisioning profile has invalid entitlements or team identifier");
		if (!o.identity.isAdhoc() && !b->profile->allows(cert))
			return fail(dir.path() + ": signing certificate is not allowed by the provisioning profile");
		const Value& expiration = b->profile->plist["ExpirationDate"];
		
		if (expiration.type != Value::Null) {
			std::time_t now = std::time(nullptr);
			char utc[21];
			std::tm* time = std::gmtime(&now);
			
			if (!time || !std::strftime(utc, sizeof utc, "%Y-%m-%dT%H:%M:%SZ", time))
				return fail("cannot determine the current UTC time");
			if (expiration.type != Value::Date || expiration.s.size() != 20)
				return fail(dir.path() + ": invalid provisioning profile expiration date");
			if (expiration.s <= utc) 
				return fail(dir.path() + ": provisioning profile has expired");
		}
	}
	
	for (const auto& job : jobs) {
		if (!job->infoNode || (o.embedProfiles && !acceptsProfile(*job->node))) continue;
		Node* embedded = job->resRoot->child(job->profileName);
		if (embedded && (embedded->isDir() || (o.embedProfiles && job->profile && embedded->isLink())))
			return fail(embedded->path() + " is not a regular file");
	}
	
	for (const auto& job : jobs) {
		if (job->edited) job->infoNode->setPlist(job->info);
		if (job->infoNode) {
			if (!o.embedProfiles) CS_TRY(job->resRoot->removeFile(job->profileName));
			else if (job->profile) job->resRoot->make(job->profileName)->set(job->profile->raw);
			
			job->resRoot->remove("_CodeSignature");
			job->resRoot->make("_CodeSignature", true)->make("CodeResources");
		}
	}
	
	std::vector<std::vector<Job*>> levels;
	for (const auto& job : jobs) {
		c.total += job->infoNode ? 2 : 1;
		if (levels.size() <= job->level) levels.resize(job->level + 1);
		levels[job->level].push_back(job.get());
	}
	
	c.budget.limit = o.memoryLimit;
	if (o.stream) o.stream->setMemoryLimit(o.memoryLimit / 2);
	if (o.stream) {
		std::unordered_set<const Node*> pending;
		for (const auto& job : jobs) {
			pending.insert(job->infoNode ? job->exe : job->node);
			if (job->infoNode) pending.insert(job->resRoot->find("_CodeSignature/CodeResources"));
		}
		
		CS_TRY(o.stream->begin(pkg.root(), pending));
	}
	
	for (const auto& level : levels) CS_TRY(runLevel(c, level, threads));
	return Status();
}

}  // namespace csign
