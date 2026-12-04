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

	#warning("TODO: move this to root")
	internal func saveChanges() throws {
		try context.save()
	}

	internal func deleteSource(for source: AltSource) throws {
		context.delete(source)
		try saveChanges()
	}
}

internal enum StorageError: Error, LocalizedError {
	case sourceAlreadyExists
	case appAlreadyExists
	case appDoesntExist
	case appInvalid
	case appUnreadable(String)
	case batchImportFailed([URL])

	internal var errorDescription: String? {
		switch self {
		case .sourceAlreadyExists:
			return "This source has already been added."
		case .appAlreadyExists:
			return "This app has already been added."
		case .appDoesntExist:
			return "This app does not exist."
		case .appInvalid:
			return "This app has invalid metadata."
		case .appUnreadable(let reason):
			return "This app could not be read: \(reason)"
		case .batchImportFailed(let urls):
			let list = urls.map { 
				"• \($0.absoluteString)" 
			}.joined(separator: "\n")
			
			return "The following sources could not be added:\n\n\(list)"
		}
	}
}

extension Storage {
	internal func makeFetchedResultsController<T: NSManagedObject, Value>(
		for type: T.Type,
		key: KeyPath<T, Value>,
		delegate: NSFetchedResultsControllerDelegate?
	) -> NSFetchedResultsController<T> {
		let request = T.fetchRequest() as! NSFetchRequest<T>
		let sortKey = NSExpression(forKeyPath: key).keyPath
		
		let isString = Value.self == String.self || Value.self == String?.self
		request.sortDescriptors = [
			isString
				? NSSortDescriptor(key: sortKey, ascending: true, selector: #selector(NSString.localizedCaseInsensitiveCompare(_:)))
				: NSSortDescriptor(key: sortKey, ascending: false)
		]

		let controller = NSFetchedResultsController(fetchRequest: request, managedObjectContext: context, sectionNameKeyPath: nil, cacheName: nil)
		controller.delegate = delegate
		try? controller.performFetch()
		return controller
	}
}
