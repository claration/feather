//
//  TabBarController.swift
//  Feather
//
//  Created by samsam on 11/23/26.
//

import UIKit

internal final class TabBarController: UITabBarController {
	
	private func createNavigation(
		with title: String,
		using image: UIImage?,
		controller: UIViewController
	) -> UIViewController {
		let n = UINavigationController(rootViewController: controller)
		n.tabBarItem.title = title
		n.tabBarItem.image = image
		return n
	}
	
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
}
