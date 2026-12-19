//
//  AppDelegate.swift
//  Feather
//
//  Created by samsam on 5/25/26.
//

import UIKit
import Nuke

@main

internal final class AppDelegate: UIResponder, UIApplicationDelegate {	
	internal func application(
		_ application: UIApplication,
		didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
	) -> Bool {
//		#warning("TODO: move this to a better spot, like pairing screen")
//		UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
//			if granted {
//				print("Notification permission granted.")
//			} else if let error = error {
//				print("Notification permission error: \(error)")
//			}
//		}
		
		[
			FileManager.default.archives,
			FileManager.default.certificates,
			FileManager.default.signed,
			FileManager.default.unsigned
		].forEach { url in
			if !FileManager.default.fileExists(atPath: url.path) {
				try? FileManager.default.createDirectory(
					at: url, 
					withIntermediateDirectories: true, 
					attributes: nil
				)
			}
		}
		
		DataLoader.sharedUrlCache.diskCapacity = 0
		ImagePipeline.shared = ImagePipeline {
			let dataLoader: DataLoader = {
				let config = URLSessionConfiguration.default
				config.urlCache = nil
				return DataLoader(configuration: config)
			}()
			
			let dataCache = try? DataCache(name: "\(Bundle.main.bundleIdentifier!).datacache")
			let imageCache = Nuke.ImageCache()
			
			dataCache?.sizeLimit = 500 * 1024 * 1024
			imageCache.costLimit = 100 * 1024 * 1024
			
			$0.dataCache = dataCache
			$0.imageCache = imageCache
			$0.dataLoader = dataLoader
			$0.dataCachePolicy = .automatic
			$0.isStoringPreviewsInMemoryCache = false
		}
		
		return true
	}
	
	internal func application(
		_ application: UIApplication,
		configurationForConnecting connectingSceneSession: UISceneSession,
		options: UIScene.ConnectionOptions
	) -> UISceneConfiguration {
		let config = UISceneConfiguration(
			name: "Default Configuration",
			sessionRole: connectingSceneSession.role
		)
		config.delegateClass = SceneDelegate.self
		return config
	}
	
#warning("TODO: support importing files, use shareextension")
}
