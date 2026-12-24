//
//  SourcesViewController.swift
//  Feather
//
//  Created by samsam on 11/23/26.
//

import UIKit
import CoreData
import Nuke
import AltSourceKit
import ToastView

internal final class SourcesViewController: ThemedCollectionViewController {
	
	private lazy var fetchedResultsController = Storage.shared.makeFetchedResultsController(
		for: AltSource.self, 
		key: \.name, 
		delegate: self
	)
	
	// MARK: Views
	
	private lazy var searchController: UISearchController = {
		let s = UISearchController(searchResultsController: nil)
		s.obscuresBackgroundDuringPresentation = false
		s.searchBar.placeholder = "Search Sources"
		s.searchResultsUpdater = self
		return s
	}()
	
	// MARK: Setup
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		self.title = "Sources"
		
		self.collectionView.register(
			SourceCell.self, 
			forCellWithReuseIdentifier: SourceCell.reuseIdentifier
		)
		
		self.collectionView.register(
			UICollectionViewListCell.self,
			forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
			withReuseIdentifier: "SectionHeader"
		)
		
		let shareButton = UIBarButtonItem(
			barButtonSystemItem: .action,
			target: self,
			action: #selector(shareAllSources)
		)
		self.navigationItem.leftBarButtonItem = shareButton
		
		self.navigationItem.rightBarButtonItem = UIBarButtonItem(
			systemItem: .add,
			menu: UIMenu(
				children: [
					UIMenu(
						options: .displayInline,
						children: [
							UIAction(
								title: "Import from Clipboard", 
								image: UIImage(systemName: "square.and.arrow.down")
							) { [weak self] _ in
								guard let self = self else { return }
								
								Task {
									do {
										try await importFromPaste(UIPasteboard.general.string)
									} catch {
										UIAlertController.showAlert(
											title: "Failed to add source", 
											message: error.localizedDescription, 
											on: self
										)
									}
								}
							},
						]
					),
					UIAction(
						title: "Add Source", 
						image: UIImage(systemName: "link.badge.plus")
					) { [weak self] _ in
						guard let self = self else { return }
						self.showManualAddAlert()
					}
				]
			)
		)
		
		self.navigationItem.searchController = searchController
		self.navigationItem.hidesSearchBarWhenScrolling = false
		self.definesPresentationContext = true
		
		try? fetchedResultsController.performFetch()
	}
}

extension SourcesViewController {
	
	// MARK: Overrides
	
	internal override func numberOfSections(in collectionView: UICollectionView) -> Int {
		1
	}
	
	internal override func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
		fetchedResultsController.fetchedObjects?.count ?? 0
	}
	
	internal override func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
		guard 
			let cell = collectionView.dequeueReusableCell(
				withReuseIdentifier: SourceCell.reuseIdentifier, 
				for: indexPath
			) as? SourceCell 
		else {
			return UICollectionViewCell()
		}
		
		cell.configure(
			with: fetchedResultsController.object(at: indexPath)
		)
		
		return cell
	}
	
	internal override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
		let detailVC = SourceViewController(
			type: .sources([
				fetchedResultsController.object(at: indexPath)
			])
		)
		
		if #available(iOS 18.0, *) {
			detailVC.preferredTransition = .zoom { [weak self] context in
				guard 
					let self,
					let cell = self.collectionView.cellForItem(at: indexPath)
				else {
					return nil
				}
				return cell.contentView
			}
		}
		
		self.navigationController?.pushViewController(detailVC, animated: true)
		self.collectionView.deselectItem(at: indexPath, animated: true)
	}
	
	override func collectionView(
		_ collectionView: UICollectionView,
		contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
		point: CGPoint
	) -> UIContextMenuConfiguration? {
		guard let indexPath = indexPaths.first else { return nil }
		
		return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
			UIMenu(
				children: [
					UIMenu(
						options: .displayInline,
						children: [
							UIAction(
								title: "Copy", 
								image: UIImage(systemName: "doc.on.doc")
							) { [weak self] _ in
								guard let self else { return }

								UIPasteboard.general.string = self.fetchedResultsController.object(
									at: indexPath
								).sourceURL?.absoluteString
							}
						]
					),
					UIAction(
						title: "Delete",
						image: UIImage(systemName: "trash"),
						attributes: .destructive
					) { [weak self] _ in
						guard let self else { return }
						
						do {
							try Storage.shared.deleteSource(
								for: self.fetchedResultsController.object(at: indexPath)
							)
						} catch {
							UIAlertController.showAlert(
								title: "Failed to delete source", 
								message: error.localizedDescription, 
								on: self
							)
						}
					}
				]
			)
		}
	}
	
	@available(iOS 17.0, *)
	internal override func updateContentUnavailableConfiguration(using state: UIContentUnavailableConfigurationState) {
		super.updateContentUnavailableConfiguration(using: state)
		
		let hasObjects = !(fetchedResultsController.fetchedObjects?.isEmpty ?? true)
		let searchController = navigationItem.searchController
		let searchText = searchController?.searchBar.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
		let isSearching = searchController?.isActive == true && !searchText.isEmpty
		
		if !hasObjects {
			var config: UIContentUnavailableConfiguration
			
			if isSearching {
				config = .search()
				config.text = "No Results"
				config.secondaryText = "No sources matched \"\(searchText)\"."
			} else {
				config = .empty()
				config.image = UIImage(systemName: "square.stack.3d.down.right")
				config.text = "No Sources"
				config.secondaryText = "Add a source to start browsing applications."
			}
			
			contentUnavailableConfiguration = config
		} else {
			contentUnavailableConfiguration = nil
		}
	}
}

