#pragma once

#include "backend.hpp"

namespace csign::pki {

struct Cert {
	Bytes der;
	Bytes tbs;						// the signed part
	Bytes issuer;					// Name, complete DER element
	Bytes subject;
	Bytes serial;					// INTEGER, complete DER element
	Bytes spki;						// SubjectPublicKeyInfo, complete DER element
	Bytes signature;
	std::string signatureAlgorithm;	// OID
	std::string keyAlgorithm;		// OID of the public key
	std::string teamId;				// first organizational unit of the subject
};

Result<Cert> parseCert(const Bytes& der);
Result<std::string> cmsSignerIdentity(const Bytes& data);

bool issuedBy(const Cert& cert, const Cert& issuer);

bool keyMatches(const crypto::PrivateKey& key, const Cert& cert);

struct CmsAttribute {
	std::string oid;
	std::vector<Bytes> values;	// complete DER
};

Result<Bytes> buildCms(const Cert& signer, 
					   const std::vector<Bytes>& certificates, 
					   const crypto::PrivateKey& key,
					   const Bytes& content, 
					   const std::vector<CmsAttribute>& extra);

struct Pkcs12 {
	std::vector<Bytes> keys;	// PKCS #8 PrivateKeyInfo
	std::vector<Bytes> certs;	// DER
};

Result<Pkcs12> parsePkcs12(const Bytes& data, const std::string& password);
std::vector<Bytes> pemCertificates(const Bytes& pem);
Result<Bytes> pemPrivateKey(const Bytes& pem, const std::string& password);

}  // namespace csign::pki
