//
//  Storage+Imported.swift
//  Feather
//
//  Created by samara on 11.04.2025.
//

import Foundation
import CoreData
import CsignKit

extension Storage {
	internal func addImported(fileURL ipaURL: URL) throws {
		let ipaInfo = try csign.readAppInfo(at: ipaURL)
		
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
			
			try saveIcon(Data(ipaInfo.icon), in: destinationDirectory)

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
