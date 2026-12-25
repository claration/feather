#include "csign/sign.hpp"
#include "try.hpp"
#include "crypto/backend.hpp"
#include "crypto/der.hpp"
#include "crypto/pki.hpp"

#include <algorithm>
#include <atomic>
#include <cctype>
#include <cstdio>
#include <mutex>
#include <thread>

namespace csign {

namespace {

constexpr uint32_t MH_MAGIC = 0xfeedface, MH_MAGIC_64 = 0xfeedfacf, FAT_MAGIC = 0xcafebabe;
constexpr uint32_t LC_SEGMENT = 0x1, LC_SEGMENT_64 = 0x19, LC_CODE_SIGNATURE = 0x1d;

// Mach-O offsets come from the file, so the accessors never touch memory outside the buffer: reads outside it
// give 0 and writes outside it are dropped. Callers still validate the structure they walk, so that an
// out-of-range access is reported as a corrupt file instead of being silently ignored.
bool inBounds(const Bytes& b, size_t o, size_t n) { 
	return o <= b.size() && n <= b.size() - o; 
}

uint32_t le32(const Bytes& b, size_t o) {
	if (!inBounds(b, o, 4)) return 0;
	return b[o] | b[o + 1] << 8 | b[o + 2] << 16 | uint32_t(b[o + 3]) << 24;
}

uint64_t le64(const Bytes& b, size_t o) { 
	return le32(b, o) | uint64_t(le32(b, o + 4)) << 32; 
}

void setLe(Bytes& b, size_t o, uint64_t v, size_t n) {
	if (!inBounds(b, o, n)) return;
	for (size_t i = 0; i < n; i++) b[o + i] = uint8_t(v >> 8 * i);
}

uint32_t be32(const uint8_t* p) { 
	return uint32_t(p[0]) << 24 | p[1] << 16 | p[2] << 8 | p[3];
}

void setBe(Bytes& b, size_t o, uint64_t v, size_t n) {
	if (!inBounds(b, o, n)) 
		return;
	for (size_t i = 0; i < n; i++) b[o + i] = uint8_t(v >> 8 * (n - 1 - i));
}

void putBe32(Bytes& b, uint32_t v) {
	for (int i = 3; i >= 0; i--) b.push_back(uint8_t(v >> 8 * i));
}

Bytes blob(uint32_t magic, const Bytes& body) {
	Bytes b;
	putBe32(b, magic);
	putBe32(b, uint32_t(body.size() + 8));
	b.insert(b.end(), body.begin(), body.end());
	return b;
}

// MARK: - DER encoding of entitlements (slot 7)

Bytes der(uint8_t tag, const Bytes& body) {
	Bytes o{tag};
	
	size_t n = body.size();
	if (n < 128) {
		o.push_back(uint8_t(n));
	} else {
		Bytes len;
		for (; n; n >>= 8) len.insert(len.begin(), uint8_t(n));
		o.push_back(uint8_t(0x80 | len.size()));
		o.insert(o.end(), len.begin(), len.end());
	}
	
	o.insert(o.end(), body.begin(), body.end());
	return o;
}

Result<Bytes> derValue(const Value& v) {
	Bytes body;
	
	switch (v.type) {
		case Value::Bool: 
			return der(0x01, {uint8_t(v.i ? 0xFF : 0)});
		case Value::Int: {
			int64_t x = v.i;
			do { body.insert(body.begin(), uint8_t(x)); x >>= 8; } while (x != 0 && x != -1);
			if (v.i >= 0 && (body[0] & 0x80)) body.insert(body.begin(), 0);
			else if (v.i < 0 && !(body[0] & 0x80)) body.insert(body.begin(), 0xFF);
			return der(0x02, body);
		}
		case Value::String: 
			return der(0x0c, Bytes(v.s.begin(), v.s.end()));
		case Value::Array:
			for (auto& e : v.a) {
				CS_ASSIGN(Bytes x, derValue(e));
				body.insert(body.end(), x.begin(), x.end());
			}
			return der(0x30, body);
		case Value::Dict:
			for (auto& kv : v.m) {
				Bytes entry = der(0x0c, Bytes(kv.first.begin(), kv.first.end()));
				CS_ASSIGN(Bytes x, derValue(kv.second));
				entry.insert(entry.end(), x.begin(), x.end());
				Bytes e = der(0x30, entry);
				body.insert(body.end(), e.begin(), e.end());
			}
			return der(0xb0, body);
		default: 
			return fail("unsupported value type in entitlements");
	}
}

Result<Bytes> derEntitlements(const Value& ents) {
	Bytes body = {0x02, 0x01, 0x01}; // version 1
	CS_ASSIGN(Bytes d, derValue(ents));
	body.insert(body.end(), d.begin(), d.end());
	return der(0x70, body); // [APPLICATION 16]
}

// MARK: - Mach-O layout

struct Layout {
	bool is64 = false;
	size_t hdr = 0;
	uint32_t ncmds = 0, sizeofcmds = 0, filetype = 0;
	size_t sigCmd = 0, linkedit = 0; // offsets of the LC_CODE_SIGNATURE / __LINKEDIT load commands
	uint64_t textOff = 0, textSize = 0;
	uint64_t firstSection = UINT64_MAX; // load commands may only grow up to here
};

// Checks that every load command lies inside the buffer and that the fixed parts of the ones that are read
// below fit into their commands.
Result<Layout> parse(const Bytes& s) {
	Layout l;
	
	if (s.size() < 28) 
		return fail("not a Mach-O file");
	
	uint32_t magic = le32(s, 0);
	
	if (magic != MH_MAGIC && magic != MH_MAGIC_64) 
		return fail("not a Mach-O file");
	
	l.is64 = magic == MH_MAGIC_64;
	l.hdr = l.is64 ? 32 : 28;
	
	if (s.size() < l.hdr) 
		return fail("not a Mach-O file");
	
	l.filetype = le32(s, 12);
	l.ncmds = le32(s, 16);
	l.sizeofcmds = le32(s, 20);
	
	if (l.sizeofcmds > s.size() - l.hdr) 
		return fail("corrupt load command");
	
	const size_t end = l.hdr + l.sizeofcmds;
	
	const size_t pw = l.is64 ? 8 : 4; // width of the address/size fields
	const size_t segmentSize = 40 + 4 * pw, sectSize = l.is64 ? 80 : 68;
	auto rdp = [&](size_t o) { return pw == 8 ? le64(s, o) : le32(s, o); };
	
	size_t p = l.hdr;
	for (uint32_t i = 0; i < l.ncmds; i++) {
		if (end - p < 8) 
			return fail("corrupt load command");
		uint32_t cmd = le32(s, p), size = le32(s, p + 4);
		
		if (size < 8 || size > end - p) 
			return fail("corrupt load command");
		
		if (cmd == LC_CODE_SIGNATURE) {
			if (size < 16) 
				return fail("corrupt load command");
			l.sigCmd = p;
		}
		
		if (cmd == LC_SEGMENT || cmd == LC_SEGMENT_64) {
			if (size < segmentSize) 
				return fail("corrupt segment command");
			
			std::string name(reinterpret_cast<const char*>(&s[p + 8]), 16);
			name.resize(name.find('\0') == std::string::npos ? 16 : name.find('\0'));
			size_t base = p + 24; // vmaddr, vmsize, fileoff, filesize
			
			if (name == "__TEXT") { 
				l.textOff = rdp(base + 2 * pw); 
				l.textSize = rdp(base + 3 * pw); 
			}
			
			if (name == "__LINKEDIT") l.linkedit = p;
			
			uint32_t nsects = le32(s, base + 4 * pw + 8);
			if (nsects > (size - segmentSize) / sectSize) 
				return fail("corrupt segment command");
			size_t sect = p + segmentSize;
			for (uint32_t k = 0; k < nsects; k++) {
				uint32_t off = le32(s, sect + k * sectSize + 32 + 2 * pw);
				if (off) l.firstSection = std::min<uint64_t>(l.firstSection, off);
			}
		}
		
		p += size;
	}
	
	return l;
}

// MARK: - signature blobs

Result<Bytes> designatedRequirement(const MachOSign& p) {
	Bytes expression;
	
	const bool signedIdentity = p.id && !p.id->isAdhoc();
	if (signedIdentity) putBe32(expression, 6); // and
	putBe32(expression, 2); // identifier
	putBe32(expression, uint32_t(p.identifier.size()));
	expression.insert(expression.end(), p.identifier.begin(), p.identifier.end());
	while (expression.size() % 4) expression.push_back(0);
	
	if (signedIdentity) {
		Bytes certificate = p.id->certDer();
		if (certificate.empty()) return fail("cannot read the signing certificate");
		putBe32(expression, 4); // certificate hash
		putBe32(expression, 0); // leaf certificate
		CS_ASSIGN(Bytes hash, digest(1, certificate));
		putBe32(expression, uint32_t(hash.size()));
		expression.insert(expression.end(), hash.begin(), hash.end());
	}
	
	Bytes requirement;
	putBe32(requirement, 1); // expression form
	requirement.insert(requirement.end(), expression.begin(), expression.end());
	Bytes entry = blob(0xfade0c00, requirement);
	Bytes entries;
	putBe32(entries, 1);
	putBe32(entries, 3); // designated requirement
	putBe32(entries, 20);
	entries.insert(entries.end(), entry.begin(), entry.end());
	return blob(0xfade0c01, entries);
}

Result<Bytes> codeDirectory(int hashType, const Bytes& img, size_t limit, const Layout& l, const MachOSign& p,
							uint64_t execFlags, bool adhoc, const std::vector<Bytes>& special, bool dry) {
	const size_t hs = hashType == 1 ? 20 : 32, nCode = (limit + 4095) / 4096;
	const size_t identOff = 88, identEnd = identOff + p.identifier.size() + 1;
	const size_t teamOff = p.teamId.empty() ? 0 : identEnd;
	const size_t hashesOff = (teamOff ? teamOff + p.teamId.size() + 1 : identEnd) + special.size() * hs;
	
	Bytes cd(hashesOff + nCode * hs, 0);
	setBe(cd, 0, 0xfade0c02, 4);
	setBe(cd, 4, cd.size(), 4);
	setBe(cd, 8, 0x20400, 4); // first version with the exec segment fields
	setBe(cd, 12, adhoc ? 0x2 : 0, 4);
	setBe(cd, 16, hashesOff, 4);
	setBe(cd, 20, identOff, 4);
	setBe(cd, 24, special.size(), 4);
	setBe(cd, 28, nCode, 4);
	setBe(cd, 32, limit, 4);
	cd[36] = uint8_t(hs);
	cd[37] = uint8_t(hashType);
	cd[39] = 12; // log2 of the 4096-byte page size
	setBe(cd, 48, teamOff, 4);
	setBe(cd, 64, l.textOff, 8);
	setBe(cd, 72, l.textSize, 8);
	setBe(cd, 80, execFlags, 8);
	std::copy(p.identifier.begin(), p.identifier.end(), cd.begin() + identOff);
	std::copy(p.teamId.begin(), p.teamId.end(), cd.begin() + teamOff);
	
	// Special slots are stored right before the code slots, slot -7 first.
	size_t at = hashesOff - special.size() * hs;
	for (auto& h : special) { std::copy(h.begin(), h.end(), cd.begin() + at); at += hs; }
	
	if (!dry) {
		unsigned workers = std::min<size_t>(std::max(1u, p.threads), std::max<size_t>(1, (nCode + 255) / 256));
		std::atomic<size_t> next{0};
		std::atomic<bool> failed{false};
		std::string error;
		std::mutex errorMutex;
		
		auto hashPages = [&] {
			auto report = [&](const char* message) {
				std::lock_guard<std::mutex> lock(errorMutex);
				if (error.empty()) error = message;
				failed = true;
			};
			
			const crypto::Hash hash = hashType == 1 ? crypto::Hash::SHA1 : crypto::Hash::SHA256;
			while (!failed) {
				size_t start = next.fetch_add(64);
				if (start >= nCode) break;
				for (size_t i = start; i < std::min(start + 64, nCode); ++i) {
					Result<Bytes> page = crypto::hash(hash, img.data() + i * 4096, std::min<size_t>(4096, limit - i * 4096));
					if (!page.ok() || page.value.size() != hs)
						return report("page digest failed");
					
					std::copy(page.value.begin(), page.value.end(), cd.begin() + hashesOff + i * hs);
				}
			}
		};
		
		std::vector<std::thread> pool;
		for (unsigned i = 1; i < workers; ++i) pool.emplace_back(hashPages);
		hashPages();
		for (auto& t : pool) t.join();
		if (!error.empty()) 
			return fail(error);
	}
	
	return cd;
}

// `dry` skips the page hashes; it only exists to learn the final signature size.
Result<Bytes> buildSignature(const Bytes& img, size_t limit, const Layout& l, const MachOSign& p, bool dry, Bytes* cdHash) {
	const bool adhoc = !p.id || p.id->isAdhoc();
	
	Bytes ents, derEnts;
	if (p.entitlements.type == Value::Dict && !p.entitlements.m.empty()) {
		std::string xml = toXml(p.entitlements);
		ents = blob(0xfade7171, Bytes(xml.begin(), xml.end()));
		CS_ASSIGN(Bytes derBody, derEntitlements(p.entitlements));
		derEnts = blob(0xfade7172, derBody);
	}
	CS_ASSIGN(Bytes req, designatedRequirement(p));
	
	// CS_EXECSEG_MAIN_BINARY
	uint64_t execFlags = l.filetype == 2 ? 0x1 : 0;
	const Value& gta = p.entitlements["get-task-allow"];
	// CS_EXECSEG_ALLOW_UNSIGNED
	if (gta.type == Value::Bool && gta.i) execFlags |= 0x10;
	
	// SHA-1 CodeDirectory goes into slot 0 for old systems, SHA-256 into the alternate slot 0x1000.
	std::vector<Bytes> cds;
	for (int ht : {1, 2}) {
		std::vector<Bytes> special(7); // slots -7..-1
		auto put = [&](int slot, const Bytes& b) -> Status {
			if (b.empty()) return Status();
			CS_ASSIGN(Bytes hash, digest(ht, b));
			special[7 - slot] = std::move(hash);
			return Status();
		};
		CS_TRY(put(1, p.infoPlist));
		CS_TRY(put(2, req));
		CS_TRY(put(3, p.codeResources));
		CS_TRY(put(5, ents));
		CS_TRY(put(7, derEnts));
		
		for (auto& s : special)
			if (s.empty()) s.assign(ht == 1 ? 20 : 32, 0);
		
		CS_ASSIGN(Bytes directory, codeDirectory(ht, img, limit, l, p, execFlags, adhoc, special, dry));
		cds.push_back(std::move(directory));
	}
	
	CS_ASSIGN(Bytes h1, digest(1, cds[0]));
	CS_ASSIGN(Bytes h2, digest(2, cds[1]));
	h1.resize(20);
	Bytes h2short = h2;
	h2short.resize(20);
	if (cdHash) *cdHash = h2short;
	
	Bytes cms;
	if (!adhoc) {
		CS_ASSIGN(Bytes signature, p.id->cms(cds[0], {h1, h2short}, h2));
		cms = blob(0xfade0b01, signature);
	}
	
	std::vector<std::pair<uint32_t, const Bytes*>> items = {{0, &cds[0]}, {2, &req}};
	if (!ents.empty()) { items.push_back({5, &ents}); items.push_back({7, &derEnts}); }
	items.push_back({0x1000, &cds[1]});
	if (!cms.empty()) items.push_back({0x10000, &cms});
	
	size_t off = 12 + 8 * items.size(), total = off;
	for (auto& it : items) total += it.second->size();
	
	Bytes out;
	putBe32(out, 0xfade0cc0);
	putBe32(out, uint32_t(total));
	putBe32(out, uint32_t(items.size()));
	
	for (auto& it : items) { 
		putBe32(out, it.first); 
		putBe32(out, uint32_t(off)); 
		off += it.second->size(); 
	}
	
	for (auto& it : items) out.insert(out.end(), it.second->begin(), it.second->end());
	
	return out;
}

Status signSlice(Bytes& s, const MachOSign& p, Bytes* cdHash, MachOSign::Unchanged* unchanged) {
	CS_ASSIGN(Layout l, parse(s));
	
	if (!l.linkedit) 
		return fail("Mach-O has no __LINKEDIT segment");
	
	if (s.size() > 0xF0000000ull) 
		return fail("Mach-O is too large to sign"); // offsets are 32 bit
	
	size_t keepEnd = s.size();
	const size_t commandsEnd = l.hdr + l.sizeofcmds;
	if (l.sigCmd) {
		// Drop the old signature; it is always the last thing in the file.
		size_t old = le32(s, l.sigCmd + 8);
		if (old > s.size() || old < commandsEnd) 
			return fail("corrupt code signature offset");
		s.resize(old);
		keepEnd = old;
	} else {
		if (commandsEnd + 16 > std::min<uint64_t>(l.firstSection, s.size()))
			return fail("no room in the Mach-O header for LC_CODE_SIGNATURE");
		setLe(s, commandsEnd, LC_CODE_SIGNATURE, 4);
		setLe(s, commandsEnd + 4, 16, 4);
		setLe(s, 16, l.ncmds + 1, 4);
		setLe(s, 20, l.sizeofcmds + 16, 4);
		l.sigCmd = commandsEnd;
	}
	
	s.resize((s.size() + 15) & ~size_t(15));
	const size_t off = s.size();
	if (unchanged) *unchanged = {l.hdr + le32(s, 20) + 16, keepEnd}; // only the load commands and the signature change
	
	const size_t pw = l.is64 ? 8 : 4, seg = l.linkedit + 24;
	const uint64_t leOff = l.is64 ? le64(s, seg + 2 * pw) : le32(s, seg + 2 * pw);
	if (leOff > off) 
		return fail("corrupt __LINKEDIT segment");
	
	auto patch = [&](uint64_t reserved) {
		setLe(s, l.sigCmd + 8, off, 4);
		setLe(s, l.sigCmd + 12, reserved, 4);
		uint64_t size = off + reserved - leOff;
		setLe(s, seg + 3 * pw, size, pw); // filesize
		setLe(s, seg + pw, (size + 0x3FFF) & ~uint64_t(0x3FFF), pw); // vmsize, rounded to 16K pages
	};
	
	// The load commands are part of what gets hashed, so the final signature size has to be known up front.
	patch(0);
	CS_ASSIGN(Bytes estimate, buildSignature(s, off, l, p, true, nullptr));
	size_t reserved = (estimate.size() + 256 + 15) & ~size_t(15);
	patch(reserved);
	CS_ASSIGN(Bytes sig, buildSignature(s, off, l, p, false, cdHash));
	if (sig.size() > reserved) return fail("signature outgrew its reserved space");
	if (s.capacity() < off + reserved) s.reserve(off + reserved); // exact size, so growing never doubles the buffer
	s.resize(off + reserved);
	std::copy(sig.begin(), sig.end(), s.begin() + off);
	return Status();
}

} // namespace

bool isMachO(const Bytes& f) {
	if (f.size() < 8) 
		return false;
	uint32_t le = le32(f, 0), fat = be32(f.data());
	return le == MH_MAGIC || le == MH_MAGIC_64 || (fat == FAT_MAGIC && be32(f.data() + 4) < 32);
}

Result<Bytes> signMachO(const Bytes& f, const MachOSign& p, Bytes* cdHash) {
	Bytes copy = f;
	CS_TRY(signMachOInPlace(copy, p, cdHash));
	return copy;
}

Status signMachOInPlace(Bytes& f, const MachOSign& p, Bytes* cdHash) {
	if (!isMachO(f)) 
		return fail("not a Mach-O file");
	
	if (p.loads) CS_TRY(editLoadCommands(f, *p.loads)); // before the SDK / slice fixes, so those apply to the final binary
	if (p.fixSlices) CS_TRY(fixArm64eSlices(f));
	if (p.sdkVersion) CS_TRY(patchSdkVersion(f, p.sdkVersion));
	if (p.unchanged) *p.unchanged = {};
	if (be32(f.data()) != FAT_MAGIC) 
		return signSlice(f, p, cdHash, p.unchanged);
	
	struct Arch { uint32_t cpu, sub, align; Bytes data; };
	std::vector<Arch> archs;
	
	uint32_t n = be32(f.data() + 4);
	if (n == 0 || f.size() < 8 + 20 * size_t(n)) 
		return fail("corrupt fat header");
	
	for (uint32_t i = 0; i < n; i++) {
		const uint8_t* e = f.data() + 8 + 20 * i;
		uint32_t off = be32(e + 8), size = be32(e + 12), align = be32(e + 16);
		
		if (size_t(off) + size > f.size() || align > 30) 
			return fail("corrupt fat header");
		
		Bytes slice(f.begin() + off, f.begin() + off + size);
		CS_TRY(signSlice(slice, p, i == 0 ? cdHash : nullptr, nullptr));
		archs.push_back({be32(e), be32(e + 4), align, std::move(slice)});
	}
	
	Bytes out(8 + 20 * n);
	setBe(out, 0, FAT_MAGIC, 4);
	setBe(out, 4, n, 4);
	
	for (uint32_t i = 0; i < n; i++) {
		size_t align = size_t(1) << archs[i].align, off = (out.size() + align - 1) & ~(align - 1);
		
		if (off + archs[i].data.size() > 0xFFFFFFFFull) 
			return fail("signed fat binary is too large");
		
		out.resize(off);
		out.insert(out.end(), archs[i].data.begin(), archs[i].data.end());
		size_t h = 8 + 20 * i;
		
		setBe(out, h, archs[i].cpu, 4);
		setBe(out, h + 4, archs[i].sub, 4);
		setBe(out, h + 8, off, 4);
		setBe(out, h + 12, archs[i].data.size(), 4);
		setBe(out, h + 16, archs[i].align, 4);
	}
	
	f = std::move(out);
	return Status();
}

namespace {

constexpr uint32_t LC_VERSION_MIN_MACOSX = 0x24, LC_VERSION_MIN_IPHONEOS = 0x25, LC_VERSION_MIN_TVOS = 0x2f,
LC_VERSION_MIN_WATCHOS = 0x30, LC_BUILD_VERSION = 0x32, LC_LOAD_DYLIB = 0xc,
LC_LOAD_WEAK_DYLIB = 0x80000018, LC_REEXPORT_DYLIB = 0x8000001f, LC_LOAD_UPWARD_DYLIB = 0x80000023,
LC_RPATH = 0x8000001c;
constexpr uint32_t CPU_ARM = 12, CPU_ARM64 = 0x0100000c, CPU_X86 = 7, CPU_X86_64 = 0x01000007, SUBTYPE_LIB64 = 0x80000000;

// Visits the load commands of the (thin) Mach-O at [base, base + sliceSize) of `f`; fn(offset of the command, cmd, cmdsize).
// Every command handed to `fn` lies completely inside the slice.
template <class F>
Status eachLoadCommand(const Bytes& f, size_t base, size_t sliceSize, F fn) {
	if (!inBounds(f, base, sliceSize) || sliceSize < 28) 
		return fail("not a Mach-O slice");
	
	uint32_t magic = le32(f, base);
	if (magic != MH_MAGIC && magic != MH_MAGIC_64) 
		return fail("not a Mach-O slice");
	
	const size_t hdr = magic == MH_MAGIC_64 ? 32 : 28;
	if (sliceSize < hdr) 
		return fail("not a Mach-O slice");
	
	uint32_t ncmds = le32(f, base + 16), total = le32(f, base + 20);
	if (total > sliceSize - hdr) 
		return fail("corrupt load command");
	
	const size_t end = base + hdr + total;
	size_t p = base + hdr;
	for (uint32_t i = 0; i < ncmds; i++) {
		if (end - p < 8) 
			return fail("corrupt load command");
		
		uint32_t cmd = le32(f, p), size = le32(f, p + 4);
		if (size < 8 || size > end - p) 
			return fail("corrupt load command");
		
		fn(p, cmd, size);
		p += size;
	}
	
	return Status();
}

// Slices of a thin or fat file as (offset, size); fat64 is not handled.
using Ranges = std::vector<std::pair<size_t, size_t>>;
Result<Ranges> sliceRanges(const Bytes& f) {
	if (!isMachO(f)) 
		return fail("not a Mach-O file");
	
	if (be32(f.data()) != FAT_MAGIC) 
		return Ranges{{0, f.size()}};
	
	Ranges out;
	uint32_t n = be32(f.data() + 4);
	for (uint32_t i = 0; i < n; i++) {
		if (8 + 20 * size_t(i + 1) > f.size()) 
			return fail("corrupt fat header");
		const uint8_t* e = f.data() + 8 + 20 * i;
		size_t off = be32(e + 8), size = be32(e + 12);
		if (off + size > f.size()) 
			return fail("corrupt fat header");
		out.emplace_back(off, size);
	}
	
	return out;
}

std::string archName(uint32_t cpu, uint32_t sub) {
	sub &= 0x00FFFFFF;
	
	switch (cpu) {
		case CPU_ARM64: 
			return sub == 2 
			? "arm64e" : sub == 1 
			? "arm64v8" 
			: "arm64";
		case CPU_ARM: 
			return sub == 9 
			? "armv7" : sub == 11 
			? "armv7s" : sub == 12 
			? "armv7k" : sub == 6 
			? "armv6" : "arm";
		case CPU_X86_64: 
			return sub == 8 
			? "x86_64h" 
			: "x86_64";
		case CPU_X86: 
			return "i386";
	}
	
	char buf[24];
	snprintf(buf, sizeof buf, "cpu-0x%x", cpu);
	return buf;
}

const char* platformName(uint32_t p) {
	static const char* names[] = {
		"unknown", 
		"macOS", 
		"iOS", 
		"tvOS", 
		"watchOS", 
		"bridgeOS", 
		"Mac Catalyst", 
		"iOS Simulator",
		"tvOS Simulator", 
		"watchOS Simulator", 
		"DriverKit", 
		"visionOS", 
		"visionOS Simulator"
	};
	
	return p < sizeof names / sizeof *names ? names[p] : "unknown";
}

std::string cString(const Bytes& f, size_t at, size_t limit) {
	std::string s;
	for (size_t i = at; i < limit && i < f.size() && f[i]; i++) s += char(f[i]);
	return s;
}

} // namespace

Result<uint32_t> parseVersion(const std::string& text) {
	unsigned v[3] = {0, 0, 0};
	size_t pos = 0;
	
	for (int i = 0; i < 3; i++) {
		if (pos >= text.size() || !isdigit((unsigned char)text[pos])) 
			return fail("invalid version: " + text);
		unsigned long n = 0;
		while (pos < text.size() && isdigit((unsigned char)text[pos])) {
			n = n * 10 + unsigned(text[pos++] - '0');
			if (n > 0xFFFF) 
				return fail("invalid version: " + text);
		}
		if (n > (i == 0 ? 0xFFFFul : 0xFFul)) 
			return fail("invalid version: " + text);
		v[i] = (unsigned)n;
		if (pos >= text.size()) 
			break;
		if (text[pos] != '.' || i == 2) 
			return fail("invalid version: " + text);
		pos++;
	}
	
	return uint32_t(v[0] << 16 | v[1] << 8 | v[2]);
}

std::string versionString(uint32_t v) {
	std::string s = std::to_string(v >> 16) + "." + std::to_string(v >> 8 & 0xFF);
	if (v & 0xFF) s += "." + std::to_string(v & 0xFF);
	return s;
}

Result<size_t> patchSdkVersion(Bytes& f, uint32_t version) {
	CS_ASSIGN(Ranges ranges, sliceRanges(f));
	size_t patched = 0;
	
	for (auto& range : ranges) {
		uint32_t magic = range.second >= 32 ? le32(f, range.first) : 0;
		if (magic != MH_MAGIC && magic != MH_MAGIC_64) 
			continue;
		
		bool done = false;
		auto patch = [&](size_t at, uint32_t cmd, uint32_t size) {
			size_t field = cmd == LC_BUILD_VERSION ? 16
			: (cmd == LC_VERSION_MIN_MACOSX || cmd == LC_VERSION_MIN_IPHONEOS || cmd == LC_VERSION_MIN_TVOS ||
			   cmd == LC_VERSION_MIN_WATCHOS) ? 12 : 0;
			if (!field || size < field + 4) 
				return;
			
			setLe(f, at + field, version, 4);
			done = true;
		};
		CS_TRY(eachLoadCommand(f, range.first, range.second, patch));
		patched += done;
	}
	
	return patched;
}

Result<bool> fixArm64eSlices(Bytes& f) {
	if (!isMachO(f) || be32(f.data()) != FAT_MAGIC) 
		return false;
	
	bool changed = false;
	uint32_t n = be32(f.data() + 4);
	for (uint32_t i = 0; i < n; i++) {
		size_t e = 8 + 20 * size_t(i);
		if (e + 20 > f.size()) 
			return fail("corrupt fat header");
		
		size_t off = be32(f.data() + e + 8);
		if (be32(f.data() + e) != CPU_ARM64 || be32(f.data() + e + 4) != 2) 
			continue; // arm64e without the LIB64 flag
		
		if (off + 12 > f.size() || le32(f, off) != MH_MAGIC_64) 
			continue;
		
		setLe(f, off + 8, le32(f, off + 8) | SUBTYPE_LIB64, 4);
		setBe(f, e + 4, 2 | SUBTYPE_LIB64, 4);
		changed = true;
	}
	
	return changed;
}

namespace {

constexpr uint32_t LC_ID_DYLIB = 0xd;

bool isDylibCommand(uint32_t cmd) {
	return cmd == LC_LOAD_DYLIB || cmd == LC_LOAD_WEAK_DYLIB || cmd == LC_REEXPORT_DYLIB || cmd == LC_LOAD_UPWARD_DYLIB ||
	cmd == LC_ID_DYLIB;
}

std::string commandPath(const Bytes& c) { 
	return cString(c, le32(c, 8), c.size()); 
}

// A dylib_command: cmd, cmdsize, name offset (24), timestamp, current version, compatibility version, then the path.
Bytes dylibCommand(uint32_t cmd, const std::string& path, uint32_t timestamp, uint32_t current, uint32_t compat, size_t align) {
	size_t size = (24 + path.size() + 1 + align - 1) / align * align;
	Bytes c(size, 0);
	setLe(c, 0, cmd, 4);
	setLe(c, 4, size, 4);
	setLe(c, 8, 24, 4);
	setLe(c, 12, timestamp, 4);
	setLe(c, 16, current, 4);
	setLe(c, 20, compat, 4);
	std::copy(path.begin(), path.end(), c.begin() + 24);
	return c;
}

// Load commands may only grow into the padding before the first section's data, and never past the end of the slice.
Result<uint64_t> headerLimit(const Bytes& f, size_t base, size_t sliceSize) {
	const size_t pw = le32(f, base) == MH_MAGIC_64 ? 8 : 4;
	uint64_t first = sliceSize;
	
	auto visit = [&](size_t at, uint32_t cmd, uint32_t size) {
		if (cmd != LC_SEGMENT && cmd != LC_SEGMENT_64) 
			return;
		
		const size_t segmentSize = 40 + 4 * pw, sectSize = pw == 8 ? 80 : 68;
		if (size < segmentSize) 
			return;
		
		uint32_t nsects = le32(f, at + 24 + 4 * pw + 8);
		if (nsects > (size - segmentSize) / sectSize) 
			return;
		
		for (uint32_t k = 0; k < nsects; k++)
			if (uint32_t off = le32(f, at + segmentSize + k * sectSize + 32 + 2 * pw)) first = std::min<uint64_t>(first, off);
	};
	
	CS_TRY(eachLoadCommand(f, base, sliceSize, visit));
	return first;
}

Result<bool> editSlice(Bytes& f, size_t base, size_t sliceSize, const LoadEdits& e) {
	const bool is64 = le32(f, base) == MH_MAGIC_64;
	const size_t hdr = is64 ? 32 : 28, align = is64 ? 8 : 4;
	const uint32_t oldTotal = le32(f, base + 20);
	
	std::vector<uint32_t> ids;
	std::vector<Bytes> cmds;
	auto collect = [&](size_t at, uint32_t cmd, uint32_t size) {
		ids.push_back(cmd);
		cmds.emplace_back(f.begin() + at, f.begin() + at + size);
	};
	
	CS_TRY(eachLoadCommand(f, base, sliceSize, collect));
	bool changed = false;
	
	for (size_t i = 0; i < cmds.size();) {
		bool pathCmd = (isDylibCommand(ids[i]) && ids[i] != LC_ID_DYLIB) || ids[i] == LC_RPATH;
		if (pathCmd && std::find(e.remove.begin(), e.remove.end(), commandPath(cmds[i])) != e.remove.end()) {
			cmds.erase(cmds.begin() + i);
			ids.erase(ids.begin() + i);
			changed = true;
		} else {
			i++;
		}
	}
	
	if (e.rewrite)
		for (size_t i = 0; i < cmds.size(); i++) {
			if (!isDylibCommand(ids[i])) 
				continue;
			
			std::string old = commandPath(cmds[i]), now = e.rewrite(old);
			if (now == old) 
				continue;
			
			cmds[i] = dylibCommand(ids[i], now, le32(cmds[i], 12), le32(cmds[i], 16), le32(cmds[i], 20), align);
			changed = true;
		}
	
	for (const std::string& path : e.addWeak) {
		bool present = false;
		for (size_t i = 0; i < cmds.size(); i++)
			present = present || (isDylibCommand(ids[i]) && ids[i] != LC_ID_DYLIB && commandPath(cmds[i]) == path);
		if (present) 
			continue;
		
		auto at = std::find(ids.begin(), ids.end(), LC_CODE_SIGNATURE) - ids.begin(); // keep the signature command last
		cmds.insert(cmds.begin() + at, dylibCommand(LC_LOAD_WEAK_DYLIB, path, 2, 0x10000, 0x10000, align));
		ids.insert(ids.begin() + at, LC_LOAD_WEAK_DYLIB);
		changed = true;
	}
	
	if (!changed) 
		return false;
	
	size_t total = 0;
	for (auto& c : cmds) total += c.size();
	const bool hasSignature = std::find(ids.begin(), ids.end(), LC_CODE_SIGNATURE) != ids.end();
	CS_ASSIGN(uint64_t limit, headerLimit(f, base, sliceSize));
	// Signing adds LC_CODE_SIGNATURE (16 bytes) if it is missing, so keep room for it.
	if (hdr + total + (hasSignature ? 0 : 16) > limit)
		return fail("no room in the Mach-O header for the new load commands");
	
	size_t at = base + hdr;
	for (auto& c : cmds) {
		std::copy(c.begin(), c.end(), f.begin() + at);
		at += c.size();
	}
	
	if (total < oldTotal) std::fill(f.begin() + at, f.begin() + base + hdr + oldTotal, 0);
	setLe(f, base + 16, cmds.size(), 4);
	setLe(f, base + 20, total, 4);
	return true;
}

} // namespace

std::string rpathForLibraryFrameworks(const std::string& path) {
	static const std::string prefix = "/Library/Frameworks/";
	return path.compare(0, prefix.size(), prefix) == 0 ? "@rpath/" + path.substr(prefix.size()) : path;
}

Result<size_t> editLoadCommands(Bytes& f, const LoadEdits& e) {
	CS_ASSIGN(Ranges ranges, sliceRanges(f));
	size_t changed = 0;
	
	for (auto& range : ranges) {
		uint32_t magic = range.second >= 32 ? le32(f, range.first) : 0;
		if (magic != MH_MAGIC && magic != MH_MAGIC_64) continue;
		CS_ASSIGN(bool edited, editSlice(f, range.first, range.second, e));
		changed += edited;
	}
	
	return changed;
}

namespace {

namespace asn1 = csign::der;

struct SignatureBlobs {
	Bytes xmlEntitlements, derEntitlements, cms;
};

Result<SignatureBlobs> signatureBlobs(const Bytes& file, size_t base, size_t sliceSize, size_t command) {
	SignatureBlobs blobs;
	if (!command) return blobs;

	const size_t offset = le32(file, command + 8), size = le32(file, command + 12);
	if (offset > sliceSize || size > sliceSize - offset || size < 12)
		return fail("invalid code signature range");
	const uint8_t* signature = file.data() + base + offset;
	const size_t length = be32(signature + 4), count = be32(signature + 8);
	if (be32(signature) != 0xfade0cc0 || length < 12 || length > size || count > (length - 12) / 8)
		return fail("corrupt code signature");

	for (size_t i = 0; i < count; i++) {
		const uint8_t* entry = signature + 12 + 8 * i;
		Bytes* target;
		uint32_t magic;
		switch (be32(entry)) {
			case 5: target = &blobs.xmlEntitlements; magic = 0xfade7171; break;
			case 7: target = &blobs.derEntitlements; magic = 0xfade7172; break;
			case 0x10000: target = &blobs.cms; magic = 0xfade0b01; break;
			default: continue;
		}
		const size_t blobOffset = be32(entry + 4);
		if (blobOffset < 12 + 8 * count || blobOffset > length || length - blobOffset < 8)
			return fail("corrupt code signature slot");
		const uint8_t* blob = signature + blobOffset;
		const size_t blobLength = be32(blob + 4);
		if (be32(blob) != magic || blobLength < 8 || blobLength > length - blobOffset)
			return fail("corrupt code signature blob");
		target->assign(blob + 8, blob + blobLength);
	}
	return blobs;
}

Result<Value> readDerValue(const asn1::Tlv& tlv, unsigned depth) {
	if (depth > 32) return fail("DER entitlements nest too deeply");

	asn1::Reader children(tlv);
	switch (tlv.tag) {
		case 0x01:
			if (tlv.bodyLen != 1) return fail("invalid DER entitlement boolean");
			return Value(tlv.body[0] != 0);
		case asn1::INTEGER: {
			if (!tlv.bodyLen || tlv.bodyLen > 8) return fail("invalid DER entitlement integer");
			int64_t n = tlv.body[0] & 0x80 ? -1 : 0;
			for (size_t i = 0; i < tlv.bodyLen; i++) n = n * 256 + tlv.body[i];
			return Value(n);
		}
		case 0x0c:
			return Value(std::string(tlv.body, tlv.body + tlv.bodyLen));
		case asn1::OCTET_STRING:
			return Value::data(tlv.bytes());
		case asn1::SEQUENCE: {
			Value array = Value::array();
			while (!children.empty()) {
				CS_ASSIGN(asn1::Tlv element, children.next());
				CS_ASSIGN(Value value, readDerValue(element, depth + 1));
				array.push(std::move(value));
			}
			return array;
		}
		case 0xb0:
		case asn1::SET: {
			Value dict = Value::dict();
			while (!children.empty()) {
				CS_ASSIGN(asn1::Tlv entry, children.next(asn1::SEQUENCE));
				asn1::Reader fields(entry);
				CS_ASSIGN(asn1::Tlv key, fields.next(0x0c));
				CS_ASSIGN(asn1::Tlv element, fields.next());
				if (!fields.empty()) return fail("invalid DER entitlement entry");
				CS_ASSIGN(dict[std::string(key.body, key.body + key.bodyLen)], readDerValue(element, depth + 1));
			}
			return dict;
		}
		default:
			return fail("unsupported DER entitlement type");
	}
}

Result<Value> readDerEntitlements(const Bytes& data) {
	asn1::Reader reader(data);
	CS_ASSIGN(asn1::Tlv root, reader.next());
	if (root.tag == 0x70) {
		asn1::Reader fields(root);
		CS_ASSIGN(asn1::Tlv version, fields.next(asn1::INTEGER));
		if (version.bodyLen != 1 || version.body[0] != 1) return fail("unsupported DER entitlements version");
		CS_ASSIGN(root, fields.next());
	}
	if (root.tag != 0xb0 && root.tag != asn1::SET) return fail("invalid DER entitlements dictionary");
	return readDerValue(root, 0);
}

} // namespace

Result<std::vector<MachOInfo>> inspectMachO(const Bytes& f) {
	CS_ASSIGN(Ranges ranges, sliceRanges(f));
	std::vector<MachOInfo> out;
	
	for (auto& range : ranges) {
		size_t base = range.first;
		uint32_t magic = range.second >= 32 ? le32(f, base) : 0;
		
		if (magic != MH_MAGIC && magic != MH_MAGIC_64)
			continue;
		
		MachOInfo m;
		m.arch = archName(le32(f, base + 4), le32(f, base + 8));
		size_t signature = 0;
		
		auto visit = [&](size_t at, uint32_t cmd, uint32_t size) {
			if (cmd == LC_BUILD_VERSION && size >= 24) {
				m.platform = platformName(le32(f, at + 8));
				m.minOS = versionString(le32(f, at + 12));
				m.sdk = versionString(le32(f, at + 16));
			} else if ((cmd == LC_VERSION_MIN_MACOSX || cmd == LC_VERSION_MIN_IPHONEOS || cmd == LC_VERSION_MIN_TVOS ||
						cmd == LC_VERSION_MIN_WATCHOS) && size >= 16) {
				m.platform = cmd == LC_VERSION_MIN_MACOSX ? "macOS" : cmd == LC_VERSION_MIN_IPHONEOS ? "iOS" : cmd == LC_VERSION_MIN_TVOS ? "tvOS" : "watchOS";
				m.minOS = versionString(le32(f, at + 8));
				m.sdk = versionString(le32(f, at + 12));
			} else if ((cmd == LC_LOAD_DYLIB || cmd == LC_LOAD_WEAK_DYLIB || cmd == LC_REEXPORT_DYLIB || cmd == LC_LOAD_UPWARD_DYLIB) && size >= 24) {
				m.dylibs.push_back(cString(f, at + le32(f, at + 8), at + size));
			} else if (cmd == LC_RPATH && size >= 12) {
				m.rpaths.push_back(cString(f, at + le32(f, at + 8), at + size));
			} else if (cmd == LC_CODE_SIGNATURE && size >= 16) {
				signature = at;
			}
		};
		
		CS_TRY(eachLoadCommand(f, base, range.second, visit));
		Result<SignatureBlobs> signatureInfo = signatureBlobs(f, base, range.second, signature);
		if (signatureInfo.ok()) {
			const auto& blobs = signatureInfo.value;
			Result<Value> entitlements = blobs.xmlEntitlements.empty() ? Value() : parsePlist(blobs.xmlEntitlements);
			if ((!entitlements.ok() || entitlements.value.type == Value::Null) && !blobs.derEntitlements.empty())
				entitlements = readDerEntitlements(blobs.derEntitlements);
			if (entitlements.ok()) m.entitlements = std::move(entitlements.value);
			Result<std::string> signer = pki::cmsSignerIdentity(blobs.cms);
			if (signer.ok()) m.signerIdentity = std::move(signer.value);
		}
		out.push_back(std::move(m));
	}
	
	return out;
}

namespace {

Result<Value> readSignedEntitlements(const Bytes& f) {
	if (!isMachO(f)) 
		return fail("not a Mach-O file");
	
	Bytes slice;
	const Bytes* input = &f;
	if (be32(f.data()) == FAT_MAGIC) {
		
		if (f.size() < 28 || !be32(f.data() + 4)) 
			return fail("corrupt fat header");
		size_t base = be32(f.data() + 16), size = be32(f.data() + 20);
		
		if (base > f.size() || size > f.size() - base) 
			return fail("corrupt fat slice");
		
		slice.assign(f.begin() + base, f.begin() + base + size);
		input = &slice;
	}
	
	const Bytes& s = *input;
	CS_ASSIGN(Layout l, parse(s));
	if (!l.sigCmd) 
		return Value();
	
	size_t sig = le32(s, l.sigCmd + 8);
	if (sig > s.size() || s.size() - sig < 12 || be32(s.data() + sig) != 0xfade0cc0)
		return fail("invalid code signature");
	
	size_t length = be32(s.data() + sig + 4);
	uint32_t count = be32(s.data() + sig + 8);
	if (length < 12 || length > s.size() - sig || count > (length - 12) / 8)
		return fail("corrupt code signature");
	
	for (uint32_t i = 0; i < count; i++) {
		size_t e = sig + 12 + 8 * i;
		if (be32(s.data() + e) != 5) continue;
		size_t off = be32(s.data() + e + 4);
		if (off > length || length - off < 8) return fail("corrupt entitlements slot");
		size_t b = sig + off, len = be32(s.data() + b + 4);
		if (be32(s.data() + b) != 0xfade7171 || len < 8 || len > length - off)
			return fail("corrupt entitlements blob");
		return parsePlist(Bytes(s.begin() + b + 8, s.begin() + b + len));
	}
	
	return Value();
}

} // namespace

Result<Value> readEntitlements(const Bytes& f, bool strict) {
	Result<Value> entitlements = readSignedEntitlements(f);
	if (entitlements.ok()) 
		return entitlements;
	
	if (strict) 
		return fail("cannot read existing entitlements: " + entitlements.error);
	
	return Value();
}

} // namespace csign
