//
//  UIApplication+exitAndSuspend.swift
//  Loader
//
//  Created by samara on 13.03.2025.
//

import class UIKit.UIApplication

extension UIApplication {
	
	/// Exit the application after an operation is complete
	internal func suspend() {
		CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
		self.perform(#selector(NSXPCConnection.suspend))
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
			exit(0)
		}
	}
	
	/// Exits the application and reopens
	internal func suspendAndReopen() {
		suspend()
		LSApplicationWorkspace.default().openApplication(
			withBundleID: Bundle.main.bundleIdentifier!
		)
	}
}
