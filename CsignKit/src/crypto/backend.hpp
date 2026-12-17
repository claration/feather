#pragma once

#include "csign/plist.hpp"

#include <memory>

// The primitives csign needs from a crypto library. There is one implementation per backend:
//   backend_apple.cpp    CommonCrypto + Security.framework (iOS, macOS, ...)
//   backend_openssl.cpp  OpenSSL (Linux and anything else, or Apple when built with CSIGN_USE_OPENSSL)
// Everything else (PKCS #12, X.509, CMS) is built on top of this and does not depend on the backend.
namespace csign::crypto {

enum class Hash { MD5, SHA1, SHA224, SHA256, SHA384, SHA512 };

inline size_t digestSize(Hash h) {
	switch (h) {
		case Hash::MD5:		return 16;
		case Hash::SHA1:	return 20;
		case Hash::SHA224:	return 28;
		case Hash::SHA256:	return 32;
		case Hash::SHA384:	return 48;
		case Hash::SHA512:	return 64;
	}
	
	return 0;
}

inline size_t blockSize(Hash h) {
	return h == Hash::SHA384 || h == Hash::SHA512 ? 128 : 64;
}

class Hasher {
public:
	explicit Hasher(Hash h);
	~Hasher();
	Hasher(const Hasher&) = delete;
	Hasher& operator=(const Hasher&) = delete;
	
	void update(const uint8_t* p, size_t n);
	
	void update(const Bytes& b) {
		update(b.data(), b.size());
	}
	
	Result<Bytes> finish();
	
private:
	struct Impl;
	std::unique_ptr<Impl> impl_;
};

inline Result<Bytes> hash(Hash h, const uint8_t* p, size_t n) {
	Hasher hasher(h);
	hasher.update(p, n);
	return hasher.finish();
}

inline Result<Bytes> hash(Hash h, const Bytes& b) {
	return hash(h, b.data(), b.size());
}

Result<Bytes> hmac(Hash h, const Bytes& key, const uint8_t* data, size_t n);
Result<Bytes> pbkdf2(Hash prf, const Bytes& password, const Bytes& salt, uint32_t iterations, size_t length);

enum class Cipher { AES, DES3, DES, RC2, RC4 };

// CBC with PKCS #7 padding (RC4 is a stream cipher without IV or padding). The key size selects the variant:
// AES-128/192/256, 24 byte 3DES, 8 byte DES, RC2 with as many effective bits as the key has (5 bytes = 40 bit).
// Fails if the data does not decrypt to valid padding, which is how a wrong password usually shows.
Result<Bytes> decrypt(Cipher c, const Bytes& key, const Bytes& iv, const Bytes& data);

struct PrivateKey {
	std::shared_ptr<void> handle;
	
	explicit operator bool() const {
		return handle != nullptr;
	}
};

// RSA and EC (P-256, P-384, P-521) keys from a PKCS #8 PrivateKeyInfo.
Result<PrivateKey> importPrivateKey(const Bytes& pkcs8);

// RSA PKCS #1 v1.5 or ECDSA (DER encoded), depending on the key.
Result<Bytes> sign(const PrivateKey& key, Hash h, const uint8_t* data, size_t n);

// Verifies a signature of the same kinds against a SubjectPublicKeyInfo.
bool verify(const Bytes& spki, Hash h, const uint8_t* data, size_t n, const Bytes& signature);

}  // namespace csign::crypto
