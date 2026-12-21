//
//  AppsViewController.swift
//  Feather
//
//  Created by samsam on 12/1/26.
//

import UIKit
import CoreData
import CsignKit

internal final class AppsViewController: ThemedCollectionViewController {
	internal static let reuseIdentifier = String(describing: AppsViewController.self)

	private lazy var unsignedFetchedResultsController = Storage.shared.makeFetchedResultsController(
		for: Imported.self, 
		key: \.date, 
		delegate: self
	)
	
	private lazy var signedFetchedResultsController = Storage.shared.makeFetchedResultsController(
		for: Signed.self, 
		key: \.date, 
		delegate: self
	)
	
	private enum Section: Int { case main }
	private typealias DataSource = UICollectionViewDiffableDataSource<Section, NSManagedObjectID>
	private typealias Snapshot = NSDiffableDataSourceSnapshot<Section, NSManagedObjectID>
	
	private var dataSource: DataSource!
	private var cachedInfo: [NSManagedObjectID: csign.AppInfo] = [:]
	private var downloadObserverToken: UUID?
	
	private var isSearching: Bool {
		searchController.isActive && !(searchController.searchBar.text?.isEmpty ?? true)
	}
	
	private var headerTitle: String {
		"\(dataSource.snapshot().numberOfItems) Apps"
	}
	
	// MARK: Views

	private lazy var addBarButtonItem: UIBarButtonItem = {
		UIBarButtonItem(
			image: UIImage(systemName: "plus"),
			menu: UIMenu(
				children: [
					UIAction(
						title: "Import from URL", 
						image: UIImage(systemName: "link.badge.plus")
					) { [weak self] _ in
						self?.showManualAddAlert()
					},
					UIAction(
						title: "Import from Files", 
						image: UIImage(systemName: "doc.badge.plus")
					) { [weak self] _ in
						guard let self else { return }
						let pickerVC = UIDocumentPickerViewController(
							forOpeningContentTypes: [.ipa, .tipa], 
							asCopy: true
						)
						
						pickerVC.delegate = self
						pickerVC.allowsMultipleSelection = true
						self.present(pickerVC, animated: true, completion: nil)
					}
				]
			)
		)
	}()

	private lazy var loadingBarButtonItem: UIBarButtonItem = {
		let indicator = UIActivityIndicatorView(style: .medium)
		indicator.startAnimating()
		return UIBarButtonItem(customView: indicator)
	}()
	
	private lazy var segmentedControl: UISegmentedControl = {
		let s = UISegmentedControl(items: ["Imported", "Signed"])
		s.selectedSegmentIndex = 0
		s.addTarget(self, action: #selector(segmentChanged(_:)), for: .valueChanged)
		return s
	}()
	
	private lazy var searchController: UISearchController = {
		let s = UISearchController(searchResultsController: nil)
		s.obscuresBackgroundDuringPresentation = false
		s.searchBar.placeholder = "Search Apps"
		s.searchResultsUpdater = self
		return s
	}()
	
	// MARK: Setup
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		self.title = "Apps"

		self.navigationItem.titleView = segmentedControl
		self.navigationItem.rightBarButtonItem = addBarButtonItem

		self.navigationItem.searchController = searchController
		self.navigationItem.hidesSearchBarWhenScrolling = false
		self.definesPresentationContext = true
		
		configureDataSource()
		observeURLDownload()
		applySnapshot(animatingDifferences: false)
	}

	private func observeURLDownload() {
		Task { @MainActor [weak self] in
			guard let self else { return }
			
			let token = await DownloadTaskManager.shared.observe(uniqueID: Self.reuseIdentifier) { [weak self] _, status in
				Task { @MainActor [weak self] in
					guard let self else { return }
					self.updateRightBarButton(for: status)
				}
			}
			
			self.downloadObserverToken = token
		}
	}

