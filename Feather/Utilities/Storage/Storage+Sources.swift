//
//  Storage+Sources.swift
//  Feather
//
//  Created by samara on 12.04.2025.
//

import CoreData
import AltSourceKit

extension Storage {
	fileprivate func sourceExists(_ identifier: String) -> Bool {
		let fetchRequest: NSFetchRequest<AltSource> = AltSource.fetchRequest()
		fetchRequest.predicate = NSPredicate(format: "identifier == %@", identifier)

		do {
			return try context.count(for: fetchRequest) > 0
		} catch {
			return false
		}
	}
	
	internal func addSource(
		_ url: URL,
		repository: ASRepository
	) throws {
		let identifier = repository.id ?? url.absoluteString
		
		if sourceExists(identifier) {
			throw StorageError.sourceAlreadyExists
		}
		
		let newSource = AltSource(context: context)
		newSource.name = repository.name ?? "???"
		newSource.date = Date()
		newSource.identifier = identifier
		newSource.sourceURL = url
		newSource.iconURL = repository.currentIconURL
	}

	internal func deleteSource(for source: AltSource) throws {
		context.delete(source)
		try saveChanges()
	}
}
