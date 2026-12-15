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
	internal var ipa: csign.AppInfo
	
	// MARK: Setup
	
	internal init(app: AppInfoPresentable) {
		self.app = app
		
		if let fileURL = Storage.shared.getAppDirectory(for: app) {
			var ipa = csign.Package.open(std.string(fileURL.relativePath))
			if !ipa.ok() { self.ipa = csign.AppInfo.init() }
			let ipaInfo = csign.readAppInfo(&ipa.value)
			if !ipaInfo.ok() { self.ipa = csign.AppInfo.init() }
			self.ipa = ipaInfo.value
		} else {
			self.ipa = csign.AppInfo.init()
		}
		
		super.init()
	}
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		
		self.title = app.name ?? "???"
		self.navigationItem.rightBarButtonItem = UIBarButtonItem.init(
			barButtonSystemItem: .close, 
			target: self, 
			action: #selector(closeSheet)
		)
	}
}

extension AppViewController {
	
	// MARK: Overrides
	
	internal override func numberOfSections(in tableView: UITableView) -> Int {
		2
	}
	
	internal override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		switch section {
		case 0: 6
		case 1: 1
		default: 0
		}
	}
	
	internal override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(
			withIdentifier: "Cell",
			for: indexPath
		)
		
		cell.selectionStyle = .none
		
		var content = cell.defaultContentConfiguration()
		
		switch (indexPath.section, indexPath.row) {
		case (0, 0):
			content.text = "Name"
			content.secondaryText = String(ipa.name)
		case (0, 1):
			content.text = "Executable"
			content.secondaryText = String(ipa.executable)
		case (0, 2):
			content.text = "Version"
			content.secondaryText = String(ipa.version)
		case (0, 3):
			content.text = "Build"
			content.secondaryText = String(ipa.build)
		case (0, 4):
			content.text = "Identifier"
			content.secondaryText = String(ipa.bundleId)
		case (0, 5):
			content.text = "Minimum Supported"
			content.secondaryText = String(ipa.minOS)
		case (1, 0):
			content.text = "Date Added"
			content.secondaryText = app.date?.mediumFormatted
		default: break
		}
		
		cell.contentConfiguration = content
		
		return cell
	}
	
	internal override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		switch (indexPath.section, indexPath.row) {
		case (0, 0):
			self.navigationController?.pushViewController(UIViewController(), animated: true)
		default: break
		}
		
		tableView.deselectRow(at: indexPath, animated: true)
	}
}

extension AppViewController {
	
	// MARK: Actions
	
	@objc private func closeSheet() {
		self.dismiss(animated: true, completion: nil)
	}
}
