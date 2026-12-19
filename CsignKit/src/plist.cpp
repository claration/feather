#include "csign/plist.hpp"
#include "try.hpp"

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>

namespace csign {

const Value& Value::operator[](const std::string& k) const {
	static const Value null;
	auto it = m.find(k);
	return it == m.end() ? null : it->second;
}

namespace {

void putUtf8(std::string& o, uint32_t c) {
	if (c < 0x80) 
		o += char(c);
	else if (c < 0x800) { 
		o += char(0xC0 | c >> 6); 
		o += char(0x80 | (c & 0x3F));
	}
	else if (c < 0x10000) { 
		o += char(0xE0 | c >> 12);
		o += char(0x80 | (c >> 6 & 0x3F)); 
		o += char(0x80 | (c & 0x3F));
	}
	else { 
		o += char(0xF0 | c >> 18);
		o += char(0x80 | (c >> 12 & 0x3F)); 
		o += char(0x80 | (c >> 6 & 0x3F));
		o += char(0x80 | (c & 0x3F)); 
	}
}

const char* B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

std::string b64enc(const Bytes& b) {
	std::string o;
	
	for (size_t i = 0; i < b.size(); i += 3) {
		uint32_t n = uint32_t(b[i]) << 16 | (i + 1 < b.size() ? b[i + 1] << 8 : 0) | (i + 2 < b.size() ? b[i + 2] : 0);
		o += B64[n >> 18];
		o += B64[n >> 12 & 63];
		o += i + 1 < b.size() ? B64[n >> 6 & 63] : '=';
		o += i + 2 < b.size() ? B64[n & 63] : '=';
	}
	
	return o;
}

Bytes b64dec(const std::string& s) {
	Bytes o;
	uint32_t acc = 0;
	int bits = 0;
	
	for (char c : s) {
		const char* p = c && c != '=' ? strchr(B64, c) : nullptr;
		if (!p) 
			continue;
		
		acc = acc << 6 | uint32_t(p - B64);
		bits += 6;
		if (bits >= 8) { 
			bits -= 8; 
			o.push_back(acc >> bits & 0xFF); 
		}
	}
	
	return o;
}

std::string unescape(const std::string& s) {
	std::string o;
	
	for (size_t i = 0; i < s.size(); i++) {
		size_t e = s[i] == '&' ? s.find(';', i) : std::string::npos;
		
		if (e == std::string::npos) { 
			o += s[i]; 
			continue; 
		}
		
		std::string n = s.substr(i + 1, e - i - 1);
		
		if (n == "lt") 
			o += '<';
		else if (n == "gt") 
			o += '>';
		else if (n == "amp") 
			o += '&';
		else if (n == "quot") 
			o += '"';
		else if (n == "apos") 
			o += '\'';
		else if (n[0] == '#') 
			putUtf8(o, n[1] == 'x' ? strtoul(n.c_str() + 2, nullptr, 16) : strtoul(n.c_str() + 1, nullptr, 10));
		else o += s.substr(i, e - i + 1);
		i = e;
	}
	
	return o;
}

std::string escape(const std::string& s) {
	std::string o;
	for (char c : s) {
		if (c == '&') o += "&amp;";
		else if (c == '<') o += "&lt;";
		else if (c == '>') o += "&gt;";
		else o += c;
	}
	return o;
}

constexpr int MAX_NESTING = 64;

struct XmlReader {
	const std::string& t;
	size_t p = 0;
	
	// Returns the next element tag without the angle brackets ("dict", "/dict", "true/"), skipping prolog and comments.
	Result<std::string> tag() {
		for (;;) {
			while (p < t.size() && isspace((unsigned char)t[p])) 
				p++;
			
			if (p >= t.size() || t[p] != '<') 
				return fail("plist: malformed XML");
			
			if (t.compare(p, 4, "<!--") == 0) {
				size_t end = t.find("-->", p);
				
				if (end == std::string::npos) 
					return fail("plist: unterminated comment");
				p = end + 3;
				
				continue;
			}
			
			size_t e = t.find('>', p);
			if (e == std::string::npos) 
				return fail("plist: malformed XML");
			
			std::string s = t.substr(p + 1, e - p - 1);
			p = e + 1;
			
			if (!s.empty() && s[0] != '?' && s[0] != '!') 
				return s;
		}
	}
	
	Result<std::string> text() {
		size_t e = t.find('<', p);
		if (e == std::string::npos) return fail("plist: malformed XML");
		std::string s = unescape(t.substr(p, e - p));
		p = e;
		return s;
	}
	
