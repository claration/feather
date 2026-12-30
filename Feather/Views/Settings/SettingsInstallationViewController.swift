//
//  SettingsInstallationViewController.swift
//  Feather
//
//  Created by samsam on 12/24/26.
//

import UIKit
import UniformTypeIdentifiers
@preconcurrency import IDeviceObjc

internal final class SettingsInstallationViewController: ThemedTableViewController {
	
	private var pairingTask: Task<Void, Never>? {
		didSet {
			if Preferences.installationMethod == 1 {
				tableView.reconfigureRows(at: [IndexPath(row: 0, section: 1)])
			}
		}
	}

	deinit {
		pairingTask?.cancel()
	}

	private var hasPairingFile: Bool {
		FileManager.default.fileExists(
			atPath: FileManager.default.pairingFile().relativePath
		)
	}
	
	// MARK: Setup
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		self.title = "Installation"
	}
}

extension SettingsInstallationViewController {
	
	// MARK: Overrides
	
	internal override func numberOfSections(in tableView: UITableView) -> Int {
		switch Preferences.installationMethod {
		case 0: 2
		case 1: 4
		default: 1
		}
	}

	internal override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		if section == 0 {
			return 1
		}

		switch Preferences.installationMethod {
		case 0:
			switch section {
			case 1: return 2
			default: return 0
			}
		case 1:
			switch section {
			case 1, 2: return 2
			case 3: return 1
			default: return 0
			}
		default: return 0
		}
	}
	
	override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
		if section == 0 {
			"""
			Server (Recommended):
			Uses a locally hosted server and itms-services:// to install applications.
			
			Idevice (Advanced):
			Uses a VPN and a pairing file. Writes to AFC and manually calls installd, while monitoring install progress by using a callback.
			Advantage: It is very reliable, does not need SSL certificates or a externally hosted server. Rather, works similarly to a computer.
			"""
		} else {
			nil
		}
	}

	internal override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(
			withIdentifier: TableCell.reuseIdentifier,
			for: indexPath
		)

		var content = cell.defaultContentConfiguration()
		cell.selectionStyle = .none
		cell.accessoryView = nil

		if indexPath.section == 0 && indexPath.row == 0 {
			content.text = "Installation Type"

			let control = UISegmentedControl(items: ["Server", "Idevice"])
			control.selectedSegmentIndex = Preferences.installationMethod
			control.addTarget(self, action: #selector(setInstallationMethod(_:)), for: .valueChanged)

			cell.accessoryView = control
			control.sizeToFit()
			cell.contentConfiguration = content
			return cell
		}

		switch Preferences.installationMethod {
		case 0:
			switch (indexPath.section, indexPath.row) {
			case (1, 0):
				content.text = "Server Type"
				
				let control = UISegmentedControl(items: ["Fully Local", "Semi Local"])
				control.selectedSegmentIndex = Preferences.serverMethod
				control.addTarget(self, action: #selector(setServerMethod(_:)), for: .valueChanged)

				cell.accessoryView = control
				control.sizeToFit()
			case (1, 1):
				content.text = "Localhost Address"
				
				let toggle = UISwitch()
				toggle.isOn = Preferences.forceLocalhostAddress
				toggle.addTarget(self, action: #selector(setIpFix(_:)), for: .valueChanged)
				cell.accessoryView = toggle
			default: break
			}
		case 1:
			switch (indexPath.section, indexPath.row) {
			case (1, 0):
				cell.selectionStyle = .default
				
				if pairingTask != nil {
					content.text = "Stop Pairing"
					content.textProperties.color = .systemRed
				} else {
					content.text = hasPairingFile ? "Start Pairing Again" : "Start Pairing"
					content.textProperties.color = .tintColor
				}
			case (1, 1):
				cell.selectionStyle = .default
				
				content.text = "Import Pairing File"
				content.textProperties.color = .tintColor
			case (2, 0):
				cell.selectionStyle = .default
				
				content.text = "Pairing File Guide"
				content.textProperties.color = .tintColor
			case (2, 1):
				cell.selectionStyle = .default
				
				content.text = "Connect to LocalDevVPN"
				content.textProperties.color = .tintColor
			case (3, 0):
				cell.selectionStyle = .default
				
				content.text = "Request Notification Permissions"
				content.textProperties.color = .tintColor
			default: break
			}
		default: break
		}

		cell.contentConfiguration = content
		return cell
	}
	
	internal override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		switch Preferences.installationMethod {
		case 1:
			switch (indexPath.section, indexPath.row) {
			case (1, 0):
				togglePairing()
			case (1, 1):
				let vc = UIDocumentPickerViewController(forOpeningContentTypes: [.propertyList], asCopy: true)
				vc.delegate = self
				vc.allowsMultipleSelection = false
				self.present(vc, animated: true)
			case (2, 0):
				UIApplication.shared.open(URL(string: "https://github.com/claration/Impactor#pairing-file")!)
			case (2, 1):
				UIApplication.shared.open(URL(string: "localdevvpn://enable?scheme=feather")!)
			case (3, 0):
				requestNotificationPermissions()
			default: break
			}
		default: break
		}
		
		tableView.deselectRow(at: indexPath, animated: true)
	}
}

