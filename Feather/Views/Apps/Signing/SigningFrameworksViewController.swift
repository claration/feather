//
//  SigningFrameworksViewController.swift
//  Feather
//
//  Created by samsam on 12/24/26.
//

import UIKit

internal final class SigningFrameworksViewController: ThemedTableViewController {
	
	internal let macho: csign.MachOInfo
	
	internal init(macho: csign.MachOInfo) {
		self.macho = macho
		super.init()
	}
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		self.title = "Frameworks & Dylibs"
	}
}

extension SigningFrameworksViewController {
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
		
		cell.selectionStyle = .none
		cell.accessoryType = .none
		
		var content = cell.defaultContentConfiguration()
		
		switch indexPath.section {
		case 0: 
			let d = macho.dylibs[indexPath.row]
			content.text = String(d)
		case 1: 
			let d = macho.rpaths[indexPath.row]
			content.text = String(d)
		default: break
		}
		
		cell.contentConfiguration = content
		
		return cell
	}
}
