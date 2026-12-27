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
		5
	}
	
	internal override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		switch section {
		case 0: 1
		case 1: 2
		case 2: 4
		case 3: 2
		#if DEBUG
		case 4: 1
		#endif
		default: 0
		}
	}
	
	internal override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(
			withIdentifier: TableCell.reuseIdentifier,
			for: indexPath
		)
		
		var content = cell.defaultContentConfiguration()
		cell.selectionStyle = .none
		cell.accessoryType = .none
		cell.accessoryView = nil
		content.textProperties.color = .label
		
		switch (indexPath.section, indexPath.row) {
		case (0, 0):
			#if DEBUG
			content.text = "[DEBUG] Show All Bundles"
			#else
			content.text = "Dark Blockchain"
			#endif
			let toggle = UISwitch()
			toggle.isOn = Preferences.__showBundles
			toggle.addTarget(self, action: #selector(showBundlesChanged(_:)), for: .valueChanged)
			cell.accessoryView = toggle
		case (1, 0):
			cell.selectionStyle = .default
			cell.accessoryType = .disclosureIndicator
			content.textProperties.color = .tintColor
			content.text = "Reset Work Cache"
		case (1, 1):
			cell.selectionStyle = .default
			cell.accessoryType = .disclosureIndicator
			content.textProperties.color = .tintColor
			content.text = "Reset Network Cache"
		case (2, 0):
			cell.selectionStyle = .default
			cell.accessoryType = .disclosureIndicator
			content.textProperties.color = .tintColor
			content.text = "Reset Sources"
		case (2, 1):
			cell.selectionStyle = .default
			cell.accessoryType = .disclosureIndicator
			content.textProperties.color = .tintColor
			content.text = "Reset Signed Apps"
		case (2, 2):
			cell.selectionStyle = .default
			cell.accessoryType = .disclosureIndicator
			content.textProperties.color = .tintColor
			content.text = "Reset Imported Apps"
		case (2, 3):
			cell.selectionStyle = .default
			cell.accessoryType = .disclosureIndicator
			content.textProperties.color = .tintColor
			content.text = "Reset Certificates"
		case (3, 0):
			cell.selectionStyle = .default
			cell.accessoryType = .disclosureIndicator
			content.textProperties.color = .systemRed
			content.text = "Reset Settings"
		case (3, 1):
			cell.selectionStyle = .default
			cell.accessoryType = .disclosureIndicator
			content.textProperties.color = .systemRed
			content.text = "Reset All"
		case (4, 0):
			cell.selectionStyle = .default
			cell.accessoryType = .disclosureIndicator
			content.textProperties.color = .tintColor
			content.text = "Reset Onboarding"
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
		case (1, 0):
			Self.clearWorkCache()
		case (1, 1):
			resetAlert(
				title: "Reset Network Cache",
				message: _cacheSize()
			) {
				Self.clearNetworkCache()
			}
		case (2, 0):
			resetAlert(
				title: "Reset Sources",
				message: Storage.shared.countContent(for: AltSource.self)
			) {
				Self.resetSources()
			}
		case (2, 1):
			resetAlert(
				title: "Reset Signed Apps",
				message: Storage.shared.countContent(for: Signed.self)
			) {
				Self.deleteSignedApps()
			}
		case (2, 2):
			resetAlert(
				title: "Reset Imported Apps",
				message: Storage.shared.countContent(for: Imported.self)
			) {
				Self.deleteImportedApps()
			}
		case (2, 3):
			resetAlert(
				title: "Reset Certificates",
				message: Storage.shared.countContent(for: CertificatePair.self)
			) {
				Self.resetCertificates()
			}
		case (3, 0):
			resetAlert(title: "Reset Settings") {
				Self.resetUserDefaults()
			}
		case (3, 1):
			resetAlert(title: "Reset All") {
				Self.resetAll()
			}
		case (4, 0):
			Preferences.showOnboarding = true
		default: break
		}
		
		tableView.deselectRow(at: indexPath, animated: true)
	}
}

extension SettingsAdvancedViewController {
	
	// MARK: Actions
	
	@objc private func showBundlesChanged(_ sender: UISwitch) {
		Preferences.__showBundles = sender.isOn
	}
	
	// ?
	
	internal static func clearWorkCache() {
		let fileManager = FileManager.default
		let tmpDirectory = fileManager.temporaryDirectory
		
		if let files = try? fileManager.contentsOfDirectory(atPath: tmpDirectory.relativePath) {
			for file in files {
				try? fileManager.removeItem(atPath: tmpDirectory.appendingPathComponent(file).relativePath)
			}
		}
	}
	
	internal static func clearNetworkCache() {
		URLCache.shared.removeAllCachedResponses()
		HTTPCookieStorage.shared.removeCookies(since: Date.distantPast)
		
		if let dataCache = ImagePipeline.shared.configuration.dataCache as? DataCache {
			dataCache.removeAll()
		}
		
		if let imageCache = ImagePipeline.shared.configuration.imageCache as? Nuke.ImageCache {
			imageCache.removeAll()
		}
	}
	
	internal static func resetSources() {
		Storage.shared.clearContext(request: AltSource.fetchRequest())
	}
	
	internal static func deleteSignedApps() {
		Storage.shared.clearContext(request: Signed.fetchRequest())
		try? FileManager.default.removeFileIfNeeded(at: FileManager.default.signed)
	}
	
	internal static func deleteImportedApps() {
		Storage.shared.clearContext(request: Imported.fetchRequest())
		try? FileManager.default.removeFileIfNeeded(at: FileManager.default.unsigned)
	}
	
	internal static func resetCertificates(resetAll: Bool = false) {
		if !resetAll { UserDefaults.standard.set(0, forKey: "feather.selectedCert") }
		Storage.shared.clearContext(request: CertificatePair.fetchRequest())
		try? FileManager.default.removeFileIfNeeded(at: FileManager.default.certificates)
	}
	
	internal static func resetUserDefaults() {
		UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier!)
	}
	
	internal static func resetAll() {
		clearWorkCache()
		clearNetworkCache()
		resetSources()
		deleteSignedApps()
		deleteImportedApps()
		resetCertificates(resetAll: true)
		resetUserDefaults()
	}
}
