#pragma once

#include "../try.hpp"
#include "csign/plist.hpp"

#include <cstdint>
#include <initializer_list>
#include <string>
#include <vector>

// A small ASN.1 reader / writer, just enough for certificates, PKCS #8, PKCS #12 and CMS.
// The reader accepts BER (indefinite lengths, constructed strings) because PKCS #12 files may use it.
namespace csign::der {

constexpr uint8_t INTEGER = 0x02, BIT_STRING = 0x03, OCTET_STRING = 0x04, NULL_TAG = 0x05, OBJECT_ID = 0x06;
constexpr uint8_t SEQUENCE = 0x30, SET = 0x31, CONTEXT_0 = 0xa0, CONTEXT_1 = 0xa1;

struct Tlv {
	uint8_t tag = 0;
	const uint8_t* start = nullptr;
	const uint8_t* body = nullptr;
	size_t bodyLen = 0;
	size_t totalLen = 0;
	
	bool constructed() const {
		return (tag & 0x20) != 0;
	}
	
	Bytes raw() const {
		return Bytes(start, start + totalLen);
	}
	
	Bytes bytes() const {
		return Bytes(body, body + bodyLen);
	}
	
	// Dotted form of an OBJECT IDENTIFIER, empty if this is not a valid one.
	std::string oid() const {
		if (tag != OBJECT_ID || bodyLen == 0) {
			return "";
		}
		
		std::string out;
		uint64_t v = 0;
		for (size_t i = 0; i < bodyLen; i++) {
			if (v >> 56) {
				return "";
			}
			
			v = v << 7 | (body[i] & 0x7f);
			if (body[i] & 0x80) {
				if (i + 1 == bodyLen) {
					return "";
				}
				continue;
			}
			
			if (out.empty()) {
				uint64_t first = v < 40 ? 0 : v < 80 ? 1 : 2;
				out = std::to_string(first) + "." + std::to_string(v - first * 40);
			} else {
				out += "." + std::to_string(v);
			}
			v = 0;
		}
		
		return out;
	}
};

constexpr int MAX_BER_DEPTH = 32;

inline Result<Tlv> parseTlv(const uint8_t* p, const uint8_t* end, int depth) {
	size_t avail = size_t(end - p);
	if (avail < 2) {
		return fail("ASN.1: truncated data");
	}
	if ((p[0] & 0x1f) == 0x1f) {
		return fail("ASN.1: unsupported tag");
	}
	
	Tlv t;
	t.tag = p[0];
	t.start = p;
	
	size_t pos = 2;
	uint8_t first = p[1];
	if (first < 0x80) {
		t.bodyLen = first;
	} else if (first == 0x80) {
		if (!t.constructed() || depth > MAX_BER_DEPTH)
			return fail("ASN.1: invalid indefinite length");
		
		const uint8_t* cursor = p + pos;
		for (;;) {
			if (end - cursor >= 2 && cursor[0] == 0 && cursor[1] == 0) {
				break;
			}
			
			CS_ASSIGN(Tlv child, parseTlv(cursor, end, depth + 1));
			cursor += child.totalLen;
		}
		
		t.body = p + pos;
		t.bodyLen = size_t(cursor - t.body);
		t.totalLen = pos + t.bodyLen + 2;
		return t;
	} else {
		size_t n = first & 0x7f;
		if (n > 4 || avail - pos < n)
			return fail("ASN.1: invalid length");
		for (size_t i = 0; i < n; i++) 
			t.bodyLen = t.bodyLen << 8 | p[pos++];
	}
	
	if (t.bodyLen > avail - pos)
		return fail("ASN.1: truncated data");
	
	t.body = p + pos;
	t.totalLen = pos + t.bodyLen;
	return t;
}

// Walks the elements one level deep.
class Reader {
public:
	Reader() = default;
	Reader(const uint8_t* p, size_t n) : p_(p), end_(p + n) {}
	explicit Reader(const Bytes& b) : Reader(b.data(), b.size()) {}
	explicit Reader(const Tlv& t) : Reader(t.body, t.bodyLen) {}
	
