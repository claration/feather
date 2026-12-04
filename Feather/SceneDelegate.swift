//
//  AppDelegate.swift
//  Feather
//
//  Created by samsam on 11/23/26.
//

import UIKit

internal final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
	internal var window: UIWindow?
	
	internal func scene(
		_ scene: UIScene,
		willConnectTo session: UISceneSession,
		options connectionOptions: UIScene.ConnectionOptions
	) {
		guard let windowScene = scene as? UIWindowScene else { 
			return 
		}
		
		let window = UIWindow(windowScene: windowScene)
		window.rootViewController = TabBarController()
		
		if 
			let data = UserDefaults.standard.data(forKey: "Feather.userTintColor"),
			let color = try? NSKeyedUnarchiver.unarchivedObject(ofClass: UIColor.self, from: data) 
		{
			window.tintColor = color
		} else {
			window.tintColor = UIColor(red: 132/255.0, green: 142/255.0, blue: 249/255.0, alpha: 1.0)
		}
		
		window.overrideUserInterfaceStyle = UIUserInterfaceStyle(
			rawValue: UserDefaults.standard.integer(forKey: "Feather.userInterfaceStyle")
		) ?? .unspecified
		
		window.makeKeyAndVisible()
		
		self.window = window
	}
}
