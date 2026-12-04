//
//  ScreenshotCarouselViewController.swift
//  Feather
//
//  Created by samsam on 11/27/26.
//

import UIKit
import Nuke

internal final class ScreenshotCarouselViewController: UIViewController {
	private let urls: [URL]
	private let initialIndex: Int
	private var didShowInitialIndex = false
	private var currentIndex: Int
	
	// MARK: Views
	
	private lazy var collectionView: UICollectionView = {
		let collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
		collectionView.backgroundColor = .systemGroupedBackground
		collectionView.showsHorizontalScrollIndicator = false
		collectionView.alwaysBounceVertical = false
		collectionView.dataSource = self
		return collectionView
	}()
	
	// MARK: Setup
	
	internal init(urls: [URL], selectedIndex: Int) {
		self.urls = urls
		let clamped = min(max(selectedIndex, 0), max(urls.count - 1, 0))
		self.initialIndex = clamped
		self.currentIndex = clamped
		super.init(nibName: nil, bundle: nil)
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		
		view.backgroundColor = .systemGroupedBackground
		
		view.addSubview(collectionView)
		collectionView.translatesAutoresizingMaskIntoConstraints = false
		NSLayoutConstraint.activate([
			collectionView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
			collectionView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
			collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
		])
		
		if #available(iOS 26.0, *) {
			collectionView.topEdgeEffect.style = .soft
		}
		
		self.navigationItem.rightBarButtonItem = UIBarButtonItem(
			systemItem: .done,
			primaryAction: UIAction { [weak self] _ in
				guard let self else { return }
				self.dismiss(animated: true) 
			}
		)
		
		collectionView.register(
			CarouselImageCell.self, 
			forCellWithReuseIdentifier: CarouselImageCell.reuseIdentifier
		)
		
		updateTitle()
	}
	
	internal override func viewDidLayoutSubviews() {
		super.viewDidLayoutSubviews()
		
		guard collectionView.bounds.size != .zero, !didShowInitialIndex, !urls.isEmpty else { return }
		didShowInitialIndex = true
		
		collectionView.scrollToItem(
			at: IndexPath(item: initialIndex, section: 0),
			at: .centeredHorizontally,
			animated: false
		)
	}
	
	internal override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
		super.viewWillTransition(to: size, with: coordinator)
		
		let targetIndex = currentIndex
		coordinator.animate(alongsideTransition: { [weak self] _ in
			guard let self, !self.urls.isEmpty else { return }
			self.collectionView.collectionViewLayout.invalidateLayout()
			self.collectionView.scrollToItem(
				at: IndexPath(item: targetIndex, section: 0),
				at: .centeredHorizontally,
				animated: false
			)
		})
	}
	
	private func makeLayout() -> UICollectionViewCompositionalLayout {
		let itemSize = NSCollectionLayoutSize(
			widthDimension: .fractionalWidth(1.0),
			heightDimension: .fractionalHeight(1.0)
		)
		let item = NSCollectionLayoutItem(layoutSize: itemSize)
		
		let groupSize = NSCollectionLayoutSize(
			widthDimension: .fractionalWidth(0.82),
			heightDimension: .fractionalHeight(1.0)
		)
		let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, subitems: [item])
		
		let section = NSCollectionLayoutSection(group: group)
		section.orthogonalScrollingBehavior = .groupPagingCentered
		section.interGroupSpacing = 16
		section.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 0, bottom: 20, trailing: 0)
		
		section.visibleItemsInvalidationHandler = { [weak self] visibleItems, offset, environment in
			guard let self, self.didShowInitialIndex else { return }
			let centerX = offset.x + environment.container.contentSize.width / 2.0
			
			if let closest = visibleItems.min(by: { abs($0.frame.midX - centerX) < abs($1.frame.midX - centerX) }),
			   self.currentIndex != closest.indexPath.item {
				self.currentIndex = closest.indexPath.item
				self.updateTitle()
			}
		}
		
		return UICollectionViewCompositionalLayout(section: section)
	}
	
	private func updateTitle() {
		navigationItem.title = "\(currentIndex + 1) of \(urls.count)"
	}
}

extension ScreenshotCarouselViewController: UICollectionViewDataSource {
	
	// MARK: UICollectionViewDataSource
	
	internal func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
		urls.count
	}
	
	internal func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
		guard let cell = collectionView.dequeueReusableCell(
			withReuseIdentifier: CarouselImageCell.reuseIdentifier,
			for: indexPath
		) as? CarouselImageCell else {
			return UICollectionViewCell()
		}
		
		cell.configure(url: urls[indexPath.item])
		return cell
	}
}
