//
//  SourceViewController.swift
//  Feather
//
//  Created by samsam on 11/24/26.
//

import UIKit
import CoreData
import Nuke
import AltSourceKit
import ToastView

internal final class SourceViewController: ThemedCollectionViewController {

	internal enum SourceViewControllerType {
		case sources([AltSource])
		case search
	}
	
	private enum Card {
		case news(ASRepository.News)
		case category(AppCategory)
	}
	
	private enum SortOption { 
		case `default`, name, date 
	}
	
	private var currentSortOption: SortOption = .default
	private let type: SourceViewControllerType
	private let category: AppCategory?
	private var sources: [AltSource] = []
	private var repositories: [ASRepository] = []
	private var cards: [Card] = []
	
	private var isLoading = true {
		didSet {
			isLoading ? activityIndicator.startAnimating() : activityIndicator.stopAnimating()
			activityIndicator.isHidden = !isLoading
			
			if #available(iOS 17.0, *) {
				self.setNeedsUpdateContentUnavailableConfiguration()
			}
		}
	}
	
	private var isAscending = true
	
	private var groupedApps: [String: [ASRepository.App]] = [:]
	private var sectionTitles: [String] = []
	private var badgeURLs: [String: URL] = [:]
	private var applyGeneration = 0
	
	private var searchQuery: String {
		self.navigationItem.searchController?.searchBar.text?.trimmingCharacters(
			in: .whitespacesAndNewlines
		) ?? ""
	}
	
	private var visibleCards: [Card] {
		searchQuery.isEmpty ? cards : []
	}
	
	private var appsSectionOffset: Int {
		visibleCards.isEmpty ? 0 : 1
	}
	
	private lazy var fetchedResultsController = Storage.shared.makeFetchedResultsController(
		for: AltSource.self, 
		key: \.name, 
		delegate: self
	)
	
	// MARK: Views
	
	private let activityIndicator: UIActivityIndicatorView = {
		let indicator = UIActivityIndicatorView(style: .large)
		indicator.hidesWhenStopped = true
		indicator.translatesAutoresizingMaskIntoConstraints = false
		return indicator
	}()
	
	// MARK: Setup
	
	internal init(type: SourceViewControllerType, category: AppCategory? = nil) {
		self.type = type
		self.category = category
		if case .sources(let providedSources) = type {
			self.sources = providedSources
		}
		
		weak var controller: SourceViewController?
		super.init(collectionViewLayout: UICollectionViewCompositionalLayout { (index: Int, environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection? in
			guard let controller, controller.isCardsSection(index) else {
				return NSCollectionLayoutSection.adaptiveSection(for: environment)
			}
			return controller.cardsSection(for: environment)
		})
		controller = self
	}
	
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		setupNavigation()
		setupSearchController()
		setupCollectionView()
		setupActivityIndicator()
		updateSortMenu()
		loadContent()
	}
	
	private func setupNavigation() {
		switch type {
		case .sources:
			self.title = sources.count == 1 ? (repositories.first?.name ?? sources.first?.name ?? "Unknown") : "\(sources.count) Sources"
			
			if #available(iOS 16.0, *) {
				configureSourceMenu()
			}
		case .search:
			self.title = category?.title ?? "Search"
			
			if #available(iOS 16.0, *) {
				self.navigationItem.titleMenuProvider = nil
			}
		}
	}
	
	@available(iOS 16.0, *)
	private func configureSourceMenu() {
		guard sources.count == 1, let repo = repositories.first else {
			self.navigationItem.titleMenuProvider = nil
			return
		}
		
		var menuActions: [UIAction] = []
		if let url = repo.website {
			menuActions.append(UIAction(title: "Visit Website", image: UIImage(systemName: "globe")) { _ in UIApplication.shared.open(url) })
		}
		if let url = repo.patreonURL {
			menuActions.append(UIAction(title: "Visit Patreon", image: UIImage(systemName: "dollarsign.circle")) { _ in UIApplication.shared.open(url) })
		}
		
		self.navigationItem.titleMenuProvider = menuActions.isEmpty ? nil : { _ in UIMenu(children: menuActions) }
	}
	
	private func setupSearchController() {
		let searchController = UISearchController(searchResultsController: nil)
		searchController.searchResultsUpdater = self
		searchController.obscuresBackgroundDuringPresentation = false
		searchController.searchBar.placeholder = "Search Apps"
		
		self.navigationItem.searchController = searchController
		self.navigationItem.hidesSearchBarWhenScrolling = false
		self.definesPresentationContext = true
	}
	
	private func setupCollectionView() {
		collectionView.register(AppCell.self, forCellWithReuseIdentifier: AppCell.reuseIdentifier)
		collectionView.register(SourceCell.self, forCellWithReuseIdentifier: SourceCell.reuseIdentifier)
		collectionView.register(NewsCell.self, forCellWithReuseIdentifier: NewsCell.reuseIdentifier)
		collectionView.register(SectionHeaderView.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: SectionHeaderView.reuseIdentifier)
		collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
	}
	
	private func setupActivityIndicator() {
		view.addSubview(activityIndicator)
		NSLayoutConstraint.activate([
			activityIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
			activityIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor)
		])
	}
	
	// MARK: Data
	
	private func loadContent() {
		isLoading = true
		
		switch type {
		case .sources:
			loadRepositoriesContent()
		case .search:
			do {
				try fetchedResultsController.performFetch()
				self.sources = fetchedResultsController.fetchedObjects ?? []
				loadRepositoriesContent()
			} catch {
				isLoading = false
			}
		}
	}
	
	private func loadRepositoriesContent() {
		Task {
			do {
				let fetched = try await withThrowingTaskGroup(of: (Int, ASRepository)?.self) { group in
					for (index, source) in sources.enumerated() {
						guard let url = source.sourceURL else { continue }
						group.addTask {
							do {
								let repo = try await SourceRepositoryCache.shared.repository(for: url)
								return (index, repo)
							} catch {
								return nil
							}
						}
					}
					
					var results: [(Int, ASRepository)] = []
					for try await pair in group {
						if let pair {
							results.append(pair)
						}
					}
					return results.sorted(by: { $0.0 < $1.0 }).map { $0.1 }
				}
				
				let badges: [String: URL] = {
					var map: [String: URL] = [:]
					var seen = Set<String>()
					for repo in fetched {
						for app in repo.apps where seen.insert(app.currentUniqueId).inserted {
							if let icon = repo.currentIconURL { map[app.currentUniqueId] = icon }
						}
					}
					return map
				}()
				
				await MainActor.run {
					self.repositories = fetched
					self.badgeURLs = badges
					self.cards = self.makeCards()
					self.setupNavigation()
					self.applyFilteringAndSorting()
					self.isLoading = false
				}
			} catch {
				await MainActor.run { 
					self.isLoading = false 
				}
			}
		}
	}
	
	private func makeCards() -> [Card] {
		switch type {
		case .search where category == nil:
			return repositories.contains { !$0.apps.isEmpty } ? AppCategory.allCases.map(Card.category) : []
		case .sources where sources.count == 1:
			return (repositories.first?.news ?? []).map(Card.news)
		default:
			return []
		}
	}
	
	// MARK: Filtering
	
	private func updateSortMenu() {
		func action(for option: SortOption, title: String) -> UIAction {
			let isSelected = currentSortOption == option
			let imageName = isSelected ? (isAscending ? "chevron.up" : "chevron.down") : nil
			
			return UIAction(
				title: title,
				image: imageName.flatMap { UIImage(systemName: $0) },
				state: isSelected ? .on : .off
			) { [weak self] _ in
				guard let self else { return }
				
				if self.currentSortOption == option {
					self.isAscending.toggle()
				} else {
					self.currentSortOption = option
					self.isAscending = true
				}
				
				self.applyFilteringAndSorting()
			}
		}
		
		let sortMenu = UIMenu(title: "Sort By", children: [
			action(for: .default, title: "Default"),
			action(for: .name, title: "Name"),
			action(for: .date, title: "Date Added")
		])
		
		navigationItem.rightBarButtonItem = UIBarButtonItem(
			image: UIImage(systemName: "line.3.horizontal.decrease"),
			menu: sortMenu
		)
	}
	
	internal func applyFilteringAndSorting() {
		let query = searchQuery.lowercased()
		let category = category
		let option = currentSortOption
		let ascending = isAscending
		let allRepos = repositories
		applyGeneration += 1
		let generation = applyGeneration
		
		DispatchQueue.global(qos: .userInitiated).async { [weak self] in
			guard let self else { return }
			
			let allApps = allRepos.flatMap { 
				$0.apps 
			}
			
			let filteredApps = allApps.filter { app in
				guard 
					category == nil || 
					app.category?.lowercased() == category?.rawValue 
				else {
					return false
				}
				
				return query.isEmpty ||
				app.currentName.lowercased().contains(query) ||
				(app.currentDescription?.lowercased().contains(query) == true) ||
				(app.developer?.lowercased().contains(query) == true)
			}
			
			var newGroupedApps: [String: [ASRepository.App]] = [:]
			var newSectionTitles: [String] = []
			
			switch option {
			case .default:
				let sectionKey = "All Apps"
				newSectionTitles = [sectionKey]
				newGroupedApps = [sectionKey: ascending ? filteredApps : filteredApps.reversed()]
			case .name:
				let sorted = filteredApps.sorted {
					let comp = $0.currentName.localizedCaseInsensitiveCompare($1.currentName)
					return ascending ? comp == .orderedAscending : comp == .orderedDescending
				}
				newGroupedApps = Dictionary(grouping: sorted) { app in
					let first = app.currentName.trimmingCharacters(in: .whitespacesAndNewlines).first?.uppercased() ?? "#"
					return first.range(of: "[A-Z]", options: .regularExpression) != nil ? first : "#"
				}
				newSectionTitles = newGroupedApps.keys.sorted {
					if $0 == "#" { return false }
					if $1 == "#" { return true }
					return ascending ? $0 < $1 : $0 > $1
				}
			case .date:
				let sorted = filteredApps.sorted {
					let d1 = $0.currentDate?.date ?? .distantPast
					let d2 = $1.currentDate?.date ?? .distantPast
					return ascending ? d1 < d2 : d1 > d2
				}
				var dateForKey: [String: Date] = [:]
				newGroupedApps = Dictionary(grouping: sorted) { app in
					guard let date = app.currentDate?.date else { return "Unknown Date" }
					let key = date.mediumFormatted
					dateForKey[key] = date
					return key
				}
				newSectionTitles = newGroupedApps.keys.sorted {
					if $0 == "Unknown Date" { return false }
					if $1 == "Unknown Date" { return true }
					guard let d1 = dateForKey[$0], let d2 = dateForKey[$1] else { return false }
					return ascending ? d1 > d2 : d1 < d2
				}
			}
			
			DispatchQueue.main.async {
				guard generation == self.applyGeneration else { 
					return
				}
				
				self.groupedApps = newGroupedApps
				self.sectionTitles = newSectionTitles
				
				self.updateSortMenu()
				
				if #available(iOS 17.0, *) {
					self.setNeedsUpdateContentUnavailableConfiguration()
				}
				
				self.collectionView.animatedReloadData()
			}
		}
	}
	
	private func isCardsSection(_ section: Int) -> Bool {
		section == 0 && !visibleCards.isEmpty
	}
	
	private func cardsSection(for environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
		switch type {
		case .sources: .newsSection()
		case .search: .categoriesSection(
				columns: environment.traitCollection.horizontalSizeClass == .compact ? 2 : 4
			)
		}
	}
	
	private func app(at indexPath: IndexPath) -> ASRepository.App {
		groupedApps[sectionTitles[indexPath.section - appsSectionOffset]]![indexPath.item]
	}
	
	private func didSelect(_ card: Card, from sourceView: UIView?) {
		switch card {
		case .news(let news):
			present(NewsViewController(news: news, sourceView: sourceView), animated: true)
		case .category(let category):
			let detailVC = SourceViewController(type: .search, category: category)
			
			if #available(iOS 18.0, *) {
				detailVC.preferredTransition = .zoom { _ in
					return sourceView
				}
			}
			
			self.navigationController?.pushViewController(detailVC, animated: true)
		}
	}
}

