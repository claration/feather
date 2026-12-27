//
//  SettingsCertificatesViewController.swift
//  Feather
//
//  Created by samsam on 12/24/26.
//

import UIKit
import CoreData

internal final class SettingsCertificatesViewController: ThemedTableViewController {
	
	private lazy var fetchedResultsController = Storage.shared.makeFetchedResultsController(
		for: CertificatePair.self, 
		key: \.date, 
		delegate: self
	)
	
	// MARK: Setup
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		self.title = "Certificates"
		
		self.navigationItem.rightBarButtonItem = UIBarButtonItem.init(
			barButtonSystemItem: .add, 
			target: self, 
			action: #selector(showAddCertificates)
		)
		
		self.tableView.register(
			CertificateCell.self, 
			forCellReuseIdentifier: CertificateCell.reuseIdentifier
		)
	}
}

extension SettingsCertificatesViewController: @preconcurrency NSFetchedResultsControllerDelegate {
	
	// MARK: NSFetchedResultsControllerDelegate
	
	internal func controllerDidChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
		self.tableView.animatedReloadData()
		
		if #available(iOS 17.0, *) {
			self.setNeedsUpdateContentUnavailableConfiguration()
		}
	}
}

extension SettingsCertificatesViewController {
	
	// MARK: Actions
	
	@objc private func showAddCertificates() {
		let nc = UINavigationController(
			rootViewController: SettingsCertificatesAddViewController()
		)
		
		if let s = nc.sheetPresentationController {
			s.detents = [.medium(), .large()]
		}
		
		self.present(
			nc, 
			animated: true
		)
	}
	
	@objc private func deleteCertificate(for indexPath: IndexPath) {
		do {
			if Preferences.selectedCert != indexPath.row {
				try Storage.shared.deleteCertificate(
					for: self.fetchedResultsController.object(at: indexPath)
				)
			} else {
				throw CocoaError(
					.coreData, 
					userInfo: [
						NSLocalizedDescriptionKey: "Unable to delete a certificate that's currently selected."
					]
				)
			}
		} catch {
			UIAlertController.showAlert(
				title: "Failed to delete certificate", 
				message: error.localizedDescription, 
				on: self
			)
		}
	}
}

extension SettingsCertificatesViewController {
	
	// MARK: Overrides
	
	internal override func numberOfSections(in tableView: UITableView) -> Int {
		1
	}
	
	internal override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		fetchedResultsController.fetchedObjects?.count ?? 0
	}
	
	internal override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		guard let cell = tableView.dequeueReusableCell(
			withIdentifier: CertificateCell.reuseIdentifier, 
			for: indexPath
		) as? CertificateCell else {
			return UITableViewCell()
		}
		
		cell.configure(
			with: fetchedResultsController.object(at: indexPath),
			isSelected: Preferences.selectedCert == indexPath.row
		)
		
		return cell
	}
	
	internal override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		UIImpactFeedbackGenerator(style: .soft).impactOccurred()
		Preferences.selectedCert = indexPath.row
		tableView.animatedReloadData()
	}
	
	internal override func tableView(
		_ tableView: UITableView,
		trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
	) -> UISwipeActionsConfiguration? {
		let deleteAction = UIContextualAction(
			style: .destructive,
			title: nil
		) { [weak self] _, _, _ in
			guard let self else { return }
			self.deleteCertificate(for: indexPath)
		}
		deleteAction.image = UIImage(systemName: "trash")
		return UISwipeActionsConfiguration(actions: [deleteAction])
	}
	
	override func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
		UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
			UIMenu(
				children: [
					UIMenu(
						options: .displayInline,
						children: [
							UIAction(
								title: "Get Info",
								image: UIImage(systemName: "info.circle")
							) { [weak self] _ in
								guard let self else { return }
								
								if 
									let cell = tableView.cellForRow(at: indexPath) as? CertificateCell,
									let profile = cell.profile
								{
									self.navigationController?.pushViewController(
										PlistValueViewController(
											title: cell.titleLabel.text ?? "???", 
											value: profile.plist
										), 
										animated: true
									)
								}
							}
						]
					),
					UIAction(
						title: "Delete",
						image: UIImage(systemName: "trash"),
						attributes: .destructive
					) { _ in
						self.deleteCertificate(for: indexPath)
					}
				]
			)
		}
	}
	
	@available(iOS 17.0, *)
	internal override func updateContentUnavailableConfiguration(using state: UIContentUnavailableConfigurationState) {
		super.updateContentUnavailableConfiguration(using: state)

		if (fetchedResultsController.fetchedObjects?.isEmpty ?? true) {
			var config = UIContentUnavailableConfiguration.empty()
			config.image = UIImage(systemName: "checkmark.seal")
			config.text = "No Certificates"
			config.secondaryText = "Add a certificate to start signing applications."
		} else {
			self.contentUnavailableConfiguration = nil
		}
	}
}
