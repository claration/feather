#include "csign/node.hpp"
#include "try.hpp"

#include <zlib.h>
#include <algorithm>
#include <cstring>
#include <atomic>
#include <condition_variable>
#include <deque>
#include <filesystem>
#include <fstream>
#include <functional>
#include <mutex>
#include <system_error>
#include <thread>
#include <unordered_map>

#ifndef _WIN32
# include <fcntl.h>
# include <sys/mman.h>
# include <sys/stat.h>
# include <unistd.h>
#endif

namespace fs = std::filesystem;

namespace csign {

Result<Bytes> readFile(const std::string& path) {
	std::ifstream f(path, std::ios::binary);
	if (!f) 
		return fail("cannot open " + path);
	
	std::error_code ec;
	const uintmax_t size = fs::file_size(path, ec); // also rejects directories and other non-regular files
	if (ec) 
		return fail("cannot read " + path + ": " + ec.message());
	
	Bytes b((size_t)size);
	f.read(reinterpret_cast<char*>(b.data()), (std::streamsize)b.size());
	if (size_t(f.gcount()) != b.size()) 
		return fail("cannot read " + path);
	
	return b;
}

Status writeFile(const std::string& path, const Bytes& data) {
	std::ofstream f(path, std::ios::binary | std::ios::trunc);
	if (!f) return fail("cannot write " + path);
	f.write(reinterpret_cast<const char*>(data.data()), (std::streamsize)data.size());
	f.close();
	if (!f) return fail("write failed: " + path);
	return Status();
}

namespace {

bool endsWith(const std::string& s, const std::string& x) {
	return s.size() >= x.size() && s.compare(s.size() - x.size(), x.size(), x) == 0;
}

std::vector<std::string> split(const std::string& p) {
	std::vector<std::string> out;
	size_t i = 0;
	while (i < p.size()) {
		size_t e = p.find('/', i);
		if (e == std::string::npos) e = p.size();
		if (e > i) out.push_back(p.substr(i, e - i));
		i = e + 1;
	}
	return out;
}

uint16_t u16(const uint8_t* p) {
	return uint16_t(p[0] | p[1] << 8); 
}

uint32_t u32(const uint8_t* p) { 
	return u16(p) | uint32_t(u16(p + 2)) << 16; 
}

void put16(Bytes& o, uint32_t v) { 
	o.push_back(uint8_t(v)); o.push_back(uint8_t(v >> 8)); 
}

void put32(Bytes& o, uint32_t v) { 
	put16(o, v & 0xFFFF); put16(o, v >> 16); 
}

Result<Bytes> deflateRaw(const Bytes& d, int level) {
	z_stream z{};
	if (deflateInit2(&z, level, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY) != Z_OK)
		return fail("cannot initialize ZIP compression");
	
	Bytes out(deflateBound(&z, (uLong)d.size()));
	z.next_in = const_cast<Bytef*>(d.data());
	z.avail_in = (uInt)d.size();
	z.next_out = out.data();
	z.avail_out = (uInt)out.size();
	
	int rc = deflate(&z, Z_FINISH);
	out.resize(z.total_out);
	int end = deflateEnd(&z);
	
	if (rc != Z_STREAM_END || end != Z_OK) return fail("ZIP compression failed");
	return out;
}

Result<Bytes> deflateChunk(const uint8_t* data, size_t size, int level, bool last) {
	z_stream z{};
	if (deflateInit2(&z, level, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY) != Z_OK)
		return fail("cannot initialize ZIP compression");
	
	Bytes out(deflateBound(&z, static_cast<uLong>(size)) + 16);
	z.next_in = const_cast<Bytef*>(data);
	z.avail_in = static_cast<uInt>(size);
	z.next_out = out.data();
	z.avail_out = static_cast<uInt>(out.size());
	
	int rc = deflate(&z, last ? Z_FINISH : Z_SYNC_FLUSH);
	bool complete = z.avail_in == 0 && z.avail_out != 0 && rc == (last ? Z_STREAM_END : Z_OK);
	out.resize(z.total_out);
	int end = deflateEnd(&z);
	
	if (!complete || (end != Z_OK && !(end == Z_DATA_ERROR && !last)))
		return fail("ZIP chunk compression failed");
	
	return out;
}

Result<Bytes> deflateParallel(const Bytes& data, int level, unsigned threads) {
	constexpr size_t chunkSize = 4 * 1024 * 1024;
	if (threads <= 1 || data.size() <= chunkSize) return deflateRaw(data, level);
	size_t count = (data.size() + chunkSize - 1) / chunkSize;
	unsigned workers = std::min<size_t>(std::min(threads, 32u), count);
	std::vector<Bytes> chunks(count);
	std::atomic<size_t> next{0};
	std::atomic<bool> failed{false};
	std::string error;
	std::mutex errorMutex;
	
	auto run = [&] {
		while (!failed) {
			size_t i = next.fetch_add(1);
			if (i >= count) break;
			size_t start = i * chunkSize;
			Result<Bytes> chunk = deflateChunk(data.data() + start, std::min(chunkSize, data.size() - start),
											   level, i + 1 == count);
			if (!chunk.ok()) {
				std::lock_guard<std::mutex> lock(errorMutex);
				if (error.empty()) error = chunk.error;
				failed = true;
				break;
			}
			chunks[i] = std::move(chunk.value);
		}
	};
	
	std::vector<std::thread> pool;
	for (unsigned i = 1; i < workers; ++i) pool.emplace_back(run);
	run();
	for (auto& t : pool) t.join();
	if (!error.empty()) 
		return fail(error);
	size_t size = 0;
	for (const Bytes& chunk : chunks) size += chunk.size();
	Bytes out;
	out.reserve(size);
	
	for (Bytes& chunk : chunks) {
		out.insert(out.end(), chunk.begin(), chunk.end());
		Bytes().swap(chunk);
	}
	
	return out;
}

// Maps the file read-only so the archive does not have to be held in (anonymous) memory; the OS can drop and
// re-read its pages at will. Platforms without mmap read the whole file instead.
Result<std::shared_ptr<const uint8_t>> mapFile(const std::string& path, size_t& size) {
#ifndef _WIN32
	int fd = open(path.c_str(), O_RDONLY);
	if (fd < 0) 
		return fail("cannot open " + path);
	
	struct stat st;
	if (fstat(fd, &st) != 0 || st.st_size <= 0) { close(fd); return fail("cannot read " + path); }
	size = (size_t)st.st_size;
	
	void* p = mmap(nullptr, size, PROT_READ, MAP_PRIVATE, fd, 0);
	close(fd);
	if (p == MAP_FAILED) 
		return fail("cannot map " + path);
	
	return std::shared_ptr<const uint8_t>(static_cast<const uint8_t*>(p), [size = size](const uint8_t* q) { munmap(const_cast<uint8_t*>(q), size); });
#else
	CS_ASSIGN(Bytes contents, readFile(path));
	auto b = std::make_shared<Bytes>(std::move(contents));
	size = b->size();
	return std::shared_ptr<const uint8_t>(b, b->data());
#endif
}

// A path that does not exist is not an error for the callers below.
fs::file_status linkStatus(const fs::path& p, std::error_code& ec) {
	fs::file_status st = fs::symlink_status(p, ec);
	if (st.type() == fs::file_type::not_found) ec.clear();
	return st;
}

Status loadDir(Node& n, const fs::path& dir, size_t depth) {
	if (depth > Node::MAX_DEPTH) 
		return fail("directory is nested too deeply: " + dir.string());
	std::error_code ec;
	std::vector<fs::path> entries;
	
	for (fs::directory_iterator it(dir, ec), end; !ec && it != end; it.increment(ec)) entries.push_back(it->path());
	if (ec) 
		return fail("cannot read directory " + dir.string() + ": " + ec.message());
	
	std::sort(entries.begin(), entries.end());
	for (auto& p : entries) {
		fs::file_status st = fs::symlink_status(p, ec);
		if (ec) 
			return fail("cannot read " + p.string() + ": " + ec.message());
		
		const bool link = fs::is_symlink(st);
		Node* c = n.make(p.filename().string(), fs::is_directory(st));
		c->mode = (c->mode & 0170000) | (uint32_t(st.permissions()) & 0777);
		
		if (link) {
			c->mode = 0120000 | (c->mode & 0777);
			std::string t = fs::read_symlink(p, ec).string();
			if (ec) return fail("cannot read link " + p.string() + ": " + ec.message());
			c->set(Bytes(t.begin(), t.end()));
		} else if (c->isDir()) {
			CS_TRY(loadDir(*c, p, depth + 1));
		} else {
			c->srcPath = p.string(); // read when needed
		}
		
		c->dirty = false;
	}
	
	return Status();
}

Status writeTree(Node& n, const fs::path& p, bool onlyDirty) {
	std::error_code ec;
	
	if (n.isDir()) {
		fs::create_directories(p, ec);
		if (ec) 
			return fail("cannot create " + p.string() + ": " + ec.message());
		
		for (const std::string& name : n.removedFiles()) {
			fs::path target = p / name;
			fs::file_status st = linkStatus(target, ec);
			
			if (ec) 
				return fail("cannot read " + target.string() + ": " + ec.message());
			
			if (fs::is_directory(st)) return fail("cannot remove directory " + target.string());
			fs::remove(target, ec);
			
			if (ec) 
				return fail("cannot remove " + target.string() + ": " + ec.message());
		}
		for (const std::string& name : n.removedDirs()) {
			fs::path target = p / name;
			fs::file_status st = linkStatus(target, ec);
			if (ec) 
				return fail("cannot read " + target.string() + ": " + ec.message());
			if (fs::is_symlink(st)) continue;
			fs::remove_all(target, ec);
			if (ec) 
				return fail("cannot remove " + target.string() + ": " + ec.message());
		}
		for (auto& c : n.children) CS_TRY(writeTree(*c, p / c->name, onlyDirty));
		return Status();
	}
	
	if (onlyDirty && !n.dirty) 
		return Status();
	CS_TRY(n.load());
	
	if (n.isLink()) {
		const Bytes& d = n.data();
		fs::remove(p, ec);
		if (ec) return fail("cannot replace " + p.string() + ": " + ec.message());
		fs::create_symlink(std::string(d.begin(), d.end()), p, ec);
		if (ec) return fail("cannot create link " + p.string() + ": " + ec.message());
		return Status();
	}
	
	CS_TRY(writeFile(p.string(), n.data()));
	fs::permissions(p, static_cast<fs::perms>(n.mode & 0777), fs::perm_options::replace, ec);
	if (ec) 
		return fail("cannot set permissions of " + p.string() + ": " + ec.message());
	n.release();
	
	return Status();
}

}  // namespace

Status Node::load() {
	if (loaded_) return Status();
	if (raw.p && raw.usize) {
		if (raw.method == 0) {
			if (raw.csize < raw.usize) return fail("corrupt zip entry: " + path());
			data_.assign(raw.p, raw.p + raw.usize);
		} else {
			// Signing appends a signature (about 1.5% of the size in page hashes) to the same buffer, so leave
			// room for it; reserved but untouched memory is not resident.
			if (raw.usize >= (1u << 20)) data_.reserve(size_t(raw.usize) + raw.usize / 64 + (256u << 10));
			data_.resize(raw.usize);
			z_stream z{};
			if (inflateInit2(&z, -15) != Z_OK) {
				Bytes().swap(data_);
				return fail("cannot initialize ZIP decompression");
			}
			z.next_in = const_cast<Bytef*>(raw.p);
			z.avail_in = raw.csize;
			z.next_out = data_.data();
			z.avail_out = raw.usize;
			// Large entries are inflated block by block so the block boundaries can be reused when saving.
			const bool track = raw.usize >= (1u << 20);
			blocks_.clear();
			int rc;
			while ((rc = inflate(&z, track ? Z_BLOCK : Z_FINISH)) == Z_OK && track && (z.data_type & 128)) {
				if (!(z.data_type & 64))  // 64: that was the final block
					blocks_.push_back({uint64_t(z.next_in - raw.p) * 8 - (z.data_type & 63), uint32_t(z.total_out)});
			}
			const bool complete = rc == Z_STREAM_END && z.total_out == raw.usize;
			inflateEnd(&z);
			if (!complete) {
				Bytes().swap(data_);
				blocks_.clear();
				return fail("corrupt zip entry: " + path());
			}
		}
	} else if (!srcPath.empty()) {
		CS_ASSIGN(Bytes contents, readFile(srcPath));
		data_ = std::move(contents);
	}
	loaded_ = true;
	return Status();
}

const Bytes& Node::data() {
	load(); // on failure data_ stays empty
	return data_;
}

size_t Node::size() {
	if (loaded_) return data_.size();
	if (raw.p) return raw.usize;
	std::error_code ec;
	return srcPath.empty() ? 0 : size_t(fs::file_size(srcPath, ec));
}

Status Node::stream(const std::function<void(const uint8_t*, size_t)>& fn) {
	if (loaded_) {
		if (!data_.empty()) fn(data_.data(), data_.size());
	} else if (raw.p) {
		if (!raw.usize) 
			return Status();
		if (raw.method == 0) {
			if (raw.csize < raw.usize) 
				return fail("corrupt zip entry: " + path());
			fn(raw.p, raw.usize);
			return Status();
		}
		
		z_stream z{};
		if (inflateInit2(&z, -15) != Z_OK) 
			return fail("cannot initialize ZIP decompression");
		
		z.next_in = const_cast<Bytef*>(raw.p);
		z.avail_in = raw.csize;
		Bytes buf(1 << 18);
		int rc;
		do {
			z.next_out = buf.data();
			z.avail_out = (uInt)buf.size();
			rc = inflate(&z, Z_NO_FLUSH);
			if (size_t got = buf.size() - z.avail_out) fn(buf.data(), got);
		} while (rc == Z_OK);
		
		const bool complete = rc == Z_STREAM_END && z.total_out == raw.usize;
		inflateEnd(&z);
		
		if (!complete) 
			return fail("corrupt zip entry: " + path());
	} else if (!srcPath.empty()) {
		std::ifstream f(srcPath, std::ios::binary);
		if (!f) 
			return fail("cannot open " + srcPath);
		Bytes buf(1 << 18);
		while (f.read(reinterpret_cast<char*>(buf.data()), (std::streamsize)buf.size()) || f.gcount() > 0)
			fn(buf.data(), (size_t)f.gcount());
		if (f.bad()) 
			return fail("cannot read " + srcPath);
	}
	
	return Status();
}

Result<Bytes> Node::take() {
	CS_TRY(load());
	Bytes b = std::move(data_);
	data_ = Bytes();
	loaded_ = false;
	return b;
}

void Node::drop() {
	Bytes().swap(data_);
	loaded_ = true;
}

Bytes Node::peek(size_t n) {
	if (loaded_) return Bytes(data_.begin(), data_.begin() + std::min(n, data_.size()));
	if (!raw.p && !srcPath.empty()) {
		std::ifstream f(srcPath, std::ios::binary);
		Bytes b(n);
		f.read(reinterpret_cast<char*>(b.data()), (std::streamsize)n);
		b.resize((size_t)f.gcount());
		return b;
	}
	n = std::min<size_t>(n, raw.usize);
	if (!raw.p || !n) 
		return {};
	
	if (raw.method == 0) 
		return Bytes(raw.p, raw.p + std::min<size_t>(n, raw.csize));
	
	Bytes out(n);
	
	z_stream z{};
	if (inflateInit2(&z, -15) != Z_OK) 
		return {};
	
	z.next_in = const_cast<Bytef*>(raw.p);
	z.avail_in = raw.csize;
	z.next_out = out.data();
	z.avail_out = (uInt)n;
	inflate(&z, Z_SYNC_FLUSH);
	out.resize(z.total_out);
	inflateEnd(&z);
	
	return out;
}

void Node::release() {
	if (loaded_ && (raw.p || !srcPath.empty()) && !dirty) {
		Bytes().swap(data_);
		loaded_ = false;
	}
}

void Node::set(Bytes d) {
	data_ = std::move(d);
	loaded_ = true;
	dirty = true;
}

Node* Node::child(const std::string& n) {
	for (auto& c : children)
		if (c->name == n) return c.get();
	
	return nullptr;
}

Node* Node::find(const std::string& p) {
	Node* n = this;
	
	for (auto& part : split(p)) {
		n = n->child(part);
		if (!n) return nullptr;
	}
	
	return n;
}

Node* Node::make(const std::string& p, bool dir) {
	Node* n = this;
	
	auto parts = split(p);
	for (size_t i = 0; i < parts.size(); i++) {
		Node* c = n->child(parts[i]);
		if (!c) {
			auto u = std::make_unique<Node>();
			u->name = parts[i];
			u->parent = n;
			u->mode = dir || i + 1 < parts.size() ? 040755 : 0100644;
			c = u.get();
			n->children.push_back(std::move(u));
		}
		n = c;
	}
	
	return n;
}

void Node::remove(const std::string& n) {
	children.erase(std::remove_if(children.begin(), children.end(), [&](auto& c) { return c->name == n; }), children.end());
}

Status Node::removeDir(const std::string& n) {
	if (n.empty() || n == "." || n == ".." || n.find('/') != std::string::npos)
		return fail("invalid child name for removal: " + n);
	
	Node* c = child(n);
	if (c && !c->isDir()) 
		return fail(path() + "/" + n + " is not a directory");
	
	removedDirs_.push_back(n);
	if (c) remove(n);
	return Status();
}

Status Node::removeFile(const std::string& n) {
	if (n.empty() || n == "." || n == ".." || n.find('/') != std::string::npos)
		return fail("invalid child name for removal: " + n);
	
	Node* c = child(n);
	if (c && c->isDir()) 
		return fail(path() + "/" + n + " is a directory");
	
	removedFiles_.push_back(n);
	if (c) remove(n);
	return Status();
}

std::string Node::path() const {
	return parent && parent->parent ? parent->path() + "/" + name : name;
}

Result<Package> Package::open(const std::string& path) {
	Package p;
	std::error_code ec;
	
	if (fs::is_directory(path, ec)) {
		p.kind = Dir;
		p.srcDir_ = path;
		fs::path rootPath = fs::absolute(path, ec).lexically_normal();
		if (ec) return fail("cannot resolve " + path + ": " + ec.message());
		if (rootPath.filename().empty()) rootPath = rootPath.parent_path();
		p.root_->name = rootPath.filename().string();
		p.root_->mode = 040755;
		CS_TRY(loadDir(*p.root_, path, 0));
		return p;
	}
	
	char magic[2] = {0, 0};
	{
		std::ifstream in(path, std::ios::binary);
		if (!in) return fail("cannot open " + path);
		in.read(magic, 2);
	}
	
	if (magic[0] == 'P' && magic[1] == 'K') {
		p.kind = Ipa;
		p.root_->mode = 040755;
		CS_ASSIGN(std::shared_ptr<const uint8_t> archive, mapFile(path, p.archiveSize_));
		p.archive_ = std::move(archive);
		CS_TRY(p.loadZip());
	} else {
		p.kind = File;
		p.root_->name = fs::path(path).filename().string();
		p.root_->mode = 0100000 | (uint32_t(fs::status(path, ec).permissions()) & 0777);
		CS_ASSIGN(Bytes contents, readFile(path));
		p.root_->set(std::move(contents));
	}
	
	return p;
}

Status Package::loadZip() {
	const uint8_t* B = archive_.get();
	size_t n = archiveSize_;
	size_t e = std::string::npos;
	for (size_t k = 22; k <= n && k <= 22 + 65535; k++)
		if (u32(B + n - k) == 0x06054b50) { e = n - k; break; }
	if (e == std::string::npos) return fail("not a zip file");
	
	uint32_t count = u16(B + e + 10), cdOff = u32(B + e + 16);
	if (count == 0xFFFF || cdOff == 0xFFFFFFFF) return fail("zip64 archives are not supported");
	
	size_t p = cdOff;
	for (uint32_t i = 0; i < count; i++) {
		if (p > n || n - p < 46 || u32(B + p) != 0x02014b50) return fail("corrupt zip directory");
		uint16_t method = u16(B + p + 10), time = u16(B + p + 12), date = u16(B + p + 14);
		uint32_t crc = u32(B + p + 16), csize = u32(B + p + 20), usize = u32(B + p + 24);
		uint32_t attr = u32(B + p + 38), loc = u32(B + p + 42);
		size_t nl = u16(B + p + 28), xl = u16(B + p + 30), cl = u16(B + p + 32);
		if (n - p - 46 < nl) return fail("corrupt zip directory");
		std::string name(reinterpret_cast<const char*>(B + p + 46), nl);
		p += 46 + nl + xl + cl;
		
		if (size_t(loc) + 30 > n || u32(B + loc) != 0x04034b50) return fail("corrupt zip entry header");
		size_t data = size_t(loc) + 30 + u16(B + loc + 26) + u16(B + loc + 28);
		if (data > n || n - data < csize) return fail("corrupt zip entry");
		
		bool dir = !name.empty() && name.back() == '/';
		if (size_t(std::count(name.begin(), name.end(), '/')) > Node::MAX_DEPTH) return fail("zip entry paths are nested too deeply");
		Node* nd = root_->make(name, dir);
		if (dir) continue;
		// The sizes decide how much is read from the mapping and allocated on inflation, so they must be plausible:
		// a stored entry is exactly as long as its data, and deflate cannot expand data more than about 1032 times.
		if (method != 0 && method != 8) return fail(name + ": unsupported zip compression method");
		if (method == 0 ? csize != usize : uint64_t(usize) > uint64_t(csize) * 1032 + 1024)
			return fail(name + ": corrupt zip entry sizes");
		nd->raw = {B + data, csize, usize, crc, method};
		nd->dosTime = time;
		nd->dosDate = date;
		uint32_t mode = attr >> 16;
		if (mode && !(mode & 0170000)) mode |= 0100000;
		nd->mode = mode ? mode : 0100644;
	}
	return Status();
}

Status Package::save(const std::string& path, int level, unsigned threads) {
	if (kind == Ipa) return saveZip(path, level, threads);
	std::error_code ec;
	if (kind == File) {
		std::string tmp = path + ".csignprocessing";
		Status written = writeTree(*root_, tmp, false);
		if (written.ok()) {
			fs::rename(tmp, path, ec);
			if (ec) written = fail("cannot move " + tmp + " to " + path + ": " + ec.message());
		}
		if (!written.ok()) {
			std::error_code ignored;
			fs::remove(tmp, ignored);
		}
		return written;
	}
	bool inPlace = fs::exists(path, ec) && fs::equivalent(path, srcDir_, ec);
	return writeTree(*root_, path, inPlace);
}

// Builds the deflate stream for a re-signed binary from the original compressed entry. Signing only changes the
// load commands at the start and the signature at the end, so the blocks in between are copied as they are:
//   [recompressed head] [padding blocks] [original blocks] [empty stored block] [recompressed tail]
// The head ends at least 32 KiB behind the changed bytes, so no copied block can refer to modified data.
// Stored blocks pad to a byte boundary of the stream, so the copied bits must keep their alignment modulo 8. The
// head ends byte-aligned; empty fixed-Huffman blocks (10 bits each) shift it to the right alignment, which is why
// only blocks starting at an even bit offset can be used. Returns an empty buffer if the entry cannot be spliced.
Bytes spliceDeflate(const Node& n, const Bytes& d, int level) {
	const auto& bl = n.blocks();
	auto a = std::lower_bound(bl.begin(), bl.end(), n.spliceHead + 32768, [](const Node::Block& b, size_t v) { return b.out < v; });
	while (a != bl.end() && (a->bit & 1)) ++a;
	auto e = std::upper_bound(bl.begin(), bl.end(), n.spliceTail, [](size_t v, const Node::Block& b) { return v < b.out; });
	if (e == bl.begin() || a == bl.end() || a >= e - 1 || (e - 1)->out > d.size() || a->out > d.size()) return {};
	--e;
	const size_t first = size_t(a->bit >> 3), last = size_t((e->bit + 7) >> 3);
	if (last > n.raw.csize || first >= last) return {};
	
	Result<Bytes> head = deflateChunk(d.data(), a->out, level, false);  // ends byte-aligned
	if (!head.ok() || head.value.empty()) return {};
	Bytes out = std::move(head.value);
	const size_t r = size_t(a->bit & 7), k = r / 2, headSize = out.size();
	out.resize(headSize + (10 * k + 7) / 8, 0);
	for (size_t j = 0; j < k; j++) out[headSize + (10 * j + 1) / 8] |= uint8_t(1u << ((10 * j + 1) % 8));  // BFINAL=0, BTYPE=01
	
	const uint8_t* src = n.raw.p;
	if (r) out.back() |= uint8_t(src[first] & ~((1u << r) - 1));  // the first copied byte shares its low bits with the padding
	out.insert(out.end(), src + first + (r ? 1 : 0), src + last);
	if (e->bit & 7) out.back() &= uint8_t((1u << (e->bit & 7)) - 1);
	
	// Empty stored block: 3 zero header bits, padding, LEN/NLEN. It lets the tail start on a byte boundary.
	out.insert(out.end(), size_t((e->bit + 3 + 7) / 8) - last, 0);
	out.insert(out.end(), {0x00, 0x00, 0xFF, 0xFF});
	if (e->out > d.size()) return {};
	Result<Bytes> tail = deflateChunk(d.data() + e->out, d.size() - e->out, level, true);
	if (!tail.ok()) return {};
	out.insert(out.end(), tail.value.begin(), tail.value.end());
	return out;
}

// Cheap safety net for the splice: the stream must inflate to exactly `expect`.
bool inflatesTo(const Bytes& comp, const Bytes& expect) {
	z_stream z{};
	if (inflateInit2(&z, -15) != Z_OK) return false;
	Bytes buf(1 << 18);
	z.next_in = const_cast<Bytef*>(comp.data());
	z.avail_in = (uInt)comp.size();
	size_t pos = 0;
	int rc;
	bool ok = true;
	do {
		z.next_out = buf.data();
		z.avail_out = (uInt)buf.size();
		rc = inflate(&z, Z_NO_FLUSH);
		size_t got = buf.size() - z.avail_out;
		ok = (rc == Z_OK || rc == Z_STREAM_END) && pos + got <= expect.size() && memcmp(buf.data(), expect.data() + pos, got) == 0 &&
		(got > 0 || rc == Z_STREAM_END || z.avail_in > 0);
		pos += got;
	} while (ok && rc != Z_STREAM_END);
	inflateEnd(&z);
	return ok && pos == expect.size() && z.avail_in == 0;
}

struct ZipStream::Impl {
	struct Entry { Node* node; std::string name; };
	struct Record { uint32_t crc = 0, csize = 0, usize = 0, loc = 0; uint16_t method = 0; };
	struct Packed { const uint8_t* ptr = nullptr; uint32_t csize = 0, usize = 0, crc = 0; uint16_t method = 0; Bytes comp, own; };
	
