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
		case session(csign.SignOptions, signingType: Int, (csign.SignOptions, Int) -> Void)
	}

	private struct _OptionRow {
		let title: String
		let footer: String
		let symbol: String
		let color: UIColor
		let control: Control

		enum Control {
			case toggle(
				get: @MainActor (SigningOptionsViewController) -> Bool,
				set: @MainActor (SigningOptionsViewController, Bool) -> Void,
				save: @MainActor (Bool) -> Void
			)
			case segmented(
				choices: [(title: String, value: Int)],
				get: @MainActor (SigningOptionsViewController) -> Int,
				set: @MainActor (SigningOptionsViewController, Int) -> Void,
				save: @MainActor (Int) -> Void
			)

			@MainActor static func toggle(
				_ path: WritableKeyPath<csign.SignOptions, Bool>,
				save: @escaping @MainActor (Bool) -> Void
			) -> Self {
				.toggle(
					get: { $0.options[keyPath: path] },
					set: { $0.options[keyPath: path] = $1 },
					save: save
				)
			}

			@MainActor static func plist(
				_ path: WritableKeyPath<csign.SignOptions, Int>,
				save: @escaping @MainActor (Int) -> Void
			) -> Self {
				.segmented(
					choices: [("OFF", 2), ("/", 0), ("ON", 1)],
					get: { $0.options[keyPath: path] },
					set: { $0.options[keyPath: path] = $1 },
					save: save
				)
			}
		}
	}

	private static let rows: [_OptionRow] = [

		// MARK: Info.plist edits

		_OptionRow(
			title: "File Sharing",
			footer: "Allows file sharing within the Files app.",
			symbol: "folder.fill",
			color: .systemBlue,
			control: .plist(\.forceFilesSharing) { Preferences.forceFilesSharing = $0 }
		),
		_OptionRow(
			title: "iTunes File Sharing",
			footer: "Allows file sharing within iTunes & Finder.",
			symbol: "desktopcomputer",
			color: .systemBlue,
			control: .plist(\.forceItunesFilesSharing) { Preferences.forceItunesFilesSharing = $0 }
		),
		_OptionRow(
			title: "Pro Motion",
			footer: "Allows ProMotion to be used within the app.",
			symbol: "speedometer",
			color: .systemGreen,
			control: .plist(\.forceProMotion) { Preferences.forceProMotion = $0 }
		),
		_OptionRow(
			title: "Game Mode",
			footer: "Allows Game Mode to be used within the app.",
			symbol: "gamecontroller.fill",
			color: .systemPurple,
			control: .plist(\.forceGameMode) { Preferences.forceGameMode = $0 }
		),

		_OptionRow(
			title: "iPad Fullscreen",
			footer: "Enables apps to be properly fullscreen on iPads.",
			symbol: "arrow.up.left.and.arrow.down.right",
			color: .systemBlue,
			control: .plist(\.forceIpadFullscreen) { Preferences.forceIpadFullscreen = $0 }
		),

		_OptionRow(
			title: "Remove URL Schemes",
			footer: "Removes accessible URL schemes within the app.",
			symbol: "link",
			color: .systemGray,
			control: .toggle(\.removeUrlSchemes) { Preferences.removeUrlSchemes = $0 }
		),
		
		_OptionRow(
			title: "Minimum Requirement",
			footer: "Sets the apps minimum requirements to 7.0+.",
			symbol: "iphone",
			color: .systemGray,
			control: .toggle(\.forceMinimumRequirement) { Preferences.forceMinimumRequirement = $0 }
		),
		
		// MARK: Bundle edits

		_OptionRow(
			title: "Remove Watch App",
			footer: "Strip bundled Apple Watch apps before signing.",
			symbol: "applewatch",
			color: .systemPink,
			control: .toggle(\.removeWatch) { Preferences.removeWatch = $0 }
		),
		_OptionRow(
			title: "Remove App Extensions",
			footer: "Remove app extensions such as widgets and share sheets from the bundle.",
			symbol: "puzzlepiece.extension.fill",
			color: .systemOrange,
			control: .toggle(\.removeExtensions) { Preferences.removeExtensions = $0 }
		),
		_OptionRow(
			title: "Embed Provisioning Profiles",
			footer: "Copy matching mobile provisioning profiles into the app and its components.",
			symbol: "doc.badge.gearshape.fill",
			color: .systemGreen,
			control: .toggle(\.embedProfiles) { Preferences.embedProfiles = $0 }
		),
		_OptionRow(
			title: "Merge Entitlements",
			footer: "Combine existing binary entitlements with the signing entitlements.",
			symbol: "checkmark.shield.fill",
			color: .systemIndigo,
			control: .toggle(\.mergeEntitlements) { Preferences.mergeEntitlements = $0 }
		),
		_OptionRow(
			title: "Inject into Extensions",
			footer: "Inject loaded dylibs or tweaks into app extensions as well as the main app.",
			symbol: "puzzlepiece.fill",
			color: .systemPurple,
			control: .toggle(\.injectExtensions) { Preferences.injectExtensions = $0 }
		),
		_OptionRow(
			title: "Fix arm64e Slices",
			footer: "Patch arm64e MachO slices for compatibility.",
			symbol: "cpu.fill",
			color: .systemGray,
			control: .toggle(\.fixSlices) { Preferences.fixSlices = $0 }
		),
		_OptionRow(
			title: "Signing Type",
			footer: "",
			symbol: "signature",
			color: .systemGray,
			control: .segmented(
				choices: [("/", 0), ("AdHoc", 1)],
				get: { $0.signingType },
				set: { $0.signingType = $1 },
				save: { Preferences.signingType = $0 }
			)
		),
		_OptionRow(
			title: "SDK Version",
			footer: "Default keeps the SDK version recorded in the app.",
			symbol: "hammer.fill",
			color: .systemBlue,
			control: .segmented(
				choices: [("/", 0), ("26", 26), ("27", 27)],
				get: { $0.options.forceSdkVersion },
				set: { $0.options.forceSdkVersion = $1 },
				save: { Preferences.forceSdkVersion = $0 }
			)
		)
	]

	private var options: csign.SignOptions
	private var signingType: Int
	private let onChange: ((csign.SignOptions, Int) -> Void)?
	
	// MARK: Setup

	internal init(mode: Mode = .global) {
		switch mode {
		case .global:
			self.options = .defaults
			self.signingType = Preferences.signingType
			self.onChange = nil
		case .session(let options, let signingType, let onChange):
			self.signingType = signingType
			self.options = options
			self.onChange = onChange
		}
		super.init()
	}

	internal override func viewDidLoad() {
		super.viewDidLoad()
		self.title = onChange == nil ? "Signing" : "Properties"
	}

	private func update<Value>(
		_ value: Value,
		set: @MainActor (SigningOptionsViewController, Value) -> Void,
		save: @MainActor (Value) -> Void
	) {
		set(self, value)
		if let onChange {
			onChange(options, signingType)
		} else {
			save(value)
		}
	}
}

