//
//  SigningOptionsViewController.swift
//  Feather
//
//  Created by samsam on 12/22/26.
//

import UIKit

internal final class SigningOptionsViewController: ThemedTableViewController {
	
//	var isFileSharingEnabled: Bool = false
	
	// MARK: Setup
	
//	internal init(
//		isFileSharingEnabled: Bool
//	) {
//		self.isFileSharingEnabled = isFileSharingEnabled
//		super.init()
//	}
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		self.title = "Signing"
	}
}

extension SigningOptionsViewController {
	
	internal override func numberOfSections(in tableView: UITableView) -> Int {
		1
	}
	
	internal override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		switch section {
		case 0: 1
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
		cell.accessoryView = nil

		switch (indexPath.section, indexPath.row) {
		case (0, 0):
			content.image = SectionIcon(symbolName: "folder.fill", color: .systemBlue).image()
			content.text = "File Sharing"

			let toggle = UISwitch()
//			toggle.isOn = isFileSharingEnabled
			toggle.addTarget(self, action: #selector(fileSharingToggled(_:)), for: .valueChanged)
			cell.accessoryView = toggle
		default:
			break
		}

		cell.contentConfiguration = content

		return cell
	}

	@objc private func fileSharingToggled(_ sender: UISwitch) {
//		isFileSharingEnabled = sender.isOn
	}
}