	std::string finalPath, tmpPath;
	std::ofstream out;
	int level;
	unsigned threads;
	
	std::vector<Entry> entries;
	std::vector<Record> records;
	std::vector<char> queued;
	std::unordered_map<const Node*, size_t> index;
	
	std::mutex mu;  // guards everything below plus `out`, `records` and `queued`
	std::condition_variable work, done, space;
	std::deque<size_t> queue;
	std::vector<size_t> sizes;  // bytes of handed-over nodes, until they are written
	std::vector<char> handed;
	size_t queuedBytes = 0, limit = size_t(256) << 20;
	std::vector<std::thread> workers;
	uint64_t off = 0;
	size_t finished = 0;
	bool stopping = false, committed = false;
	std::string error;  // the first failure; non-empty once a writer or the output has failed
	
	void stop() {
		{
			std::lock_guard<std::mutex> lock(mu);
			stopping = true;
		}
		work.notify_all();
		for (auto& t : workers)
			if (t.joinable()) t.join();
		workers.clear();
	}
	
	// Caller holds `mu`.
	void setErrorLocked(std::string message) {
		if (error.empty()) error = std::move(message);
		stopping = true;
		work.notify_all();
		done.notify_all();
		space.notify_all();  // producers waiting in hand() must not outlive a failed writer
	}
	
