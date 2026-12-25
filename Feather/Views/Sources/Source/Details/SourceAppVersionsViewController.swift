//
//  SourceAppVersionsViewController.swift
//  Feather
//
//  Created by samsam on 11/27/26.
//

import UIKit
import AltSourceKit

internal final class SourceAppVersionsViewController: ThemedTableViewController {
	private let app: ASRepository.App
	
	// MARK: Setup
	
	internal init(app: ASRepository.App) {
		self.app = app
		super.init()
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		
		self.title = "Version History"
		
		self.tableView.allowsSelection = false
		self.tableView.register(
			AppDetailVersionCell.self, 
			forCellReuseIdentifier: AppDetailVersionCell.reuseIdentifier
		)
	}
}

extension SourceAppVersionsViewController {
	
	// MARK: Overrides
	
	internal override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		app.versions?.count ?? 0
	}
	
	internal override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		guard 
			let cell = tableView.dequeueReusableCell(
				withIdentifier: AppDetailVersionCell.reuseIdentifier,
				for: indexPath
			) as? AppDetailVersionCell,
			let version = app.versions?[indexPath.row] 
		else {
			return UITableViewCell()
		}
		
		let isLatest = indexPath.row == 0
		
		let uniqueID = isLatest
			? app.currentUniqueId
			: "\(app.currentUniqueId).\(version.id)".replacingOccurrences(of: "/", with: "-")
		
		cell.configure(
			version: version,
			uniqueID: uniqueID,
			downloadURL: isLatest ? app.currentDownloadUrl : version.downloadURL
		)
	
		return cell
	}
	
	internal override func tableView(
		_ tableView: UITableView,
		contextMenuConfigurationForRowAt indexPath: IndexPath,
		point: CGPoint
	) -> UIContextMenuConfiguration? {
		guard let version = app.versions?[indexPath.row] else {
			return nil
		}
		
		let isLatest = indexPath.row == 0
		guard let downloadURL = isLatest ? app.currentDownloadUrl : version.downloadURL else {
			return nil
		}
		
		return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
			let copyAction = UIAction(
				title: "Copy",
				image: UIImage(systemName: "doc.on.doc")
			) { _ in
				UIPasteboard.general.string = downloadURL.absoluteString
			}
			
			return UIMenu(children: [copyAction])
		}
	}
}
