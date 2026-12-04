//
//  ThemedTableViewController.swift
//  Feather
//
//  Created by samsam on 11/23/26.
//

import UIKit

internal class ThemedCollectionViewController: UICollectionViewController {
	private var overwrittenTraitCollection: Bool = false
		
	internal init() {
		let initialLayout = UICollectionViewLayout.adaptiveLayout(for: UITraitCollection.current)
		super.init(collectionViewLayout: initialLayout)
	}
	
	internal override init(collectionViewLayout layout: UICollectionViewLayout) {
		super.init(collectionViewLayout: layout)
		overwrittenTraitCollection = true
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
		
	internal override func viewDidLoad() {
		super.viewDidLoad()
		
		#if os(iOS)
		if self.navigationController?.viewControllers.first === self {
			self.navigationItem.largeTitleDisplayMode = .always
			self.navigationController?.navigationBar.prefersLargeTitles = true
		} else {
			self.navigationItem.largeTitleDisplayMode = .never
		}
		#endif
		
		self.collectionView.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "CollectionCell")
		self.collectionView.backgroundView = UIView()
	}
	
	internal override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
		super.traitCollectionDidChange(previousTraitCollection)
		
		guard
			!overwrittenTraitCollection,
			self.traitCollection.horizontalSizeClass != previousTraitCollection?.horizontalSizeClass
		else { 
			return 
		}

		self.collectionView.setCollectionViewLayout(.adaptiveLayout(for: traitCollection), animated: true)
	}
}

extension UICollectionViewLayout {
	fileprivate static func adaptiveLayout(for traitCollection: UITraitCollection) -> UICollectionViewLayout {
		switch traitCollection.horizontalSizeClass {
		case .compact:
			compactLayout()
		default:
			gridLayout()
		}
	}
	
	fileprivate static func compactLayout() -> UICollectionViewLayout {
		UICollectionViewCompositionalLayout.list(using: .compact)
	}
	
	internal static func gridLayout() -> UICollectionViewLayout {
		UICollectionViewCompositionalLayout(section: .gridSection())
	}
}

extension UICollectionLayoutListConfiguration {
	fileprivate static var compact: UICollectionLayoutListConfiguration {
		var configuration = UICollectionLayoutListConfiguration(appearance: .grouped)
		configuration.headerMode = .supplementary
		return configuration
	}
}

extension NSCollectionLayoutSection {
	internal static func adaptiveSection(for environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
		switch environment.traitCollection.horizontalSizeClass {
		case .compact:
			.list(using: .compact, layoutEnvironment: environment)
		default:
			.gridSection()
		}
	}
	
	fileprivate static func gridSection() -> NSCollectionLayoutSection {
		let itemSize = NSCollectionLayoutSize(
			widthDimension: .fractionalWidth(1.0), 
			heightDimension: .estimated(78)
		)
		let item = NSCollectionLayoutItem(layoutSize: itemSize)
		
		let groupSize = NSCollectionLayoutSize(
			widthDimension: .fractionalWidth(1.0), 
			heightDimension: .estimated(78)
		)
		
		let group = NSCollectionLayoutGroup.horizontal(
			layoutSize: groupSize,
			subitem: item,
			count: 2
		)
		
		group.edgeSpacing = NSCollectionLayoutEdgeSpacing(leading: .none, top: .fixed(4), trailing: .none, bottom: .fixed(4))
		group.interItemSpacing = .fixed(12)
		
		let section = NSCollectionLayoutSection(group: group)
		section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16)
		return section
	}
	
	internal static func newsSection() -> NSCollectionLayoutSection {
		let size = NSCollectionLayoutSize(
			widthDimension: .absolute(NewsCell.size.width),
			heightDimension: .absolute(NewsCell.size.height)
		)
		let group = NSCollectionLayoutGroup.horizontal(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)])
		
		let section = NSCollectionLayoutSection(group: group)
		section.orthogonalScrollingBehavior = .continuousGroupLeadingBoundary
		section.interGroupSpacing = 12
		section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16)
		return section
	}
	
	internal static func categoriesSection(columns: Int) -> NSCollectionLayoutSection {
		let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(96))
		let group = NSCollectionLayoutGroup.horizontal(
			layoutSize: size,
			subitem: NSCollectionLayoutItem(layoutSize: size),
			count: columns
		)
		group.interItemSpacing = .fixed(12)
		
		let section = NSCollectionLayoutSection(group: group)
		section.interGroupSpacing = 12
		section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16)
		return section
	}
}