extension SourceViewController: UISearchResultsUpdating {
	
	// MARK: UISearchResultsUpdating
	
	internal func updateSearchResults(for searchController: UISearchController) {
		applyFilteringAndSorting()
	}
}

extension SourceViewController: @preconcurrency NSFetchedResultsControllerDelegate {
	
	// MARK: NSFetchedResultsControllerDelegate
	
	internal func controllerDidChangeContent(_ controller: NSFetchedResultsController<any NSFetchRequestResult>) {
		if case .search = type {
			self.sources = fetchedResultsController.fetchedObjects ?? []
			loadRepositoriesContent()
		}
	}
}

extension SourceViewController {
	
	// MARK: Overrides
	
	internal override func numberOfSections(in collectionView: UICollectionView) -> Int {
		sectionTitles.count + appsSectionOffset
	}
	
	internal override func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
		if isCardsSection(section) {
			visibleCards.count
		} else {
			groupedApps[sectionTitles[section - appsSectionOffset]]?.count ?? 0
		}
	}
	
	internal override func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
		if isCardsSection(indexPath.section) {
			return cardCell(at: indexPath)
		}
		
		guard let cell = collectionView.dequeueReusableCell(
			withReuseIdentifier: AppCell.reuseIdentifier,
			for: indexPath
		) as? AppCell else {
			return UICollectionViewCell()
		}
		
		let app = app(at: indexPath)
		let badgeURL = badgeURLs[app.currentUniqueId]
		
		cell.configure(using: app, badgeURL: badgeURL)
		return cell
	}
	
	private func cardCell(at indexPath: IndexPath) -> UICollectionViewCell {
		switch visibleCards[indexPath.item] {
		case .news(let news):
			guard let cell = collectionView.dequeueReusableCell(
				withReuseIdentifier: NewsCell.reuseIdentifier,
				for: indexPath
			) as? NewsCell else {
				return UICollectionViewCell()
			}
			
			cell.configure(with: news)
			return cell
		case .category(let category):
			guard let cell = collectionView.dequeueReusableCell(
				withReuseIdentifier: SourceCell.reuseIdentifier,
				for: indexPath
			) as? SourceCell else {
				return UICollectionViewCell()
			}
			
			cell.configure(symbol: category.symbolName, color: category.color, title: category.title)
			return cell
		}
	}
	
	internal override func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
		guard 
			kind == UICollectionView.elementKindSectionHeader,
			let header = collectionView.dequeueReusableSupplementaryView(
				ofKind: kind,
				withReuseIdentifier: SectionHeaderView.reuseIdentifier,
				for: indexPath
			) as? SectionHeaderView 
		else {
			return UICollectionReusableView()
		}
		
		let sectionTitle = sectionTitles[indexPath.section - appsSectionOffset]
		let headerTitle = currentSortOption == .default
		? "\(groupedApps[sectionTitle]?.count ?? 0) Apps"
		: sectionTitle
		
		header.configure(title: headerTitle)
		return header
	}
	
	internal override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
		collectionView.deselectItem(at: indexPath, animated: true)
		
		if isCardsSection(indexPath.section) {
			didSelect(visibleCards[indexPath.item], from: collectionView.cellForItem(at: indexPath))
			return
		}
		
		let app = app(at: indexPath)
		let detailVC = SourceAppViewController(app: app)
		detailVC.headerURL = badgeURLs[app.currentUniqueId]
		self.navigationController?.pushViewController(detailVC, animated: true)
	}
	
	internal override func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
		guard !isCardsSection(indexPath.section) else {
			return nil
		}
		
		return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
			guard let self else { return nil }
			let app = self.app(at: indexPath)
			
			var actions: [UIAction] = []
			if let url = app.currentDownloadUrl {
				actions.append(UIAction(
					title: "Share", 
					image: UIImage(systemName: "square.and.arrow.up")
				) { [weak self] _ in
					let activityVC = UIActivityViewController(
						activityItems: [url], 
						applicationActivities: nil
					)
					self?.present(activityVC, animated: true)
				})
				
				actions.append(UIAction(
					title: "Copy", 
					image: UIImage(systemName: "doc.on.doc")
				) { _ in
					UIPasteboard.general.string = url.absoluteString
				})
			}
			
			return UIMenu(children: actions)
		}
	}
	
	@available(iOS 17.0, *)
	internal override func updateContentUnavailableConfiguration(using state: UIContentUnavailableConfigurationState) {
		super.updateContentUnavailableConfiguration(using: state)
		
		guard !isLoading else {
			self.contentUnavailableConfiguration = nil
			return
		}
		
		let hasAnyApps = repositories.contains { !$0.apps.isEmpty }
		
		if !hasAnyApps || sectionTitles.isEmpty {
			var config = UIContentUnavailableConfiguration.search()
			if searchQuery.isEmpty {
				config = .empty()
				config.image = UIImage(systemName: "square.stack.3d.down.right")
				config.text = "No Apps Available"
				config.secondaryText = "This source doesn't contain any applications."
			} else {
				config.text = "No Results"
				config.secondaryText = "No apps matched \"\(searchQuery)\"."
			}
			self.contentUnavailableConfiguration = config
		} else {
			self.contentUnavailableConfiguration = nil
		}
	}
}
