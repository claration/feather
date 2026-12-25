#include "backend.hpp"

#if !defined(__APPLE__) || defined(CSIGN_USE_OPENSSL)

#include "../try.hpp"
#include "pki.hpp"

#include <openssl/err.h>
#include <openssl/evp.h>
#include <openssl/hmac.h>
#include <openssl/pkcs12.h>
#include <openssl/x509.h>
#if OPENSSL_VERSION_NUMBER >= 0x30000000L
# include <openssl/provider.h>
#endif

#include <climits>
#include <mutex>

namespace csign::crypto {

namespace {

Failure opensslFailure(const std::string& what) {
	unsigned long e = ERR_get_error();
	char buf[256] = "";
	if (e) {
		ERR_error_string_n(e, buf, sizeof buf);
	}
	ERR_clear_error();
	return fail(e ? what + ": " + buf : what);
}

const EVP_MD* mdFor(Hash h) {
	switch (h) {
		case Hash::MD5: return EVP_md5();
		case Hash::SHA1: return EVP_sha1();
		case Hash::SHA224: return EVP_sha224();
		case Hash::SHA256: return EVP_sha256();
		case Hash::SHA384: return EVP_sha384();
		case Hash::SHA512: return EVP_sha512();
	}
	return nullptr;
}

// RC2, RC4 and DES only live in the legacy provider of OpenSSL 3 and later.
void loadProviders() {
#if OPENSSL_VERSION_NUMBER >= 0x30000000L
	static std::once_flag once;
	std::call_once(once, [] {
		OSSL_PROVIDER_load(nullptr, "legacy");
		OSSL_PROVIDER_load(nullptr, "default");
	});
#endif
}

using MdCtx = std::unique_ptr<EVP_MD_CTX, decltype(&EVP_MD_CTX_free)>;
using KeyPtr = std::unique_ptr<EVP_PKEY, decltype(&EVP_PKEY_free)>;

}  // namespace

struct Hasher::Impl {
	MdCtx ctx{EVP_MD_CTX_new(), EVP_MD_CTX_free};
	bool ok = false;
};

Hasher::Hasher(Hash h) : impl_(new Impl) {
	loadProviders();
	impl_->ok = impl_->ctx && EVP_DigestInit_ex(impl_->ctx.get(), mdFor(h), nullptr) == 1;
}

Hasher::~Hasher() = default;

void Hasher::update(const uint8_t* p, size_t n) {
	if (impl_->ok && n && EVP_DigestUpdate(impl_->ctx.get(), p, n) != 1) {
		impl_->ok = false;
	}
}

Result<Bytes> Hasher::finish() {
	Bytes out(EVP_MAX_MD_SIZE);
	unsigned len = 0;
	if (!impl_->ok || EVP_DigestFinal_ex(impl_->ctx.get(), out.data(), &len) != 1) {
		return opensslFailure("digest failed");
	}
	
	out.resize(len);
	return out;
}

Result<Bytes> hmac(Hash h, const Bytes& key, const uint8_t* data, size_t n) {
	loadProviders();
	static const uint8_t none = 0;
	Bytes out(EVP_MAX_MD_SIZE);
	unsigned len = 0;
	if (key.size() > size_t(INT_MAX) || !HMAC(mdFor(h), key.empty() ? &none : key.data(), int(key.size()), data, n, out.data(), &len)) {
		return opensslFailure("HMAC failed");
	}
	
	out.resize(len);
	return out;
}

Result<Bytes> pbkdf2(Hash prf, const Bytes& password, const Bytes& salt, uint32_t iterations, size_t length) {
	loadProviders();
	static const char none = 0;
	Bytes out(length);
	if (password.size() > size_t(INT_MAX) || salt.size() > size_t(INT_MAX) || iterations > uint32_t(INT_MAX) ||
		!PKCS5_PBKDF2_HMAC(password.empty() ? &none : reinterpret_cast<const char*>(password.data()), int(password.size()),
						   salt.data(), int(salt.size()), int(iterations), mdFor(prf), int(length), out.data())) {
		return opensslFailure("PBKDF2 failed");
	}
	
	return out;
}

Result<Bytes> decrypt(Cipher c, const Bytes& key, const Bytes& iv, const Bytes& data) {
	loadProviders();
	
	const EVP_CIPHER* cipher = nullptr;
	switch (c) {
		case Cipher::AES:
			cipher = key.size() == 16 ? EVP_aes_128_cbc() : key.size() == 24 ? EVP_aes_192_cbc() : key.size() == 32 ? EVP_aes_256_cbc() : nullptr;
			break;
		case Cipher::DES3: cipher = key.size() == 24 ? EVP_des_ede3_cbc() : nullptr; break;
		case Cipher::DES: cipher = key.size() == 8 ? EVP_des_cbc() : nullptr; break;
		case Cipher::RC2: cipher = key.size() == 5 ? EVP_rc2_40_cbc() : key.size() == 8 ? EVP_rc2_64_cbc() : key.size() == 16 ? EVP_rc2_cbc() : nullptr; break;
		case Cipher::RC4: cipher = EVP_rc4(); break;
	}
	
	if (!cipher || data.size() > size_t(INT_MAX) - 64) {
		return fail("unsupported cipher");
	}
	if (c != Cipher::RC4 && iv.size() != size_t(EVP_CIPHER_iv_length(cipher))) {
		return fail("invalid IV length");
	}
	
	std::unique_ptr<EVP_CIPHER_CTX, decltype(&EVP_CIPHER_CTX_free)> ctx(EVP_CIPHER_CTX_new(), EVP_CIPHER_CTX_free);
	if (!ctx || EVP_DecryptInit_ex(ctx.get(), cipher, nullptr, nullptr, nullptr) != 1) {
		return opensslFailure("cannot initialize the cipher");
	}
	
	if (c == Cipher::RC4 && EVP_CIPHER_CTX_set_key_length(ctx.get(), int(key.size())) != 1) {
		return opensslFailure("unsupported RC4 key size");
	}
	if (EVP_DecryptInit_ex(ctx.get(), nullptr, nullptr, key.data(), c == Cipher::RC4 ? nullptr : iv.data()) != 1) {
		return opensslFailure("cannot initialize the cipher");
	}
	
	Bytes out(data.size() + 32);
	int n = 0, m = 0;
	if (EVP_DecryptUpdate(ctx.get(), out.data(), &n, data.data(), int(data.size())) != 1 ||
		EVP_DecryptFinal_ex(ctx.get(), out.data() + n, &m) != 1) {
		ERR_clear_error();
		return fail("cannot decrypt (wrong password?)");
	}
	
	out.resize(size_t(n + m));
	return out;
}

Result<PrivateKey> importPrivateKey(const Bytes& pkcs8) {
	loadProviders();
	const unsigned char* p = pkcs8.data();
	EVP_PKEY* key = pkcs8.size() > size_t(LONG_MAX) ? nullptr : d2i_AutoPrivateKey(nullptr, &p, long(pkcs8.size()));
	if (!key) {
		return opensslFailure("unsupported private key");
	}
	
	PrivateKey out;
	out.handle = std::shared_ptr<void>(key, [](void* k) { EVP_PKEY_free(static_cast<EVP_PKEY*>(k)); });
	return out;
}

Result<Bytes> sign(const PrivateKey& key, Hash h, const uint8_t* data, size_t n) {
	MdCtx ctx(EVP_MD_CTX_new(), EVP_MD_CTX_free);
	size_t len = 0;
	if (!ctx || EVP_DigestSignInit(ctx.get(), nullptr, mdFor(h), nullptr, static_cast<EVP_PKEY*>(key.handle.get())) != 1 ||
		EVP_DigestSignUpdate(ctx.get(), data, n) != 1 || EVP_DigestSignFinal(ctx.get(), nullptr, &len) != 1) {
		return opensslFailure("signing failed");
	}
	
	Bytes out(len);
	if (EVP_DigestSignFinal(ctx.get(), out.data(), &len) != 1) {
		return opensslFailure("signing failed");
	}
	
	out.resize(len);
	return out;
}

bool verify(const Bytes& spki, Hash h, const uint8_t* data, size_t n, const Bytes& signature) {
	const unsigned char* p = spki.data();
	KeyPtr key(spki.size() > size_t(LONG_MAX) ? nullptr : d2i_PUBKEY(nullptr, &p, long(spki.size())), EVP_PKEY_free);
	MdCtx ctx(EVP_MD_CTX_new(), EVP_MD_CTX_free);
	bool ok = key && ctx && EVP_DigestVerifyInit(ctx.get(), nullptr, mdFor(h), nullptr, key.get()) == 1 &&
	EVP_DigestVerifyUpdate(ctx.get(), data, n) == 1 &&
	EVP_DigestVerifyFinal(ctx.get(), signature.data(), signature.size()) == 1;
	
	ERR_clear_error();
	return ok;
}

}  // namespace csign::crypto

