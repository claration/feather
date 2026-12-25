#include "csign/appinfo.hpp"
#include "try.hpp"

#include <algorithm>
#include <cstring>

namespace csign {

namespace {

bool endsWith(const std::string& s, const std::string& x) {
	return s.size() >= x.size() && s.compare(s.size() - x.size(), x.size(), x) == 0;
}

std::string iconBase(std::string n) {
	if (endsWith(n, ".png")) n.resize(n.size() - 4);
	for (const char* suffix : {"~ipad", "~iphone"})
		if (endsWith(n, suffix)) n.resize(n.size() - strlen(suffix));
	for (const char* suffix : {"@2x", "@3x"})
		if (endsWith(n, suffix)) n.resize(n.size() - strlen(suffix));
	return n;
}

// Reads the architectures and entitlements of a Mach-O file; anything else is left out of `a`.
Status inspectExecutable(Node& exe, AppInfo& a) {
	CS_TRY(exe.load());
	const Bytes& data = exe.data();
	if (!isMachO(data)) return Status();
	CS_ASSIGN(a.slices, inspectMachO(data));
	return Status();
}

// The largest PNG image of an .icns file. Current icon sizes store their pixels as PNG data inside the chunks;
// the older RGB / JPEG 2000 variants are not handled.
Bytes largestIcnsPng(const Bytes& icns) {
	if (icns.size() < 8 || memcmp(icns.data(), "icns", 4) != 0) return Bytes();
	Bytes best;
	uint64_t bestArea = 0;
	for (size_t pos = 8; icns.size() - pos >= 8;) {  // chunks: 4 byte type, 4 byte big-endian length (with this header)
		const uint8_t* p = &icns[pos];
		size_t length = size_t(p[4]) << 24 | size_t(p[5]) << 16 | size_t(p[6]) << 8 | p[7];
		if (length < 8 || length > icns.size() - pos) break;
		Bytes chunk(icns.begin() + pos + 8, icns.begin() + pos + length);
		uint32_t w = 0, h = 0;
		if (pngSize(chunk, w, h) && uint64_t(w) * h > bestArea) {
			bestArea = uint64_t(w) * h;
			best = std::move(chunk);
		}
		pos += length;
	}
	return best;
}

}  // namespace

Bytes findIcon(Bundle& app) {
	Result<Value> parsed = app.info();
	if (!parsed.ok()) return Bytes();
	const Value& info = parsed.value;
	
	if (app.layout == Bundle::Contents) {
		Node* resources = app.root().child("Resources");
		const std::string& name = info["CFBundleIconFile"].s;
		if (!resources || name.empty()) return Bytes();
		Node* icon = resources->child(name);
		if (!icon && !endsWith(name, ".icns")) icon = resources->child(name + ".icns");
		if (!icon || icon->isDir() || icon->isLink()) return Bytes();
		return normalizePng(largestIcnsPng(icon->data()));
	}
	
	std::vector<std::string> files, prefixes;
	auto collect = [&](const Value& icons) {
		const Value& primary = icons["CFBundlePrimaryIcon"];
		if (primary.type == Value::String) files.push_back(primary.s);
		for (auto& f : primary["CFBundleIconFiles"].a) files.push_back(f.s);
		if (!primary["CFBundleIconName"].s.empty()) prefixes.push_back(primary["CFBundleIconName"].s);
	};
	collect(info["CFBundleIcons"]);
	collect(info["CFBundleIcons~ipad"]);
	for (auto& f : info["CFBundleIconFiles"].a) files.push_back(f.s);
	if (!info["CFBundleIconFile"].s.empty()) files.push_back(info["CFBundleIconFile"].s);
	for (auto& f : files) f = iconBase(f);
	
	Node* best = nullptr;
	uint64_t bestArea = 0;
	for (auto& child : app.root().children) {
		if (child->isDir() || !endsWith(child->name, ".png")) continue;
		std::string base = iconBase(child->name);
		bool match = std::find(files.begin(), files.end(), base) != files.end();
		for (auto& p : prefixes) match = match || base.rfind(p, 0) == 0;
		if (!match) continue;
		uint32_t w = 0, h = 0;
		if (!pngSize(child->peek(64), w, h)) continue;
		if (uint64_t(w) * h > bestArea) { bestArea = uint64_t(w) * h; best = child.get(); }
	}
	return best ? normalizePng(best->data()) : Bytes();
}

Result<AppInfo> readAppInfo(Bundle& app, bool withIcon, bool withEmbeddedBundles) {
	CS_ASSIGN(Value info, app.info());
	AppInfo a;
	a.info = std::move(info);
	const Value& i = a.info;
	a.bundlePath = app.dir.path();
	a.bundleId = i["CFBundleIdentifier"].s;
	a.version = i["CFBundleShortVersionString"].s;
	a.build = i["CFBundleVersion"].s;
	a.executable = i["CFBundleExecutable"].s;
	a.minOS = !i["MinimumOSVersion"].s.empty() ? i["MinimumOSVersion"].s : i["LSMinimumSystemVersion"].s;
	a.name = !i["CFBundleDisplayName"].s.empty() ? i["CFBundleDisplayName"].s : !i["CFBundleName"].s.empty() ? i["CFBundleName"].s : a.executable;
	if (a.name.empty()) a.name = app.dir.name;
	if (Node* exe = app.executable(a.executable); exe && !exe->isDir()) {
		Status inspected = inspectExecutable(*exe, a);
		exe->release();
		if (!inspected.ok()) return fail(exe->path() + ": " + inspected.error);
	}
	if (withIcon) a.icon = findIcon(app);
	if (withEmbeddedBundles) {
		for (Node* node : app.nested(true)) {
			Bundle nested(*node);
			Result<AppInfo> embedded = readAppInfo(nested, false);
			if (embedded.ok()) a.embeddedBundles.push_back(std::move(embedded.value));
		}
	}
	return a;
}

Result<AppInfo> readAppInfo(Package& pkg, bool withIcon, bool withEmbeddedBundles) {
	if (Node* app = pkg.mainBundle()) {
		Bundle b(*app);
		return readAppInfo(b, withIcon, withEmbeddedBundles);
	}
	
	Node& f = pkg.root();
	AppInfo a;
	a.name = a.executable = f.name;
	
	if (!f.isDir()) {
		Status inspected = inspectExecutable(f, a);
		if (!inspected.ok()) return fail(f.name + ": " + inspected.error);
	}
	
	return a;
}

}  // namespace csign
