//
//  SourceAppViewController.swift
//  Feather
//
//  Created by samsam on 11/25/26.
//

import UIKit
import AltSourceKit

internal final class SourceAppViewController: UICollectionViewController {
	private enum Section: Hashable {
		case info, stats, whatsNew, screenshots, about, details
	}
	
	private enum Item: Hashable {
		case info
		case stats
		case whatsNew
		case screenshot(Int)
		case about
		case detail(title: String, value: String)
	}
	
	internal let app: ASRepository.App
	
	private let whatsNew: (version: String, date: String?, notes: String?)?
	private let screenshotURLs: [URL]
	private let aboutText: String?
	private let statRows: [(title: String, value: String)]
	private let detailRows: [(title: String, value: String)]
	private let sections: [Section]
	
	private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!
	private var expandedItems = Set<Item>()
	private var screenshotAspectRatios: [Int: CGFloat] = [:]
	
	private static let headerHeight: CGFloat = 120
	
	private static let maxContentWidth: CGFloat = 700
	private let headerView = StretchyHeaderView()
	
	internal var headerURL: URL? {
		didSet {
			headerView.configure(with: headerURL)
		}
	}
	
	// MARK: Setup
	
	internal init(app: ASRepository.App) {
		let latest = app.currentAppVersion
		let size = latest?.size.flatMap { Int64(exactly: $0) } ?? app.size
		let date = app.currentDate?.date.mediumFormatted
		
		let phoneScreenshots = app.screenshots?.iPhone ?? []
		let screenshotURLs = phoneScreenshots.isEmpty ? (app.screenshotURLs ?? []) : phoneScreenshots
		
		let aboutText = app.localizedDescription ?? app.description
		
		let whatsNew = app.currentVersion.map {
			(version: $0, date: date, notes: latest?.localizedDescription ?? app.versionDescription)
		}
		
		let statRows = nonEmptyRows([
			("Version", app.currentVersion),
			("Size", size?.formattedBytes()),
			("Category", app.category?.capitalized)
		])
		let detailRows = nonEmptyRows([
			("Developer", app.developer),
			("Bundle ID", app.id),
			("Updated", date)
		])
		
		var sections: [Section] = [.info]
		if !statRows.isEmpty { sections.append(.stats) }
		if !screenshotURLs.isEmpty { sections.append(.screenshots) }
		if whatsNew != nil { sections.append(.whatsNew) }
		if aboutText != nil { sections.append(.about) }
		if !detailRows.isEmpty { sections.append(.details) }
		
		self.app = app
		self.whatsNew = whatsNew
		self.screenshotURLs = screenshotURLs
		self.aboutText = aboutText
		self.statRows = statRows
		self.detailRows = detailRows
		self.sections = sections
		
		super.init(collectionViewLayout: SourceAppViewController.makeLayout(sections: sections))
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		
		self.collectionView.backgroundColor = .systemBackground
		self.collectionView.alwaysBounceVertical = true
		self.collectionView.insertSubview(headerView, at: 0)
		
		if #available(iOS 26.0, *) {
			self.collectionView.topEdgeEffect.style = .soft
		}
		
		self.navigationItem.largeTitleDisplayMode = .never
		setupShareButton()
		
