//
//  TabBarController.swift
//  Feather
//
//  Created by samsam on 11/23/26.
//

import UIKit

internal final class TabBarController: UITabBarController {
	
	private var didPresentOnboarding = false
	
	// MARK: Setup
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		
		if #available(iOS 18.0, *) {
			self.mode = .tabSidebar
		}
		
		let sources = createNavigation(
			with: "Sources",
			using: UIImage(systemName: {
				if #available(iOS 16.0, *) {
					"globe.desk.fill"
				} else {
					"books.vertical.fill"
				}
			}()),
			controller: SourcesViewController(collectionViewLayout: .gridLayout()),
		)
		
		let library = createNavigation(
			with: "Apps",
			using: UIImage(systemName: "square.grid.2x2.fill"),
			controller: AppsViewController(),
		)
		
		let search = createNavigation(
			with: "Search",
			using: UIImage(systemName: "magnifyingglass"),
			controller: SourceViewController(type: .search)
		)
		
		let settings = createNavigation(
			with: "Settings",
			using: UIImage(systemName: "gearshape.2.fill"),
			controller: SettingsViewController(),
		)
		
		self.setViewControllers([
			sources,
			library,
			search,
			settings,
		], animated: false)
	}
	
	internal override func viewDidAppear(_ animated: Bool) {
		super.viewDidAppear(animated)
		
		guard 
			!didPresentOnboarding, 
			Preferences.showOnboarding 
		else { 
			return
		}
		
		didPresentOnboarding = true

		let nc = OnboardingViewController()
		nc.isModalInPresentation = true
		
		if UIDevice.current.userInterfaceIdiom == .phone {
			nc.modalPresentationStyle = .custom
			nc.transitioningDelegate = self
		}
		
		self.present(nc, animated: true)
	}
	
	private func createNavigation(
		with title: String,
		using image: UIImage?,
		controller: UIViewController
	) -> UIViewController {
		let nc = UINavigationController(rootViewController: controller)
		nc.tabBarItem.title = title
		nc.tabBarItem.image = image
		return nc
	}
}

extension TabBarController: UIViewControllerTransitioningDelegate {
	
	// MARK: UIViewControllerTransitioningDelegate
	
	internal func animationController(forPresented presented: UIViewController, presenting: UIViewController, source: UIViewController) -> UIViewControllerAnimatedTransitioning? {
		SlideTransition(presenting: true)
	}
	
	internal func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
		SlideTransition(presenting: false)
	}
}