	@MainActor
	private func updateRightBarButton(for status: DownloadTaskManager.Status) {
		switch status {
		case .downloading:
			if let indicator = loadingBarButtonItem.customView as? UIActivityIndicatorView {
				indicator.startAnimating()
			}
			self.navigationItem.rightBarButtonItem = loadingBarButtonItem
		case .idle, .failed:
			if let indicator = loadingBarButtonItem.customView as? UIActivityIndicatorView {
				indicator.stopAnimating()
			}
			self.navigationItem.rightBarButtonItem = addBarButtonItem
		}
	}
	
	private func configureDataSource() {
		let cellRegistration = UICollectionView.CellRegistration<AppCell, NSManagedObjectID> { [weak self] cell, _, objectID in
			guard 
				let self, 
				let app = self.app(for: objectID) 
			else { 
				return 
			}
			
			cell.configure(using: app)
		}
		
		dataSource = DataSource(collectionView: collectionView) { collectionView, indexPath, objectID in
			collectionView.dequeueConfiguredReusableCell(using: cellRegistration, for: indexPath, item: objectID)
		}
		
		let headerRegistration = UICollectionView.SupplementaryRegistration<SectionHeaderView>(
			elementKind: UICollectionView.elementKindSectionHeader
		) { [weak self] header, _, _ in
			guard let self else { return }
			header.configure(title: self.headerTitle)
		}
		
		dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
			collectionView.dequeueConfiguredReusableSupplementary(using: headerRegistration, for: indexPath)
		}
	}

	internal func applySnapshot(animatingDifferences: Bool = true) {
		var snapshot = Snapshot()
		snapshot.appendSections([.main])
		
		let objects: [NSManagedObject] = segmentedControl.selectedSegmentIndex == 0
			? (unsignedFetchedResultsController.fetchedObjects ?? [])
			: (signedFetchedResultsController.fetchedObjects ?? [])
		
		let filteredObjects: [NSManagedObject]
		
		if
			isSearching,
			let searchText = searchController.searchBar.text
		{
			filteredObjects = objects.filter { obj in
				guard let app = obj as? AppInfoPresentable else { return false }
				return app.name?.localizedCaseInsensitiveContains(searchText) ?? false
			}
		} else {
			filteredObjects = objects
		}
		
		snapshot.appendItems(filteredObjects.map(\.objectID), toSection: .main)
		dataSource.apply(snapshot, animatingDifferences: animatingDifferences) { [weak self] in
			guard let self else { return }
			self.collectionView.visibleSupplementaryViews(ofKind: UICollectionView.elementKindSectionHeader)
				.compactMap { $0 as? SectionHeaderView }
				.forEach { $0.configure(title: self.headerTitle) }
		}
	}
	
	internal func app(for objectID: NSManagedObjectID) -> AppInfoPresentable? {
		let context = Storage.shared.context
		let object = context.registeredObject(for: objectID) 
		?? (try? context.existingObject(with: objectID))
		
		guard 
			let object, 
			!object.isDeleted, 
			object.managedObjectContext != nil 
		else { 
			return nil 
		}
		
		return object as? AppInfoPresentable
	}
}

extension AppsViewController: UISearchResultsUpdating {
	
	// MARK: UISearchResultsUpdating
	
	internal func updateSearchResults(for searchController: UISearchController) {
		applySnapshot(animatingDifferences: true)
	}
}

extension AppsViewController: @preconcurrency NSFetchedResultsControllerDelegate {
	
	// MARK: NSFetchedResultsControllerDelegate

	internal func controllerDidChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
		cachedInfo.removeAll()
		let isCurrentController = (segmentedControl.selectedSegmentIndex == 0 
		&& controller == unsignedFetchedResultsController) 
		|| (!(segmentedControl.selectedSegmentIndex == 0) && controller == signedFetchedResultsController)
		
		if isCurrentController {
			Task { @MainActor [weak self] in
				self?.applySnapshot(animatingDifferences: true)
			}
		}
	}
}

