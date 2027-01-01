//
//  Storage+Certificate.swift
//  Feather
//
//  Created by samara on 16.04.2025.
//

import CoreData
import UIKit.UIImpactFeedbackGenerator
import Zsign

// MARK: - Class extension: certificate
extension Storage {
	func addCertificate(
		uuid: String,
		password: String? = nil,
		nickname: String? = nil,
		ppq: Bool = false,
		expiration: Date,
		isDefault: Bool = false,
		completion: @escaping (Error?) -> Void
	) {
		let generator = UIImpactFeedbackGenerator(style: .light)
		
		if isDefault {
			for other in getAllCertificates() {
				other.isDefault = false
			}
		}
		
		let new = CertificatePair(context: context)
		new.uuid = uuid
		new.date = Date()
		// Passwords live in the Keychain, never in Core Data.
		new.password = nil
		new.ppQCheck = ppq
		new.expiration = expiration
		new.nickname = nickname
		new.isDefault = isDefault
		storePassword(password ?? "", for: new)
		Storage.shared.revokagedCertificate(for: new)
		saveContext()
		generator.impactOccurred()
		completion(nil)
	}
	
	func deleteCertificate(for cert: CertificatePair) {
		deleteSecrets(for: cert)
		if let url = getUuidDirectory(for: cert) {
			try? FileManager.default.removeItem(at: url)
		}
		context.delete(cert)
		CertificateInspector.invalidateCache()
		saveContext()
	}
	
	/// Marks the given certificate as the default and selects it for signing.
	func setDefaultCertificate(_ cert: CertificatePair) {
		let all = getAllCertificates()
		for other in all {
			other.isDefault = (other.uuid == cert.uuid)
		}
		if let index = all.firstIndex(where: { $0.uuid == cert.uuid }) {
			UserDefaults.standard.set(index, forKey: "feather.selectedCert")
		}
		saveContext()
	}
	
	/// Replaces the .p12 and .mobileprovision files of an existing certificate.
	@discardableResult
	func replaceCertificateFiles(for cert: CertificatePair, p12URL: URL, provisionURL: URL, password: String) -> Bool {
		guard let directory = getUuidDirectory(for: cert) else { return false }
		let fm = FileManager.default
		
		let p12Access = p12URL.startAccessingSecurityScopedResource()
		let provisionAccess = provisionURL.startAccessingSecurityScopedResource()
		defer {
			if p12Access { p12URL.stopAccessingSecurityScopedResource() }
			if provisionAccess { provisionURL.stopAccessingSecurityScopedResource() }
		}
		
		do {
			try fm.createDirectoryIfNeeded(at: directory)
			for url in (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] {
				if url.pathExtension.lowercased() == "p12" || url.pathExtension.lowercased() == "mobileprovision" {
					try? fm.removeItem(at: url)
				}
			}
			try fm.copyItem(at: p12URL, to: directory.appendingPathComponent(p12URL.lastPathComponent))
			try fm.copyItem(at: provisionURL, to: directory.appendingPathComponent(provisionURL.lastPathComponent))
		} catch {
			return false
		}
		
		let profile = CertificateReader(provisionURL).decoded
		cert.expiration = profile?.ExpirationDate ?? cert.expiration
		cert.ppQCheck = profile?.PPQCheck ?? false
		cert.revoked = false
		storePassword(password, for: cert)
		cert.password = nil
		CertificateInspector.invalidateCache()
		revokagedCertificate(for: cert)
		saveContext()
		return true
	}
	
	func getCertificate(for index: Int) -> CertificatePair? {
		let fetchRequest: NSFetchRequest<CertificatePair> = CertificatePair.fetchRequest()
		fetchRequest.sortDescriptors = [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)]

		guard
			let results = try? context.fetch(fetchRequest),
			index >= 0 && index < results.count
		else {
			return nil
		}
		
		return results[index]
	}
	
	func revokagedCertificate(for cert: CertificatePair) {
		guard !cert.revoked else { return }
		
		Zsign.checkRevokage(
			provisionPath: Storage.shared.getFile(.provision, from: cert)?.path ?? "",
			p12Path: Storage.shared.getFile(.certificate, from: cert)?.path ?? "",
			p12Password: password(for: cert)
		) { (status, _, _) in
			if status == 1 {
				DispatchQueue.main.async {
					cert.revoked = true
					self.saveContext()
				}
			}
		}
	}
	
	enum FileRequest: String {
		case certificate = "p12"
		case provision = "mobileprovision"
	}
	
	func getFile(_ type: FileRequest, from cert: CertificatePair) -> URL? {
		guard let url = getUuidDirectory(for: cert) else {
			return nil
		}
		
		return FileManager.default.getPath(in: url, for: type.rawValue)
	}
	
	func getProvisionFileDecoded(for cert: CertificatePair) -> Certificate? {
		guard let url = getFile(.provision, from: cert) else {
			return nil
		}
		
		let read = CertificateReader(url)
		return read.decoded
	}
	
	func getUuidDirectory(for cert: CertificatePair) -> URL? {
		guard let uuid = cert.uuid else {
			return nil
		}
		
		return FileManager.default.certificates(uuid)
	}
	
	func getAllCertificates() -> [CertificatePair] {
		let fetchRequest: NSFetchRequest<CertificatePair> = CertificatePair.fetchRequest()
		fetchRequest.sortDescriptors = [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)]
		return (try? context.fetch(fetchRequest)) ?? []
	}
}
