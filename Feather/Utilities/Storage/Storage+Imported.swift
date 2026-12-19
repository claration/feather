//
//  Storage+Imported.swift
//  Feather
//
//  Created by samara on 11.04.2025.
//

import Foundation
import CoreData
import CsignKit

#warning("TODO: move")

extension Storage {
	internal func readAppInfo(at url: URL) throws -> csign.AppInfo {
		var ipa = csign.Package.open(std.string(url.relativePath))
		guard ipa.ok() else {
			throw StorageError.appUnreadable(String(ipa.error))
		}
		
		let info = csign.readAppInfo(&ipa.value)
		guard info.ok() else {
			throw StorageError.appUnreadable(String(info.error))
		}
		
		return info.value
	}
}

extension Storage {
	internal func addImported(fileURL ipaURL: URL) throws {
		let ipaInfo = try readAppInfo(at: ipaURL)
		
		let identifier = String(ipaInfo.bundleId)
		let name = String(ipaInfo.name)
		let version = String(ipaInfo.version)

		guard 
			!identifier.isEmpty, 
			!name.isEmpty,
			!version.isEmpty
		else {
			return
		}
		
		let uuid = UUID().uuidString
		
		let i = Imported(context: context)
		i.uuid = uuid
		i.date = Date()
		i.identifier = identifier
		i.name = name
		i.version = version
		
		let destinationDirectory = FileManager.default.unsigned(uuid)
		
		if !FileManager.default.fileExists(atPath: destinationDirectory.relativePath) {
			try FileManager.default.createDirectory(
				at: destinationDirectory, withIntermediateDirectories: true
			)
			
			try FileManager.default.moveItem(
				at: ipaURL, 
				to: destinationDirectory.appendingPathComponent(ipaURL.lastPathComponent)
			)
		} else {
			throw StorageError.appAlreadyExists
		}
		
		try saveChanges()
	}
}