	std::string currentError() {
		std::lock_guard<std::mutex> lock(mu);
		return error;
	}
	
	// Compression runs outside the lock; only the file append is serialized.
	Result<Packed> pack(Node& n) const {
		Packed p;
		
		if (n.isDir()) 
			return p;
		
		if (!n.dirty && n.raw.p) {  // untouched zip entry: copy the compressed bytes through
			p.ptr = n.raw.p; p.csize = n.raw.csize; p.usize = n.raw.usize; p.crc = n.raw.crc; p.method = n.raw.method;
			return p;
		}
		
		// Files copied in from disk are read here without touching the node, which the signer may be hashing.
		const bool fromDisk = !n.raw.p && !n.srcPath.empty() && !n.inMemory();
		if (fromDisk) {
			CS_ASSIGN(Bytes contents, readFile(n.srcPath));
			p.own = std::move(contents);
		} else {
			CS_TRY(n.load());
		}
		
		const Bytes& d = fromDisk ? p.own : n.data();
		if (d.size() > 0xFFFFFFFFull) return fail(n.path() + ": too large for a non-zip64 archive");
		p.ptr = d.data();
		p.csize = p.usize = (uint32_t)d.size();
		p.crc = (uint32_t)::crc32(0, d.data(), (uInt)d.size());
		
		if (level > 0 && p.usize > 0 && !n.isLink()) {
			if (n.spliceTail > n.spliceHead && n.raw.p && n.raw.method == 8) {
				p.comp = spliceDeflate(n, d, level);
				if (!p.comp.empty() && !inflatesTo(p.comp, d)) p.comp.clear();  // fall back to a full recompression
			}
			if (p.comp.empty()) {
				CS_ASSIGN(Bytes comp, deflateParallel(d, level, threads));
				p.comp = std::move(comp);
			}
			if (p.comp.size() < p.usize) { p.ptr = p.comp.data(); p.csize = (uint32_t)p.comp.size(); p.method = 8; }
		}
		
		return p;
	}
	