namespace csign::pki {

Result<Pkcs12> parsePkcs12(const Bytes& data, const std::string& password) {
	if (data.empty() || data.size() > LONG_MAX)
		return fail("not a valid .p12 file");
	if (password.find('\0') != std::string::npos)
		return fail(".p12 password contains a null byte");

	crypto::loadProviders();
	ERR_clear_error();
	const unsigned char* cursor = data.data();
	std::unique_ptr<PKCS12, decltype(&PKCS12_free)> p12(
		d2i_PKCS12(nullptr, &cursor, static_cast<long>(data.size())), PKCS12_free);
	if (!p12)
		return crypto::opensslFailure("not a valid .p12 file");

	EVP_PKEY* key = nullptr;
	X509* leaf = nullptr;
	STACK_OF(X509)* chain = nullptr;
	int parsed = PKCS12_parse(p12.get(), password.c_str(), &key, &leaf, &chain);
	crypto::KeyPtr ownedKey(key, EVP_PKEY_free);
	std::unique_ptr<X509, decltype(&X509_free)> ownedLeaf(leaf, X509_free);
	auto freeChain = [](STACK_OF(X509)* certs) { sk_X509_pop_free(certs, X509_free); };
	std::unique_ptr<STACK_OF(X509), decltype(freeChain)> ownedChain(chain, freeChain);
	if (!parsed)
		return crypto::opensslFailure("cannot open .p12 (wrong password?)");
	if (!key || !leaf)
		return fail(".p12 does not contain a certificate and private key");

	// The shared identity loader expects PKCS #8 keys and DER certificates.
	std::unique_ptr<PKCS8_PRIV_KEY_INFO, decltype(&PKCS8_PRIV_KEY_INFO_free)> info(
		EVP_PKEY2PKCS8(key), PKCS8_PRIV_KEY_INFO_free);
	if (!info)
		return crypto::opensslFailure("cannot convert .p12 private key");

	auto encode = [](auto* object, auto i2d) -> Result<Bytes> {
		int size = i2d(object, nullptr);
		if (size <= 0)
			return crypto::opensslFailure("cannot size .p12 entry");
		Bytes der(size);
		unsigned char* out = der.data();
		if (i2d(object, &out) != size)
			return crypto::opensslFailure("cannot encode .p12 entry");
		return der;
	};

	Pkcs12 result;
	CS_ASSIGN(Bytes privateKey, encode(info.get(), i2d_PKCS8_PRIV_KEY_INFO));
	result.keys.push_back(std::move(privateKey));
	CS_ASSIGN(Bytes cert, encode(leaf, i2d_X509));
	result.certs.push_back(std::move(cert));
	for (int i = 0; i < sk_X509_num(chain); ++i) {
		CS_ASSIGN(Bytes extra, encode(sk_X509_value(chain, i), i2d_X509));
		result.certs.push_back(std::move(extra));
	}
	return result;
}

}  // namespace csign::pki

#endif
