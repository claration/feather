//
//  Persistence.swift
//  Feather
//
//  Created by samara on 10.04.2025.
//

import CoreData
import Foundation
import UIKit

@MainActor
internal final class Storage {
	internal static let shared = Storage()
	private let container: NSPersistentContainer
	
	internal var context: NSManagedObjectContext {
		container.viewContext
	}
	
	// MARK: Setup

	private init() {
		container = NSPersistentContainer(name: Bundle.main.name)
		container.persistentStoreDescriptions.first?.shouldMigrateStoreAutomatically = true
		container.persistentStoreDescriptions.first?.shouldInferMappingModelAutomatically = true
		_loadPersistentStoreAggressively()
		container.viewContext.automaticallyMergesChangesFromParent = true
		container.viewContext.mergePolicy = NSMergePolicy.mergeByPropertyObjectTrump
	}
	
	private func _loadPersistentStoreAggressively() {
		container.loadPersistentStores { description, error in
//				if error != nil {
//					self._destroyStore(at: description.url)
//					self.container.loadPersistentStores { _, error in
//						if let error {
//							fatalError("Core Data unrecoverable: \(error)")
//						}
//					}
//				}
		}
	}
	
	internal func saveChanges() throws {
		UIImpactFeedbackGenerator(style: .soft).impactOccurred()
		try context.save()
	}
	
	func clearContext<T: NSManagedObject>(request: NSFetchRequest<T>) {
		let deleteRequest = NSBatchDeleteRequest(fetchRequest: (request as? NSFetchRequest<NSFetchRequestResult>)!)
		_ = try? context.execute(deleteRequest)
	}
	
	internal func countContent<T: NSManagedObject>(for type: T.Type) -> String {
		let request = T.fetchRequest()
		return "\((try? context.count(for: request)) ?? 0)"
	}
}

extension Storage {
	
	// MARK: Controllers
	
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

// MARK: Errors

internal enum StorageError: Error, LocalizedError {
	case sourceAlreadyExists
	case appAlreadyExists
	case appDoesntExist
	case appInvalid
	case appUnreadable(String)
	case certificateInvalid(String)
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
		case .certificateInvalid(let reason):
			return reason
		case .batchImportFailed(let urls):
			let list = urls.map { 
				"• \($0.absoluteString)" 
			}.joined(separator: "\n")
			
			return "The following sources could not be added:\n\n\(list)"
		}
	}
}