		dataSource = makeDataSource()
		applySnapshot()
	}
	
	internal override func viewDidLayoutSubviews() {
		super.viewDidLayoutSubviews()
		updateHeaderFrame()
	}
	
	internal override func scrollViewDidScroll(_ scrollView: UIScrollView) {
		updateHeaderFrame()
	}

	private func updateHeaderFrame() {
		let restOffset = -collectionView.adjustedContentInset.top
		let y = min(collectionView.contentOffset.y, restOffset)
		headerView.frame = CGRect(x: 0, y: y, width: collectionView.bounds.width, height: Self.headerHeight - y)
	}
	
	private func setupShareButton() {
		guard let url = app.currentDownloadUrl else { return }
		navigationItem.rightBarButtonItem = UIBarButtonItem(
			systemItem: .action,
			primaryAction: UIAction { [weak self] _ in self?.share(url) }
		)
	}
	
	private func share(_ url: URL) {
		let activityController = UIActivityViewController(activityItems: [url], applicationActivities: nil)
		activityController.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
		present(activityController, animated: true)
	}
	
	// MARK: Layout
	
	private static func makeLayout(sections: [Section]) -> UICollectionViewLayout {
		UICollectionViewCompositionalLayout { (index: Int, environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection? in
			let columnInset = max(0, (environment.container.effectiveContentSize.width - maxContentWidth) / 2)
			
			let separator = index != sections.count - 1
			
			let section: NSCollectionLayoutSection
			switch sections[index] {
			case .info:
				section = fullWidthSection(separator: separator)
				section.contentInsets.top = headerHeight
			case .stats:
				section = fullWidthSection(separator: separator)
			case .whatsNew, .about:
				section = fullWidthSection(header: true, separator: separator)
			case .screenshots:
				return screenshotsSection(separator: separator, columnInset: columnInset)
			case .details:
				var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
				configuration.headerMode = .supplementary
				configuration.backgroundColor = .clear
				section = NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
			}
			
			section.contentInsets.leading = columnInset
			section.contentInsets.trailing = columnInset
			return section
		}
	}
	
	private static func headerItem() -> NSCollectionLayoutBoundarySupplementaryItem {
		NSCollectionLayoutBoundarySupplementaryItem(
			layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(48)),
			elementKind: UICollectionView.elementKindSectionHeader,
			alignment: .top
		)
	}
	
	private static func separatorItem() -> NSCollectionLayoutBoundarySupplementaryItem {
		NSCollectionLayoutBoundarySupplementaryItem(
			layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(0.5)),
			elementKind: UICollectionView.elementKindSectionFooter,
			alignment: .bottom
		)
	}
	
	private static func fullWidthSection(header: Bool = false, separator: Bool) -> NSCollectionLayoutSection {
		let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(100))
		let item = NSCollectionLayoutItem(layoutSize: size)
		let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [item])
		
		let section = NSCollectionLayoutSection(group: group)
		section.boundarySupplementaryItems = (header ? [headerItem()] : []) + (separator ? [separatorItem()] : [])
		return section
	}
	
	private static func screenshotsSection(separator: Bool, columnInset: CGFloat) -> NSCollectionLayoutSection {
		let size = NSCollectionLayoutSize(
			widthDimension: .estimated(AppDetailScreenshotCell.height * AppDetailScreenshotCell.placeholderAspectRatio),
			heightDimension: .absolute(AppDetailScreenshotCell.height)
		)
		let item = NSCollectionLayoutItem(layoutSize: size)
		let group = NSCollectionLayoutGroup.horizontal(layoutSize: size, subitems: [item])
		
		let section = NSCollectionLayoutSection(group: group)
		section.orthogonalScrollingBehavior = .continuousGroupLeadingBoundary
		section.interGroupSpacing = 12
		
		section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: columnInset + 20, bottom: 24, trailing: columnInset + 20)

		section.supplementariesFollowContentInsets = false
		
		let boundaryItems = [headerItem()] + (separator ? [separatorItem()] : [])
		boundaryItems.forEach {
			$0.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: columnInset, bottom: 0, trailing: columnInset)
		}
		section.boundarySupplementaryItems = boundaryItems
		return section
	}
	
	// MARK: Data
	
	private func makeDataSource() -> UICollectionViewDiffableDataSource<Section, Item> {
		let app = self.app
		let whatsNewContent = self.whatsNew
		let screenshotURLs = self.screenshotURLs
		let aboutText = self.aboutText
		let statRows = self.statRows
		
		let info = UICollectionView.CellRegistration<AppDetailCell, Item> { cell, _, _ in
			cell.configure(app: app)
		}
		let stats = UICollectionView.CellRegistration<AppDetailStatsCell, Item> { cell, _, _ in
			cell.configure(rows: statRows)
		}
		let whatsNew = UICollectionView.CellRegistration<AppDetailWhatsNewCell, Item> { [weak self] cell, _, _ in
			guard let content = whatsNewContent else { return }
			cell.configure(
				version: content.version,
				date: content.date,
				notes: content.notes,
				isExpanded: self?.expandedItems.contains(.whatsNew) == true
			) { self?.didExpand(.whatsNew) }
		}
		let screenshot = UICollectionView.CellRegistration<AppDetailScreenshotCell, Item> { [weak self] cell, _, item in
			guard case .screenshot(let index) = item else { return }
			cell.configure(url: screenshotURLs[index], aspectRatio: self?.screenshotAspectRatios[index]) { ratio in
				DispatchQueue.main.async { 
					self?.didLoadScreenshot(index, aspectRatio: ratio) 
				}
			}
		}
		let about = UICollectionView.CellRegistration<AppDetailAboutCell, Item> { [weak self] cell, _, _ in
			cell.configure(
				text: aboutText,
				isExpanded: self?.expandedItems.contains(.about) == true
			) { self?.didExpand(.about) }
		}
		let detail = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { cell, _, item in
			guard case .detail(let title, let value) = item else { return }
			var content = UIListContentConfiguration.valueCell()
			content.text = title
			content.secondaryText = value
			content.directionalLayoutMargins.leading = 20
			content.directionalLayoutMargins.trailing = 20
			cell.contentConfiguration = content
		}
		
		let dataSource = UICollectionViewDiffableDataSource<Section, Item>(collectionView: collectionView) { collectionView, indexPath, item in
			switch item {
			case .info:
				return collectionView.dequeueConfiguredReusableCell(using: info, for: indexPath, item: item)
			case .stats:
				return collectionView.dequeueConfiguredReusableCell(using: stats, for: indexPath, item: item)
			case .whatsNew:
				return collectionView.dequeueConfiguredReusableCell(using: whatsNew, for: indexPath, item: item)
			case .screenshot:
				return collectionView.dequeueConfiguredReusableCell(using: screenshot, for: indexPath, item: item)
			case .about:
				return collectionView.dequeueConfiguredReusableCell(using: about, for: indexPath, item: item)
			case .detail:
				return collectionView.dequeueConfiguredReusableCell(using: detail, for: indexPath, item: item)
			}
		}
		
		let header = UICollectionView.SupplementaryRegistration<AppDetailHeaderView>(
			elementKind: UICollectionView.elementKindSectionHeader
		) { [weak self] view, _, indexPath in
			guard let self else { return }
			
			switch self.sections[indexPath.section] {
			case .whatsNew:
				let hasHistory = self.app.versions?.isEmpty == false
				view.configure(title: "What's New", buttonTitle: hasHistory ? "Version History" : nil) { 
					self.navigationController?.pushViewController(SourceAppVersionsViewController(app: app), animated: true)
				}
			case .screenshots:
				view.configure(title: "Screenshots")
			case .details:
				view.configure(title: "Information")
			case .about:
				view.configure(title: "Description")
			case .info, .stats:
				break
			}
		}
		let separator = UICollectionView.SupplementaryRegistration<AppDetailSeparatorView>(
			elementKind: UICollectionView.elementKindSectionFooter
		) { _, _, _ in }
		
		dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
			if kind == UICollectionView.elementKindSectionFooter {
				return collectionView.dequeueConfiguredReusableSupplementary(using: separator, for: indexPath)
			}
			return collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
		}
		
		return dataSource
	}
	
	private func applySnapshot() {
		var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
		snapshot.appendSections(sections)
		
		for section in sections {
			switch section {
			case .info: snapshot.appendItems([.info], toSection: section)
			case .stats: snapshot.appendItems([.stats], toSection: section)
			case .whatsNew: snapshot.appendItems([.whatsNew], toSection: section)
			case .about: snapshot.appendItems([.about], toSection: section)
			case .screenshots:
				snapshot.appendItems(screenshotURLs.indices.map { .screenshot($0) }, toSection: section)
			case .details:
				snapshot.appendItems(detailRows.map { .detail(title: $0.title, value: $0.value) }, toSection: section)
			}
		}
		
		dataSource.apply(snapshot, animatingDifferences: false)
	}
	
	private func didExpand(_ item: Item) {
		expandedItems.insert(item)
		
		var snapshot = dataSource.snapshot()
		snapshot.reconfigureItems([item])
		dataSource.apply(snapshot, animatingDifferences: true)
	}
	
	private func didLoadScreenshot(_ index: Int, aspectRatio: CGFloat) {
		screenshotAspectRatios[index] = aspectRatio
		
		var snapshot = dataSource.snapshot()
		snapshot.reconfigureItems([.screenshot(index)])
		dataSource.apply(snapshot, animatingDifferences: false)
	}
	
	// MARK: Navigation
	
	private func showScreenshots(startingAt index: Int) {
		let carousel = ScreenshotCarouselViewController(urls: screenshotURLs, selectedIndex: index)
		let navigation = UINavigationController(rootViewController: carousel)
		navigation.modalPresentationStyle = .fullScreen
		navigation.overrideUserInterfaceStyle = .dark
		present(navigation, animated: true)
	}
	
	// MARK: UICollectionViewDelegate
	
	internal override func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
		if case .screenshot? = dataSource.itemIdentifier(for: indexPath) { true } else { false }
	}
	
	internal override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
		collectionView.deselectItem(at: indexPath, animated: true)
		
		if case .screenshot(let index)? = dataSource.itemIdentifier(for: indexPath) {
			showScreenshots(startingAt: index)
		}
	}
}

/// Drops pairs whose value is missing or empty.
private func nonEmptyRows(_ pairs: [(String, String?)]) -> [(title: String, value: String)] {
	pairs.compactMap { title, value in
		guard let value, !value.isEmpty else { return nil }
		return (title: title, value: value)
	}
}
