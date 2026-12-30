#include "backend.hpp"

#if defined(__APPLE__) && !defined(CSIGN_USE_OPENSSL)

#include "../try.hpp"
#include "der.hpp"

#include <CommonCrypto/CommonCryptor.h>
#include <CommonCrypto/CommonDigest.h>
#include <CommonCrypto/CommonHMAC.h>
#include <CommonCrypto/CommonKeyDerivation.h>
#include <Security/Security.h>

#pragma clang diagnostic ignored "-Wdeprecated-declarations"

namespace csign::crypto {

namespace {

const char* const RSA_ENCRYPTION = "1.2.840.113549.1.1.1";
const char* const EC_PUBLIC_KEY = "1.2.840.10045.2.1";

// Owns a Core Foundation object.
template <class T>
class Ref {
public:
	explicit Ref(T ref = nullptr) : ref_(ref) {}
	Ref(Ref&& o) noexcept : ref_(o.ref_) { o.ref_ = nullptr; }
	Ref(const Ref&) = delete;
	Ref& operator=(const Ref&) = delete;
	
	~Ref() {
		if (ref_) {
			CFRelease(ref_);
		}
	}
	
	operator T() const {
		return ref_;
	}
	
private:
	T ref_;
};

Ref<CFDataRef> cfData(const uint8_t* p, size_t n) {
	static const uint8_t none = 0;
	return Ref<CFDataRef>(CFDataCreate(kCFAllocatorDefault, n ? p : &none, CFIndex(n)));
}

std::string describe(CFErrorRef error) {
	if (!error) {
		return "";
	}
	
	Ref<CFStringRef> text(CFErrorCopyDescription(error));
	char buf[256] = "";
	if (text) {
		CFStringGetCString(text, buf, sizeof buf, kCFStringEncodingUTF8);
	}
	CFRelease(error);
	return buf;
}

struct HashAlgorithms {
	CCHmacAlgorithm hmac;
	CCPseudoRandomAlgorithm prf;
	SecKeyAlgorithm rsa;
	SecKeyAlgorithm ec;
};

// Algorithms the Apple frameworks have for a hash; null where there is none.
bool algorithmsFor(Hash h, HashAlgorithms& a) {
	switch (h) {
		case Hash::MD5: a = {kCCHmacAlgMD5, 0, nullptr, nullptr}; return true;
		case Hash::SHA1: a = {kCCHmacAlgSHA1, kCCPRFHmacAlgSHA1, kSecKeyAlgorithmRSASignatureMessagePKCS1v15SHA1, kSecKeyAlgorithmECDSASignatureMessageX962SHA1}; return true;
		case Hash::SHA224: a = {kCCHmacAlgSHA224, kCCPRFHmacAlgSHA224, kSecKeyAlgorithmRSASignatureMessagePKCS1v15SHA224, kSecKeyAlgorithmECDSASignatureMessageX962SHA224}; return true;
		case Hash::SHA256: a = {kCCHmacAlgSHA256, kCCPRFHmacAlgSHA256, kSecKeyAlgorithmRSASignatureMessagePKCS1v15SHA256, kSecKeyAlgorithmECDSASignatureMessageX962SHA256}; return true;
		case Hash::SHA384: a = {kCCHmacAlgSHA384, kCCPRFHmacAlgSHA384, kSecKeyAlgorithmRSASignatureMessagePKCS1v15SHA384, kSecKeyAlgorithmECDSASignatureMessageX962SHA384}; return true;
		case Hash::SHA512: a = {kCCHmacAlgSHA512, kCCPRFHmacAlgSHA512, kSecKeyAlgorithmRSASignatureMessagePKCS1v15SHA512, kSecKeyAlgorithmECDSASignatureMessageX962SHA512}; return true;
	}
	return false;
}

}  // namespace

struct Hasher::Impl {
	Hash hash;
	bool ok = true;
	union {
		CC_MD5_CTX md5;
		CC_SHA1_CTX sha1;
		CC_SHA256_CTX sha256;
		CC_SHA512_CTX sha512;
	};
};

Hasher::Hasher(Hash h) : impl_(new Impl) {
	Impl& i = *impl_;
	i.hash = h;
	switch (h) {
		case Hash::MD5:		CC_MD5_Init(&i.md5); break;
		case Hash::SHA1: 	CC_SHA1_Init(&i.sha1); break;
		case Hash::SHA224:	CC_SHA224_Init(&i.sha256); break;
		case Hash::SHA256:	CC_SHA256_Init(&i.sha256); break;
		case Hash::SHA384:	CC_SHA384_Init(&i.sha512); break;
		case Hash::SHA512:	CC_SHA512_Init(&i.sha512); break;
	}
}

Hasher::~Hasher() = default;

void Hasher::update(const uint8_t* p, size_t n) {
	Impl& i = *impl_;
	while (n) {
		CC_LONG chunk = n > 0x40000000 ? 0x40000000 : CC_LONG(n);
		switch (i.hash) {
			case Hash::MD5:		CC_MD5_Update(&i.md5, p, chunk); break;
			case Hash::SHA1:	CC_SHA1_Update(&i.sha1, p, chunk); break;
			case Hash::SHA224:
			case Hash::SHA256:	CC_SHA256_Update(&i.sha256, p, chunk); break;
			case Hash::SHA384:
			case Hash::SHA512:	CC_SHA512_Update(&i.sha512, p, chunk); break;
		}
		p += chunk;
		n -= chunk;
	}
}

Result<Bytes> Hasher::finish() {
	Impl& i = *impl_;
	Bytes out(digestSize(i.hash));
	switch (i.hash) {
		case Hash::MD5:		CC_MD5_Final(out.data(), &i.md5); break;
		case Hash::SHA1:	CC_SHA1_Final(out.data(), &i.sha1); break;
		case Hash::SHA224:	CC_SHA224_Final(out.data(), &i.sha256); break;
		case Hash::SHA256:	CC_SHA256_Final(out.data(), &i.sha256); break;
		case Hash::SHA384:	CC_SHA384_Final(out.data(), &i.sha512); break;
		case Hash::SHA512:	CC_SHA512_Final(out.data(), &i.sha512); break;
	}
	return out;
}

Result<Bytes> hmac(Hash h, const Bytes& key, const uint8_t* data, size_t n) {
	static const uint8_t none = 0;
	HashAlgorithms a;
	if (!algorithmsFor(h, a))
		return fail("unsupported HMAC digest");
	
	Bytes out(digestSize(h));
	CCHmac(a.hmac, key.empty() ? &none : key.data(), key.size(), n ? data : &none, n, out.data());
	return out;
}

Result<Bytes> pbkdf2(Hash prf, const Bytes& password, const Bytes& salt, uint32_t iterations, size_t length) {
	static const char none = 0;
	HashAlgorithms a;
	if (!algorithmsFor(prf, a) || !a.prf) 
		return fail("unsupported PBKDF2 digest");
	
	Bytes out(length);
	CCStatus status = CCKeyDerivationPBKDF(kCCPBKDF2, 
										   password.empty() ? &none : reinterpret_cast<const char*>(password.data()), password.size(),
										   salt.empty() ? reinterpret_cast<const uint8_t*>(&none) : salt.data(), 
										   salt.size(), 
										   a.prf, 
										   iterations,
										   out.data(), 
										   out.size());
	if (status != kCCSuccess) 
		return fail("PBKDF2 failed");
	
	
	return out;
}

Result<Bytes> decrypt(Cipher c, const Bytes& key, const Bytes& iv, const Bytes& data) {
	CCAlgorithm algorithm = kCCAlgorithmAES;
	CCOptions options = kCCOptionPKCS7Padding;
	size_t ivSize = 8;
	bool keyOk = false;
	
	switch (c) {
		case Cipher::AES:	algorithm = kCCAlgorithmAES; ivSize = 16; keyOk = key.size() == 16 || key.size() == 24 || key.size() == 32; break;
		case Cipher::DES3:	algorithm = kCCAlgorithm3DES; keyOk = key.size() == kCCKeySize3DES; break;
		case Cipher::DES:	algorithm = kCCAlgorithmDES; keyOk = key.size() == kCCKeySizeDES; break;
		case Cipher::RC2:	algorithm = kCCAlgorithmRC2; keyOk = !key.empty() && key.size() <= kCCKeySizeMaxRC2; break;
		case Cipher::RC4:	algorithm = kCCAlgorithmRC4; options = 0; ivSize = 0; keyOk = !key.empty() && key.size() <= kCCKeySizeMaxRC4; break;
	}
	
	if (!keyOk) 
		return fail("unsupported cipher");
	if (iv.size() != ivSize) 
		return fail("invalid IV length");
	
	
	Bytes out(data.size() + 32);
	size_t moved = 0;
	CCCryptorStatus status = CCCrypt(kCCDecrypt, 
									 algorithm, 
									 options, 
									 key.data(), 
									 key.size(), 
									 ivSize ? iv.data() : nullptr,
									 data.data(), 
									 data.size(), 
									 out.data(), 
									 out.size(), 
									 &moved);
	if (status != kCCSuccess) {
		return fail("cannot decrypt (wrong password?)");
	}
	
	out.resize(moved);
	return out;
}

namespace {

struct AppleKey {
	AppleKey(Ref<SecKeyRef> k, bool isEc) : key(std::move(k)), ec(isEc) {}
	
