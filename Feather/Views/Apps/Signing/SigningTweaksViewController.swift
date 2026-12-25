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

	internal override func tableView(
		_ tableView: UITableView,
		commit editingStyle: UITableViewCell.EditingStyle,
		forRowAt indexPath: IndexPath
	) {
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
			let destination = workspaceDirectory.appendingPathComponent(
				url.lastPathComponent, 
				isDirectory: isDirectory
			)
			
			do {
				// Frameworks & Appex's need a secure scope, for many users
				// this might even error, but it's fine, this is rarely used
				if isDirectory {
					let allowed = ["framework", "bundle"]
					guard allowed.contains(url.pathExtension.lowercased()) else {
						throw SigningTweaksViewControllerError.invalidDirectoryType(url.pathExtension)
					}
					
					guard url.startAccessingSecurityScopedResource() else {
						throw SigningTweaksViewControllerError.unableToGetSecurityScope
					}
					
					defer {
						url.stopAccessingSecurityScopedResource() 
					}
					
					if FileManager.default.fileExists(atPath: destination.path) {
						try FileManager.default.removeItem(at: destination)
					}
					
					try FileManager.default.copyItem(at: url, to: destination)
				} else {
					if FileManager.default.fileExists(atPath: destination.path) {
						_ = try FileManager.default.replaceItemAt(destination, withItemAt: url)
					} else {
						try FileManager.default.moveItem(at: url, to: destination)
					}
				}
				
				if !tweakPaths.contains(destination) {
					tweakPaths.append(destination)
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

// I didnt know what to name it
fileprivate enum SigningTweaksViewControllerError: Error, LocalizedError {
	case unableToGetSecurityScope
	case invalidDirectoryType(String)
	
	internal var errorDescription: String? {
		switch self {
		case .unableToGetSecurityScope:
			"Unable to obtain the security scope."
		case .invalidDirectoryType(let ext):
			ext.isEmpty
				? "Unsupported folder type. Only .appex and .framework bundles are allowed."
				: "Unsupported directory type '.\(ext)'. Only .appex and .framework bundles are allowed."
		}
	}
}
