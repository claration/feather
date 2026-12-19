//
//  SettingsResetViewController.swift
//  Feather
//
//  Created by samsam on 11/23/26.
//

import UIKit
import Nuke

internal final class SettingsAdvancedViewController: ThemedTableViewController {
	
	// MARK: Setup
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		self.title = "Advanced"
	}
	
	private func resetAlert(
		title: String,
		message: String = "",
		action: @escaping () -> Void
	) {
		let action = UIAlertAction(
			title: "Proceed",
			style: .destructive
		) { _ in
			action()
			UIApplication.shared.suspendAndReopen()
		}
		
		let style: UIAlertController.Style = UIDevice.current.userInterfaceIdiom == .pad
			? .alert
			: .actionSheet
		
		var msg = ""
		if !message.isEmpty { msg = message + "\n" }
		msg.append("This action cannot be undone. Would you like to proceed?")
	
		UIAlertController.showAlertWithCancel(
			title: title,
			message: msg,
			preferredStyle: style,
			actions: [action], on: self
		)
	}
}

extension SettingsAdvancedViewController {
	
	// MARK: Overrides
	
	internal override func numberOfSections(in tableView: UITableView) -> Int {
		3
	}
	
	internal override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		switch section {
		case 0: 2
		case 1: 4
		case 2: 2
		default: 0
		}
	}
	
	internal override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(
			withIdentifier: TableCell.reuseIdentifier,
			for: indexPath
		)
		
		var content = cell.defaultContentConfiguration()
		cell.accessoryType = .disclosureIndicator
		content.textProperties.color = .tintColor
		
		switch (indexPath.section, indexPath.row) {
		case (0, 0):
			content.text = "Reset Work Cache"
		case (0, 1):
			content.text = "Reset Network Cache"
		case (1, 0):
			content.text = "Reset Sources"
		case (1, 1):
			content.text = "Reset Signed Apps"
		case (1, 2):
			content.text = "Reset Imported Apps"
		case (1, 3):
			content.text = "Reset Certificates"
		case (2, 0):
			content.textProperties.color = .systemRed
			content.text = "Reset Settings"
		case (2, 1):
			content.textProperties.color = .systemRed
			content.text = "Reset All"
		default: break
		}
		
		cell.contentConfiguration = content
		
		return cell
	}
	
	private func _cacheSize() -> String {
		var totalCacheSize = URLCache.shared.currentDiskUsage
		if let nukeCache = ImagePipeline.shared.configuration.dataCache as? DataCache {
			totalCacheSize += nukeCache.totalSize
		}
		return "\(ByteCountFormatter.string(fromByteCount: Int64(totalCacheSize), countStyle: .file))"
	}
	
	internal override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		switch (indexPath.section, indexPath.row) {
		case (0, 0): 
			Self.clearWorkCache()
		case (0, 1): 
			resetAlert(
				title: "Reset Network Cache",
				message: _cacheSize()
			) {
				Self.clearNetworkCache()
			}
		case (1, 0):
			resetAlert(
				title: "Reset Sources",
				message: Storage.shared.countContent(for: AltSource.self)
			) {
				Self.resetSources()
			}
		case (1, 1):
			resetAlert(
				title: "Reset Signed Apps",
				message: Storage.shared.countContent(for: Signed.self)
			) {
				Self.deleteSignedApps()
			}
		case (1, 2):
			resetAlert(
				title: "Reset Imported Apps",
				message: Storage.shared.countContent(for: Imported.self)
			) {
				Self.deleteImportedApps()
			}
		case (1, 3):
			resetAlert(
				title: "Reset Certificates",
				message: Storage.shared.countContent(for: CertificatePair.self)
			) {
				Self.resetCertificates()
			}
		case (2, 0):
			resetAlert(title: "Reset Settings") {
				Self.resetUserDefaults()
			}
		case (2, 1):
			resetAlert(title: "Reset All") {
				Self.resetAll()
			}
		default: break
		}
		
		tableView.deselectRow(at: indexPath, animated: true)
	}
}

extension SettingsAdvancedViewController {
	
	// MARK: Actions
	
	static func clearWorkCache() {
		let fileManager = FileManager.default
		let tmpDirectory = fileManager.temporaryDirectory
		
		if let files = try? fileManager.contentsOfDirectory(atPath: tmpDirectory.relativePath) {
			for file in files {
				try? fileManager.removeItem(atPath: tmpDirectory.appendingPathComponent(file).relativePath)
			}
		}
	}
	
	static func clearNetworkCache() {
		URLCache.shared.removeAllCachedResponses()
		HTTPCookieStorage.shared.removeCookies(since: Date.distantPast)
		
		if let dataCache = ImagePipeline.shared.configuration.dataCache as? DataCache {
			dataCache.removeAll()
		}
		
		if let imageCache = ImagePipeline.shared.configuration.imageCache as? Nuke.ImageCache {
			imageCache.removeAll()
		}
	}
	
	static func resetSources() {
		Storage.shared.clearContext(request: AltSource.fetchRequest())
	}
	
	static func deleteSignedApps() {
		try? Storage.shared.deleteSourceMetadata(kind: .signed)
		Storage.shared.clearContext(request: Signed.fetchRequest())
		try? FileManager.default.removeFileIfNeeded(at: FileManager.default.signed)
	}
	
	static func deleteImportedApps() {
		try? Storage.shared.deleteSourceMetadata(kind: .imported)
		Storage.shared.clearContext(request: Imported.fetchRequest())
		try? FileManager.default.removeFileIfNeeded(at: FileManager.default.unsigned)
	}
	
	static func resetCertificates(resetAll: Bool = false) {
		if !resetAll { UserDefaults.standard.set(0, forKey: "feather.selectedCert") }
		Storage.shared.clearContext(request: CertificatePair.fetchRequest())
		try? FileManager.default.removeFileIfNeeded(at: FileManager.default.certificates)
	}
	
	static func resetUserDefaults() {
		UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier!)
	}
	
	static func resetAll() {
		clearWorkCache()
		clearNetworkCache()
		resetSources()
		deleteSignedApps()
		deleteImportedApps()
		resetCertificates(resetAll: true)
		resetUserDefaults()
	}
}
