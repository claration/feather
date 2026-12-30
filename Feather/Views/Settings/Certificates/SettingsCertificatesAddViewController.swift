//
//  SettingsCertificatesAddViewController.swift
//  Feather
//
//  Created by samsam on 12/24/26.
//

import UIKit
import UniformTypeIdentifiers

internal final class SettingsCertificatesAddViewController: ThemedTableViewController {
	
	private var certNick: String? = nil
	private var provPath: URL? = nil
	private var certPath: URL? = nil
	private var certPass: String? = nil
	
	private let workspaceDirectory: URL
	
	// MARK: Views
	
	private lazy var saveBarButtonItem = UIBarButtonItem.init(
		barButtonSystemItem: .save, 
		target: self, 
		action: #selector(importPair)
	)
	
	private lazy var loadingBarButtonItem: UIBarButtonItem = {
		let v = UIActivityIndicatorView(style: .medium)
		v.startAnimating()
		return UIBarButtonItem(customView: v)
	}()
	
	private lazy var passwordTextField: UITextField = {
		let f = UITextField(frame: CGRect(x: 0, y: 0, width: 180, height: 32))
		f.placeholder = "Optional"
		f.textAlignment = .right
		f.isSecureTextEntry = true
		f.autocapitalizationType = .none
		f.autocorrectionType = .no
		f.returnKeyType = .done
		f.delegate = self
		f.addTarget(self, action: #selector(passwordChanged(_:)), for: .editingChanged)
		return f
	}()
	
	private lazy var nicknameTextField: UITextField = {
		let f = UITextField(frame: CGRect(x: 0, y: 0, width: 180, height: 32))
		f.placeholder = "Optional"
		f.textAlignment = .right
		f.autocapitalizationType = .words
		f.autocorrectionType = .no
		f.returnKeyType = .done
		f.delegate = self
		f.addTarget(self, action: #selector(nicknameChanged(_:)), for: .editingChanged)
		return f
	}()
	
	// MARK: Setup
	
	override init() {
		self.workspaceDirectory = FileManager.default
			.temporaryDirectory
			.appendingPathComponent("certs-\(UUID().uuidString)")
		
		try? FileManager.default.createDirectory(
			at: self.workspaceDirectory, 
			withIntermediateDirectories: true
		)
		
		super.init()
	}
	
	deinit {
		try? FileManager.default.removeItem(at: self.workspaceDirectory)
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		self.title = "Add Certificate"
		
		self.navigationItem.largeTitleDisplayMode = .never
		self.navigationItem.leftBarButtonItem = UIBarButtonItem.init(
			barButtonSystemItem: .close, 
			target: self, 
			action: #selector(closeSheet)
		)
		
		self.navigationItem.rightBarButtonItem = saveBarButtonItem
	}
}

extension SettingsCertificatesAddViewController {
	
	// MARK: Actions
	
	@objc private func closeSheet() {
		self.dismiss(animated: true)
	}
	
	@objc private func passwordChanged(_ sender: UITextField) {
		certPass = sender.text?.isEmpty == true ? nil : sender.text
	}
	
	@objc private func nicknameChanged(_ sender: UITextField) {
		certNick = sender.text?.isEmpty == true ? nil : sender.text
	}
	
	@objc private func importPair() {
		self.navigationItem.rightBarButtonItem = loadingBarButtonItem
		self.tableView.isUserInteractionEnabled = false
		
		Task {
			do {
				guard 
					let provPath, 
					let certPath 
				else {
					throw CocoaError(
						.fileReadNoSuchFile, 
						userInfo: [
							NSLocalizedDescriptionKey: "Missing provisioning or certificate file."
						]
					)
				}
				
				try Storage.shared.addCertificate(
					name: certNick, 
					provURL: provPath,
					certURL: certPath,
					password: certPass
				)
				
				closeSheet()
			} catch {
				self.tableView.isUserInteractionEnabled = true
				
				UIAlertController.showAlert(
					title: "Failed to import certificate", 
					message: error.localizedDescription, 
					on: self
				)
			}
			
			self.navigationItem.rightBarButtonItem = saveBarButtonItem
		}
	}
	
	private func presentPicker(forOpeningContentTypes contentTypes: [UTType]) {
		let vc = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: true)
		vc.delegate = self
		vc.allowsMultipleSelection = false
		self.present(vc, animated: true)
	}
}

extension SettingsCertificatesAddViewController {
	
	// MARK: Overrides
	
	internal override func numberOfSections(in tableView: UITableView) -> Int {
		3
	}
	
	internal override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		section == 1 ? 2 : 1
	}
	
	override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
		switch section {
		case 1: ".mobileprovision and .p12 files."
		case 2: "Password for the certificate file."
		default: nil
		}
	}
	
	internal override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(
			withIdentifier: TableCell.reuseIdentifier,
			for: indexPath
		)
		
		var content = cell.defaultContentConfiguration()
		cell.selectionStyle = .none
		
		switch indexPath.section {
		case 0:
			content.text = "Nickname"
			nicknameTextField.text = certNick
			cell.accessoryView = nicknameTextField
		case 1:
			let provisioning = indexPath.row == 0
			let imported = (provisioning ? provPath : certPath) != nil
			cell.accessoryView = nil
			cell.selectionStyle = imported ? .none : .default
			content.text = provisioning ? "Import Provisioning File" : "Import Certificate File"
			content.textProperties.color = imported ? .secondaryLabel : .tintColor
		case 2:
			content.text = "Password"
			passwordTextField.text = certPass
			cell.accessoryView = passwordTextField
		default: break
		}
		
		cell.contentConfiguration = content
		return cell
	}
	
	internal override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		switch indexPath.section {
		case 1:
			switch indexPath.row {
			case 0:
				if provPath == nil {
					presentPicker(forOpeningContentTypes: [.mobileProvision])
				}
			case 1:
				if certPath == nil {
					presentPicker(forOpeningContentTypes: [.p12])
				}
			default: break
			}
		default: break
		}
		
		tableView.deselectRow(at: indexPath, animated: true)
	}
}

extension SettingsCertificatesAddViewController: UIDocumentPickerDelegate {
	
	// MARK: UIDocumentPickerDelegate
	
	internal func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
		guard let url = urls.first else { return }
		
		do {
			let destPath = workspaceDirectory.appendingPathComponent(url.lastPathComponent)
			
			if FileManager.default.fileExists(atPath: destPath.path) {
				_ = try FileManager.default.replaceItemAt(destPath, withItemAt: url)
			} else {
				try FileManager.default.moveItem(
					at: url, 
					to: destPath
				)
			}
			
			let row: Int
			switch url.pathExtension.lowercased() {
			case "mobileprovision":
				provPath = destPath
				row = 0
			case "p12":
				certPath = destPath
				row = 1
			default:
				return
			}

			self.tableView.reconfigureRows(at: [IndexPath(row: row, section: 1)])
		} catch {
			UIAlertController.showAlert(
				title: "Failed to Import Certificate", 
				message: error.localizedDescription, 
				on: self
			)
		}
	}
}

extension SettingsCertificatesAddViewController: UITextFieldDelegate {
	internal func textFieldShouldReturn(_ textField: UITextField) -> Bool {
		textField.resignFirstResponder()
		return true
	}
}