extension AppsViewController {
	
	// MARK: Overrides
	
	internal override func collectionView(
		_ collectionView: UICollectionView,
		contextMenuConfigurationForItemAt indexPath: IndexPath,
		point: CGPoint
	) -> UIContextMenuConfiguration? {
		guard 
			let id = dataSource.itemIdentifier(for: indexPath),
			let app = app(for: id),
			let info = cachedInfo[id]
		else {
			return nil
		}
		
		return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
			
			let infoAction = UIAction(
				title: "Get Info",
				image: UIImage(systemName: "info.circle")
			) { _ in
				guard let self else { return }
				
				do {
					self.present(
						UINavigationController(
							rootViewController: try AppViewController(
								app: app, 
								info: info
							)
						),
						animated: true
					)
				} catch {
					UIAlertController.showAlert(
						title: "Unable to open app", 
						message: error.localizedDescription, 
						on: self
					)
				}
			}
			
			let deleteAction = UIAction(
				title: "Delete",
				image: UIImage(systemName: "trash"),
				attributes: .destructive
			) { _ in
				self?.deleteApp(app)
			}
			
			return UIMenu(children: [infoAction, deleteAction])
		}
	}
	
	internal override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
		collectionView.deselectItem(at: indexPath, animated: true)
		
		guard 
			let id = dataSource.itemIdentifier(for: indexPath), 
			let app = app(for: id),
			let info = cachedInfo[id]
		else { 
			return 
		}
		
		let controller = SigningViewController(app: app, info: info)
		let nc = UINavigationController(rootViewController: controller)
		nc.modalPresentationStyle = .pageSheet

		if let s = nc.sheetPresentationController {
			s.detents = [._detent(withIdentifier: "160", constant: 160.0)]
			s.largestUndimmedDetentIdentifier = nil
			s.prefersGrabberVisible = true
			s.prefersScrollingExpandsWhenScrolledToEdge = false
		}

		self.present(nc, animated: true)
	}
}

extension AppsViewController: UIDocumentPickerDelegate {
	
	// MARK: UIDocumentPickerDelegate
	
	internal func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
		for fileURL in urls {
			do {
				try Storage.shared.addImported(fileURL: fileURL)
			} catch {
				UIAlertController.showAlert(
					title: "Failed to import app", 
					message: error.localizedDescription, 
					on: self
				)
			}
		}
	}
}

extension AppsViewController {
	
	// MARK: Actions
	
	@objc private func segmentChanged(_ sender: UISegmentedControl) {
		applySnapshot(animatingDifferences: true)
	}
	
	private func deleteApp(_ app: AppInfoPresentable) {
		do {
			try Storage.shared.deleteApp(for: app)
		} catch {
			UIAlertController.showAlert(
				title: "Failed to delete an app", 
				message: error.localizedDescription, 
				on: self
			)
		}
	}
	
	@objc private func showManualAddAlert() {
		let alert = UIAlertController(
			title: "Import from URL",
			message: nil,
			preferredStyle: .alert
		)
		
		alert.addTextField { textField in
			textField.placeholder = "https://cdn.claration.dev/feather.ipa"
			textField.keyboardType = .URL
			textField.autocapitalizationType = .none
			textField.autocorrectionType = .no
		}
		
		alert.addAction(UIAlertAction(title: "Confirm", style: .default) { [weak alert] _ in
			guard 
				let text = alert?.textFields?.first?.text?.trimmingCharacters(
					in: .whitespacesAndNewlines
				),
				let url = URL(string: text),
				url.scheme != nil
			else {
				return 
			}
			
			Task {
				await importAndDownloadFromURL(url)
			}
		})
		
		alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
		present(alert, animated: true)
	}
}

// MARK: Imports

fileprivate func importAndDownloadFromURL(_ url: URL) async {
	await DownloadTaskManager.shared.startDownload(
		uniqueID: AppsViewController.reuseIdentifier,
		from: url
	)
}
