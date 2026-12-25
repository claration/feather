//
//  Storage+Certificate.swift
//  Feather
//
//  Created by samara on 16.04.2025.
//

import CoreData

extension Storage {
	internal func addCertificate(
		password: String? = nil,
		nickname: String? = nil,
		ppq: Bool = false,
		expiration: Date,
		isDefault: Bool = false
	) throws {
		let uuid = UUID().uuidString
		
		let i = CertificatePair(context: context)
		i.uuid = uuid
		i.date = Date()
		i.password = password
		i.ppQCheck = ppq
		i.expiration = expiration
		i.nickname = nickname
		i.isDefault = isDefault
		
		// TODO: we need input files
		
		try saveChanges()
	}
	
	internal func deleteCertificate(for cert: CertificatePair) throws {
		if let url = getUuidDirectory(for: cert) {
			try FileManager.default.removeItem(at: url)
		}
		context.delete(cert)
		try saveChanges()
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
	
	func getUuidDirectory(for cert: CertificatePair) -> URL? {
		guard let uuid = cert.uuid else {
			return nil
		}
		
		return FileManager.default.certificates(uuid)
	}
}
