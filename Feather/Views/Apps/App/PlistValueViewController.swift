//
//  PlistValueViewController.swift
//  Feather
//
//  Created by samsam on 12/12/26.
//

import UIKit
import CsignKit

internal final class PlistValueViewController: ThemedTableViewController {
	private let entries: [(label: String, value: csign.Value)]
	
	// MARK: Setup

	internal init(title: String, value: csign.Value) {
		switch value.type {
		case .Dict:
			entries = value.dictionaryEntries().map { 
				(String($0.first), $0.second) 
			}
		case .Array:
			entries = value.a.enumerated().map { 
				("\($0.offset)", $0.element) 
			}
		default:
			entries = [("Value", value)]
		}

		super.init()
		self.title = title
	}

	private static func isContainer(_ value: csign.Value) -> Bool {
		value.type == .Dict || value.type == .Array
	}

	private static func description(of value: csign.Value) -> String? {
		switch value.type {
		case .Null:				"Null"
		case .Bool:				value.i != 0 ? "True" : "False"
		case .Int:				String(value.i)
		case .Real:				String(value.r)
		case .String, .Date: 	String(value.s)
		case .Data:				Data(value.d).base64EncodedString()
		case .Array:			"Array (\(value.a.count))"
		case .Dict:				"Dictionary (\(value.m.size()))"
		default: nil
		}
	}
}

extension PlistValueViewController {
	
	// MARK: Overrides
	
	internal override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		entries.count
	}

	internal override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
		entries.isEmpty ? "No entries" : nil
	}

	internal override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(
			withIdentifier: TableCell.reuseIdentifier, 
			for: indexPath
		)
		
		let entry = entries[indexPath.row]
		let isContainer = Self.isContainer(entry.value)
		
		var content = cell.defaultContentConfiguration()
		content.text = entry.label
		content.secondaryText = Self.description(of: entry.value)
		content.secondaryTextProperties.numberOfLines = 0
		
		cell.contentConfiguration = content
		cell.selectionStyle = isContainer ? .default : .none
		cell.accessoryType = isContainer ? .disclosureIndicator : .none
		
		return cell
	}

	internal override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: true)

		let entry = entries[indexPath.row]
		guard Self.isContainer(entry.value) else { return }
		let controller = PlistValueViewController(title: entry.label, value: entry.value)
		self.navigationController?.pushViewController(controller, animated: true)
	}

	internal override func tableView(
		_ tableView: UITableView,
		contextMenuConfigurationForRowAt indexPath: IndexPath,
		point: CGPoint
	) -> UIContextMenuConfiguration? {
		let value = entries[indexPath.row].value

		return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
			let copy = UIAction(title: "Copy", image: UIImage(systemName: "doc.on.doc")) { _ in
				UIPasteboard.general.string = Self.isContainer(value)
					? String(csign.toXml(value))
					: Self.description(of: value)
			}
			
			return UIMenu(children: [copy])
		}
	}
}
