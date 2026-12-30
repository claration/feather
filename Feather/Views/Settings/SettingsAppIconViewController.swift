//
//  SettingsAppIconViewController.swift
//  Feather
//
//  Created by samsam on 11/23/26.
//

import UIKit

internal final class SettingsAppIconViewController: ThemedTableViewController {
	fileprivate struct AltIcon {
		internal var key: String?
		internal var title: String
		internal var imageName: String
	}

	private let sectionTitles = ["Main", "Wingio"]
	private let iconSections: [[AltIcon]] = [
		[
			AltIcon(key: nil, title: "Default", imageName: "AppIcon60x60"),
			AltIcon(key: "V2Mac", title: "V2 Mac", imageName: "V2Mac"),
			AltIcon(key: "V1", title: "V1", imageName: "V1"),
			AltIcon(key: "V1Mac", title: "V1 Mac", imageName: "V1Mac"),
			AltIcon(key: "V0", title: "V0", imageName: "V0"),
			AltIcon(key: "Donor", title: "Donor", imageName: "Donor")
		],
		[
			AltIcon(key: "Wing", title: "Wing", imageName: "Wing")
		]
	]
	
	// MARK: Setup

	internal override func viewDidLoad() {
		super.viewDidLoad()
		self.title = "App Icon"
	}

	private func icon(for indexPath: IndexPath) -> AltIcon {
		iconSections[indexPath.section][indexPath.row]
	}
}

extension SettingsAppIconViewController {
	
	// MARK: Overrides
	
	internal override func numberOfSections(in tableView: UITableView) -> Int {
		iconSections.count
	}

	internal override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		iconSections[section].count
	}
	
	internal override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
		sectionTitles[section]
	}

	internal override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		guard let cell = tableView.dequeueReusableCell(
			withIdentifier: IconCell.reuseIdentifier,
			for: indexPath
		) as? IconCell else {
			return UITableViewCell()
		}

		let altIcon = icon(for: indexPath)
		let currentIconKey = UIApplication.shared.alternateIconName
		let isSelected = (altIcon.key == currentIconKey)

		cell.configure(
			image: UIImage(named: altIcon.imageName),
			title: altIcon.title
		)
		
		cell.accessoryType = isSelected ? .checkmark : .none
		return cell
	}

	internal override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: true)
		
		let key = icon(for: indexPath).key
		
		guard
			UIApplication.shared.supportsAlternateIcons,
			UIApplication.shared.alternateIconName != key 
		else {
			return
		}
		
		UIApplication.shared.setAlternateIconName(key) { [weak self] error in
			guard let self else { return }
			
			DispatchQueue.main.async {
				if let error = error {
					UIAlertController.showAlert(
						title: "Failed to change app icon", 
						message: error.localizedDescription, 
						on: self
					)
					
					return
				}
				UISelectionFeedbackGenerator().selectionChanged()
				self.tableView.animatedReloadData()
			}
		}
	}
}
