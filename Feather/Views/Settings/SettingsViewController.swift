//
//  SettingsViewController.swift
//  Feather
//
//  Created by samsam on 11/23/26.
//

import UIKit
import Nuke

internal final class SettingsViewController: ThemedTableViewController {
	
	// MARK: Setup
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		self.title = "Settings"
	}
}

extension SettingsViewController {
	
	// MARK: Overrides
	
	internal override func numberOfSections(in tableView: UITableView) -> Int {
		3
	}
	
	internal override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		switch section {
		case 0: 3
		case 1: 3
		case 2: 1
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
		
		switch (indexPath.section, indexPath.row) {
		case (0, 0):
			content.image = SectionIcon(symbolName: "textformat", color: .tintColor).image()
			content.text = "Appearance"
		case (0, 1):
			content.image = SectionIcon(symbolName: "app.gift.fill", color: .systemBlue).image()
			content.text = "App Icon"
		case (0, 2):
			content.image = SectionIcon(symbolName: "gearshape.2.fill", color: .systemGray).image()
			content.text = "Advanced"
		case (1, 0):
			content.image = SectionIcon(symbolName: "checkmark.seal", color: .systemGreen).image()
			content.text = "Certificates"
		case (1, 1):
			content.image = SectionIcon(symbolName: "pencil.line", color: .systemBlue).image()
			content.text = "Signing"
		case (1, 2):
			content.image = SectionIcon(symbolName: "arrow.down.app", color: .systemIndigo).image()
			content.text = "Installation"
		case (2, 0):
			content.image = SectionIcon(symbolName: "questionmark.app", color: .systemGray).image()
			content.text = "About"
		default: break
		}
		
		cell.contentConfiguration = content
		return cell
	}
	
	internal override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		switch (indexPath.section, indexPath.row) {
		case (0, 0):
			self.navigationController?.pushViewController(SettingsAppearanceViewController(), animated: true)
		case (0, 1):
			self.navigationController?.pushViewController(SettingsAppIconViewController(), animated: true)
		case (0, 2):
			self.navigationController?.pushViewController(SettingsAdvancedViewController(), animated: true)
		case (1, 0):
			self.navigationController?.pushViewController(SettingsCertificatesViewController(), animated: true)
		case (1, 1):
			self.navigationController?.pushViewController(SigningOptionsViewController(), animated: true)
		case (1, 2):
			self.navigationController?.pushViewController(SettingsInstallationViewController(), animated: true)
		case (2, 0):
			self.navigationController?.pushViewController(SettingsAboutViewController(), animated: true)
		default: break
		}
		
		tableView.deselectRow(at: indexPath, animated: true)
	}
}
