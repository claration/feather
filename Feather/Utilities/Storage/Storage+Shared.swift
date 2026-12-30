//
//  Storage+Shared.swift
//  Feather
//
//  Created by samara on 17.04.2025.
//

import CoreData

extension Storage {
	internal func deleteApp(for app: AppInfoPresentable) throws {
		guard let uuid = app.uuid else { 
			throw StorageError.appDoesntExist
		}
		
		let appDirectory = app.isSigned
			? FileManager.default.signed(uuid)
			: FileManager.default.unsigned(uuid)
		
		// maybe this will fix that issue of it not working
		try? FileManager.default.removeItem(at: appDirectory)		
		
//		try deleteSourceMetadata(for: app.uuid)
		
		if let app = app as? NSManagedObject {
			context.delete(app)
		}
		
		try saveChanges()
	}
	
	internal func getCertificate(from app: AppInfoPresentable) -> CertificatePair? {
		if let signed = app as? Signed {
			signed.certificate
		} else {
			nil
		}
	}
	
	internal func getUuidDirectory(for app: AppInfoPresentable) -> URL? {
		guard let uuid = app.uuid else { return nil }
		
		return app.isSigned
			? FileManager.default.signed(uuid)
			: FileManager.default.unsigned(uuid)
	}
	
	internal func getAppDirectory(for app: AppInfoPresentable) -> URL? {
		guard let url = getUuidDirectory(for: app) else { return nil }
		return Self.getAppDirectory(in: url)
	}

	nonisolated static func getAppDirectory(in url: URL) -> URL? {
		if let url = FileManager.default.getPath(in: url, for: "app") {
			return url
		} else {
			return FileManager.default.getPath(in: url, for: "ipa")
		}
	}
}

internal protocol AppInfoPresentable {
	var name: String? { get }
	var version: String? { get }
	var identifier: String? { get }
	var date: Date? { get }
	var icon: String? { get }
	var uuid: String? { get }
	var source: URL? { get }
	var isSigned: Bool { get }
}

extension Signed: AppInfoPresentable {
	internal var isSigned: Bool { true }
}

extension Imported: AppInfoPresentable {
	internal var isSigned: Bool { false }
}