	Result<Value> value(const std::string& g, int depth) {
		if (depth > MAX_NESTING) 
			return fail("plist: nesting too deep");
		
		if (g == "true/") 
			return Value(true);
		
		if (g == "false/") 
			return Value(false);
		
		if (g == "dict/")
			return Value::dict();
		
		if (g == "array/") 
			return Value::array();
		
		if (g == "string/") 
			return Value("");
		
		if (g == "dict") {
			Value v = Value::dict();
			
			for (;;) {
				CS_ASSIGN(std::string k, tag());
				if (k == "/dict") break;
				if (k != "key") return fail("plist: expected <key>");
				CS_ASSIGN(std::string name, text());
				CS_TRY(tag());  // closing </key>
				CS_ASSIGN(std::string open, tag());
				CS_ASSIGN(Value item, value(open, depth + 1));
				v.m[name] = std::move(item);
			}
			
			return v;
		}
		
		if (g == "array") {
			Value v = Value::array();
			
			for (;;) {
				CS_ASSIGN(std::string e, tag());
				if (e == "/array") break;
				CS_ASSIGN(Value item, value(e, depth + 1));
				v.a.push_back(std::move(item));
			}
			
			return v;
		}
		
		CS_ASSIGN(std::string body, text());
		CS_TRY(tag());
		
		if (g == "string") 
			return Value(body);
		
		if (g == "integer") 
			return Value((int64_t)strtoll(body.c_str(), nullptr, 10));
		
		if (g == "real") 
			return Value(strtod(body.c_str(), nullptr));
		
		if (g == "data") 
			return Value::data(b64dec(body));
		
		if (g == "date") { 
			Value v(body); 
			v.type = Value::Date; 
			return v; 
		}
		
		return fail("plist: unsupported element <" + g + ">");
	}
};

Result<Value> parseXml(const std::string& t) {
	XmlReader x{t};
	std::string g;
	
	do {
		CS_ASSIGN(std::string next, x.tag());
		g = std::move(next);
	} while (g.compare(0, 5, "plist") != 0);
	
	CS_ASSIGN(std::string open, x.tag());
	
	return x.value(open, 0);
}

bool utcTime(time_t t, std::tm& out) {
#ifdef _WIN32
	return gmtime_s(&out, &t) == 0;
#else
	return gmtime_r(&t, &out) != nullptr;
#endif
}

// Offsets, sizes and references in a binary plist come from the file, so every one of them is range checked
// before it is used (without ever computing pos + n in a way that can wrap around).
struct BinReader {
	const Bytes& b;
	size_t offSize = 0, refSize = 0, offTable = 0, numObjects = 0;
	mutable size_t budget = size_t(1) << 20;  // objects a document may expand to; references can share objects
	
	bool inRange(uint64_t pos, uint64_t n) const { return n <= b.size() && pos <= b.size() - n; }
	
	bool read(uint64_t pos, size_t n, uint64_t& v) const {
		if (n > 8 || !inRange(pos, n)) return false;
		v = 0;
		for (size_t i = 0; i < n; i++) v = v << 8 | b[pos + i];
		return true;
	}
	
	// Collection sizes live in the marker's low nibble, or in a following int object when it is 15.
	bool count(size_t& q, unsigned lo, uint64_t& n) const {
		if (lo != 15) { n = lo; return true; }
		if (q >= b.size()) return false;
		size_t width = size_t(1) << (b[q] & 15);
		if (!read(q + 1, width, n)) return false;
		q += 1 + width;
		return true;
	}
	
