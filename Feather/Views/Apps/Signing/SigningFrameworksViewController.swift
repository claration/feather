//
//  SigningFrameworksViewController.swift
//  Feather
//
//  Created by samsam on 12/24/26.
//

import UIKit
import CsignKit

internal final class SigningFrameworksViewController: ThemedTableViewController {
	internal enum Mode {
		case read
		case session(csign.SignOptions, (csign.SignOptions) -> Void)
	}

	private var options: csign.SignOptions?
	private let onChange: ((csign.SignOptions) -> Void)?
	
	internal let macho: csign.MachOInfo
	
	// MARK: Setup

	internal init(macho: csign.MachOInfo, mode: Mode = .read) {
		self.macho = macho
		switch mode {
		case .read:
			self.options = nil
			self.onChange = nil
		case .session(let options, let onChange):
			self.options = options
			self.onChange = onChange
		}
		super.init()
	}
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		self.title = "Frameworks & Dylibs"
	}
}

extension SigningFrameworksViewController {

	// MARK: Overrides

	internal override func numberOfSections(in tableView: UITableView) -> Int {
		2
	}
	
	internal override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		switch section {
		case 0: macho.dylibs.count
		case 1: macho.rpaths.count
		default: 0	
		}
	}
	
	internal override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
		switch section {
		case 0: "Dylibs"
		case 1: "Rpaths"
		default: nil
		}
	}
	
	internal override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(
			withIdentifier: TableCell.reuseIdentifier,
			for: indexPath
		)
		
		let path = indexPath.section == 0 
		? macho.dylibs[indexPath.row] 
		: macho.rpaths[indexPath.row]
		
		var content = cell.defaultContentConfiguration()
		content.text = String(path)

		let toggle = UISwitch()
		toggle.isEnabled = onChange != nil
		toggle.isOn = options?.removeDylibs.contains(path) != true
		toggle.accessibilityLabel = content.text
		toggle.addAction(UIAction { [weak self, weak toggle] _ in
			guard 
				let self, 
				let toggle, 
				var options = self.options 
			else { 
				return 
			}
			
			if toggle.isOn {
				options.removeDylibs = .init(options.removeDylibs.filter { $0 != path })
			} else if !options.removeDylibs.contains(path) {
				options.removeDylibs.push_back(path)
			}
			
			self.options = options
			self.onChange?(options)
		}, for: .valueChanged)

		cell.selectionStyle = .none
		cell.accessoryView = toggle
		cell.contentConfiguration = content
		return cell
	}
	
}
