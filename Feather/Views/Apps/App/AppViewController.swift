//
//  AppViewController.swift
//  Feather
//
//  Created by samsam on 12/12/26.
//

import UIKit
import CsignKit

internal final class AppViewController: ThemedTableViewController {
	internal let app: AppInfoPresentable
	private var ipa: csign.AppInfo?
	private var appInfoTask: Task<Void, Never>?

	private var sliceSections: Range<Int> {
		2..<(2 + (ipa?.slices.count ?? 0))
	}
	
	// MARK: Setup
	
	internal init(app: AppInfoPresentable) {
		self.app = app
		super.init()
	}

	deinit {
		appInfoTask?.cancel()
	}
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		
		self.title = app.name ?? "???"
		self.navigationItem.largeTitleDisplayMode = .never
		self.navigationItem.rightBarButtonItem = UIBarButtonItem.init(
			barButtonSystemItem: .close, 
			target: self, 
			action: #selector(closeSheet)
		)
		
		loadAppInfo()
	}

	private func loadAppInfo() {
		guard let fileURL = Storage.shared.getAppDirectory(for: app) else { return }

		let indicator = UIActivityIndicatorView(style: .medium)
		indicator.startAnimating()
		navigationItem.leftBarButtonItem = UIBarButtonItem(customView: indicator)

		appInfoTask = Task.detached(priority: .userInitiated) { [weak self] in
			guard !Task.isCancelled else { return }

			let info = try? csign.readAppInfo(at: fileURL)
			await self?.finishLoadingAppInfo(info)
		}
	}

	private func finishLoadingAppInfo(_ info: sending csign.AppInfo?) {
		guard !Task.isCancelled else { return }

		appInfoTask = nil
		self.navigationItem.leftBarButtonItem = nil
		ipa = info
		self.tableView.animatedReloadData()
	}
}

extension AppViewController {
	
	// MARK: Overrides
	
	internal override func numberOfSections(in tableView: UITableView) -> Int {
		sliceSections.upperBound + 1
	}
	
	internal override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		switch section {
		case 0: 3
		case 1: 1
		case sliceSections: 6
		case sliceSections.upperBound: 1
		default: 0
		}
	}
	
	internal override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(
			withIdentifier: TableCell.reuseIdentifier,
			for: indexPath
		)
		
		cell.selectionStyle = .none
		cell.accessoryType = .none
		
		var content = cell.defaultContentConfiguration()
		
		switch (indexPath.section, indexPath.row) {
		case (0, 0):
			content.text = "Name"
			content.secondaryText = ipa.map { String($0.name) }
			if ipa != nil {
				cell.selectionStyle = .default
				cell.accessoryType = .disclosureIndicator
			}
		case (0, 1):
			content.text = "Version"
			content.secondaryText = ipa.map { "\(String($0.version)) (\(String($0.build)))" }
		case (0, 2):
			content.text = "Bundle Identifier"
			content.secondaryText = ipa.map { String($0.bundleId) }
		case (1, 0):
			content.text = "Date Added"
			content.secondaryText = app.date?.mediumFormatted
		case (sliceSections, 5):
			content.text = "Entitlements"
			cell.selectionStyle = .default
			cell.accessoryType = .disclosureIndicator
		case (sliceSections, let row):
			if let slice = executableSlice(in: indexPath.section) {
				switch row {
				case 0:
					content.text = "Platform"
					content.secondaryText = String(slice.platform)
				case 1:
					content.text = "Minimum iOS Version Required"
					content.secondaryText = String(slice.minOS)
				case 2:
					content.text = "SDK Version Built with"
					content.secondaryText = String(slice.sdk)
				case 3:
					content.text = "Signed"
					content.secondaryText = slice.signedCode ? "Yes" : "No"
				case 4:
					content.text = "Dylibs"
					content.secondaryText = String(slice.dylibs.count)
				default: break
				}
			}
		case (sliceSections.upperBound, 0):
			cell.selectionStyle = .default
			content.text = "Open in Files"
			content.textProperties.color = .tintColor
			content.image = .init(systemName: "folder")
		default: break
		}
		
		cell.contentConfiguration = content
		
		return cell
	}
	
	internal override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		switch (indexPath.section, indexPath.row) {
		case (0, 0):
			if let ipa {
				let controller = PlistValueViewController(title: "Info.plist", value: ipa.info)
				self.navigationController?.pushViewController(controller, animated: true)
			}
		case (sliceSections, 5):
			if let ipa {
				let controller = PlistValueViewController(title: "Entitlements", value: ipa.entitlements)
				self.navigationController?.pushViewController(controller, animated: true)
			}
		case (sliceSections.upperBound, 0):
			UIApplication.shared.open(Storage.shared.getUuidDirectory(for: app)!.toSharedDocumentsURL()!)
		default: break
		}
		
		tableView.deselectRow(at: indexPath, animated: true)
	}
	
	internal override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
		switch section {
		case 0: "Info"
		case sliceSections: executableSlice(in: section).map { String($0.arch) }
		default: nil
		}
	}

	private func executableSlice(in section: Int) -> csign.MachOInfo? {
		ipa?.slices[section - sliceSections.lowerBound]
	}
}

extension AppViewController {
	
	// MARK: Actions
	
	@objc private func closeSheet() {
		self.dismiss(animated: true)
	}
}
