//
//  Preferences.swift
//  Feather
//
//  Created by samsam on 12/18/26.
//

import CsignKit

/// A set of user controlled preferences.
@MainActor internal enum Preferences {
	
	// MARK: Appearance
	
	@Preference(key: "Feather.userInterfaceStyle", defaultValue: 0)
	internal static var userInterfaceStyle: Int
	
	@Preference(key: "Feather.shouldTintIcons", defaultValue: false)
	internal static var shouldTintIcons: Bool
	
	@Preference(key: "Feather.shouldChangeIconsBasedOffStyle", defaultValue: false)
	internal static var shouldChangeIconsBasedOffStyle: Bool
	
	@Preference(key: "Feather.storeCellAppearance", defaultValue: 0)
	internal static var storeCellAppearance: Int
	
	// WHY IS THIS A STRING.
	@Preference(key: "Feather.userTintColor", defaultValue: "#848ef9")
	internal static var userTintColor: String
	
	// MARK: Certificates
	
	// WHY IS THIS LOWERCASE.
	@Preference(key: "feather.selectedCert", defaultValue: 0)
	internal static var selectedCert: Int
	
	// MARK: Installation
	
	@Preference(key: "Feather.installationMethod", defaultValue: 0)
	internal static var installationMethod: Int
	
	@Preference(key: "Feather.ipFix", defaultValue: false)
	internal static var forceLocalhostAddress: Bool
	
	@Preference(key: "Feather.serverMethod", defaultValue: 1)
	internal static var serverMethod: Int
	
	@Preference(key: "Feather.installation.__remoteUrl", defaultValue: "https://api.palera.in")
	internal static var __serverRemoteUrl: String
	
	// MARK: Archive
	
	@Preference(key: "Feather.compressionLevel", defaultValue: 0)
	internal static var compressionLevel: Int
	
	// MARK: Onboarding
	
	@Preference(key: "Feather.showOnboarding", defaultValue: true)
	internal static var showOnboarding: Bool
	
	// MARK: Apps
	
	@Preference(key: "Feather.apps.__showBundles", defaultValue: false)
	internal static var __showBundles: Bool
	
	// MARK: Signing Options
	
	// Bundle edits
	
	// TODO: 0 == default, 1 == adhoc, 2 == modify
	@Preference(key: "Feather.signing.signingType", defaultValue: 0)
	internal static var signingType: Int

	@Preference(key: "Feather.signing.removeWatch", defaultValue: false)
	internal static var removeWatch: Bool

	@Preference(key: "Feather.signing.removeExtensions", defaultValue: false)
	internal static var removeExtensions: Bool

	@Preference(key: "Feather.signing.embedProfiles", defaultValue: true)
	internal static var embedProfiles: Bool

	@Preference(key: "Feather.signing.mergeEntitlements", defaultValue: false)
	internal static var mergeEntitlements: Bool

	@Preference(key: "Feather.signing.injectExtensions", defaultValue: false)
	internal static var injectExtensions: Bool

	@Preference(key: "Feather.signing.fixSlices", defaultValue: false)
	internal static var fixSlices: Bool
	
	// 0 == default, unchanged
	@Preference(key: "Feather.signing.forceSdkVersion", defaultValue: 0)
	internal static var forceSdkVersion: Int
	
	@Preference(key: "Feather.signing.forceEllekitInsteadOfSubstrate", defaultValue: false)
	internal static var forceEllekitInsteadOfSubstrate: Bool
	
	// Info.plist edits
	
	@Preference(key: "Feather.signing.forceMinimumRequirement", defaultValue: false)
	internal static var forceMinimumRequirement: Bool
	
	@Preference(key: "Feather.signing.forceFilesSharing", defaultValue: 0)
	internal static var forceFilesSharing: Int
	
	@Preference(key: "Feather.signing.forceItunesFilesSharing", defaultValue: 0)
	internal static var forceItunesFilesSharing: Int
	
	@Preference(key: "Feather.signing.forceProMotion", defaultValue: 0)
	internal static var forceProMotion: Int
	
	@Preference(key: "Feather.signing.forceGameMode", defaultValue: 0)
	internal static var forceGameMode: Int
	