	Result<Value> obj(uint64_t idx, int depth) const {
		static const char* truncated = "plist: truncated binary plist";
		if (depth > MAX_NESTING) return fail("plist: nesting too deep");
		if (idx >= numObjects) return fail("plist: invalid object reference");
		if (budget == 0) return fail("plist: too many objects");
		budget--;
		
		uint64_t p = 0;
		if (!read(offTable + idx * offSize, offSize, p) || p >= b.size()) return fail(truncated);
		const uint8_t m = b[p];
		const unsigned hi = m >> 4, lo = m & 15;
		size_t q = size_t(p) + 1;
		uint64_t n = 0;
		switch (hi) {
			case 0x0: 
				return lo == 8 ? Value(false) : lo == 9 ? Value(true) : Value();
			case 0x1: {
				uint64_t v = 0;
				if (!read(q, size_t(1) << lo, v)) 
					return fail(truncated);
				return Value((int64_t)v);
			}
			case 0x2: {
				uint64_t raw = 0;
				
				if (lo != 2 && lo != 3) 
					return fail("plist: unsupported real size");
				if (!read(q, size_t(1) << lo, raw)) 
					return fail(truncated);
				
				double d;
				if (lo == 2) { uint32_t u = (uint32_t)raw; float f; memcpy(&f, &u, 4); d = f; }
				else memcpy(&d, &raw, 8);
				return Value(d);
			}
			case 0x3: {
				uint64_t raw = 0;
				if (!read(q, 8, raw)) 
					return fail(truncated);
				
				double d;
				memcpy(&d, &raw, 8);
				const double seconds = d + 978307200; // seconds from 2001-01-01 to the Unix epoch
				std::tm utc;
				char buf[32];
				
				if (!std::isfinite(seconds) || std::fabs(seconds) > 1e12 || !utcTime((time_t)seconds, utc) ||
					!strftime(buf, sizeof buf, "%Y-%m-%dT%H:%M:%SZ", &utc))
					return fail("plist: invalid date");
				
				Value v{std::string(buf)};
				v.type = Value::Date;
				return v;
			}
			case 0x4: {
				if (!count(q, lo, n)) 
					return fail(truncated);
				if (!inRange(q, n)) 
					return fail(truncated);
				
				return Value::data(Bytes(b.begin() + q, b.begin() + q + n));
			}
			case 0x5: {
				if (!count(q, lo, n))
					return fail(truncated);
				if (!inRange(q, n)) 
					return fail(truncated);
				
				return Value(std::string(reinterpret_cast<const char*>(b.data()) + q, size_t(n)));
			}
			case 0x6: {
				if (!count(q, lo, n) || n > b.size() || !inRange(q, n * 2)) return fail(truncated);
				std::string o;
				for (size_t i = 0; i < n; i++) {
					uint64_t unit = 0, low = 0;
					read(q + 2 * i, 2, unit);
					uint32_t c = (uint32_t)unit;
					if (c >= 0xD800 && c < 0xDC00 && i + 1 < n) {
						read(q + 2 * ++i, 2, low);
						c = 0x10000 + ((c - 0xD800) << 10) + ((uint32_t)low - 0xDC00);
					}
					putUtf8(o, c);
				}
				return Value(o);
			}
			case 0x8: {
				uint64_t v = 0;
				if (!read(q, lo + 1, v)) return fail(truncated);
				return Value((int64_t)v);
			}
			case 0xA: {
				if (!count(q, lo, n) || n > b.size() || !inRange(q, n * refSize)) return fail(truncated);
				Value v = Value::array();
				for (size_t i = 0; i < n; i++) {
					uint64_t ref = 0;
					read(q + i * refSize, refSize, ref);
					CS_ASSIGN(Value item, obj(ref, depth + 1));
					v.a.push_back(std::move(item));
				}
				return v;
			}
			case 0xD: {
				if (!count(q, lo, n) || n > b.size() || !inRange(q, 2 * n * refSize)) return fail(truncated);
				Value v = Value::dict();
				for (size_t i = 0; i < n; i++) {
					uint64_t keyRef = 0, valueRef = 0;
					read(q + i * refSize, refSize, keyRef);
					read(q + (n + i) * refSize, refSize, valueRef);
					CS_ASSIGN(Value key, obj(keyRef, depth + 1));
					CS_ASSIGN(Value item, obj(valueRef, depth + 1));
					v.m[key.s] = std::move(item);
				}
				return v;
			}
		}
		return fail("plist: unsupported binary object");
	}
};

void put(const Value& v, std::string& o, int depth) {
	std::string in(depth, '\t');
	
	switch (v.type) {
		case Value::Bool: 
			o += in + (v.i ? "<true/>\n" : "<false/>\n");
			break;
		case Value::Int: 
			o += in + "<integer>" + std::to_string(v.i) + "</integer>\n"; 
			break;
		case Value::Real: { 
			char buf[40]; 
			snprintf(buf, sizeof buf, "%.15g", v.r); o += in + "<real>" + buf + "</real>\n"; 
			break; 
		}
		case Value::String: 
			o += in + "<string>" + escape(v.s) + "</string>\n"; 
			break;
		case Value::Data: 
			o += in + "<data>" + b64enc(v.d) + "</data>\n"; 
			break;
		case Value::Date: 
			o += in + "<date>" + v.s + "</date>\n"; 
			break;
		case Value::Array:
			if (v.a.empty()) { 
				o += in + "<array/>\n"; 
				break; 
			}
			
			o += in + "<array>\n";
			for (auto& e : v.a) put(e, o, depth + 1);
			o += in + "</array>\n";
			
			break;
		case Value::Dict:
			if (v.m.empty()) { 
				o += in + "<dict/>\n"; 
				break; 
			}
			
			o += in + "<dict>\n";
			for (auto& kv : v.m) {
				o += in + "\t<key>" + escape(kv.first) + "</key>\n";
				put(kv.second, o, depth + 1);
			}
			
			o += in + "</dict>\n";
			break;
		case Value::Null: o += in + "<string/>\n"; 
			break;
	}
}

struct JsonReader {
	const std::string& t;
	size_t p = 0;
	
