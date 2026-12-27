//
//  Storage+Certificate.swift
//  Feather
//
//  Created by samara on 16.04.2025.
//

import CoreData
import CsignKit

extension Storage {
	internal func addCertificate(
		name certName: String? = nil,
		provURL: URL,
		certURL: URL,
		password: String? = nil,
	) throws {
		let certBytes = csign.readFile(std.string(certURL.relativePath))
		let provBytes = csign.readFile(std.string(provURL.relativePath))
		
		guard 
			certBytes.ok(),
			provBytes.ok()
		else {
			throw StorageError.appUnreadable(String(certBytes.error))
		}

		let certInfo = csign.Identity.fromP12(
			certBytes.value,
			std.string(password)
		)
		
		let provInfo = csign.Profile.load(provBytes.value)
		
		guard 
			certInfo.ok(),
			provInfo.ok()
		else {
			throw StorageError.appUnreadable(String(certInfo.error))
		}
		
		guard provInfo.value.allows(certInfo.value.certDer()) else {
			throw StorageError.appUnreadable("Certificate doesnt match provisioning profile.")
		}
		
		let dict = Dictionary(
			uniqueKeysWithValues: provInfo.value.plist.dictionaryEntries().map { 
				(String($0.first), $0.second) 
			}
		)

		let ppqCheck: Bool = dict["PPQCheck"].map { 
			$0.i != 0 
		} ?? false
		
		let expirationDate: Date = dict["ExpirationDate"].flatMap { 
			String($0.s).iso8601Date 
		} ?? Date()

		let uuid = UUID().uuidString
		let destURL = FileManager.default.certificates(uuid)
		
		if !FileManager.default.fileExists(atPath: destURL.relativePath) {
			try FileManager.default.createDirectory(
				at: destURL, withIntermediateDirectories: true
			)
			
			try FileManager.default.moveItem(
				at: provURL, 
				to: destURL.appendingPathComponent(provURL.lastPathComponent)
			)
			
			try FileManager.default.moveItem(
				at: certURL, 
				to: destURL.appendingPathComponent(certURL.lastPathComponent)
			)
		} else {
			throw StorageError.appAlreadyExists
		}
		
		let i = CertificatePair(context: context)
		i.uuid = uuid
		i.date = Date()
		i.password = password
		i.ppQCheck = ppqCheck
		i.expiration = expirationDate 
		i.nickname = certName
		i.isDefault = false
		
		try saveChanges()
	}
	
	internal func deleteCertificate(for cert: CertificatePair) throws {
		if let url = getUuidDirectory(for: cert) {
			try FileManager.default.removeItem(at: url)
		}
		context.delete(cert)
		try saveChanges()
	}
	
	internal enum FileRequest: String {
		case certificate = "p12"
		case provision = "mobileprovision"
	}
	
	internal func getFile(_ type: FileRequest, from cert: CertificatePair) -> URL? {
		guard let url = getUuidDirectory(for: cert) else {
			return nil
		}
		
		return FileManager.default.getPath(in: url, for: type.rawValue)
	}
	
	internal func getUuidDirectory(for cert: CertificatePair) -> URL? {
		guard let uuid = cert.uuid else {
			return nil
		}
		
		return FileManager.default.certificates(uuid)
	}
}
