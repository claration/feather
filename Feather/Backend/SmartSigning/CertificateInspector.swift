//
//  CertificateInspector.swift
//  OrbisSign
//
//  Reads public metadata from a .p12 identity using the Security framework.
//  The private key never leaves the device and is never logged.
//  Based on Feather by Samara (GPL-3.0). Modified for OrbisSign.
//

import Foundation
import Security

struct CertificateIdentityInfo: Equatable {
	/// Common Name of the signing certificate (for example "Apple Development: Name (TEAMID)").
	let commonName: String
	/// Team identifier parsed from the certificate subject, when present.
	let teamIdentifier: String?
	/// DER encoded certificate, used to compare against DeveloperCertificates in a profile.
	let derData: Data
}

enum CertificateInspector {
	private final class CacheBox: NSObject {
		let info: CertificateIdentityInfo?
		init(_ info: CertificateIdentityInfo?) {
			self.info = info
		}
	}

	private static let _cache = NSCache<NSString, CacheBox>()

	/// Returns certificate metadata for a .p12 file and password.
	static func inspect(p12URL: URL, password: String) -> CertificateIdentityInfo? {
		let modified = (try? FileManager.default.attributesOfItem(atPath: p12URL.path)[.modificationDate] as? Date)?
			.timeIntervalSince1970 ?? 0
		let cacheKey = "\(p12URL.path)#\(modified)#\(password)" as NSString

		if let cached = _cache.object(forKey: cacheKey) {
			return cached.info
		}

		let info = _inspect(p12URL: p12URL, password: password)
		_cache.setObject(CacheBox(info), forKey: cacheKey)
		return info
	}

	/// Returns certificate metadata for a stored certificate pair.
	static func inspect(cert: CertificatePair) -> CertificateIdentityInfo? {
		guard let url = Storage.shared.getFile(.certificate, from: cert) else { return nil }
		return inspect(p12URL: url, password: Storage.shared.password(for: cert))
	}

	static func invalidateCache() {
		_cache.removeAllObjects()
	}

	/// Extracts a 10 character team identifier from a certificate common name such as
	/// "Apple Development: Jane Doe (ABCDE12345)".
	static func teamIdentifier(fromCommonName name: String) -> String? {
		guard
			let open = name.lastIndex(of: "("),
			let close = name.lastIndex(of: ")"),
			open < close
		else {
			return nil
		}

		let candidate = String(name[name.index(after: open)..<close])
			.trimmingCharacters(in: .whitespacesAndNewlines)

		guard candidate.count == 10 else { return nil }
		let allowed = CharacterSet.alphanumerics
		guard candidate.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
		return candidate
	}

	private static func _inspect(p12URL: URL, password: String) -> CertificateIdentityInfo? {
		guard let data = try? Data(contentsOf: p12URL) else { return nil }

		var rawItems: CFArray?
		let options: [String: Any] = [
			kSecImportExportPassphrase as String: password
		]

		let status = SecPKCS12Import(data as CFData, options as CFDictionary, &rawItems)
		guard
			status == errSecSuccess,
			let items = rawItems as? [[String: Any]],
			let first = items.first,
			let identityObject = first[kSecImportItemIdentity as String]
		else {
			return nil
		}

		// SecPKCS12Import returns SecIdentityRef values inside the item dictionary.
		guard let identity = identityObject as? SecIdentity else { return nil }
		var certificate: SecCertificate?
		guard
			SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess,
			let certificate
		else {
			return nil
		}

		let summary = (SecCertificateCopySubjectSummary(certificate) as String?) ?? ""
		let derData = SecCertificateCopyData(certificate) as Data

		return CertificateIdentityInfo(
			commonName: summary,
			teamIdentifier: teamIdentifier(fromCommonName: summary),
			derData: derData
		)
	}
}
