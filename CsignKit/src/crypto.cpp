#include "csign/sign.hpp"
#include "try.hpp"
#include "crypto/der.hpp"
#include "crypto/pki.hpp"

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

using crypto::Hash;

const std::vector<pki::Cert>& embeddedCAs() {
	static const std::vector<pki::Cert> certs = [] {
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
		
		// The certificates are compiled in; one that does not parse is skipped, which only shortens the chain.
		std::vector<pki::Cert> result;
		for (const Der& entry : entries) {
			Result<pki::Cert> cert = pki::parseCert(Bytes(entry.data, entry.data + entry.size));
			if (cert.ok()) {
				result.push_back(std::move(cert.value));
			}
		}
		
		return result;
	}();
	
	return certs;
}

}  // namespace

struct Identity::Impl {
	pki::Cert leaf;
	std::vector<pki::Cert> chain;  // issuers of the leaf, up to a root
	crypto::PrivateKey key;
};

namespace {

// Appends the issuers of the leaf to the chain. The certificates supplied with the key are used if they contain
// the leaf's issuer, otherwise the embedded Apple CAs are.
Status completeChain(Identity::Impl& impl, const std::vector<pki::Cert>& supplied) {
	auto suppliedIssuer = [&](const pki::Cert& child) -> const pki::Cert* {
		for (const pki::Cert& candidate : supplied) {
			if (candidate.der != child.der && pki::issuedBy(child, candidate)) {
				return &candidate;
			}
		}
		return nullptr;
	};
	
	const bool useSupplied = suppliedIssuer(impl.leaf) != nullptr;
	const pki::Cert* current = &impl.leaf;
	std::vector<Bytes> visited{current->der};
	
	while (!pki::issuedBy(*current, *current)) {
		const pki::Cert* issuer = useSupplied ? suppliedIssuer(*current) : nullptr;
		
		if (!issuer) {
			for (const pki::Cert& candidate : embeddedCAs()) {
				if (candidate.der != current->der && pki::issuedBy(*current, candidate)) {
					issuer = &candidate;
					break;
				}
			}
		}
		
		if (!issuer) {
			break;
		}
		
		for (const Bytes& seen : visited) {
			if (seen == issuer->der) {
				return fail("certificate chain contains a cycle");
			}
		}
		
		impl.chain.push_back(*issuer);
		visited.push_back(issuer->der);
		current = issuer;
	}
	
	return Status();
}

// Pairs a private key with its certificate; the other certificates are candidates for the chain.
Result<std::shared_ptr<Identity::Impl>> makeImpl(const std::vector<Bytes>& certDers, const std::vector<Bytes>& keys) {
	std::vector<pki::Cert> certs;
	for (const Bytes& der : certDers) {
		CS_ASSIGN(pki::Cert cert, pki::parseCert(der));
		certs.push_back(std::move(cert));
	}
	
	if (certs.empty() || keys.empty()) {
		return fail("no certificate and private key found");
	}
	
	std::string error = "private key does not match the certificate";
	for (const Bytes& pkcs8 : keys) {
		Result<crypto::PrivateKey> key = crypto::importPrivateKey(pkcs8);
		if (!key.ok()) {
			error = key.error;
			continue;
		}
		
		for (size_t i = 0; i < certs.size(); i++) {
			if (!pki::keyMatches(key.value, certs[i])) {
				continue;
			}
			
			auto impl = std::make_shared<Identity::Impl>();
			impl->leaf = certs[i];
			impl->key = key.value;
			certs.erase(certs.begin() + long(i));
			CS_TRY(completeChain(*impl, certs));
			return impl;
		}
	}
	
	return fail(error);
}

}  // namespace

Result<Bytes> digest(int type, const uint8_t* p, size_t n) {
	return crypto::hash(type == 1 ? Hash::SHA1 : Hash::SHA256, p, n);
}

Status digestNode(Node& n, Bytes& sha1, Bytes& sha256) {
	crypto::Hasher h1(Hash::SHA1), h2(Hash::SHA256);
	CS_TRY(n.stream([&](const uint8_t* p, size_t len) {
		h1.update(p, len);
		h2.update(p, len);
	}));
	
	CS_ASSIGN(Bytes d1, h1.finish());
	CS_ASSIGN(Bytes d2, h2.finish());
	sha1 = std::move(d1);
	sha256 = std::move(d2);
	return Status();
}

Result<Identity> Identity::fromP12(const Bytes& data, const std::string& pass) {
	CS_ASSIGN(pki::Pkcs12 contents, pki::parsePkcs12(data, pass));
	if (contents.certs.empty() || contents.keys.empty()) {
		return fail(".p12 does not contain a certificate and private key");
	}
	
	CS_ASSIGN(std::shared_ptr<Impl> impl, makeImpl(contents.certs, contents.keys));
	Identity id;
	id.impl_ = std::move(impl);
	return id;
}

Result<Identity> Identity::fromPem(const Bytes& certPem, const Bytes& keyPem, const std::string& pass) {
	std::vector<Bytes> certs = pki::pemCertificates(certPem);
	if (certs.empty()) {
		return fail("no certificate found in PEM data");
	}
	
	CS_ASSIGN(Bytes key, pki::pemPrivateKey(keyPem, pass));
	CS_ASSIGN(std::shared_ptr<Impl> impl, makeImpl(certs, {key}));
	Identity id;
	id.impl_ = std::move(impl);
	return id;
}

std::string Identity::teamId() const {
	return impl_ ? impl_->leaf.teamId : "";
}

Bytes Identity::certDer() const {
	return impl_ ? impl_->leaf.der : Bytes();
}

Result<Bytes> Identity::cms(const Bytes& content, const std::vector<Bytes>& cdHashes, const Bytes& sha256CdHash) const {
	if (!impl_)
		return fail("an ad-hoc identity cannot produce a CMS signature");
	
	if (sha256CdHash.size() != 32 || (cdHashes.size() > 1 && cdHashes[0].size() != 20))
		return fail("invalid CodeDirectory hashes");
	
	
	// Apple's two custom signed attributes:
	//   1.2.840.113635.100.9.1  OCTET STRING holding a plist with the truncated cdhash of every CodeDirectory
	//   1.2.840.113635.100.9.2  SEQUENCE values for each CodeDirectory's full digest
	Value plist = Value::dict();
	plist["cdhashes"] = Value::array();
	for (const Bytes& h : cdHashes) {
		plist["cdhashes"].push(Value::data(h));
	}
	std::string xml = toXml(plist);
	
	std::vector<pki::CmsAttribute> attributes(2);
	attributes[0].oid = "1.2.840.113635.100.9.1";
	attributes[0].values = {der::octetString(Bytes(xml.begin(), xml.end()))};
	
	attributes[1].oid = "1.2.840.113635.100.9.2";
	attributes[1].values = {der::seq({der::objectId("2.16.840.1.101.3.4.2.1"), der::octetString(sha256CdHash)})};
	if (cdHashes.size() > 1) {
		attributes[1].values.push_back(der::seq({der::objectId("1.3.14.3.2.26"), der::octetString(cdHashes[0])}));
	}
	
	std::vector<Bytes> certificates = {impl_->leaf.der};
	for (const pki::Cert& c : impl_->chain) {
		certificates.push_back(c.der);
	}
	
	return pki::buildCms(impl_->leaf, certificates, impl_->key, content, attributes);
}

}  // namespace csign