	void ws() { 
		while (p < t.size() && isspace((unsigned char)t[p])) 
			p++; 
	}
	
	bool eat(char c) { ws(); 
		if (p < t.size() && t[p] == c) { 
			p++;
			return true; 
		} 
		
		return false; 
	}
	
	Result<std::string> str() {
		std::string o;
		if (!eat('"')) return fail("json: expected string");
		while (p < t.size() && t[p] != '"') {
			char c = t[p++];
			if (c != '\\') { 
				o += c; 
				continue; 
			}
			
			if (p >= t.size()) 
				break;
			c = t[p++];
			
			switch (c) {
				case 'n': 
					o += '\n'; 
					break;
				case 't': 
					o += '\t'; 
					break;
				case 'r': 
					o += '\r'; 
					break;
				case 'b': 
					o += '\b'; 
					break;
				case 'f': 
					o += '\f'; 
					break;
				case 'u': {
					if (p + 4 > t.size()) return fail("json: bad \\u escape");
					uint32_t u = (uint32_t)strtoul(t.substr(p, 4).c_str(), nullptr, 16);
					p += 4;
					if (u >= 0xD800 && u < 0xDC00 && p + 6 <= t.size() && t.compare(p, 2, "\\u") == 0) {
						uint32_t lo = (uint32_t)strtoul(t.substr(p + 2, 4).c_str(), nullptr, 16);
						p += 6;
						u = 0x10000 + ((u - 0xD800) << 10) + (lo - 0xDC00);
					}
					putUtf8(o, u);
					break;
				}
				default: o += c;  // \" \\ \/
			}
		}
		
		if (p >= t.size()) 
			return fail("json: unterminated string");
		p++;
		
		return o;
	}
	
