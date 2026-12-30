//
//  SigningTweaksViewController.swift
//  Feather
//
//  Created by samsam on 12/24/26.
//

import UIKit
import UniformTypeIdentifiers

internal final class SigningTweaksViewController: ThemedTableViewController {
	private var tweakPaths: [URL]
	private let workspaceDirectory: URL
	private let onChange: ([URL]) -> Void

	// MARK: Views

	private lazy var addBarButtonItem: UIBarButtonItem = {
		UIBarButtonItem(image: UIImage(systemName: "plus"), menu: UIMenu(children: [
			UIAction(
				title: "Import from Files", 
				image: UIImage(systemName: "doc.badge.plus")
			) { [weak self] _ in
				guard let self else { return }
				let vc = UIDocumentPickerViewController(forOpeningContentTypes: [.deb, .dylib], asCopy: true)
				vc.delegate = self
				vc.allowsMultipleSelection = true
				self.present(vc, animated: true)
			},
			UIAction(
				title: "Import Bundle from Files", 
				image: UIImage(systemName: "folder.badge.plus")
			) { [weak self] _ in
				guard let self else { return }
				// Crashes if asCopy is true
				let vc = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
				vc.delegate = self
				vc.allowsMultipleSelection = true
				self.present(vc, animated: true)
			}
		]))
	}()

	// MARK: Setup

	internal init(
		tweakPaths: [URL],
		using workspaceDirectory: URL,
		onChange: @escaping ([URL]) -> Void
	) {
		self.tweakPaths = tweakPaths
		self.onChange = onChange
		self.workspaceDirectory = workspaceDirectory
		super.init()
	}

	internal override func viewDidLoad() {
		super.viewDidLoad()
		self.title = "Tweaks"
		self.navigationItem.rightBarButtonItem = addBarButtonItem
	}
}

extension SigningTweaksViewController {

	// MARK: Overrides

	internal override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		tweakPaths.count
	}

	internal override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(
			withIdentifier: TableCell.reuseIdentifier,
			for: indexPath
		)

		let url = tweakPaths[indexPath.row]
		
		var content = cell.defaultContentConfiguration()
		
		content.text = url.lastPathComponent
		content.image = UIImage(systemName: url.hasDirectoryPath ? "folder.fill" : "doc")
		cell.selectionStyle = .none
		cell.contentConfiguration = content
		
		return cell
	}

	internal override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
		guard editingStyle == .delete else { return }
		tweakPaths.remove(at: indexPath.row)
		onChange(tweakPaths)
		tableView.deleteRows(at: [indexPath], with: .automatic)
	}
	
	@available(iOS 17.0, *)
	internal override func updateContentUnavailableConfiguration(using state: UIContentUnavailableConfigurationState) {
		super.updateContentUnavailableConfiguration(using: state)
		
		guard !tweakPaths.isEmpty else {
			self.contentUnavailableConfiguration = nil
			return
		}
		
		var config = UIContentUnavailableConfiguration.empty()
		config.image = UIImage(systemName: "shippingbox")
		config.text = "No Tweaks Added"
		config.secondaryText = "Press the \"+\" button to import a tweak you want to inject."
		self.contentUnavailableConfiguration = config
	}
}

extension SigningTweaksViewController: UIDocumentPickerDelegate {

	// MARK: UIDocumentPickerDelegate

	internal func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
		for url in urls {
			let isDirectory = url.hasDirectoryPath
			let destPath = workspaceDirectory.appendingPathComponent(
				url.lastPathComponent, 
				isDirectory: isDirectory
			)
			
			do {
				// Frameworks & Appex's need a secure scope, for many users
				// this might even error, but it's fine, this is rarely used
				if isDirectory {
					let allowed = ["framework", "bundle"]
					guard allowed.contains(url.pathExtension.lowercased()) else {
						throw CocoaError(
							.fileNoSuchFile,
							userInfo: [
								NSLocalizedDescriptionKey: "Invalid file type: \(url.pathExtension)"
							]
						)
					}
					
					guard url.startAccessingSecurityScopedResource() else {
						throw CocoaError(.fileWriteVolumeReadOnly)
					}
					
					defer {
						url.stopAccessingSecurityScopedResource() 
					}
					
					if FileManager.default.fileExists(atPath: destPath.path) {
						try FileManager.default.removeItem(at: destPath)
					}
					
					try FileManager.default.copyItem(at: url, to: destPath)
				} else {
					if FileManager.default.fileExists(atPath: destPath.path) {
						_ = try FileManager.default.replaceItemAt(destPath, withItemAt: url)
					} else {
						try FileManager.default.moveItem(at: url, to: destPath)
					}
				}
				
				if !tweakPaths.contains(destPath) {
					tweakPaths.append(destPath)
				}
			} catch {
				UIAlertController.showAlert(
					title: "Failed to Import Tweak", 
					message: error.localizedDescription, 
					on: self
				)
				
				break
			}
		}
		
		onChange(tweakPaths)
		
		if #available(iOS 17.0, *) {
			self.setNeedsUpdateContentUnavailableConfiguration()
		}
		
		self.tableView.animatedReloadData()
	}
}