extension SigningOptionsViewController {
	
	// MARK: Overrides
	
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
		let row = Self.rows[indexPath.section]

		let cell = tableView.dequeueReusableCell(withIdentifier: TableCell.reuseIdentifier, for: indexPath)
		var content = cell.defaultContentConfiguration()

		content.image = SectionIcon(symbolName: row.symbol, color: row.color).image()
		content.text = row.title

		cell.selectionStyle = .none
		cell.contentConfiguration = content

		switch row.control {
		case let .toggle(get, set, save):
			let toggle = UISwitch()
			toggle.accessibilityLabel = row.title
			toggle.isOn = get(self)
			toggle.addAction(UIAction { [weak self, weak toggle] _ in
				guard
					let self,
					let toggle
				else {
					return
				}

				self.update(toggle.isOn, set: set, save: save)
			}, for: .valueChanged)

			cell.accessoryView = toggle
		case let .segmented(choices, get, set, save):
			let control = UISegmentedControl(items: choices.map(\.title))
			control.accessibilityLabel = row.title

			let value = get(self)
			control.selectedSegmentIndex = choices.firstIndex { $0.value == value } ?? UISegmentedControl.noSegment
			control.addAction(UIAction { [weak self, weak control] _ in
				guard
					let self,
					let index = control?.selectedSegmentIndex,
					choices.indices.contains(index)
				else {
					return
				}

				self.update(choices[index].value, set: set, save: save)
			}, for: .valueChanged)
			control.sizeToFit()

			cell.accessoryView = control
		}
		return cell
	}
}
