//
//  AppViewController.swift
//  Feather
//
//  Created by samsam on 12/12/26.
//

import UIKit
import CsignKit

internal final class AppViewController: ThemedTableViewController {
	private static let iconSize: CGFloat = 90

	private let app: AppInfoPresentable?
	internal let ipa: csign.AppInfo

	private let iconImageView: BorderedImageView = {
		let v = BorderedImageView()
		v.layer.cornerRadius = AppViewController.iconSize.appIconCornerRadius
		return v
	}()

	private var sliceSections: Range<Int> {
		let firstSlice = app == nil ? 1 : 2
		return firstSlice..<(firstSlice + ipa.slices.count)
	}

	private var embeddedBundleCount: Int { ipa.embeddedBundles.count }
	private var filesSection: Int { sliceSections.upperBound + (embeddedBundleCount > 0 ? 1 : 0) }
	
	// MARK: Setup
	
	internal init(app: AppInfoPresentable, info: csign.AppInfo? = nil) throws {
		self.app = app
		let icon = Storage.shared.savedIcon(for: app)
		
		if let info {
			self.ipa = info
		} else {
			guard let url = Storage.shared.getAppDirectory(for: app) else {
				throw StorageError.appDoesntExist 
			}
			
			self.ipa = try csign.readAppInfo(
				at: url, 
				withIcon: icon == nil,
				withEmbeddedBundles: true
			)
		}
		
		super.init()

		if let icon {
			iconImageView.image = icon
		} else if let image = UIImage(data: Data(ipa.icon)) {
			iconImageView.image = image
		}
	}

	private init(info: csign.AppInfo) {
		self.app = nil
		self.ipa = info
		super.init()
	}

	internal override func viewDidLoad() {
		super.viewDidLoad()

		configureIconHeader()
		self.title = app?.name ?? String(ipa.name)
		self.navigationItem.largeTitleDisplayMode = .never
		self.navigationItem.rightBarButtonItem = UIBarButtonItem.init(
			barButtonSystemItem: .close, 
			target: self, 
			action: #selector(closeSheet)
		)
	}

	private func configureIconHeader() {
		let size = Self.iconSize
		let header = UIView(frame: CGRect(x: 0, y: 0, width: tableView.bounds.width, height: size + 32))
		iconImageView.translatesAutoresizingMaskIntoConstraints = false
		header.addSubview(iconImageView)
		NSLayoutConstraint.activate([
			iconImageView.centerXAnchor.constraint(equalTo: header.centerXAnchor),
			iconImageView.centerYAnchor.constraint(equalTo: header.centerYAnchor),
			iconImageView.widthAnchor.constraint(equalToConstant: size),
			iconImageView.heightAnchor.constraint(equalToConstant: size),
		])
		tableView.tableHeaderView = header
	}
}

extension AppViewController {
	
	// MARK: Overrides
	
	internal override func numberOfSections(in tableView: UITableView) -> Int {
		filesSection + (app == nil ? 0 : 1)
	}
	
	internal override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		switch section {
		case 0: 3
		case sliceSections: 6
		case 1 where app != nil: 1
		case filesSection where app != nil: 1
		case sliceSections.upperBound: embeddedBundleCount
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
			content.secondaryText = String(ipa.name)
			cell.selectionStyle = .default
			cell.accessoryType = .disclosureIndicator
		case (0, 1):
			content.text = "Version"
			content.secondaryText = "\(String(ipa.version)) (\(String(ipa.build)))"
		case (0, 2):
			content.text = "Bundle Identifier"
			content.secondaryText = String(ipa.bundleId)
		case (1, 0) where app != nil:
			content.text = "Date Added"
			content.secondaryText = app?.date?.mediumFormatted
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
					content.text = "Signer Identity"
					let signer = String(slice.signerIdentity)
					content.secondaryText = signer.isEmpty ? "None" : signer
				case 4:
					content.text = "Dylibs"
					content.secondaryText = String(slice.dylibs.count)
				default: break
				}
			}
		case (filesSection, 0) where app != nil:
			cell.selectionStyle = .default
			content.text = "Open in Files"
			content.textProperties.color = .tintColor
			content.image = .init(systemName: "folder")
		case (sliceSections.upperBound, let row):
			let bundle = ipa.embeddedBundles[row]
			content.text = String(bundle.name)
			content.secondaryText = String(bundle.bundlePath)
			cell.selectionStyle = .default
			cell.accessoryType = .disclosureIndicator
		default: break
		}
		
		cell.contentConfiguration = content
		
		return cell
	}
	
	internal override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		switch (indexPath.section, indexPath.row) {
		case (0, 0):
			let controller = PlistValueViewController(title: "Info.plist", value: ipa.info)
			self.navigationController?.pushViewController(controller, animated: true)
		case (sliceSections, 5):
			if let slice = executableSlice(in: indexPath.section) {
				let controller = PlistValueViewController(title: "Entitlements", value: slice.entitlements)
				self.navigationController?.pushViewController(controller, animated: true)
			}
		case (filesSection, 0) where app != nil:
			if let app, let url = Storage.shared.getUuidDirectory(for: app)?.toSharedDocumentsURL() {
				UIApplication.shared.open(url)
			}
		case (sliceSections.upperBound, let row):
			let bundle = ipa.embeddedBundles[row]
			self.navigationController?.pushViewController(AppViewController(info: bundle), animated: true)
		default: break
		}
		
		tableView.deselectRow(at: indexPath, animated: true)
	}
	
	internal override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
		switch section {
		case 0: "Info"
		case sliceSections: executableSlice(in: section).map { String($0.arch) }
		case sliceSections.upperBound where embeddedBundleCount > 0: "Embedded Bundles"
		default: nil
		}
	}

	private func executableSlice(in section: Int) -> csign.MachOInfo? {
		ipa.slices[section - sliceSections.lowerBound]
	}
}

extension AppViewController {
	
	// MARK: Actions
	
	@objc private func closeSheet() {
		self.dismiss(animated: true)
	}
}
