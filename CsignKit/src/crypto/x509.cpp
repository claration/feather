#include "pki.hpp"

#include "der.hpp"

#include <algorithm>
#include <ctime>

namespace csign::pki {

namespace {

const char* const RSA_ENCRYPTION = "1.2.840.113549.1.1.1";
const char* const EC_PUBLIC_KEY = "1.2.840.10045.2.1";
const char* const ECDSA_WITH_SHA256 = "1.2.840.10045.4.3.2";

const char* const ID_DATA = "1.2.840.113549.1.7.1";
const char* const ID_SIGNED_DATA = "1.2.840.113549.1.7.2";
const char* const ID_CONTENT_TYPE = "1.2.840.113549.1.9.3";
const char* const ID_MESSAGE_DIGEST = "1.2.840.113549.1.9.4";
const char* const ID_SIGNING_TIME = "1.2.840.113549.1.9.5";
const char* const ID_SHA256 = "2.16.840.1.101.3.4.2.1";

bool signatureHash(const std::string& oid, crypto::Hash& hash) {
	static const struct { const char* oid; crypto::Hash hash; } table[] = {
		{"1.2.840.113549.1.1.5", crypto::Hash::SHA1},
		{"1.2.840.113549.1.1.14", crypto::Hash::SHA224},
		{"1.2.840.113549.1.1.11", crypto::Hash::SHA256},
		{"1.2.840.113549.1.1.12", crypto::Hash::SHA384},
		{"1.2.840.113549.1.1.13", crypto::Hash::SHA512},
		{"1.2.840.10045.4.1", crypto::Hash::SHA1},
		{"1.2.840.10045.4.3.1", crypto::Hash::SHA224},
		{"1.2.840.10045.4.3.2", crypto::Hash::SHA256},
		{"1.2.840.10045.4.3.3", crypto::Hash::SHA384},
		{"1.2.840.10045.4.3.4", crypto::Hash::SHA512},
	};
	
	for (const auto& entry : table) {
		if (oid == entry.oid) {
			hash = entry.hash;
			return true;
		}
	}
	return false;
}

std::string nameAttribute(const der::Tlv& name, const char* attributeOid) {
	der::Reader rdns(name);
	while (!rdns.empty()) {
		Result<der::Tlv> rdn = rdns.next(der::SET);
		if (!rdn.ok()) {
			break;
		}
		
		der::Reader attributes(rdn.value);
		while (!attributes.empty()) {
			Result<der::Tlv> attribute = attributes.next(der::SEQUENCE);
			if (!attribute.ok()) {
				return "";
			}
			
			der::Reader fields(attribute.value);
			Result<der::Tlv> oid = fields.next(der::OBJECT_ID);
			Result<der::Tlv> value = fields.next();
			if (oid.ok() && value.ok() && oid.value.oid() == attributeOid) {
				return std::string(value.value.body, value.value.body + value.value.bodyLen);
			}
		}
	}
	return "";
}

Result<Bytes> subjectKeyIdentifier(const Cert& cert) {
	CS_ASSIGN(der::Tlv tbs, der::Reader(cert.tbs).next(der::SEQUENCE));
	der::Reader fields(tbs);
	if (fields.peek() == der::CONTEXT_0) {
		CS_TRY(fields.next());
	}
	for (unsigned i = 0; i < 6; i++) {
		CS_TRY(fields.next());
	}
	while (!fields.empty()) {
		CS_ASSIGN(der::Tlv field, fields.next());
		if (field.tag != 0xa3) continue;  // [3] EXPLICIT Extensions
		CS_ASSIGN(der::Tlv sequence, der::Reader(field).next(der::SEQUENCE));
		der::Reader extensions(sequence);
		while (!extensions.empty()) {
			CS_ASSIGN(der::Tlv extension, extensions.next(der::SEQUENCE));
			der::Reader entry(extension);
			CS_ASSIGN(der::Tlv oid, entry.next(der::OBJECT_ID));
			if (oid.oid() != "2.5.29.14") continue;
			if (entry.peek() == 0x01) {
				CS_TRY(entry.next());
			}
			CS_ASSIGN(der::Tlv wrapped, entry.next(der::OCTET_STRING));
			CS_ASSIGN(der::Tlv identifier, der::Reader(wrapped).next(der::OCTET_STRING));
			return identifier.bytes();
		}
	}
	return Bytes();
}

Result<Bytes> utcTime(std::time_t t) {
	std::tm utc{};
#ifdef _WIN32
	if (gmtime_s(&utc, &t) != 0) {
#else
		if (!gmtime_r(&t, &utc)) {
#endif
			return fail("cannot determine the current UTC time");
		}
		
		char buf[16];
		if (!std::strftime(buf, sizeof buf, "%y%m%d%H%M%SZ", &utc)) {
			return fail("cannot determine the current UTC time");
		}
		
		return der::enc(0x17, Bytes(buf, buf + 13));
	}
	
}  // namespace

Result<Cert> parseCert(const Bytes& data) {
	der::Reader top(data);
	CS_ASSIGN(der::Tlv cert, top.next(der::SEQUENCE));
	if (cert.totalLen != data.size()) {
		return fail("invalid certificate");
	}
	
	der::Reader r(cert);
	CS_ASSIGN(der::Tlv tbs, r.next(der::SEQUENCE));
	CS_ASSIGN(der::Tlv algorithm, r.next(der::SEQUENCE));
	CS_ASSIGN(der::Tlv signature, r.next(der::BIT_STRING));
	if (signature.bodyLen < 1) {
		return fail("invalid certificate");
	}
	
	der::Reader t(tbs);
	if (t.peek() == der::CONTEXT_0) {
		CS_TRY(t.next());  // version
	}
	CS_ASSIGN(der::Tlv serial, t.next(der::INTEGER));
	CS_TRY(t.next(der::SEQUENCE));  // signature algorithm
	CS_ASSIGN(der::Tlv issuer, t.next(der::SEQUENCE));
	CS_TRY(t.next(der::SEQUENCE));  // validity
	CS_ASSIGN(der::Tlv subject, t.next(der::SEQUENCE));
	CS_ASSIGN(der::Tlv spki, t.next(der::SEQUENCE));
	
	der::Reader a(algorithm);
	CS_ASSIGN(der::Tlv signatureOid, a.next(der::OBJECT_ID));
	der::Reader k(spki);
	CS_ASSIGN(der::Tlv keyAlgorithm, k.next(der::SEQUENCE));
	der::Reader ka(keyAlgorithm);
	CS_ASSIGN(der::Tlv keyOid, ka.next(der::OBJECT_ID));
	
	Cert out;
	out.der = data;
	out.tbs = tbs.raw();
	out.issuer = issuer.raw();
	out.subject = subject.raw();
	out.serial = serial.raw();
	out.spki = spki.raw();
	out.signature.assign(signature.body + 1, signature.body + signature.bodyLen);
	out.signatureAlgorithm = signatureOid.oid();
	out.keyAlgorithm = keyOid.oid();
	out.teamId = nameAttribute(subject, "2.5.4.11");
	return out;
}

Result<std::string> cmsSignerIdentity(const Bytes& data) {
	if (data.empty()) return std::string();
	der::Reader top(data);
	CS_ASSIGN(der::Tlv contentInfo, top.next(der::SEQUENCE));
	der::Reader content(contentInfo);
	CS_ASSIGN(der::Tlv contentType, content.next(der::OBJECT_ID));
	if (contentType.oid() != ID_SIGNED_DATA) return fail("CMS content is not SignedData");
	CS_ASSIGN(der::Tlv wrapped, content.next(der::CONTEXT_0));
	CS_ASSIGN(der::Tlv signedData, der::Reader(wrapped).next(der::SEQUENCE));
	der::Reader fields(signedData);
	CS_TRY(fields.next(der::INTEGER));
	CS_TRY(fields.next(der::SET));
	CS_TRY(fields.next(der::SEQUENCE));
	if (fields.peek() != der::CONTEXT_0) return std::string();
	CS_ASSIGN(der::Tlv certificates, fields.next(der::CONTEXT_0));
	if (fields.peek() == der::CONTEXT_1) {
		CS_TRY(fields.next());
	}
	CS_ASSIGN(der::Tlv signers, fields.next(der::SET));
	der::Reader signerInfos(signers);
	while (!signerInfos.empty()) {
		CS_ASSIGN(der::Tlv signerInfo, signerInfos.next(der::SEQUENCE));
		der::Reader signer(signerInfo);
		CS_TRY(signer.next(der::INTEGER));
		CS_ASSIGN(der::Tlv identifier, signer.next());
		Bytes issuerBytes, serialBytes, keyId;
		if (identifier.tag == der::SEQUENCE) {
			der::Reader id(identifier);
			CS_ASSIGN(der::Tlv issuer, id.next(der::SEQUENCE));
			CS_ASSIGN(der::Tlv serial, id.next(der::INTEGER));
			issuerBytes = issuer.raw();
			serialBytes = serial.raw();
		} else if (identifier.tag == 0x80 && identifier.bodyLen) {
			keyId = identifier.bytes();  // [0] IMPLICIT SubjectKeyIdentifier
		} else {
			continue;
		}
		der::Reader certs(certificates);
		while (!certs.empty()) {
			CS_ASSIGN(der::Tlv certificate, certs.next());
			if (certificate.tag != der::SEQUENCE) continue;
			Result<Cert> cert = parseCert(certificate.raw());
			if (!cert.ok()) continue;
			if (keyId.empty()) {
				if (cert.value.issuer != issuerBytes || cert.value.serial != serialBytes) continue;
			} else {
				Result<Bytes> id = subjectKeyIdentifier(cert.value);
				if (!id.ok() || id.value != keyId) continue;
			}
			CS_ASSIGN(der::Tlv subject, der::Reader(cert.value.subject).next(der::SEQUENCE));
			std::string name = nameAttribute(subject, "2.5.4.3");
			return name.empty() ? cert.value.teamId : name;
		}
	}
	return std::string();
}

bool issuedBy(const Cert& cert, const Cert& issuer) {
	crypto::Hash hash = crypto::Hash::SHA256;
	return cert.issuer == issuer.subject && signatureHash(cert.signatureAlgorithm, hash) &&
	crypto::verify(issuer.spki, hash, cert.tbs.data(), cert.tbs.size(), cert.signature);
}

bool keyMatches(const crypto::PrivateKey& key, const Cert& cert) {
	static const Bytes probe = {'c', 's', 'i', 'g', 'n'};
	Result<Bytes> signature = crypto::sign(key, crypto::Hash::SHA256, probe.data(), probe.size());
	return signature.ok() && crypto::verify(cert.spki, crypto::Hash::SHA256, probe.data(), probe.size(), signature.value);
}

Result<Bytes> buildCms(const Cert& signer, const std::vector<Bytes>& certificates, const crypto::PrivateKey& key,
					   const Bytes& content, const std::vector<CmsAttribute>& extra) {
	const bool ec = signer.keyAlgorithm == EC_PUBLIC_KEY;
	if (!ec && signer.keyAlgorithm != RSA_ENCRYPTION) {
		return fail("unsupported signing key type");
	}
	
	CS_ASSIGN(Bytes digest, crypto::hash(crypto::Hash::SHA256, content));
	CS_ASSIGN(Bytes now, utcTime(std::time(nullptr)));
	
	std::vector<CmsAttribute> attributes = {
		{ID_CONTENT_TYPE, {der::objectId(ID_DATA)}},
		{ID_SIGNING_TIME, {now}},
		{ID_MESSAGE_DIGEST, {der::octetString(digest)}},
	};
	attributes.insert(attributes.end(), extra.begin(), extra.end());
	
	// Both the attributes and the values of each one are SET OFs, which DER keeps sorted by encoding.
	std::vector<Bytes> encoded;
	for (CmsAttribute& attribute : attributes) {
		std::sort(attribute.values.begin(), attribute.values.end());
		Bytes values;
		for (const Bytes& v : attribute.values) {
			values.insert(values.end(), v.begin(), v.end());
		}
		encoded.push_back(der::seq({der::objectId(attribute.oid), der::set(values)}));
	}
	std::sort(encoded.begin(), encoded.end());
	
	Bytes signedAttributes;
	for (const Bytes& a : encoded) {
		signedAttributes.insert(signedAttributes.end(), a.begin(), a.end());
	}
	
	// The signature covers the attributes encoded as a SET, while SignerInfo stores them with an implicit [0] tag.
	Bytes toSign = der::enc(der::SET, signedAttributes);
	CS_ASSIGN(Bytes signature, crypto::sign(key, crypto::Hash::SHA256, toSign.data(), toSign.size()));
	
	Bytes algorithm = ec ? der::seq({der::objectId(ECDSA_WITH_SHA256)}) : der::seq({der::objectId(RSA_ENCRYPTION), der::null()});
	Bytes sha256 = der::seq({der::objectId(ID_SHA256)});
	Bytes signerInfo = der::seq({
		der::integer(1),
		der::seq({signer.issuer, signer.serial}),
		sha256,
		der::enc(der::CONTEXT_0, signedAttributes),
		algorithm,
		der::octetString(signature),
	});
	
	std::vector<Bytes> sortedCertificates = certificates;
	std::sort(sortedCertificates.begin(), sortedCertificates.end());
	Bytes certificateSet;
	for (const Bytes& c : sortedCertificates) {
		certificateSet.insert(certificateSet.end(), c.begin(), c.end());
	}
	
	Bytes signedData = der::seq({
		der::integer(1),
		der::set(sha256),
		der::seq({der::objectId(ID_DATA)}),
		der::enc(der::CONTEXT_0, certificateSet),
		der::set(signerInfo),
	});
	
	return der::seq({der::objectId(ID_SIGNED_DATA), der::enc(der::CONTEXT_0, signedData)});
}

}  // namespace csign::pki