	Result<Value> value(int depth = 0) {
		if (depth > MAX_NESTING) return fail("json: nesting too deep");
		ws();
		if (p >= t.size()) return fail("json: unexpected end");
		char c = t[p];
		
		if (c == '{') {
			p++;
			Value v = Value::dict();
			if (eat('}')) return v;
			do {
				CS_ASSIGN(std::string k, str());
				if (!eat(':')) return fail("json: expected ':'");
				CS_ASSIGN(Value item, value(depth + 1));
				v.m[k] = std::move(item);
			} while (eat(','));
			if (!eat('}')) return fail("json: expected '}'");
			return v;
		}
		
		if (c == '[') {
			p++;
			Value v = Value::array();
			if (eat(']')) return v;
			do {
				CS_ASSIGN(Value item, value(depth + 1));
				v.a.push_back(std::move(item));
			} while (eat(','));
			if (!eat(']')) return fail("json: expected ']'");
			return v;
		}
		
		if (c == '"') {
			CS_ASSIGN(std::string s, str());
			return Value(std::move(s));
		}
		
		if (t.compare(p, 4, "true") == 0) { 
			p += 4; 
			return Value(true); 
		}
		
		if (t.compare(p, 5, "false") == 0) { 
			p += 5; 
			return Value(false); 
		}
		
		size_t e = p;
		while (e < t.size() && t[e] && strchr("+-0123456789.eE", t[e])) e++;
		if (e == p) 
			return fail("json: unsupported value");
		
		std::string num = t.substr(p, e - p);
		p = e;
		if (num.find_first_of(".eE") != std::string::npos) 
			return Value(strtod(num.c_str(), nullptr));
		
		return Value((int64_t)strtoll(num.c_str(), nullptr, 10));
	}
};

Result<std::vector<std::string>> splitPath(const std::string& path) {
	std::vector<std::string> out;
	size_t i = 0;
	
	while (i <= path.size()) {
		size_t e = path.find('/', i);
		if (e == std::string::npos) e = path.size();
		if (e > i) out.push_back(path.substr(i, e - i));
		i = e + 1;
	}
	
	if (out.empty()) 
		return fail("empty plist path");
	return out;
}

bool arrayIndex(const std::string& s, size_t& idx) {
	if (s.empty() || s.find_first_not_of("0123456789") != std::string::npos) return false;
	idx = (size_t)strtoull(s.c_str(), nullptr, 10);
	return true;
}

} // namespace

Result<Value> parseJson(const std::string& text) {
	JsonReader r{text};
	CS_ASSIGN(Value v, r.value());
	r.ws();
	if (r.p != text.size()) return fail("json: trailing characters");
	return v;
}

Result<PlistEdit> PlistEdit::parse(const std::string& arg) {
	size_t eq = arg.find('=');
	if (eq == std::string::npos || eq == 0)
		return fail("expected PATH=VALUE: " + arg);
	
	std::string path = arg.substr(0, eq), val = arg.substr(eq + 1), type;
	size_t colon = path.rfind(':');
	if (colon != std::string::npos) { type = path.substr(colon + 1); path.resize(colon); }
	if (path.empty()) 
		return fail("empty plist path: " + arg);
	
	if (type.empty()) 
		return set(path, val == "true" ? Value(true) : val == "false" ? Value(false) : Value(val));
	
	if (type == "string") 
		return set(path, Value(val));
	
	if (type == "bool") {
		if (val != "true" && val != "false") return fail("expected true or false: " + arg);
		return set(path, Value(val == "true"));
	}
	
	if (type == "int") {
		char* end = nullptr;
		long long n = strtoll(val.c_str(), &end, 10);
		if (val.empty() || *end) return fail("expected an integer: " + arg);
		return set(path, Value((int64_t)n));
	}
	
	if (type == "real") {
		char* end = nullptr;
		double d = strtod(val.c_str(), &end);
		if (val.empty() || *end) return fail("expected a number: " + arg);
		return set(path, Value(d));
	}
	
	if (type == "json") {
		CS_ASSIGN(Value json, parseJson(val));
		return set(path, std::move(json));
	}
	
	return fail("unknown value type '" + type + "' (use string, bool, int, real or json)");
}

Status applyEdit(Value& root, const PlistEdit& e) {
	CS_ASSIGN(std::vector<std::string> parts, splitPath(e.path));
	Value* cur = &root;
	
	for (size_t i = 0; i < parts.size(); i++) {
		const std::string& k = parts[i];
		const bool last = i + 1 == parts.size();
		Value* next = nullptr;
		size_t idx = 0;
		
		if (cur->type == Value::Array) {
			if (!arrayIndex(k, idx)) 
				return fail("'" + k + "' is not an array index in " + e.path);
			
			if (e.remove) {
				if (idx >= cur->a.size()) return Status();
				if (last) { cur->a.erase(cur->a.begin() + idx); return Status(); }
			} else if (idx > cur->a.size()) {
				return fail("array index out of range in " + e.path);
			} else if (idx == cur->a.size()) {
				cur->a.emplace_back();
			}
			
			next = &cur->a[idx];
		} else {
			if (cur->type == Value::Null && !e.remove) cur->type = Value::Dict;
			if (cur->type != Value::Dict) {
				if (e.remove) 
					return Status();
				return fail((i ? "'" + parts[i - 1] + "'" : std::string("the root")) + " is not a dictionary or array in " + e.path);
			}
			
			if (e.remove) {
				auto it = cur->m.find(k);
				if (it == cur->m.end()) 
					return Status();
				
				if (last) { 
					cur->m.erase(it);
					return Status(); 
				}
				
				next = &it->second;
			} else {
				next = &cur->m[k];
			}
		}
		
		if (last) { 
			*next = e.value; 
			return Status(); 
		}
		
		cur = next;
	}
	return Status();
}

Result<Value> parsePlist(const Bytes& b) {
	if (b.size() > 40 && memcmp(b.data(), "bplist00", 8) == 0) {
		BinReader r{b};
		const size_t trailer = b.size() - 32;
		r.offSize = b[trailer + 6];
		r.refSize = b[trailer + 7];
		uint64_t objects = 0, top = 0, table = 0;
		r.read(trailer + 8, 8, objects);
		r.read(trailer + 16, 8, top);
		r.read(trailer + 24, 8, table);
		if (r.offSize < 1 || r.offSize > 8 || r.refSize < 1 || r.refSize > 8 || objects == 0 || objects > b.size() ||
			table > trailer || objects * r.offSize > trailer - table)
			return fail("plist: corrupt binary plist trailer");
		r.numObjects = size_t(objects);
		r.offTable = size_t(table);
		return r.obj(top, 0);
	}
	return parseXml(std::string(b.begin(), b.end()));
}

std::string toXml(const Value& v) {
	std::string o =
	"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
	"<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
	"<plist version=\"1.0\">\n";
	put(v, o, 0);
	return o + "</plist>\n";
}

}  // namespace csign
