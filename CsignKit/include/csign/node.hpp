#pragma once
#include "plist.hpp"
#include <functional>
#include <memory>
#include <string>
#include <unordered_set>
#include <vector>

namespace csign {

Result<Bytes> readFile(const std::string& path);
Status writeFile(const std::string& path, const Bytes& data);

// A file, directory or symlink. Nodes read from a zip keep a pointer to their still-compressed
// bytes and only inflate on data(), so entries nobody touches are copied through verbatim on save.
class Node {
public:
	std::string name;
	uint32_t mode = 0100644; // type bits & permissions
	Node* parent = nullptr;
	std::vector<std::unique_ptr<Node>> children;
	
	bool isDir() const { 
		return (mode & 0170000) == 040000; 
	}
	
	bool isLink() const { 
		return (mode & 0170000) == 0120000; 
	}
	
	// Brings the contents into memory (a no-op if they already are). Fails if the entry is corrupt or unreadable.
	Status load();
	// The contents, loaded on demand. If loading fails this is an empty buffer, so call load() first when the
	// difference between "empty" and "unreadable" matters.
	const Bytes& data();
	Bytes peek(size_t n);  // up to the first n bytes, without inflating the whole entry; empty if unreadable
	size_t size();         // content size, without loading it
	bool inMemory() const { return loaded_; }
	// Feeds the contents to `fn` in pieces without keeping them in memory (hashing, copying).
	Status stream(const std::function<void(const uint8_t*, size_t)>& fn);
	Result<Bytes> take();  // hands the contents over; the node is empty until set() is called
	void release();        // drops the in-memory copy of an untouched zip/disk entry; data() loads it again
	void drop();           // drops the contents for good; only for nodes that have been written out
	
	std::string srcPath;   // files of a loaded directory are read from here on demand
	void set(Bytes d);
	
	Result<Value> plist() { 
		Status s = load(); 
		return s.ok() ? parsePlist(data_) : Result<Value>(fail(s.error)); 
	}
	
	void setPlist(const Value& v) { 
		std::string x = toXml(v); 
		set(Bytes(x.begin(), x.end())); 
	}
	
	Node* child(const std::string& n);
	Node* find(const std::string& path);                    // e.g. "Payload/App.app/Info.plist"
	Node* make(const std::string& path, bool dir = false);  // creates missing parents
	static constexpr size_t MAX_DEPTH = 128;                // deepest tree the loaders accept; bounds the tree walks' recursion
	
	void remove(const std::string& n);
	Status removeFile(const std::string& n);
	const std::vector<std::string>& removedFiles() const { 
		return removedFiles_; 
	}
	
	Status removeDir(const std::string& n);
	const std::vector<std::string>& removedDirs() const { 
		return removedDirs_; 
	}
	
	std::string path() const;
	
	struct Raw { const uint8_t* p = nullptr; uint32_t csize = 0, usize = 0, crc = 0; uint16_t method = 0; } raw;
	uint16_t dosTime = 0, dosDate = 0x21;
	bool dirty = false;
	
	// Deflate block boundaries of the original zip entry (bit offset in the compressed stream, offset in the
	// inflated data), recorded while inflating large entries.
	struct Block { uint64_t bit; uint32_t out; };
	const std::vector<Block>& blocks() const { 
		return blocks_; 
	}
	
	// Set after set() when bytes [spliceHead, spliceTail) still equal the original entry's, so the writer
	// can copy the original compressed blocks for that range and only recompress the rest.
	size_t spliceHead = 0, spliceTail = 0;
	
private:
	Bytes data_;
	bool loaded_ = false;
	std::vector<Block> blocks_;
	std::vector<std::string> removedFiles_;
	std::vector<std::string> removedDirs_;
};

// Writes a Node tree as a zip into "<path>.csignprocessing" and renames it to <path> in finish().
// Entries are packed and written by worker threads as soon as they are ready, so output can be
// produced while the tree is still being modified:
//   - begin() takes a snapshot of the tree; entries not listed in `pending` are written right away.
//   - Nodes in `pending` are written once ready() is called for them (after their final set()).
// The tree must not gain or lose nodes between begin() and finish(). If the stream is destroyed
// before finish() succeeds, the temporary file is deleted and the target is left untouched.
class ZipStream {
public:
	ZipStream(const std::string& path, int level = 6, unsigned threads = 0);
	~ZipStream();
	ZipStream(const ZipStream&) = delete;
	ZipStream& operator=(const ZipStream&) = delete;
	
	Status begin(Node& root, const std::unordered_set<const Node*>& pending = {});
	// Hands a pending node over for writing (thread-safe). Its contents are freed once written, and the call
	// waits while more than the memory limit of handed-over data is still waiting to be written.
	Status ready(Node& n);
	void setMemoryLimit(size_t bytes); // default: 256 MiB
	Status finish();
	
private:
	struct Impl;
	std::unique_ptr<Impl> impl_;
};

// .ipa
class Package {
public:
	enum Kind { Ipa, Dir, File };
	
	Kind kind = File;
	
	static Result<Package> open(const std::string& path);
	Status save(const std::string& path, int zipLevel = 6, unsigned threads = 0);
	
	Node& root() { 
		return *root_; 
	}
	
	Node* mainBundle();
	
private:
	std::shared_ptr<const uint8_t> archive_; // ipa
	size_t archiveSize_ = 0;
	std::unique_ptr<Node> root_ = std::make_unique<Node>();
	std::string srcDir_;
	
	Status loadZip();
	Status saveZip(const std::string& path, int level, unsigned threads);
};

// .app
class Bundle {
public:
	enum Layout { Flat, Contents, Versioned };
	
	explicit Bundle(Node& dir);
	Node& dir;
	Layout layout;
	
	static bool isBundle(Node& n);

	Node& root() { return *root_; }
	Node* infoNode();
	Result<Value> info();
	
	// Info.plist
	std::string get(const std::string& key);
	
	std::string identifier() { 
		return get("CFBundleIdentifier"); 
	}
	std::string version() { 
		return get("CFBundleShortVersionString"); 
	}
	Node* executable() { 
		return executable(get("CFBundleExecutable")); 
	}
	
	Node* executable(const std::string& name);
	std::string executablePath(const std::string& name) const;
	
	std::string profileName() const { 
		return layout == Contents ? "embedded.provisionprofile" : "embedded.mobileprovision"; 
	}
	
	std::vector<Node*> nested(bool includeResourceBundles = false);
	
private:
	Node* root_;
};

}  // namespace csign
