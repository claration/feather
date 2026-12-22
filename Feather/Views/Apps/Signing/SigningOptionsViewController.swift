//
//  SigningOptionsViewController.swift
//  Feather
//
//  Created by samsam on 12/22/26.
//

import UIKit
import CsignKit

extension csign.SignOptions {
	
	@MainActor internal static var defaults: csign.SignOptions {
		var options = csign.SignOptions()
		options.removeWatch = Preferences.removeWatch
		options.removeExtensions = Preferences.removeExtensions
		options.embedProfiles = Preferences.embedProfiles
		options.mergeEntitlements = Preferences.mergeEntitlements
		options.injectExtensions = Preferences.injectExtensions
		options.fixSlices = Preferences.fixSlices
		return options
	}
}

internal final class SigningOptionsViewController: ThemedTableViewController {
	internal enum Mode {
		case global
		case session(csign.SignOptions, (csign.SignOptions) -> Void)
	}

	private static let rows: [(
		title: String,
		symbol: String,
		color: UIColor,
		path: WritableKeyPath<csign.SignOptions, Bool>,
		save: @MainActor (Bool) -> Void
	)] = [
		("Remove Watch App", "applewatch", .systemPink, \.removeWatch, { Preferences.removeWatch = $0 }),
		("Remove App Extensions", "puzzlepiece.extension.fill", .systemOrange, \.removeExtensions, { Preferences.removeExtensions = $0 }),
		("Embed Provisioning Profiles", "doc.badge.gearshape.fill", .systemGreen, \.embedProfiles, { Preferences.embedProfiles = $0 }),
		("Merge Entitlements", "checkmark.shield.fill", .systemIndigo, \.mergeEntitlements, { Preferences.mergeEntitlements = $0 }),
		("Inject into Extensions", "puzzlepiece.fill", .systemPurple, \.injectExtensions, { Preferences.injectExtensions = $0 }),
		("Fix arm64e Slices", "cpu.fill", .systemGray, \.fixSlices, { Preferences.fixSlices = $0 })
	]

	private var options: csign.SignOptions
	private let onChange: ((csign.SignOptions) -> Void)?

	internal init(mode: Mode = .global) {
		switch mode {
		case .global:
			self.options = .defaults
			self.onChange = nil
		case .session(let options, let onChange):
			self.options = options
			self.onChange = onChange
		}
		super.init()
	}

	internal override func viewDidLoad() {
		super.viewDidLoad()
		self.title = onChange == nil ? "Signing" : "Properties"
	}
}

extension SigningOptionsViewController {
	internal override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		Self.rows.count
	}

	internal override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(
			withIdentifier: TableCell.reuseIdentifier,
			for: indexPath
		)

		let row = Self.rows[indexPath.row]
		var content = cell.defaultContentConfiguration()
		content.image = SectionIcon(symbolName: row.symbol, color: row.color).image()
		content.text = row.title

		let toggle = UISwitch()
		toggle.isOn = options[keyPath: row.path]
		toggle.accessibilityLabel = row.title
		toggle.addAction(UIAction { [weak self, weak toggle] _ in
			guard let self, let toggle else { return }
			self.options[keyPath: row.path] = toggle.isOn

			if let onChange = self.onChange {
				onChange(self.options)
			} else {
				row.save(toggle.isOn)
			}
		}, for: .valueChanged)

		cell.selectionStyle = .none
		cell.accessoryView = toggle
		cell.contentConfiguration = content
		return cell
	}
}
