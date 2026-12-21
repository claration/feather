//
//  Storage+Signed.swift
//  Feather
//
//  Created by samara on 17.04.2025.
//

import CoreData
import CsignKit

extension Storage {
	internal func addSigned(
		fileURL ipaURL: URL,
		certificate: CertificatePair? = nil,
	) throws {
		let ipaInfo = try csign.readAppInfo(at: ipaURL)
		
		let identifier = String(ipaInfo.bundleId)
		let name = String(ipaInfo.name)
		let version = String(ipaInfo.version)

		guard 
			!identifier.isEmpty, 
			!name.isEmpty,
			!version.isEmpty
		else {
			throw StorageError.appInvalid
		}
		
		let uuid = UUID().uuidString
		let destURL = FileManager.default.signed(uuid)
		
		if !FileManager.default.fileExists(atPath: destURL.relativePath) {
			try FileManager.default.createDirectory(
				at: destURL, withIntermediateDirectories: true
			)
			
			try saveIcon(Data(ipaInfo.icon), in: destURL)

			try FileManager.default.moveItem(
				at: ipaURL, 
				to: destURL.appendingPathComponent(ipaURL.lastPathComponent)
			)
		} else {
			throw StorageError.appAlreadyExists
		}
		
		let i = Signed(context: context)
		i.uuid = uuid
		i.date = Date()
		i.certificate = certificate
		i.identifier = identifier
		i.name = name
		i.version = version
		
		try saveChanges()
	}
}
