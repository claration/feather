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
	
	@Preference(key: "Feather.installation.remoteUrl", defaultValue: "https://api.palera.in")
	internal static var serverRemoteUrl: String
	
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
	
	@Preference(key: "Feather.signing.forceFilesSharing", defaultValue: false)
	internal static var forceFilesSharing: Bool
	
	@Preference(key: "Feather.signing.forceItunesFilesSharing", defaultValue: false)
	internal static var forceItunesFilesSharing: Bool
	
	@Preference(key: "Feather.signing.forceProMotion", defaultValue: false)
	internal static var forceProMotion: Bool
	
	@Preference(key: "Feather.signing.forceGameMode", defaultValue: false)
	internal static var forceGameMode: Bool
	
	@Preference(key: "Feather.signing.forceIpadFullscreen", defaultValue: false)
	internal static var forceIpadFullscreen: Bool
	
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
		get { self[plistFlag: "MinimumOSVersion", .string("7.0")] }
		set { self[plistFlag: "MinimumOSVersion", .string("7.0")] = newValue }
	}

	internal var forceFilesSharing: Bool {
		get { self[plistFlag: "UISupportsDocumentBrowser"] }
		set { self[plistFlag: "UISupportsDocumentBrowser"] = newValue }
	}

	internal var forceItunesFilesSharing: Bool {
		get { self[plistFlag: "UIFileSharingEnabled"] }
		set { self[plistFlag: "UIFileSharingEnabled"] = newValue }
	}

	internal var forceProMotion: Bool {
		get { self[plistFlag: "CADisableMinimumFrameDurationOnPhone"] }
		set { self[plistFlag: "CADisableMinimumFrameDurationOnPhone"] = newValue }
	}

	internal var forceGameMode: Bool {
		get { self[plistFlag: "GCSupportsGameMode"] }
		set { self[plistFlag: "GCSupportsGameMode"] = newValue }
	}

	internal var forceIpadFullscreen: Bool {
		get { self[plistFlag: "UIRequiresFullScreen"] }
		set { self[plistFlag: "UIRequiresFullScreen"] = newValue }
	}

	internal var removeUrlSchemes: Bool {
		get { self[plistFlag: "CFBundleURLTypes", .remove] }
		set { self[plistFlag: "CFBundleURLTypes", .remove] = newValue }
	}

	private enum _PlistAction {
		case bool(Bool)
		case string(String)
		case remove
	}

	private subscript(plistFlag key: String, _ action: _PlistAction = .bool(true)) -> Bool {
		get {
			guard let edit = infoEdits.last(where: { String($0.path) == key }) else { 
				return false 
			}

			switch action {
			case .bool(let value):
				return !edit.remove && edit.value.type == .Bool && (edit.value.i != 0) == value
			case .string(let value):
				return !edit.remove && edit.value.type == .String && String(edit.value.s) == value
			case .remove:
				return edit.remove
			}
		}
		set {
			guard self[plistFlag: key, action] != newValue else { 
				return 
			}

			let remaining = infoEdits.filter { 
				String($0.path) != key 
			}
			
			infoEdits = .init()
			for edit in remaining {
				infoEdits.push_back(edit)
			}

			guard newValue else { return }
			let path = std.string(key)
			switch action {
			case .bool(let value):
				infoEdits.push_back(csign.PlistEdit.set(path, csign.Value(value)))
			case .string(let value):
				infoEdits.push_back(csign.PlistEdit.set(path, csign.Value(std.string(value))))
			case .remove:
				infoEdits.push_back(csign.PlistEdit.del(path))
			}
		}
	}
}
