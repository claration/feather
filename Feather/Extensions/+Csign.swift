//
//  +Csign.swift
//  Feather
//
//  Created by samsam on 12/19/26.
//

import CsignKit
import Foundation
import UIKit

extension csign {
	internal static func readAppInfo(
		at url: URL,
		withIcon: Bool = true,
		withEmbeddedBundles: Bool = false
	) throws -> csign.AppInfo {
		var ipa = csign.Package.open(std.string(url.relativePath))
		guard ipa.ok() else {
			throw StorageError.appUnreadable(String(ipa.error))
		}

		let info = csign.readAppInfo(&ipa.value, withIcon, withEmbeddedBundles)
		guard info.ok() else {
			throw StorageError.appUnreadable(String(info.error))
		}

		return info.value
	}
}

extension csign.AppInfo {
	internal var iconImage: UIImage? {
		UIImage(data: Data(icon)) ?? UIImage(named: "App_Unknown")
	}
}

extension csign.SignOptions {
	@MainActor internal static var defaults: csign.SignOptions {
		var options = csign.SignOptions()
		options.removeWatch = Preferences.removeWatch
		options.removeExtensions = Preferences.removeExtensions
		options.embedProfiles = Preferences.embedProfiles
		options.mergeEntitlements = Preferences.mergeEntitlements
		options.injectExtensions = Preferences.injectExtensions
		options.fixSlices = Preferences.fixSlices
		return options
	}
}
