import CoreData
import CsignKit
import UIKit

@MainActor
internal final class AppInfoCache {
	private var cache: [NSManagedObjectID: csign.AppInfo] = [:]
	private var icons: [NSManagedObjectID: UIImage] = [:]
	private var inFlightRequests: [NSManagedObjectID: Task<Void, Error>] = [:]

	internal subscript(id: NSManagedObjectID) -> csign.AppInfo? {
		cache[id]
	}

	internal func contains(_ id: NSManagedObjectID) -> Bool {
		cache.keys.contains(id)
	}

	internal func icon(for id: NSManagedObjectID) -> UIImage? {
		icons[id]
	}

	internal func load(for id: NSManagedObjectID, app: AppInfoPresentable) async throws {
		if contains(id) { return }
		if let task = inFlightRequests[id] {
			return try await task.value
		}

		guard let directory = Storage.shared.getUuidDirectory(for: app) else {
			throw StorageError.appDoesntExist
		}

		let task = Task {
			defer { inFlightRequests[id] = nil }
			let (info, icon) = try await Self.readAppInfo(in: directory)
			try Task.checkCancellation()
			icons[id] = icon
			cache[id] = info
		}

		inFlightRequests[id] = task
		try await task.value
	}

	internal func remove(_ id: NSManagedObjectID) {
		inFlightRequests[id]?.cancel()
		icons[id] = nil
		cache[id] = nil
	}

	@concurrent private static func readAppInfo(in directory: URL) async throws -> sending (csign.AppInfo, UIImage?) {
		guard let url = Storage.getAppDirectory(in: directory) else {
			throw StorageError.appDoesntExist
		}

		// TODO: make with bundles a bit faster
		let info = try csign.readAppInfo(at: url, withEmbeddedBundles: false)
		let image = info.iconImage
		let thumbnail = image?.preparingThumbnail(of: CGSize(width: 162, height: 162))
		return (info, thumbnail ?? image)
	}
}
