//
//  Storage+Shared.swift
//  Feather
//
//  Created by samara on 17.04.2025.
//

import CoreData
import UIKit
import CsignKit

extension Storage {
	internal func saveIcon(_ data: Data, in directory: URL) throws {
		let png = data.isEmpty ? UIImage(named: "App_Unknown")?.pngData() : data
		try png?.write(to: directory.appendingPathComponent("icon.png"), options: .atomic)
	}

	internal func savedIcon(for app: AppInfoPresentable) -> UIImage? {
		guard let directory = getUuidDirectory(for: app) else { return nil }
		return UIImage(contentsOfFile: directory.appendingPathComponent("icon.png").path)
	}

	internal func appIcon(for app: AppInfoPresentable) async -> UIImage? {
		if let icon = savedIcon(for: app) { return icon }
		guard let directory = getUuidDirectory(for: app) else { return nil }

		// Backfill icons for apps imported before icon.png was saved.
		guard let url = getAppDirectory(for: app) else { return nil }
		guard let data = try? await Task.detached(operation: {
			Data(try csign.readAppInfo(at: url).icon)
		}).value else { return nil }
		try? saveIcon(data, in: directory)
		return UIImage(data: data) ?? UIImage(named: "App_Unknown")
	}

	internal func deleteApp(for app: AppInfoPresentable) throws {
		guard let uuid = app.uuid else { 
			throw StorageError.appDoesntExist
		}
		
		let appDirectory = app.isSigned
			? FileManager.default.signed(uuid)
			: FileManager.default.unsigned(uuid)
		
		try FileManager.default.removeItem(at: appDirectory)		
		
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
