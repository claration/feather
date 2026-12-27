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
	private let cachedInfo = AppInfoCache()
	private var preloadTask: Task<Void, Never>?
	private var selectionTask: Task<Void, Never>?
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
						let vc = UIDocumentPickerViewController(
							forOpeningContentTypes: [.ipa, .tipa], 
							asCopy: true
						)
						
						vc.delegate = self
						vc.allowsMultipleSelection = true
						self.present(vc, animated: true, completion: nil)
					}
				]
			)
		)
	}()

	private lazy var loadingBarButtonItem: UIBarButtonItem = {
		let v = UIActivityIndicatorView(style: .medium)
		v.startAnimating()
		return UIBarButtonItem(customView: v)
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
			
			cell.configure(using: app, icon: self.cachedInfo.icon(for: objectID))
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
		let objects: [NSManagedObject] = segmentedControl.selectedSegmentIndex == 0
			? (unsignedFetchedResultsController.fetchedObjects ?? [])
			: (signedFetchedResultsController.fetchedObjects ?? [])
		
		let searchText = isSearching ? searchController.searchBar.text : nil
		let ids = objects.compactMap { object -> NSManagedObjectID? in
			if let searchText, (object as? AppInfoPresentable)?.name?.localizedCaseInsensitiveContains(searchText) != true {
				return nil
			}
			return object.objectID
		}

		var snapshot = Snapshot()
		snapshot.appendSections([.main])
		snapshot.appendItems(ids, toSection: .main)
		dataSource.apply(snapshot, animatingDifferences: animatingDifferences) { [weak self] in
			guard let self else { return }
			self.collectionView.visibleSupplementaryViews(ofKind: UICollectionView.elementKindSectionHeader)
				.compactMap { $0 as? SectionHeaderView }
				.forEach { $0.configure(title: self.headerTitle) }
		}

		preloadAppInfo(for: ids.filter { !cachedInfo.contains($0) })
	}

	private func preloadAppInfo(for ids: [NSManagedObjectID]) {
		preloadTask?.cancel()
		guard !ids.isEmpty else { return }
		
		preloadTask = Task(priority: .utility) { [weak self] in
			await withTaskGroup(of: Void.self) { group in
				for (index, id) in ids.enumerated() {
					if index >= 2 { await group.next() }
					guard !Task.isCancelled else { return }

					group.addTask { [weak self] in
						try? await self?.loadAppInfo(for: id)
					}
				}
			}
		}
	}

	private func loadAppInfo(for id: NSManagedObjectID) async throws {
		guard let app = app(for: id) else { return }
		try await cachedInfo.load(for: id, app: app)

		guard
			let icon = cachedInfo.icon(for: id),
			let indexPath = dataSource.indexPath(for: id),
			let cell = collectionView.cellForItem(at: indexPath) as? AppCell
		else { 
			return 
		}

		cell.setIcon(icon)
	}

	private func withAppInfo(
		for id: NSManagedObjectID,
		perform: @escaping (csign.AppInfo) -> Void
	) {
		selectionTask?.cancel()
		if let info = cachedInfo[id] {
			perform(info)
			return
		}

		selectionTask = Task { [weak self] in
			guard let self else { return }
			do {
				try await loadAppInfo(for: id)
				
				guard
					!Task.isCancelled,
					view.window != nil,
					dataSource.indexPath(for: id) != nil,
					let info = cachedInfo[id]
				else { 
					return 
				}

				perform(info)
			} catch {
				guard 
					!Task.isCancelled, 
					view.window != nil, 
					self.app(for: id) != nil 
				else { 
					return 
				}
				
				UIAlertController.showAlert(
					title: "Unable to open app",
					message: error.localizedDescription, 
					on: self
				)
			}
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
		for object in Storage.shared.context.deletedObjects {
			cachedInfo.remove(object.objectID)
		}

		let isCurrentController = (segmentedControl.selectedSegmentIndex == 0 
		&& controller == unsignedFetchedResultsController) 
		|| (!(segmentedControl.selectedSegmentIndex == 0) && controller == signedFetchedResultsController)
		
		if isCurrentController {
			Task { @MainActor [weak self] in
				self?.applySnapshot(animatingDifferences: true)
			}
		}
		
		if #available(iOS 17.0, *) {
			self.setNeedsUpdateContentUnavailableConfiguration()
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
			let app = app(for: id)
		else {
			return nil
		}
		
		#warning("TODO: these")
		
		return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
			UIMenu(
				children: [
					UIMenu(
						options: .displayInline,
						children: [
							UIAction(
								title: "Get Info",
								image: UIImage(systemName: "info.circle")
							) { _ in
								self?.withAppInfo(for: id) { [weak self] info in
									self?.present(
										UINavigationController(
											rootViewController: AppViewController(
												app: app,
												info: info
											)
										), animated: true
									)
								}
							}
						]
					),
					UIMenu(
						options: .displayInline,
						children: [
							UIAction(
								title: "Open",
								image: UIImage(systemName: "app.badge.checkmark")
							) { _ in
								
							},
							UIAction(
								title: "Install",
								image: UIImage(systemName: "square.and.arrow.down")
							) { _ in
								
							},
							UIAction(
								title: "Re-sign",
								image: UIImage(systemName: "signature")
							) { _ in
								
							},
							UIAction(
								title: "Export",
								image: UIImage(systemName: "square.and.arrow.up")
							) { _ in
								
							}
						]
					),
					UIAction(
						title: "Delete",
						image: UIImage(systemName: "trash"),
						attributes: .destructive
					) { _ in
						self?.deleteApp(app)
					}
				]
			)
		}
	}
	
	internal override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
		collectionView.deselectItem(at: indexPath, animated: true)
		
		guard 
			let id = dataSource.itemIdentifier(for: indexPath), 
			let app = app(for: id)
		else { 
			return 
		}
		
		withAppInfo(for: id) { [weak self] info in
			let nc = UINavigationController(
				rootViewController: SigningViewController(
					app: app,
					info: info
				)
			)
			nc.modalPresentationStyle = .pageSheet

			if let s = nc.sheetPresentationController {
				s.detents = [._detent(withIdentifier: "???", constant: 140.0)]
				s.largestUndimmedDetentIdentifier = nil
				s.prefersGrabberVisible = true
				s.prefersScrollingExpandsWhenScrolledToEdge = false
			}

			self?.present(nc, animated: true)
		}
	}
	
	@available(iOS 17.0, *)
	internal override func updateContentUnavailableConfiguration(using state: UIContentUnavailableConfigurationState) {
		super.updateContentUnavailableConfiguration(using: state)

		if (unsignedFetchedResultsController.fetchedObjects?.isEmpty ?? true) 
			&& (signedFetchedResultsController.fetchedObjects?.isEmpty ?? true) {
			var config = UIContentUnavailableConfiguration.empty()
			config.image = UIImage(systemName: "questionmark.app")
			config.text = "No Apps"
			config.secondaryText = "Add an app to get started."
		} else {
			self.contentUnavailableConfiguration = nil
		}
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
				title: "Failed to delete app", 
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
				await DownloadTaskManager.shared.startDownload(
					uniqueID: AppsViewController.reuseIdentifier,
					from: url
				)
			}
		})
		
		alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
		present(alert, animated: true)
	}
}