	void append(const void* data, size_t n) {
		out.write(static_cast<const char*>(data), (std::streamsize)n);
		off += n;
	}
	
	// Caller holds `mu`.
	Status write(size_t i, const Packed& p) {
		const Node& n = *entries[i].node;
		const std::string& name = entries[i].name;
		if (off > 0xFFFFFFFFull) return fail("archive too large for zip32; zip64 is not supported");
		records[i] = {p.crc, p.csize, p.usize, (uint32_t)off, p.method};
		Bytes h;
		put32(h, 0x04034b50); put16(h, 20); put16(h, 0x800); put16(h, p.method);
		put16(h, n.dosTime); put16(h, n.dosDate);
		put32(h, p.crc); put32(h, p.csize); put32(h, p.usize);
		put16(h, (uint32_t)name.size()); put16(h, 0);
		h.insert(h.end(), name.begin(), name.end());
		append(h.data(), h.size());
		if (p.csize) append(p.ptr, p.csize);
		if (!out) return fail("write failed: " + tmpPath);
		return Status();
	}
	
	void run() {
		for (;;) {
			size_t i;
			{
				std::unique_lock<std::mutex> lock(mu);
				work.wait(lock, [&] { return stopping || !queue.empty(); });
				if (stopping) return;
				i = queue.front();
				queue.pop_front();
			}
			
			Result<Packed> packed = pack(*entries[i].node);
			std::lock_guard<std::mutex> lock(mu);
			if (stopping) 
				return;
			
			if (!packed.ok()) { 
				setErrorLocked(packed.error); 
				return; 
			}
			
			Status written = write(i, packed.value);
			if (!written.ok()) { 
				setErrorLocked(written.error); 
				return; 
			}
			
			if (handed[i]) {
				entries[i].node->drop();
				queuedBytes -= sizes[i];
				space.notify_all();
			}
			
			if (++finished == entries.size()) done.notify_all();
		}
	}
	
