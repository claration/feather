//
//  SigningOptionsViewController.swift
//  Feather
//
//  Created by samsam on 12/22/26.
//

import UIKit
import CsignKit

internal final class SigningOptionsViewController: ThemedTableViewController {
	internal enum Mode {
		case global
		case session(csign.SignOptions, (csign.SignOptions) -> Void)
	}

	private struct _OptionRow {
		internal let title: String
		internal let footer: String
		internal let symbol: String
		internal let color: UIColor
		internal let path: WritableKeyPath<csign.SignOptions, Bool>
		internal let save: @MainActor (Bool) -> Void
	}

	private static let rows: [_OptionRow] = [
		_OptionRow(
			title: "Remove Watch App",
			footer: "Strip bundled Apple Watch apps before signing.",
			symbol: "applewatch",
			color: .systemPink,
			path: \.removeWatch,
			save: { Preferences.removeWatch = $0 }
		),
		_OptionRow(
			title: "Remove App Extensions",
			footer: "Remove app extensions such as widgets and share sheets from the bundle.",
			symbol: "puzzlepiece.extension.fill",
			color: .systemOrange,
			path: \.removeExtensions,
			save: { Preferences.removeExtensions = $0 }
		),
		_OptionRow(
			title: "Embed Provisioning Profiles",
			footer: "Copy matching mobile provisioning profiles into the app and its components.",
			symbol: "doc.badge.gearshape.fill",
			color: .systemGreen,
			path: \.embedProfiles,
			save: { Preferences.embedProfiles = $0 }
		),
		_OptionRow(
			title: "Merge Entitlements",
			footer: "Combine existing binary entitlements with the signing entitlements.",
			symbol: "checkmark.shield.fill",
			color: .systemIndigo,
			path: \.mergeEntitlements,
			save: { Preferences.mergeEntitlements = $0 }
		),
		_OptionRow(
			title: "Inject into Extensions",
			footer: "Inject loaded dylibs or tweaks into app extensions as well as the main app.",
			symbol: "puzzlepiece.fill",
			color: .systemPurple,
			path: \.injectExtensions,
			save: { Preferences.injectExtensions = $0 }
		),
		_OptionRow(
			title: "Fix arm64e Slices",
			footer: "Patch arm64e MachO slices for compatibility.",
			symbol: "cpu.fill",
			color: .systemGray,
			path: \.fixSlices,
			save: { Preferences.fixSlices = $0 }
		)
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
	internal override func numberOfSections(in tableView: UITableView) -> Int {
		Self.rows.count
	}

	internal override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		1
	}

	internal override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
		Self.rows[section].footer
	}

	internal override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(
			withIdentifier: TableCell.reuseIdentifier,
			for: indexPath
		)

		let row = Self.rows[indexPath.section]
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
