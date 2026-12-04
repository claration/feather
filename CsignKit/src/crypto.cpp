#include "csign/sign.hpp"
#include "try.hpp"

#include <climits>
#include <memory>
#include <mutex>

#include <openssl/cms.h>
#include <openssl/err.h>
#include <openssl/evp.h>
#include <openssl/pem.h>
#include <openssl/pkcs12.h>
#include <openssl/x509.h>
#include <openssl/x509v3.h>
#if OPENSSL_VERSION_NUMBER >= 0x30000000L
# include <openssl/provider.h>
#endif

namespace csign {

namespace {

#include "csign/ca/AppleIncRootCA.h"
#include "csign/ca/AppleRootCA-G2.h"
#include "csign/ca/AppleRootCA-G3.h"
#include "csign/ca/AppleWWDRCAG2.h"
#include "csign/ca/AppleWWDRCAG3.h"
#include "csign/ca/AppleWWDRCAG4.h"
#include "csign/ca/AppleWWDRCAG5.h"
#include "csign/ca/AppleWWDRCAG6.h"

Failure opensslFailure(const std::string& what) {
	unsigned long e = ERR_get_error();
	char buf[256] = "";
	if (e) ERR_error_string_n(e, buf, sizeof buf);
	ERR_clear_error();
	return fail(e ? what + ": " + buf : what);
}

using BioPtr = std::unique_ptr<BIO, decltype(&BIO_free_all)>;
// Null when the buffer is empty or too large for a BIO (a negative length would make OpenSSL use strlen).
BioPtr memBio(const Bytes& b) {
	if (b.empty() || b.size() > size_t(INT_MAX)) return BioPtr(nullptr, BIO_free_all);
	return BioPtr(BIO_new_mem_buf(b.data(), (int)b.size()), BIO_free_all);
}

}  // namespace

struct Identity::Impl {
	X509* cert = nullptr;
	EVP_PKEY* key = nullptr;
	STACK_OF(X509)* chain = nullptr;
	~Impl() {
		X509_free(cert);
		EVP_PKEY_free(key);
		sk_X509_pop_free(chain, X509_free);
	}
};

namespace {

using CertPtr = std::unique_ptr<X509, decltype(&X509_free)>;

const std::vector<CertPtr>& embeddedCAs() {
	static const std::vector<CertPtr> certs = [] {
		struct Der { const unsigned char* data; size_t size; };
		
		const Der entries[] = {
			{embedded_AppleWWDRCAG2_cer, sizeof embedded_AppleWWDRCAG2_cer},
			{embedded_AppleWWDRCAG3_cer, sizeof embedded_AppleWWDRCAG3_cer},
			{embedded_AppleWWDRCAG4_cer, sizeof embedded_AppleWWDRCAG4_cer},
			{embedded_AppleWWDRCAG5_cer, sizeof embedded_AppleWWDRCAG5_cer},
			{embedded_AppleWWDRCAG6_cer, sizeof embedded_AppleWWDRCAG6_cer},
			{embedded_AppleIncRootCA_cer, sizeof embedded_AppleIncRootCA_cer},
			{embedded_AppleRootCA_G2_cer, sizeof embedded_AppleRootCA_G2_cer},
			{embedded_AppleRootCA_G3_cer, sizeof embedded_AppleRootCA_G3_cer},
		};
		
		std::vector<CertPtr> result;
		
		for (const auto& entry : entries) {
			const unsigned char* p = entry.data;
			CertPtr cert(d2i_X509(nullptr, &p, static_cast<long>(entry.size)), X509_free);
			if (!cert || p != entry.data + entry.size) { 
				ERR_clear_error(); continue;
			}
			result.push_back(std::move(cert));
		}
		
		return result;
	}();
	
	return certs;
}

bool issuedBy(X509* child, X509* issuer) {
	if (X509_check_issued(issuer, child) != X509_V_OK) 
		return false;
	
	std::unique_ptr<EVP_PKEY, decltype(&EVP_PKEY_free)> key(X509_get_pubkey(issuer), EVP_PKEY_free);
	if (!key) { 
		ERR_clear_error(); 
		return false; 
	}
	
	int ok = X509_verify(child, key.get());
	if (ok != 1) ERR_clear_error();
	return ok == 1;
}

Status completeChain(Identity::Impl& impl) {
	auto freeChain = [](STACK_OF(X509)* chain) { sk_X509_pop_free(chain, X509_free); };
	std::unique_ptr<STACK_OF(X509), decltype(freeChain)> selected(sk_X509_new_null(), freeChain);
	if (!selected) return opensslFailure("cannot allocate certificate chain");
	
	auto suppliedIssuer = [&](X509* child) -> X509* {
		for (int i = 0; impl.chain && i < sk_X509_num(impl.chain); ++i) {
			X509* candidate = sk_X509_value(impl.chain, i);
			if (X509_cmp(child, candidate) != 0 && issuedBy(child, candidate)) return candidate;
		}
		return nullptr;
	};
	
	const bool useSupplied = suppliedIssuer(impl.cert) != nullptr;
	X509* current = impl.cert;
	std::vector<X509*> visited{current};
	
	while (!issuedBy(current, current)) {
		X509* issuer = useSupplied ? suppliedIssuer(current) : nullptr;
		
		if (!issuer) {
			for (const auto& candidate : embeddedCAs()) {
				if (X509_cmp(current, candidate.get()) != 0 && issuedBy(current, candidate.get())) {
					issuer = candidate.get();
					break;
				}
			}
		}
		
		if (!issuer) 
			break;
		
		bool seen = false;
		for (X509* cert : visited) if (X509_cmp(cert, issuer) == 0) { seen = true; break; }
		if (seen) 
			return fail("certificate chain contains a cycle");
		if (!X509_up_ref(issuer)) 
			return opensslFailure("cannot retain issuer certificate");
		
		if (!sk_X509_push(selected.get(), issuer)) {
			X509_free(issuer);
			return opensslFailure("cannot add issuer certificate");
		}
		
		visited.push_back(issuer);
		current = issuer;
	}
	
	sk_X509_pop_free(impl.chain, X509_free);
	impl.chain = selected.release();
	return Status();
}

}  // namespace

Result<Bytes> digest(int type, const uint8_t* p, size_t n) {
	Bytes out(EVP_MAX_MD_SIZE);
	
	unsigned len = 0;
	if (!EVP_Digest(p, n, out.data(), &len, type == 1 ? EVP_sha1() : EVP_sha256(), nullptr)) return opensslFailure("digest failed");
	out.resize(len);
	
	return out;
}

Status digestNode(Node& n, Bytes& sha1, Bytes& sha256) {
	using Ctx = std::unique_ptr<EVP_MD_CTX, decltype(&EVP_MD_CTX_free)>;
	Ctx c1(EVP_MD_CTX_new(), EVP_MD_CTX_free), c2(EVP_MD_CTX_new(), EVP_MD_CTX_free);
	if (!c1 || !c2 || !EVP_DigestInit_ex(c1.get(), EVP_sha1(), nullptr) || !EVP_DigestInit_ex(c2.get(), EVP_sha256(), nullptr))
		return opensslFailure("digest failed");
	
	bool updated = true;
	CS_TRY(n.stream([&](const uint8_t* p, size_t len) {
		if (!EVP_DigestUpdate(c1.get(), p, len) || !EVP_DigestUpdate(c2.get(), p, len)) updated = false;
	}));
	
	if (!updated) 
		return opensslFailure("digest failed");
	
	unsigned l1 = 0, l2 = 0;
	sha1.resize(EVP_MAX_MD_SIZE);
	sha256.resize(EVP_MAX_MD_SIZE);
	if (!EVP_DigestFinal_ex(c1.get(), sha1.data(), &l1) || !EVP_DigestFinal_ex(c2.get(), sha256.data(), &l2)) 
		return opensslFailure("digest failed");
	
	sha1.resize(l1);
	sha256.resize(l2);
	return Status();
}

Result<Identity> Identity::fromP12(const Bytes& data, const std::string& pass) {
#if OPENSSL_VERSION_NUMBER >= 0x30000000L
	static std::once_flag providers;
	std::call_once(providers, [] {
		OSSL_PROVIDER_load(nullptr, "legacy");
		OSSL_PROVIDER_load(nullptr, "default");
	});
#endif
	
	auto bio = memBio(data);
	if (!bio) 
		return fail("not a valid .p12 file");
	
	PKCS12* p12 = d2i_PKCS12_bio(bio.get(), nullptr);
	if (!p12) 
		return opensslFailure("not a valid .p12 file");
	
	auto impl = std::make_shared<Impl>();
	int ok = PKCS12_parse(p12, pass.c_str(), &impl->key, &impl->cert, &impl->chain);
	PKCS12_free(p12);
	if (!ok) 
		return opensslFailure("cannot open .p12 (wrong password?)");
	
	if (!impl->cert || !impl->key) 
		return fail(".p12 does not contain a certificate and private key");
	
	CS_TRY(completeChain(*impl));
	Identity id;
	id.impl_ = impl;
	return id;
}

Result<Identity> Identity::fromPem(const Bytes& certPem, const Bytes& keyPem, const std::string& pass) {
	auto impl = std::make_shared<Impl>();
	impl->chain = sk_X509_new_null();
	
	if (!impl->chain) 
		return opensslFailure("cannot allocate certificate chain");
	
	auto cb = memBio(certPem);
	if (!cb) 
		return fail("no certificate found in PEM data");
	
	while (X509* x = PEM_read_bio_X509(cb.get(), nullptr, nullptr, nullptr)) {
		if (!impl->cert) {
			impl->cert = x;
		} else if (!sk_X509_push(impl->chain, x)) {
			X509_free(x);
			return opensslFailure("cannot add certificate to the chain");
		}
	}
	
	ERR_clear_error();
	if (!impl->cert) return fail("no certificate found in PEM data");
	
	auto kb = memBio(keyPem);
	if (!kb) 
		return fail("no private key found in PEM data");
	
	impl->key = PEM_read_bio_PrivateKey(kb.get(), nullptr, nullptr, const_cast<char*>(pass.c_str()));
	if (!impl->key) 
		return opensslFailure("cannot read private key (wrong password?)");
	
	if (!X509_check_private_key(impl->cert, impl->key)) {
		ERR_clear_error();
		return fail("private key does not match the certificate");
	}
	
	CS_TRY(completeChain(*impl));
	Identity id;
	id.impl_ = impl;
	
	return id;
}

std::string Identity::teamId() const {
	char buf[64];
	if (!impl_ || X509_NAME_get_text_by_NID(X509_get_subject_name(impl_->cert), NID_organizationalUnitName, buf, sizeof buf) < 0) 
		return "";
	
	return buf;
}

Bytes Identity::certDer() const {
	if (!impl_) 
		return {};
	
	int size = i2d_X509(impl_->cert, nullptr);
	if (size <= 0) { 
		ERR_clear_error(); 
		return {}; 
	}
	
	Bytes o(static_cast<size_t>(size));
	uint8_t* p = o.data();
	if (i2d_X509(impl_->cert, &p) != size) { 
		ERR_clear_error(); 
		return {}; 
	}
	
	return o;
}

Result<Bytes> Identity::cms(const Bytes& content, const std::vector<Bytes>& cdHashes, const Bytes& sha256CdHash) const {
	if (!impl_) 
		return fail("an ad-hoc identity cannot produce a CMS signature");
	
	// Apple's two custom signed attributes:
	//   1.2.840.113635.100.9.1  OCTET STRING holding a plist with the truncated cdhash of every CodeDirectory
	//   1.2.840.113635.100.9.2  SEQUENCE values for each CodeDirectory's full digest
	Value plist = Value::dict();
	plist["cdhashes"] = Value::array();
	for (auto& h : cdHashes) plist["cdhashes"].push(Value::data(h));
	std::string xml = toXml(plist);
	
	// OpenSSL copies a V_ASN1_SEQUENCE attribute verbatim, so the bytes must already include the tag and length.
	Bytes seq = {0x30, 0x2d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01, 0x04, 0x20};
	if (sha256CdHash.size() != 32 || (cdHashes.size() > 1 && cdHashes[0].size() != 20))
		return fail("invalid CodeDirectory hashes");
	seq.insert(seq.end(), sha256CdHash.begin(), sha256CdHash.end());
	
	auto in = memBio(content);
	if (!in) 
		return fail("cannot sign empty or oversized content");
	
	CMS_ContentInfo* raw = CMS_sign(nullptr, nullptr, nullptr, nullptr, CMS_PARTIAL | CMS_DETACHED | CMS_BINARY);
	if (!raw) 
		return opensslFailure("CMS_sign failed");
	
	std::unique_ptr<CMS_ContentInfo, decltype(&CMS_ContentInfo_free)> cms(raw, CMS_ContentInfo_free);
	
	for (int i = 0; impl_->chain && i < sk_X509_num(impl_->chain); i++)
		if (!CMS_add1_cert(raw, sk_X509_value(impl_->chain, i))) 
			return opensslFailure("cannot add certificate chain");
	
	CMS_SignerInfo* si = CMS_add1_signer(raw, impl_->cert, impl_->key, EVP_sha256(), CMS_PARTIAL | CMS_NOSMIMECAP);
	if (!si) 
		return opensslFailure("cannot add signer");
	
	using Obj = std::unique_ptr<ASN1_OBJECT, decltype(&ASN1_OBJECT_free)>;
	Obj o1(OBJ_txt2obj("1.2.840.113635.100.9.1", 1), ASN1_OBJECT_free);
	Obj o2(OBJ_txt2obj("1.2.840.113635.100.9.2", 1), ASN1_OBJECT_free);
	if (!o1 || !o2) 
		return opensslFailure("cannot create the cdhash attribute identifiers");
	
	bool ok = CMS_signed_add1_attr_by_OBJ(si, o1.get(), V_ASN1_OCTET_STRING, xml.data(), (int)xml.size()) &&
	CMS_signed_add1_attr_by_OBJ(si, o2.get(), V_ASN1_SEQUENCE, seq.data(), (int)seq.size());
	if (ok && cdHashes.size() > 1) {
		Bytes sha1Seq = {0x30, 0x1d, 0x06, 0x05, 0x2b, 0x0e, 0x03, 0x02, 0x1a, 0x04, 0x14};
		sha1Seq.insert(sha1Seq.end(), cdHashes[0].begin(), cdHashes[0].end());
		int attr = CMS_signed_get_attr_by_OBJ(si, o2.get(), -1);
		X509_ATTRIBUTE* existing = attr >= 0 ? CMS_signed_get_attr(si, attr) : nullptr;
		ok = existing && X509_ATTRIBUTE_set1_data(existing, V_ASN1_SEQUENCE, sha1Seq.data(), (int)sha1Seq.size());
	}
	if (!ok) 
		return opensslFailure("cannot add cdhash attributes");
	
	if (!CMS_final(raw, in.get(), nullptr, CMS_BINARY)) 
		return opensslFailure("CMS_final failed");
	BioPtr out(BIO_new(BIO_s_mem()), BIO_free_all);
	if (!out || !i2d_CMS_bio(out.get(), raw)) 
		return opensslFailure("cannot encode CMS signature");
	
	char* ptr = nullptr;
	long n = BIO_get_mem_data(out.get(), &ptr);
	if (n <= 0 || !ptr) 
		return fail("cannot encode CMS signature");
	
	return Bytes(ptr, ptr + n);
}

} // namespace csign