	@Preference(key: "Feather.signing.forceIpadFullscreen", defaultValue: 0)
	internal static var forceIpadFullscreen: Int
	
	@Preference(key: "Feather.signing.removeUrlSchemes", defaultValue: false)
	internal static var removeUrlSchemes: Bool
}

// MARK: Csign

extension csign.SignOptions {
	@MainActor internal static var defaults: csign.SignOptions {
		var options = csign.SignOptions()
		options.removeWatch = Preferences.removeWatch
		options.removeExtensions = Preferences.removeExtensions
		options.embedProfiles = Preferences.embedProfiles
		options.mergeEntitlements = Preferences.mergeEntitlements
		options.injectExtensions = Preferences.injectExtensions
		options.fixSlices = Preferences.fixSlices
		options.forceSdkVersion = Preferences.forceSdkVersion
		options.forceMinimumRequirement = Preferences.forceMinimumRequirement
		options.forceFilesSharing = Preferences.forceFilesSharing
		options.forceItunesFilesSharing = Preferences.forceItunesFilesSharing
		options.forceProMotion = Preferences.forceProMotion
		options.forceGameMode = Preferences.forceGameMode
		options.forceIpadFullscreen = Preferences.forceIpadFullscreen
		options.removeUrlSchemes = Preferences.removeUrlSchemes
		// TODO: do something with this
		options.setLogCallback { @Sendable message in
			print("[csign] \(String(message))")
		}
		return options
	}

	internal var forceSdkVersion: Int {
		get { Int(sdkVersion >> 16) }
		set { sdkVersion = UInt32(UInt16(exactly: newValue) ?? 0) << 16 }
	}

	internal var forceMinimumRequirement: Bool {
		get {
			guard let edit = self[plistEdit: "MinimumOSVersion"] else { return false }
			return !edit.remove && edit.value.type == .String && String(edit.value.s) == "7.0"
		}
		set {
			self[plistEdit: "MinimumOSVersion"] = newValue
				? .set(std.string("MinimumOSVersion"), csign.Value(std.string("7.0")))
				: nil
		}
	}

	internal var forceFilesSharing: Int {
		get { self[plistFlag: "UISupportsDocumentBrowser"] }
		set { self[plistFlag: "UISupportsDocumentBrowser"] = newValue }
	}

	internal var forceItunesFilesSharing: Int {
		get { self[plistFlag: "UIFileSharingEnabled"] }
		set { self[plistFlag: "UIFileSharingEnabled"] = newValue }
	}

	internal var forceProMotion: Int {
		get { self[plistFlag: "CADisableMinimumFrameDurationOnPhone"] }
		set { self[plistFlag: "CADisableMinimumFrameDurationOnPhone"] = newValue }
	}

	internal var forceGameMode: Int {
		get { self[plistFlag: "GCSupportsGameMode"] }
		set { self[plistFlag: "GCSupportsGameMode"] = newValue }
	}

	internal var forceIpadFullscreen: Int {
		get { self[plistFlag: "UIRequiresFullScreen"] }
		set { self[plistFlag: "UIRequiresFullScreen"] = newValue }
	}

	internal var removeUrlSchemes: Bool {
		get { self[plistEdit: "CFBundleURLTypes"]?.remove == true }
		set { self[plistEdit: "CFBundleURLTypes"] = newValue ? .del(std.string("CFBundleURLTypes")) : nil }
	}

	private subscript(plistFlag key: String) -> Int {
		get {
			guard let edit = self[plistEdit: key], !edit.remove, edit.value.type == .Bool else { return 0 }
			return edit.value.i != 0 ? 1 : 2
		}
		set {
			self[plistEdit: key] = switch newValue {
			case 1, 2: .set(std.string(key), csign.Value(newValue == 1))
			default: nil
			}
		}
	}

	private subscript(plistEdit key: String) -> csign.PlistEdit? {
		get { infoEdits.last { String($0.path) == key } }
		set {
			infoEdits = .init(infoEdits.filter { String($0.path) != key })
			if let newValue { infoEdits.push_back(newValue) }
		}
	}
}