	Ref<SecKeyRef> key;
	bool ec;
};

Result<Ref<SecKeyRef>> createKey(const Bytes& material, bool ec, bool isPrivate) {
	Ref<CFDataRef> data = cfData(material.data(), material.size());
	const void* keys[] = {kSecAttrKeyType, kSecAttrKeyClass};
	const void* values[] = {ec ? kSecAttrKeyTypeECSECPrimeRandom : kSecAttrKeyTypeRSA,
		isPrivate ? kSecAttrKeyClassPrivate : kSecAttrKeyClassPublic};
	Ref<CFDictionaryRef> attributes(CFDictionaryCreate(kCFAllocatorDefault, keys, values, 2, &kCFTypeDictionaryKeyCallBacks,
													   &kCFTypeDictionaryValueCallBacks));
	CFErrorRef error = nullptr;
	SecKeyRef key = SecKeyCreateWithData(data, attributes, &error);
	if (!key) {
		std::string reason = describe(error);
		return fail("unsupported key" + (reason.empty() ? "" : ": " + reason));
	}
	
	return Ref<SecKeyRef>(key);
}

// RSA: the PKCS #1 RSAPrivateKey inside the PKCS #8. EC: the X9.63 form (04 || X || Y || K) that Security wants.
Result<Bytes> privateKeyMaterial(const Bytes& pkcs8, bool& ec) {
	der::Reader top(pkcs8);
	CS_ASSIGN(der::Tlv info, top.next(der::SEQUENCE));
	der::Reader r(info);
	CS_TRY(r.next(der::INTEGER));
	CS_ASSIGN(der::Tlv algorithm, r.next(der::SEQUENCE));
	CS_ASSIGN(der::Tlv wrapped, r.next(der::OCTET_STRING));
	
	der::Reader a(algorithm);
	CS_ASSIGN(der::Tlv oid, a.next(der::OBJECT_ID));
	std::string id = oid.oid();
	
	ec = id == EC_PUBLIC_KEY;
	if (id == RSA_ENCRYPTION) 
		return wrapped.bytes();
	if (!ec) 
		return fail("unsupported private key type");
	
	
	Bytes inner = wrapped.bytes();
	der::Reader kr(inner);
	CS_ASSIGN(der::Tlv ecKey, kr.next(der::SEQUENCE));
	der::Reader e(ecKey);
	CS_TRY(e.next(der::INTEGER));
	CS_ASSIGN(der::Tlv scalar, e.next(der::OCTET_STRING));
	
	Bytes point;
	while (!e.empty()) {
		CS_ASSIGN(der::Tlv field, e.next());
		if (field.tag == der::CONTEXT_1) {
			der::Reader p(field);
			CS_ASSIGN(der::Tlv bits, p.next(der::BIT_STRING));
			if (bits.bodyLen > 1) {
				point.assign(bits.body + 1, bits.body + bits.bodyLen);
			}
		}
	}
	
	if (point.size() < 3 || point[0] != 4 || point.size() % 2 == 0) 
		return fail("EC private keys without a public point are not supported");
	
	
	size_t size = (point.size() - 1) / 2;
	if (scalar.bodyLen > size) 
		return fail("invalid EC private key");
	
	
	point.insert(point.end(), size - scalar.bodyLen, 0);
	point.insert(point.end(), scalar.body, scalar.body + scalar.bodyLen);
	return point;
}

}  // namespace

Result<PrivateKey> importPrivateKey(const Bytes& pkcs8) {
	bool ec = false;
	CS_ASSIGN(Bytes material, privateKeyMaterial(pkcs8, ec));
	CS_ASSIGN(Ref<SecKeyRef> key, createKey(material, ec, true));
	
	PrivateKey out;
	out.handle = std::make_shared<AppleKey>(std::move(key), ec);
	return out;
}

Result<Bytes> sign(const PrivateKey& key, Hash h, const uint8_t* data, size_t n) {
	auto* k = static_cast<AppleKey*>(key.handle.get());
	HashAlgorithms a;
	SecKeyAlgorithm algorithm = algorithmsFor(h, a) ? (k->ec ? a.ec : a.rsa) : nullptr;
	if (!algorithm) 
		return fail("unsupported signature digest");
	
	Ref<CFDataRef> message = cfData(data, n);
	CFErrorRef error = nullptr;
	Ref<CFDataRef> signature(SecKeyCreateSignature(k->key, algorithm, message, &error));
	if (!signature) {
		std::string reason = describe(error);
		return fail("signing failed" + (reason.empty() ? "" : ": " + reason));
	}
	
	const uint8_t* p = CFDataGetBytePtr(signature);
	return Bytes(p, p + CFDataGetLength(signature));
}

bool verify(const Bytes& spki, Hash h, const uint8_t* data, size_t n, const Bytes& signature) {
	der::Reader top(spki);
	Result<der::Tlv> info = top.next(der::SEQUENCE);
	if (!info.ok()) 
		return false;
	
	der::Reader r(info.value);
	Result<der::Tlv> algorithm = r.next(der::SEQUENCE);
	Result<der::Tlv> bits = r.next(der::BIT_STRING);
	if (!algorithm.ok() || !bits.ok() || bits.value.bodyLen < 2) 
		return false;
	
	der::Reader a(algorithm.value);
	Result<der::Tlv> oid = a.next(der::OBJECT_ID);
	if (!oid.ok()) 
		return false;
	
	std::string id = oid.value.oid();
	bool ec = id == EC_PUBLIC_KEY;
	HashAlgorithms algorithms;
	SecKeyAlgorithm algorithm2 = algorithmsFor(h, algorithms) ? (ec ? algorithms.ec : algorithms.rsa) : nullptr;
	if ((!ec && id != RSA_ENCRYPTION) || !algorithm2) 
		return false;
	
	Bytes material(bits.value.body + 1, bits.value.body + bits.value.bodyLen);
	Result<Ref<SecKeyRef>> key = createKey(material, ec, false);
	if (!key.ok()) 
		return false;
	
	Ref<CFDataRef> message = cfData(data, n);
	Ref<CFDataRef> sig = cfData(signature.data(), signature.size());
	CFErrorRef error = nullptr;
	bool ok = SecKeyVerifySignature(key.value, algorithm2, message, sig, &error);
	if (error) 
		CFRelease(error);
	
	return ok;
}

}  // namespace csign::crypto

#endif