	bool empty() const {
		return p_ >= end_;
	}
	
	uint8_t peek() const {
		return empty() ? 0 : *p_;
	}
	
	Result<Tlv> next() {
		CS_ASSIGN(Tlv t, parseTlv(p_, end_, 0));
		p_ += t.totalLen;
		return t;
	}
	
	Result<Tlv> next(uint8_t tag) {
		CS_ASSIGN(Tlv t, next());
		if (t.tag != tag) {
			return fail("ASN.1: unexpected element");
		}
		return t;
	}
	
private:
	const uint8_t* p_ = nullptr;
	const uint8_t* end_ = nullptr;
};

// The value of an OCTET STRING, which BER may split into several constructed chunks.
inline Result<Bytes> octetValue(const Tlv& t, int depth = 0) {
	if (!t.constructed())
		return t.bytes();
	if (depth > MAX_BER_DEPTH)
		return fail("ASN.1: nested too deeply");
	
	Bytes out;
	Reader r(t);
	while (!r.empty()) {
		CS_ASSIGN(Tlv chunk, r.next());
		CS_ASSIGN(Bytes part, octetValue(chunk, depth + 1));
		out.insert(out.end(), part.begin(), part.end());
	}
	
	return out;
}

inline Result<uint64_t> uintValue(const Tlv& t) {
	if (t.tag != INTEGER || t.bodyLen == 0 || t.bodyLen > 9 || (t.body[0] & 0x80))
		return fail("ASN.1: unsupported integer");
	
	uint64_t v = 0;
	for (size_t i = 0; i < t.bodyLen; i++) {
		if (v >> 56) {
			return fail("ASN.1: integer too large");
		}
		v = v << 8 | t.body[i];
	}
	
	return v;
}

inline Bytes cat(std::initializer_list<Bytes> parts) {
	Bytes out;
	for (const Bytes& part : parts) {
		out.insert(out.end(), part.begin(), part.end());
	}
	
	return out;
}

inline Bytes enc(uint8_t tag, const Bytes& body) {
	Bytes out{tag};
	size_t n = body.size();
	if (n < 0x80) {
		out.push_back(uint8_t(n));
	} else {
		Bytes len;
		for (; n; n >>= 8) {
			len.insert(len.begin(), uint8_t(n));
		}
		out.push_back(uint8_t(0x80 | len.size()));
		out.insert(out.end(), len.begin(), len.end());
	}
	
	out.insert(out.end(), body.begin(), body.end());
	return out;
}

inline Bytes seq(std::initializer_list<Bytes> parts) {
	return enc(SEQUENCE, cat(parts));
}

inline Bytes set(const Bytes& body) {
	return enc(SET, body);
}

inline Bytes octetString(const Bytes& b) {
	return enc(OCTET_STRING, b);
}

inline Bytes integer(uint8_t v) {
	return enc(INTEGER, Bytes{v});
}

inline Bytes null() {
	return Bytes{NULL_TAG, 0};
}

// Encodes a dotted object identifier such as "1.2.840.113549.1.1.1".
inline Bytes objectId(const std::string& dotted) {
	std::vector<uint64_t> arcs;
	uint64_t arc = 0;
	for (char c : dotted) {
		if (c == '.') {
			arcs.push_back(arc);
			arc = 0;
		} else {
			arc = arc * 10 + uint64_t(c - '0');
		}
	}
	
	arcs.push_back(arc);
	
	Bytes body;
	for (size_t i = 0; i < arcs.size(); i++) {
		if (i == 1) {
			continue;
		}
		
		uint64_t v = i == 0 ? arcs[0] * 40 + (arcs.size() > 1 ? arcs[1] : 0) : arcs[i];
		Bytes group{uint8_t(v & 0x7f)};
		for (v >>= 7; v; v >>= 7) {
			group.insert(group.begin(), uint8_t(0x80 | (v & 0x7f)));
		}
		body.insert(body.end(), group.begin(), group.end());
	}
	
	return enc(OBJECT_ID, body);
}

}  // namespace csign::der
