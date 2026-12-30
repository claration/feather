#include "pki.hpp"

#include "der.hpp"

#include <cstring>
#include <map>

namespace csign::pki {

namespace {

using crypto::Cipher;
using crypto::Hash;

const char* const PKCS12_PBE = "1.2.840.113549.1.12.1.";
const char* const PBES2 = "1.2.840.113549.1.5.13";
const char* const PBKDF2 = "1.2.840.113549.1.5.12";
const char* const RSA_ENCRYPTION = "1.2.840.113549.1.1.1";
const char* const EC_PUBLIC_KEY = "1.2.840.10045.2.1";

constexpr uint64_t MAX_ITERATIONS = 100000000;

bool hashFor(const std::string& oid, Hash& hash) {
	static const struct { const char* oid; Hash hash; } table[] = {
		{"1.2.840.113549.2.5", Hash::MD5},
		{"1.3.14.3.2.26", Hash::SHA1},
		{"2.16.840.1.101.3.4.2.4", Hash::SHA224},
		{"2.16.840.1.101.3.4.2.1", Hash::SHA256},
		{"2.16.840.1.101.3.4.2.2", Hash::SHA384},
		{"2.16.840.1.101.3.4.2.3", Hash::SHA512},
		{"1.2.840.113549.2.7", Hash::SHA1},
		{"1.2.840.113549.2.8", Hash::SHA224},
		{"1.2.840.113549.2.9", Hash::SHA256},
		{"1.2.840.113549.2.10", Hash::SHA384},
		{"1.2.840.113549.2.11", Hash::SHA512},
	};
	
	for (const auto& entry : table) {
		if (oid == entry.oid) {
			hash = entry.hash;
			return true;
		}
	}
	return false;
}

// MARK: - Password

// PKCS #12 derives its keys from the password as a BMPString (UTF-16BE with a terminating null),
// everything else from the UTF-8 bytes.
struct Password {
	Bytes utf8;
	Bytes bmp;
};

Result<Bytes> toBmp(const std::string& s) {
	Bytes out;
	auto put = [&](uint32_t unit) {
		out.push_back(uint8_t(unit >> 8));
		out.push_back(uint8_t(unit));
	};
	
	for (size_t i = 0; i < s.size();) {
		uint8_t c = uint8_t(s[i]);
		size_t extra = c < 0x80 ? 0 : (c >> 5) == 6 ? 1 : (c >> 4) == 14 ? 2 : (c >> 3) == 30 ? 3 : size_t(-1);
		if (extra == size_t(-1) || s.size() - i <= extra) {
			return fail("the password is not valid UTF-8");
		}
		
		uint32_t cp = extra == 0 ? c : c & (0x3f >> extra);
		for (size_t k = 1; k <= extra; k++) {
			uint8_t cont = uint8_t(s[i + k]);
			if ((cont & 0xc0) != 0x80) {
				return fail("the password is not valid UTF-8");
			}
			cp = cp << 6 | (cont & 0x3f);
		}
		i += extra + 1;
		
		if (cp >= 0x10000) {
			cp -= 0x10000;
			put(0xd800 + (cp >> 10));
			put(0xdc00 + (cp & 0x3ff));
		} else {
			put(cp);
		}
	}
	
	put(0);
	return out;
}

// An empty password is ambiguous: PKCS #12 files exist with no password at all and with an empty string.
Result<std::vector<Password>> passwordCandidates(const std::string& s) {
	Bytes utf8(s.begin(), s.end());
	if (s.empty()) {
		return std::vector<Password>{{utf8, {}}, {utf8, {0, 0}}};
	}
	
	CS_ASSIGN(Bytes bmp, toBmp(s));
	return std::vector<Password>{{utf8, bmp}};
}

// MARK: - Key derivation

// The PKCS #12 key derivation of RFC 7292, appendix B.
Result<Bytes> pkcs12Kdf(Hash h, const Bytes& password, const Bytes& salt, uint64_t iterations, uint8_t id, size_t length) {
	const size_t u = crypto::digestSize(h), v = crypto::blockSize(h);
	auto fill = [&](const Bytes& source) {
		Bytes out;
		if (!source.empty()) {
			size_t n = v * ((source.size() + v - 1) / v);
			for (size_t i = 0; i < n; i++) {
				out.push_back(source[i % source.size()]);
			}
		}
		return out;
	};
	
	Bytes diversifier(v, id);
	Bytes mixed = fill(salt);
	Bytes pw = fill(password);
	mixed.insert(mixed.end(), pw.begin(), pw.end());
	
	Bytes out;
	while (out.size() < length) {
		Bytes a = diversifier;
		a.insert(a.end(), mixed.begin(), mixed.end());
		for (uint64_t i = 0; i < iterations; i++) {
			CS_ASSIGN(Bytes next, crypto::hash(h, a));
			a = std::move(next);
		}
		out.insert(out.end(), a.begin(), a.end());
		
		Bytes b(v);
		for (size_t i = 0; i < v; i++) {
			b[i] = a[i % u];
		}
		for (size_t block = 0; block < mixed.size(); block += v) {
			unsigned carry = 1;
			for (size_t k = v; k-- > 0;) {
				carry += mixed[block + k] + b[k];
				mixed[block + k] = uint8_t(carry);
				carry >>= 8;
			}
		}
	}
	
	out.resize(length);
	return out;
}

// PKCS #5 v1.5 key derivation: the hash applied `iterations` times, split into key and IV.
Result<Bytes> pbkdf1(Hash h, const Bytes& password, const Bytes& salt, uint64_t iterations) {
	Bytes t = password;
	t.insert(t.end(), salt.begin(), salt.end());
	for (uint64_t i = 0; i < iterations; i++) {
		CS_ASSIGN(Bytes next, crypto::hash(h, t));
		t = std::move(next);
	}
	return t;
}

// MARK: - Encryption schemes

struct Pbkdf2Params {
	Bytes salt;
	uint64_t iterations = 0;
	size_t keyLength = 0;
	Hash prf = Hash::SHA1;
};

// An AlgorithmIdentifier of PBKDF2.
Result<Pbkdf2Params> readPbkdf2(const der::Tlv& algorithm) {
	der::Reader r(algorithm);
	CS_ASSIGN(der::Tlv oid, r.next(der::OBJECT_ID));
	if (oid.oid() != PBKDF2)
		return fail("unsupported key derivation function");
	
	CS_ASSIGN(der::Tlv params, r.next(der::SEQUENCE));
	der::Reader p(params);
	CS_ASSIGN(der::Tlv salt, p.next(der::OCTET_STRING));
	CS_ASSIGN(der::Tlv iterations, p.next(der::INTEGER));
	
	Pbkdf2Params out;
	out.salt = salt.bytes();
	CS_ASSIGN(uint64_t count, der::uintValue(iterations));
	out.iterations = count;
	
	while (!p.empty()) {
		CS_ASSIGN(der::Tlv field, p.next());
		if (field.tag == der::INTEGER) {
			CS_ASSIGN(uint64_t length, der::uintValue(field));
			out.keyLength = size_t(length);
		} else if (field.tag == der::SEQUENCE) {
			der::Reader pr(field);
			CS_ASSIGN(der::Tlv prfOid, pr.next(der::OBJECT_ID));
			if (!hashFor(prfOid.oid(), out.prf)) {
				return fail("unsupported PBKDF2 digest");
			}
		}
	}
	
	if (out.iterations == 0 || out.iterations > MAX_ITERATIONS)
		return fail("unsupported iteration count");
	
	return out;
}

Result<Bytes> decryptPbes2(der::Reader& r, const Bytes& data, const Password& pw) {
	CS_ASSIGN(der::Tlv params, r.next(der::SEQUENCE));
	der::Reader p(params);
	CS_ASSIGN(der::Tlv kdf, p.next(der::SEQUENCE));
	CS_ASSIGN(der::Tlv scheme, p.next(der::SEQUENCE));
	CS_ASSIGN(Pbkdf2Params kdfParams, readPbkdf2(kdf));
	
	der::Reader s(scheme);
	CS_ASSIGN(der::Tlv oid, s.next(der::OBJECT_ID));
	CS_ASSIGN(der::Tlv ivTlv, s.next(der::OCTET_STRING));
	
	static const struct { const char* oid; Cipher cipher; size_t keySize; } schemes[] = {
		{"2.16.840.1.101.3.4.1.2", Cipher::AES, 16},
		{"2.16.840.1.101.3.4.1.22", Cipher::AES, 24},
		{"2.16.840.1.101.3.4.1.42", Cipher::AES, 32},
		{"1.2.840.113549.3.7", Cipher::DES3, 24},
		{"1.3.14.3.2.7", Cipher::DES, 8},
	};
	
	std::string id = oid.oid();
	for (const auto& candidate : schemes) {
		if (id != candidate.oid) {
			continue;
		}
		
		if (kdfParams.keyLength && kdfParams.keyLength != candidate.keySize) {
			return fail("invalid key length");
		}
		
		CS_ASSIGN(Bytes key, crypto::pbkdf2(kdfParams.prf, pw.utf8, kdfParams.salt, uint32_t(kdfParams.iterations), candidate.keySize));
		return crypto::decrypt(candidate.cipher, key, ivTlv.bytes(), data);
	}
	
	return fail("unsupported encryption scheme");
}

// Decrypts `data` as described by an AlgorithmIdentifier: PKCS #12 PBE, PKCS #5 v1.5 or PBES2.
Result<Bytes> decryptPbe(const der::Tlv& algorithm, const Bytes& data, const Password& pw) {
	der::Reader r(algorithm);
	CS_ASSIGN(der::Tlv oidTlv, r.next(der::OBJECT_ID));
	std::string oid = oidTlv.oid();
	if (oid == PBES2)
		return decryptPbes2(r, data, pw);
	
	CS_ASSIGN(der::Tlv params, r.next(der::SEQUENCE));
	der::Reader p(params);
	CS_ASSIGN(der::Tlv saltTlv, p.next(der::OCTET_STRING));
	CS_ASSIGN(der::Tlv iterTlv, p.next(der::INTEGER));
	CS_ASSIGN(uint64_t iterations, der::uintValue(iterTlv));
	if (iterations == 0 || iterations > MAX_ITERATIONS)
		return fail("unsupported iteration count");
	
	Bytes salt = saltTlv.bytes();
	
	if (oid.compare(0, strlen(PKCS12_PBE), PKCS12_PBE) == 0) {
		struct Scheme { Cipher cipher; size_t keySize; size_t usedKey; };
		static const Scheme schemes[] = {
			{Cipher::RC4, 16, 16},  // 1: 128 bit RC4
			{Cipher::RC4, 5, 5},    // 2: 40 bit RC4
			{Cipher::DES3, 24, 24}, // 3: three key 3DES
			{Cipher::DES3, 24, 16}, // 4: two key 3DES (K1 K2 K1)
			{Cipher::RC2, 16, 16},  // 5: 128 bit RC2
			{Cipher::RC2, 5, 5},    // 6: 40 bit RC2
		};
		
		std::string kind = oid.substr(strlen(PKCS12_PBE));
		if (kind.size() != 1 || kind[0] < '1' || kind[0] > '6')
			return fail("unsupported encryption scheme");
		
		const Scheme& scheme = schemes[kind[0] - '1'];
		CS_ASSIGN(Bytes key, pkcs12Kdf(Hash::SHA1, pw.bmp, salt, iterations, 1, scheme.usedKey));
		if (scheme.usedKey < scheme.keySize) {
			Bytes head(key.begin(), key.begin() + (scheme.keySize - scheme.usedKey));
			key.insert(key.end(), head.begin(), head.end());
		}
		
		Bytes iv;
		if (scheme.cipher != Cipher::RC4) {
			CS_ASSIGN(Bytes derived, pkcs12Kdf(Hash::SHA1, pw.bmp, salt, iterations, 2, 8));
			iv = std::move(derived);
		}
		
		return crypto::decrypt(scheme.cipher, key, iv, data);
	}
	
	// PKCS #5 v1.5: pbeWithMD5AndDES (3), MD5AndRC2 (6), SHA1AndDES (10), SHA1AndRC2 (11), all with 64 bit keys.
	static const struct { const char* oid; Hash hash; Cipher cipher; } legacy[] = {
		{"1.2.840.113549.1.5.3", Hash::MD5, Cipher::DES},
		{"1.2.840.113549.1.5.6", Hash::MD5, Cipher::RC2},
		{"1.2.840.113549.1.5.10", Hash::SHA1, Cipher::DES},
		{"1.2.840.113549.1.5.11", Hash::SHA1, Cipher::RC2},
	};
	
	for (const auto& scheme : legacy) {
		if (oid != scheme.oid) {
			continue;
		}
		
		CS_ASSIGN(Bytes derived, pbkdf1(scheme.hash, pw.utf8, salt, iterations));
		Bytes key(derived.begin(), derived.begin() + 8), iv(derived.begin() + 8, derived.begin() + 16);
		return crypto::decrypt(scheme.cipher, key, iv, data);
	}
	
	return fail("unsupported encryption scheme");
}

// MARK: - PKCS #8

bool isSequence(const Bytes& b) {
	der::Reader r(b);
	return r.next(der::SEQUENCE).ok();
}

Result<Bytes> decryptPkcs8(const Bytes& encrypted, const std::string& password) {
	der::Reader top(encrypted);
	CS_ASSIGN(der::Tlv info, top.next(der::SEQUENCE));
	der::Reader r(info);
	CS_ASSIGN(der::Tlv algorithm, r.next(der::SEQUENCE));
	CS_ASSIGN(der::Tlv data, r.next(der::OCTET_STRING));
	CS_ASSIGN(Bytes cipherText, der::octetValue(data));
	CS_ASSIGN(std::vector<Password> candidates, passwordCandidates(password));
	
	std::string error = "cannot decrypt the private key (wrong password?)";
	for (const Password& pw : candidates) {
		Result<Bytes> plain = decryptPbe(algorithm, cipherText, pw);
		if (plain.ok() && isSequence(plain.value))
			return plain;
		if (!plain.ok() && plain.error.compare(0, 11, "unsupported") == 0)
			error = plain.error;
	}
	return fail(error);
}

}  // namespace

#if defined(__APPLE__) && !defined(CSIGN_USE_OPENSSL)

// ---- PKCS #12

namespace {

const char* const ID_DATA = "1.2.840.113549.1.7.1";
const char* const ID_ENCRYPTED_DATA = "1.2.840.113549.1.7.6";
const char* const PBMAC1 = "1.2.840.113549.1.5.14";
const char* const KEY_BAG = "1.2.840.113549.1.12.10.1.1";
const char* const SHROUDED_KEY_BAG = "1.2.840.113549.1.12.10.1.2";
const char* const CERT_BAG = "1.2.840.113549.1.12.10.1.3";
const char* const X509_CERTIFICATE = "1.2.840.113549.1.9.22.1";

struct Safe {
	std::vector<Bytes> keys;
	std::vector<Bytes> certs;
};

Result<Bytes> contentOf(const der::Tlv& wrapper) {
	der::Reader r(wrapper);
	CS_ASSIGN(der::Tlv inner, r.next());
	return der::octetValue(inner);
}

Status readSafeContents(const Bytes& contents, const Password& pw, Safe& out) {
	der::Reader top(contents);
	CS_ASSIGN(der::Tlv bags, top.next(der::SEQUENCE));
	der::Reader list(bags);
	
	while (!list.empty()) {
		CS_ASSIGN(der::Tlv bag, list.next(der::SEQUENCE));
		der::Reader fields(bag);
		CS_ASSIGN(der::Tlv bagId, fields.next(der::OBJECT_ID));
		CS_ASSIGN(der::Tlv value, fields.next(der::CONTEXT_0));
		der::Reader v(value);
		CS_ASSIGN(der::Tlv inner, v.next());
		std::string id = bagId.oid();
		
		if (id == KEY_BAG) {
			out.keys.push_back(inner.raw());
		} else if (id == SHROUDED_KEY_BAG) {
			der::Reader e(inner);
			CS_ASSIGN(der::Tlv algorithm, e.next(der::SEQUENCE));
			CS_ASSIGN(der::Tlv data, e.next(der::OCTET_STRING));
			CS_ASSIGN(Bytes cipherText, der::octetValue(data));
			CS_ASSIGN(Bytes plain, decryptPbe(algorithm, cipherText, pw));
			if (!isSequence(plain))
				return fail("cannot decrypt the private key (wrong password?)");
			
			out.keys.push_back(std::move(plain));
		} else if (id == CERT_BAG) {
			der::Reader c(inner);
			CS_ASSIGN(der::Tlv certId, c.next(der::OBJECT_ID));
			if (certId.oid() != X509_CERTIFICATE) {
				continue;
			}
			CS_ASSIGN(der::Tlv certValue, c.next(der::CONTEXT_0));
			CS_ASSIGN(Bytes certDer, contentOf(certValue));
			out.certs.push_back(std::move(certDer));
		}
	}
	return Status();
}

Result<Safe> readAuthenticatedSafe(const Bytes& authSafe, const Password& pw) {
	der::Reader top(authSafe);
	CS_ASSIGN(der::Tlv infos, top.next(der::SEQUENCE));
	der::Reader list(infos);
	
	Safe out;
	while (!list.empty()) {
		CS_ASSIGN(der::Tlv info, list.next(der::SEQUENCE));
		der::Reader r(info);
		CS_ASSIGN(der::Tlv type, r.next(der::OBJECT_ID));
		CS_ASSIGN(der::Tlv content, r.next(der::CONTEXT_0));
		std::string id = type.oid();
		
		if (id == ID_DATA) {
			CS_ASSIGN(Bytes contents, contentOf(content));
			CS_TRY(readSafeContents(contents, pw, out));
		} else if (id == ID_ENCRYPTED_DATA) {
			der::Reader c(content);
			CS_ASSIGN(der::Tlv encrypted, c.next(der::SEQUENCE));
			der::Reader e(encrypted);
			CS_TRY(e.next(der::INTEGER));
			CS_ASSIGN(der::Tlv encInfo, e.next(der::SEQUENCE));
			der::Reader ei(encInfo);
			CS_TRY(ei.next(der::OBJECT_ID));
			CS_ASSIGN(der::Tlv algorithm, ei.next(der::SEQUENCE));
			CS_ASSIGN(der::Tlv data, ei.next());  // [0] IMPLICIT OCTET STRING
			CS_ASSIGN(Bytes cipherText, der::octetValue(data));
			CS_ASSIGN(Bytes plain, decryptPbe(algorithm, cipherText, pw));
			CS_TRY(readSafeContents(plain, pw, out));
		} else {
			return fail("unsupported PKCS #12 content");
		}
	}
	return out;
}

bool sameBytes(const Bytes& a, const Bytes& b) {
	if (a.size() != b.size()) {
		return false;
	}
	
	uint8_t diff = 0;
	for (size_t i = 0; i < a.size(); i++) {
		diff |= a[i] ^ b[i];
	}
	return diff == 0;
}

// Checks the MAC of the authSafe bytes: HMAC with a PKCS #12 derived key, or PBMAC1 (RFC 9579).
Result<bool> macMatches(const der::Tlv& macData, const Bytes& authSafe, const Password& pw) {
	der::Reader r(macData);
	CS_ASSIGN(der::Tlv digestInfo, r.next(der::SEQUENCE));
	CS_ASSIGN(der::Tlv saltTlv, r.next(der::OCTET_STRING));
	uint64_t iterations = 1;
	if (!r.empty()) {
		CS_ASSIGN(der::Tlv iterTlv, r.next(der::INTEGER));
		CS_ASSIGN(uint64_t count, der::uintValue(iterTlv));
		iterations = count;
	}
	if (iterations == 0 || iterations > MAX_ITERATIONS) {
		return fail("unsupported iteration count");
	}
	
	der::Reader d(digestInfo);
	CS_ASSIGN(der::Tlv algorithm, d.next(der::SEQUENCE));
	CS_ASSIGN(der::Tlv digestTlv, d.next(der::OCTET_STRING));
	der::Reader a(algorithm);
	CS_ASSIGN(der::Tlv oidTlv, a.next(der::OBJECT_ID));
	std::string oid = oidTlv.oid();
	
	Hash hash = Hash::SHA1;
	Bytes key;
	if (oid == PBMAC1) {
		CS_ASSIGN(der::Tlv params, a.next(der::SEQUENCE));
		der::Reader p(params);
		CS_ASSIGN(der::Tlv kdf, p.next(der::SEQUENCE));
		CS_ASSIGN(der::Tlv scheme, p.next(der::SEQUENCE));
		CS_ASSIGN(Pbkdf2Params kdfParams, readPbkdf2(kdf));
		
		der::Reader s(scheme);
		CS_ASSIGN(der::Tlv schemeOid, s.next(der::OBJECT_ID));
		if (!hashFor(schemeOid.oid(), hash)) {
			return fail("unsupported MAC algorithm");
		}
		
		size_t length = kdfParams.keyLength ? kdfParams.keyLength : crypto::digestSize(hash);
		CS_ASSIGN(Bytes derived, crypto::pbkdf2(kdfParams.prf, pw.utf8, kdfParams.salt, uint32_t(kdfParams.iterations), length));
		key = std::move(derived);
	} else {
		if (!hashFor(oid, hash)) {
			return fail("unsupported MAC algorithm");
		}
		
		CS_ASSIGN(Bytes derived, pkcs12Kdf(hash, pw.bmp, saltTlv.bytes(), iterations, 3, crypto::digestSize(hash)));
		key = std::move(derived);
	}
	
	CS_ASSIGN(Bytes mac, crypto::hmac(hash, key, authSafe.data(), authSafe.size()));
	return sameBytes(mac, digestTlv.bytes());
}

}  // namespace

Result<Pkcs12> parsePkcs12(const Bytes& data, const std::string& password) {
	const std::string invalid = "not a valid .p12 file";
	der::Reader top(data);
	Result<der::Tlv> pfx = top.next(der::SEQUENCE);
	if (!pfx.ok()) {
		return fail(invalid);
	}
	
	der::Reader r(pfx.value);
	CS_TRY(r.next(der::INTEGER));  // version
	Result<der::Tlv> contentInfo = r.next(der::SEQUENCE);
	if (!contentInfo.ok()) {
		return fail(invalid);
	}
	
	der::Reader ci(contentInfo.value);
	Result<der::Tlv> type = ci.next(der::OBJECT_ID);
	Result<der::Tlv> content = ci.next(der::CONTEXT_0);
	if (!type.ok() || !content.ok() || type.value.oid() != ID_DATA) {
		return fail(invalid);
	}
	
	Result<Bytes> authSafe = contentOf(content.value);
	if (!authSafe.ok()) {
		return fail(invalid);
	}
	
	bool hasMac = !r.empty();
	der::Tlv macData;
	if (hasMac) {
		Result<der::Tlv> mac = r.next(der::SEQUENCE);
		if (!mac.ok()) {
			return fail(invalid);
		}
		macData = mac.value;
	}
	
	CS_ASSIGN(std::vector<Password> candidates, passwordCandidates(password));
	std::string error = "cannot open .p12 (wrong password?)";
	for (const Password& pw : candidates) {
		if (hasMac) {
			Result<bool> matches = macMatches(macData, authSafe.value, pw);
			if (!matches.ok()) {
				return fail(matches.error);
			}
			if (!matches.value) {
				continue;
			}
		}
		
		Result<Safe> safe = readAuthenticatedSafe(authSafe.value, pw);
		if (safe.ok()) {
			Pkcs12 out;
			out.keys = std::move(safe.value.keys);
			out.certs = std::move(safe.value.certs);
			return out;
		}
		
		error = safe.error.compare(0, 11, "unsupported") == 0 ? safe.error : "cannot open .p12 (wrong password?)";
	}
	
	return fail(error);
}

#endif

// MARK: - PEM

namespace {

struct PemBlock {
	std::string label;
	std::map<std::string, std::string> headers;
	Bytes der;
};

Bytes decodeBase64(const std::string& s) {
	Bytes out;
	uint32_t acc = 0;
	int bits = 0;
	for (char c : s) {
		int v = c >= 'A' && c <= 'Z' ? c - 'A' : c >= 'a' && c <= 'z' ? c - 'a' + 26 : c >= '0' && c <= '9' ? c - '0' + 52 : c == '+' ? 62 : c == '/' ? 63 : -1;
		if (v < 0) {
			continue;
		}
		
		acc = acc << 6 | uint32_t(v);
		bits += 6;
		if (bits >= 8) {
			bits -= 8;
			out.push_back(uint8_t(acc >> bits));
		}
	}
	return out;
}

std::string trim(const std::string& s) {
	size_t a = s.find_first_not_of(" \t\r\n"), b = s.find_last_not_of(" \t\r\n");
	return a == std::string::npos ? "" : s.substr(a, b - a + 1);
}

std::vector<PemBlock> readPem(const Bytes& text) {
	std::string s(text.begin(), text.end());
	std::vector<PemBlock> blocks;
	
	size_t pos = 0;
	while ((pos = s.find("-----BEGIN ", pos)) != std::string::npos) {
		size_t labelEnd = s.find("-----", pos + 11);
		if (labelEnd == std::string::npos) {
			break;
		}
		
		PemBlock block;
		block.label = s.substr(pos + 11, labelEnd - pos - 11);
		size_t bodyStart = labelEnd + 5;
		std::string endMarker = "-----END " + block.label + "-----";
		size_t end = s.find(endMarker, bodyStart);
		if (end == std::string::npos) {
			break;
		}
		
		std::string base64;
		size_t line = bodyStart;
		while (line < end) {
			size_t eol = s.find('\n', line);
			eol = eol == std::string::npos || eol > end ? end : eol;
			std::string content = trim(s.substr(line, eol - line));
			size_t colon = content.find(':');
			if (colon != std::string::npos) {
				block.headers[trim(content.substr(0, colon))] = trim(content.substr(colon + 1));
			} else {
				base64 += content;
			}
			line = eol + 1;
		}
		
		block.der = decodeBase64(base64);
		blocks.push_back(std::move(block));
		pos = end + endMarker.size();
	}
	return blocks;
}

bool fromHex(const std::string& s, Bytes& out) {
	if (s.size() % 2) {
		return false;
	}
	
	auto digit = [](char c) { return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1; };
	for (size_t i = 0; i < s.size(); i += 2) {
		int hi = digit(s[i]), lo = digit(s[i + 1]);
		if (hi < 0 || lo < 0) {
			return false;
		}
		out.push_back(uint8_t(hi << 4 | lo));
	}
	return true;
}

// The "Proc-Type: 4,ENCRYPTED" form: the key comes from OpenSSL's EVP_BytesToKey (MD5, one round, IV as salt).
Result<Bytes> decryptTraditional(const PemBlock& block, const std::string& password) {
	auto header = block.headers.find("DEK-Info");
	std::string dek = header == block.headers.end() ? "" : header->second;
	size_t comma = dek.find(',');
	if (comma == std::string::npos) {
		return fail("invalid encrypted private key");
	}
	
	static const struct { const char* name; Cipher cipher; size_t keySize; } ciphers[] = {
		{"AES-128-CBC", Cipher::AES, 16},
		{"AES-192-CBC", Cipher::AES, 24},
		{"AES-256-CBC", Cipher::AES, 32},
		{"DES-EDE3-CBC", Cipher::DES3, 24},
		{"DES-CBC", Cipher::DES, 8},
	};
	
	std::string name = dek.substr(0, comma);
	Bytes iv;
	if (!fromHex(dek.substr(comma + 1), iv) || iv.size() < 8) {
		return fail("invalid encrypted private key");
	}
	
	for (const auto& c : ciphers) {
		if (name != c.name) {
			continue;
		}
		
		Bytes key, previous;
		while (key.size() < c.keySize) {
			Bytes input = previous;
			input.insert(input.end(), password.begin(), password.end());
			input.insert(input.end(), iv.begin(), iv.begin() + 8);
			CS_ASSIGN(Bytes digest, crypto::hash(Hash::MD5, input));
			key.insert(key.end(), digest.begin(), digest.end());
			previous = std::move(digest);
		}
		key.resize(c.keySize);
		
		Result<Bytes> plain = crypto::decrypt(c.cipher, key, iv, block.der);
		if (!plain.ok() || !isSequence(plain.value)) {
			return fail("cannot decrypt the private key (wrong password?)");
		}
		return plain;
	}
	return fail("unsupported private key encryption: " + name);
}

// PKCS #1 / SEC1 keys are wrapped into a PrivateKeyInfo.
Result<Bytes> wrapPkcs8(const std::string& label, const Bytes& key) {
	if (label == "RSA PRIVATE KEY") {
		return der::seq({der::integer(0), der::seq({der::objectId(RSA_ENCRYPTION), der::null()}), der::octetString(key)});
	}
	
	der::Reader top(key);
	CS_ASSIGN(der::Tlv ecKey, top.next(der::SEQUENCE));
	der::Reader r(ecKey);
	CS_TRY(r.next(der::INTEGER));
	CS_TRY(r.next(der::OCTET_STRING));
	if (r.peek() != der::CONTEXT_0) {
		return fail("EC private key without curve parameters");
	}
	
	CS_ASSIGN(der::Tlv explicitParams, r.next());
	der::Reader p(explicitParams);
	CS_ASSIGN(der::Tlv curve, p.next(der::OBJECT_ID));
	return der::seq({der::integer(0), der::seq({der::objectId(EC_PUBLIC_KEY), curve.raw()}), der::octetString(key)});
}

}  // namespace

std::vector<Bytes> pemCertificates(const Bytes& pem) {
	std::vector<Bytes> out;
	for (PemBlock& block : readPem(pem)) {
		if ((block.label == "CERTIFICATE" || block.label == "X509 CERTIFICATE") && !block.der.empty()) {
			out.push_back(std::move(block.der));
		}
	}
	return out;
}

Result<Bytes> pemPrivateKey(const Bytes& pem, const std::string& password) {
	for (const PemBlock& block : readPem(pem)) {
		if (block.der.empty()) {
			continue;
		}
		
		if (block.label == "PRIVATE KEY") {
			return block.der;
		}
		if (block.label == "ENCRYPTED PRIVATE KEY") {
			return decryptPkcs8(block.der, password);
		}
		if (block.label == "RSA PRIVATE KEY" || block.label == "EC PRIVATE KEY") {
			if (block.headers.count("DEK-Info")) {
				CS_ASSIGN(Bytes plain, decryptTraditional(block, password));
				return wrapPkcs8(block.label, plain);
			}
			return wrapPkcs8(block.label, block.der);
		}
	}
	return fail("no private key found in PEM data");
}

}  // namespace csign::pki