extension SettingsInstallationViewController: UIDocumentPickerDelegate {
	internal func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
		guard let url = urls.first else { return }
		
		do {
			let data = try Data(contentsOf: url)
			try data.write(to: FileManager.default.pairingFile(), options: .atomic)
			stopPairing()
		} catch {
			UIAlertController.showAlert(
				title: "Failed to Import Pairing", 
				message: error.localizedDescription, 
				on: self
			)
		}
	}
}

extension SettingsInstallationViewController {

	// MARK: Actions

	private func stopPairing() {
		pairingTask?.cancel()
		pairingTask = nil
	}

	private func togglePairing() {
		if pairingTask != nil {
			stopPairing()
			return
		}

		guard #available(iOS 27, *) else {
			UIAlertController.showAlert(
				title: "Pairing Unavailable",
				message: "Pairing is not supported on iOS 26 or earlier.",
				on: self
			)
			return
		}

		pairingTask = Task { [weak self] in
			do {
				let data = try await initiatePairing()
				try Task.checkCancellation()
				try data.write(to: FileManager.default.pairingFile(), options: .atomic)
			} catch {
				guard let self, !Task.isCancelled else { return }
				UIAlertController.showAlert(title: "Failed to Pair", message: error.localizedDescription, on: self)
			}
			self?.pairingTask = nil
		}
	}

	@objc private func setInstallationMethod(_ sender: UISegmentedControl) {
		Preferences.installationMethod = sender.selectedSegmentIndex
		if sender.selectedSegmentIndex != 1 {
			stopPairing()
		}
		self.tableView.animatedReloadData()
	}
	
	@objc private func setServerMethod(_ sender: UISegmentedControl) {
		Preferences.serverMethod = sender.selectedSegmentIndex
	}
	
	@objc private func setIpFix(_ sender: UISwitch) {
		Preferences.forceLocalhostAddress = sender.isOn
	}
}

extension PairableHostCancelToken: @unchecked @retroactive Sendable {}

@concurrent fileprivate func initiatePairing() async throws -> Data {
	guard let token = PairableHostCancelToken() else {
		throw CocoaError(.featureUnsupported)
	}

	return try await withTaskCancellationHandler {
		try Task.checkCancellation()
		let result = try PairableHost.acceptPairing(
			withName: "Feather",
			model: nil,
			port: 0,
			allowsPinlessPairing: false,
			cancelToken: token
		) { pin in
			let content = UNMutableNotificationContent()
			content.title = "Pairing PIN"
			content.body = "Your pairing PIN is \(pin)"
			content.sound = .default
			
			let request = UNNotificationRequest(
				identifier: UUID().uuidString, 
				content: content, 
				trigger: nil
			)
			
			UNUserNotificationCenter.current().add(request)
		}
		return try result.pairingFile.serializedData()
	} onCancel: {
		token.signal()
	}
}

fileprivate func requestNotificationPermissions() {
	UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
		if granted {
			print("[Feather] Notification permission granted.")
		} else if let error = error {
			print("[Feather] Notification permission error: \(error)")
		}
	}
}
