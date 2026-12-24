//
//  AppDelegate.swift
//  Feather
//
//  Created by samsam on 11/23/26.
//

import UIKit

internal final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
	internal var window: UIWindow?
	private var importing = Set<URL>()
	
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
			rawValue: Preferences.userInterfaceStyle
		)!
		
		window.makeKeyAndVisible()
		
		self.window = window
		handleURLs(connectionOptions.urlContexts.map(\.url))
	}

	internal func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
		handleURLs(URLContexts.map(\.url))
	}

	internal func sceneDidBecomeActive(_ scene: UIScene) {
		guard let urls = try? FileManager.default.contentsOfDirectory(
			at: FileManager.default.imports,
			includingPropertiesForKeys: nil,
			options: .skipsHiddenFiles
		) else {
			return
		}
		
		importFiles(urls)
	}
	
	
	private func handleURLs(_ urls: [URL]) {
		for url in urls where url.scheme?.lowercased() == "feather" {
			if let url = url.validatedScheme(after: "/source/") {
				Task {
					do {
						try await importFromURL(url)
					} catch {
						print(error)
					}
				}
			} else if let url = url.validatedScheme(after: "/install/") {
				Task {
					await DownloadTaskManager.shared.startDownload(
						uniqueID: AppsViewController.reuseIdentifier,
						from: url
					)
				}
			}
		}

		importFiles(urls)
	}

	private func importFiles(_ urls: [URL]) {
		let files = urls.filter {
			$0.isFileURL && ["ipa", "tipa"]
				.contains($0.pathExtension.lowercased()) && importing.insert($0)
				.inserted
		}
		
		guard !files.isEmpty else { 
			return 
		}

		Task {
			for file in files {
				defer { 
					importing.remove(file) 
				}
				
				do {
					try Storage.shared.addImported(fileURL: file)
				} catch {
					print(error)
				}
			}
		}
	}
}

extension URL {
	fileprivate func validatedScheme(after marker: String) -> URL? {
		guard let range = absoluteString.range(of: marker) else { 
			return nil
		}
		
		let path = String(absoluteString[range.upperBound...])
		
		guard path.hasPrefix("https://") else {
			return nil
		}
		
		return URL(string: path)
	}
}