extension SourcesViewController: UISearchResultsUpdating {
	
	// MARK: UISearchResultsUpdating
	
	internal func updateSearchResults(for searchController: UISearchController) {
		let text = searchController.searchBar.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
		
		fetchedResultsController.fetchRequest.predicate = text.isEmpty
		? nil
		: NSPredicate(format: "name CONTAINS[cd] %@ OR identifier CONTAINS[cd] %@", text, text)
		
		try? fetchedResultsController.performFetch()
		self.collectionView.animatedReloadData()
		
		if #available(iOS 17.0, *) {
			self.setNeedsUpdateContentUnavailableConfiguration()
		}
	}
}

extension SourcesViewController: @preconcurrency NSFetchedResultsControllerDelegate {
	
	// MARK: NSFetchedResultsControllerDelegate
	
	internal func controllerDidChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
		self.collectionView.animatedReloadData()
		
		if #available(iOS 17.0, *) {
			self.setNeedsUpdateContentUnavailableConfiguration()
		}
	}
}

extension SourcesViewController {
	
	// MARK: Actions
	
	@objc private func shareAllSources() {
		let urls = (fetchedResultsController.fetchedObjects ?? []).compactMap { $0.sourceURL }
		guard !urls.isEmpty else { 
			return 
		}
		
		let activityVC = UIActivityViewController(activityItems: urls, applicationActivities: nil)
		if let popover = activityVC.popoverPresentationController {
			popover.barButtonItem = navigationItem.leftBarButtonItem
		}
		
		present(activityVC, animated: true)
	}
	
	@objc private func showManualAddAlert() {
		let alert = UIAlertController(
			title: "Add Source",
			message: "Add AltSource URL",
			preferredStyle: .alert
		)
		
		alert.addTextField { textField in
			textField.placeholder = "https://apps.altstore.io"
			textField.autocapitalizationType = .words
		}
		
		alert.addAction(UIAlertAction(title: "Confirm", style: .default) { [weak alert] _ in
			guard 
				let text = alert?.textFields?.first?.text?.trimmingCharacters(
					in: .whitespacesAndNewlines
				),
				let url = URL(string: text) 
			else {
				return 
			}
			
			Task {
				do {
					try await importFromURL(url)
				} catch {
					UIAlertController.showAlert(
						title: "Failed to add source", 
						message: error.localizedDescription, 
						on: self
					)
				}
			}
		})
		
		alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
		self.present(alert, animated: true)
	}
}

// MARK: Imports

fileprivate func importFromPaste(_ paste: String?) async throws {
	guard let paste else { return }
	
	let repoURLs = ASDeobfuscator.decode(with: paste).compactMap { URL(string: $0) }
	var failedURLs: [URL] = []
	
	try await withThrowingTaskGroup(of: (URL, Result<ASRepository, Error>).self) { group in
		for url in repoURLs {
			group.addTask {
				do {
					let data = try await SourceRepositoryCache.shared.repository(for: url)
					return (url, .success(data))
				} catch {
					return (url, .failure(error))
				}
			}
		}
		
		for try await (url, result) in group {
			switch result {
			case .success(let data):
				do {
					try await Storage.shared.addSource(url, repository: data)
				} catch {
					failedURLs.append(url)
				}
			case .failure:
				failedURLs.append(url)
			}
		}
	}
	
	try await Storage.shared.saveChanges()
	
	if !failedURLs.isEmpty {
		throw StorageError.batchImportFailed(failedURLs)
	}
}

fileprivate func importFromURL(_ url: URL) async throws {
	let data = try await SourceRepositoryCache.shared.repository(for: url) 
	
	try await Storage.shared.addSource(url, repository: data)
	try await Storage.shared.saveChanges()
}
