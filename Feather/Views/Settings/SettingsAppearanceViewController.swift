//
//  SettingsAppearanceViewController.swift
//  Feather
//
//  Created by samsam on 12/18/26.
//

import UIKit

internal final class SettingsAppearanceViewController: ThemedTableViewController {
	
	// MARK: Setup
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		self.title = "Appearance"
	}
}

extension SettingsAppearanceViewController {
	
	// MARK: Overrides
	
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
		
		cell.selectionStyle = .none
		
		var content = cell.defaultContentConfiguration()
		
		switch (indexPath.section, indexPath.row) {
		case (0, 0):
			content.text = "Appearance"
			
			let control = UISegmentedControl(items: UIUserInterfaceStyle.allCases.map(\.label))
			control.selectedSegmentIndex = UIUserInterfaceStyle.allCases.firstIndex(
				of: UIUserInterfaceStyle(rawValue: Preferences.userInterfaceStyle)!
			)!
			control.addTarget(self, action: #selector(appearanceChanged(_:)), for: .valueChanged)
			
			cell.accessoryView = control
			control.sizeToFit()
		default: break
		}
		
		cell.contentConfiguration = content
		
		return cell
	}
	
}

extension SettingsAppearanceViewController {
	
	// MARK: Actions
	
	@objc private func appearanceChanged(_ sender: UISegmentedControl) {
		let style = UIUserInterfaceStyle.allCases[sender.selectedSegmentIndex]
		Preferences.userInterfaceStyle = style.rawValue
		
		self.view.window?.windowScene?.windows.forEach { 
			$0.overrideUserInterfaceStyle = style 
		}
	}
}