	// Like enqueue, for nodes whose contents live in memory: waits while too much handed-over data is unwritten.
	// One item is always admitted, so a single large binary cannot deadlock the pipeline.
	void hand(size_t i, size_t bytes) {
		{
			std::unique_lock<std::mutex> lock(mu);
			space.wait(lock, [&] { return stopping || queuedBytes == 0 || queuedBytes + bytes <= limit; });
			
			if (queued[i]) 
				return;
			queued[i] = 1;
			
			if (stopping) 
				return;
			
			handed[i] = 1;
			sizes[i] = bytes;
			queuedBytes += bytes;
			queue.push_back(i);
		}
		
		work.notify_one();
	}
	
	void enqueue(size_t i) {
		{
			std::lock_guard<std::mutex> lock(mu);
			if (queued[i]) return;
			queued[i] = 1;
			queue.push_back(i);
		}
		
		work.notify_one();
	}
};

ZipStream::ZipStream(const std::string& path, int level, unsigned threads) : impl_(std::make_unique<Impl>()) {
	impl_->finalPath = path;
	impl_->tmpPath = path + ".csignprocessing";
	impl_->level = level;
	impl_->threads = threads ? threads : std::min(32u, std::max(1u, std::thread::hardware_concurrency()));
	impl_->out.open(impl_->tmpPath, std::ios::binary | std::ios::trunc);
	if (!impl_->out) impl_->error = "cannot write " + impl_->tmpPath;  // reported by begin()
}

ZipStream::~ZipStream() {
	impl_->stop();
	if (!impl_->committed) {
		impl_->out.close();
		std::error_code ec;
		fs::remove(impl_->tmpPath, ec);
	}
}

Status ZipStream::begin(Node& root, const std::unordered_set<const Node*>& pending) {
	Impl& m = *impl_;
	if (!m.error.empty()) 
		return fail(m.error);
	
	std::function<void(Node&, const std::string&)> walk = [&](Node& dir, const std::string& prefix) {
		for (auto& c : dir.children) {
			std::string name = prefix + c->name + (c->isDir() ? "/" : "");
			m.entries.push_back({c.get(), name});
			if (c->isDir()) walk(*c, name);
		}
	};
	
	walk(root, "");
	if (m.entries.size() > 0xFFFF) 
		return fail("too many entries for zip32; zip64 is not supported");
	
	m.records.resize(m.entries.size());
	m.queued.assign(m.entries.size(), 0);
	m.handed.assign(m.entries.size(), 0);
	m.sizes.assign(m.entries.size(), 0);
	for (size_t i = 0; i < m.entries.size(); i++) m.index[m.entries[i].node] = i;
	
	for (unsigned i = 0; i < m.threads; i++) m.workers.emplace_back([&m] { m.run(); });
	for (size_t i = 0; i < m.entries.size(); i++)
		if (!pending.count(m.entries[i].node)) m.enqueue(i);
	
	return Status();
}

Status ZipStream::ready(Node& n) {
	auto it = impl_->index.find(&n);
	if (it == impl_->index.end()) 
		return fail("node is not part of the archive: " + n.path());
	
	impl_->hand(it->second, n.isDir() ? 0 : n.size());
	std::string error = impl_->currentError(); // stop early once a writer has failed
	if (!error.empty()) 
		return fail(error);
	
	return Status();
}

void ZipStream::setMemoryLimit(size_t bytes) { impl_->limit = bytes; }

Status ZipStream::finish() {
	Impl& m = *impl_;
	for (size_t i = 0; i < m.entries.size(); i++)
		if (!m.queued[i]) return fail("entry was never finalized: " + m.entries[i].name);
	{
		std::unique_lock<std::mutex> lock(m.mu);
		m.done.wait(lock, [&] { return m.finished == m.entries.size() || !m.error.empty(); });
	}
	m.stop();
	if (!m.error.empty()) return fail(m.error);
	
	Bytes cd;
	for (size_t i = 0; i < m.entries.size(); i++) {
		const Node& n = *m.entries[i].node;
		const Impl::Record& r = m.records[i];
		const std::string& name = m.entries[i].name;
		put32(cd, 0x02014b50); put16(cd, 0x031E); put16(cd, 20); put16(cd, 0x800); put16(cd, r.method);
		put16(cd, n.dosTime); put16(cd, n.dosDate);
		put32(cd, r.crc); put32(cd, r.csize); put32(cd, r.usize);
		put16(cd, (uint32_t)name.size()); put16(cd, 0); put16(cd, 0); put16(cd, 0); put16(cd, 0);
		put32(cd, (n.mode << 16) | (n.isDir() ? 0x10 : 0));
		put32(cd, r.loc);
		cd.insert(cd.end(), name.begin(), name.end());
	}
	if (m.off > 0xFFFFFFFFull) return fail("archive too large for zip32; zip64 is not supported");
	uint32_t cdOff = (uint32_t)m.off;
	m.append(cd.data(), cd.size());
	Bytes end;
	put32(end, 0x06054b50); put16(end, 0); put16(end, 0);
	put16(end, (uint32_t)m.entries.size()); put16(end, (uint32_t)m.entries.size());
	put32(end, (uint32_t)cd.size()); put32(end, cdOff); put16(end, 0);
	m.append(end.data(), end.size());
	m.out.close();
	if (!m.out) return fail("write failed: " + m.tmpPath);
	
	std::error_code ec;
	fs::rename(m.tmpPath, m.finalPath, ec);
	if (ec) return fail("cannot move " + m.tmpPath + " to " + m.finalPath + ": " + ec.message());
	m.committed = true;
	return Status();
}

Status Package::saveZip(const std::string& path, int level, unsigned threads) {
	ZipStream zip(path, level, threads);
	CS_TRY(zip.begin(*root_));
	return zip.finish();
}

Node* Package::mainBundle() {
	if (kind == Dir) 
		return root_.get();
	
	if (kind == Ipa) {
		if (Node* payload = root_->child("Payload"))
			for (auto& c : payload->children)
				if (c->isDir() && endsWith(c->name, ".app")) return c.get();
		for (auto& c : root_->children)  // a zipped macOS app
			if (c->isDir() && endsWith(c->name, ".app")) return c.get();
	}
	
	return nullptr;
}

namespace {

bool hasExtension(const std::string& name, std::initializer_list<const char*> extensions) {
	for (const char* e : extensions)
		if (endsWith(name, e)) return true;
	return false;
}

bool hasInfoPlist(Node* dir) { return dir && dir->isDir() && dir->child("Info.plist"); }

// The version directory (Versions/A) that a framework's top-level links lead to, or nullptr if `framework` is not
// a versioned framework. Without a usable Versions/Current link the first version that has an Info.plist is used.
Node* currentVersion(Node& framework) {
	Node* versions = framework.child("Versions");
	if (!versions || !versions->isDir() || framework.child("Info.plist")) 
		return nullptr;
	auto usable = [](Node* v) -> bool {
		if (!v || !v->isDir()) 
			return false;
		
		Node* resources = v->child("Resources");
		return resources && resources->isDir() && resources->child("Info.plist") != nullptr;
	};
	Node* current = versions->child("Current");
	if (current && current->isLink()) {
		const Bytes& target = current->data();
		std::string name(target.begin(), target.end());
		while (!name.empty() && name.back() == '/') name.pop_back();
		Node* version = versions->child(name);
		if (usable(version)) 
			return version;
	}
	
	Node* best = nullptr;
	for (auto& c : versions->children)
		if (usable(c.get()) && (!best || c->name < best->name)) best = c.get();
	
	return best;
}

}  // namespace

Bundle::Bundle(Node& d) : dir(d), layout(Flat), root_(&d) {
	if (d.child("Info.plist")) 
		return;
	
	Node* contents = d.child("Contents");
	if (hasInfoPlist(contents)) {
		layout = Contents;
		root_ = contents;
	} else if (Node* version = currentVersion(d)) {
		layout = Versioned;
		root_ = version;
	}
}

Node* Bundle::infoNode() {
	Node* holder = layout == Versioned ? root_->child("Resources") : root_;
	return holder ? holder->child("Info.plist") : nullptr;
}

Node* Bundle::executable(const std::string& name) {
	if (name.empty()) 
		return nullptr;
	
	Node* holder = layout == Contents ? root_->child("MacOS") : root_;
	return holder ? holder->child(name) : nullptr;
}

std::string Bundle::executablePath(const std::string& name) const {
	return layout == Contents ? "MacOS/" + name : name;
}

Result<Value> Bundle::info() {
	Node* n = infoNode();
	
	if (!n || n->isDir()) 
		return fail(dir.path() + ": missing Info.plist");
	
	Result<Value> parsed = n->plist();
	if (!parsed.ok()) 
		return fail(n->path() + ": " + parsed.error);
	
	return parsed;
}

std::string Bundle::get(const std::string& key) {
	Result<Value> parsed = info();
	
	if (!parsed.ok()) 
		return std::string();
	
	const Value& v = parsed.value;
	return v[key].str();
}

bool Bundle::isBundle(Node& n) {
	if (!n.isDir()) 
		return false;
	
	if (hasExtension(n.name, {".app", ".appex", ".framework", ".xpc"}) && n.child("Info.plist")) 
		return true;
	
	Node* contents = n.child("Contents");
	if (hasInfoPlist(contents) &&
		hasExtension(n.name, {".app", ".appex", ".xpc", ".plugin", ".bundle", ".systemextension", ".mdimporter",
		".qlgenerator", ".prefPane", ".saver"}))
		return !endsWith(n.name, ".bundle") || contents->child("MacOS") != nullptr;
	
	return endsWith(n.name, ".framework") && currentVersion(n) != nullptr;
}

static void findBundles(Node& n, std::vector<Node*>& out, bool includeResourceBundles) {
	for (auto& c : n.children) {
		if (!c->isDir() || c->name == "_CodeSignature") continue;
		const bool resourceBundle = includeResourceBundles && hasExtension(c->name, {".bundle", ".plugin"}) &&
			(hasInfoPlist(c.get()) || hasInfoPlist(c->child("Contents")));
		if (resourceBundle || Bundle::isBundle(*c)) out.push_back(c.get());
		else findBundles(*c, out, includeResourceBundles);
	}
}

std::vector<Node*> Bundle::nested(bool includeResourceBundles) {
	std::vector<Node*> out;
	findBundles(*root_, out, includeResourceBundles);
	return out;
}

}  // namespace csign
