//
//  Preferences.swift
//  Feather
//
//  Created by samsam on 12/18/26.
//

/// A set of user controlled preferences.
@MainActor internal enum Preferences {
	@Preference(key: "Feather.userInterfaceStyle", defaultValue: 0)
	internal static var userInterfaceStyle: Int
	
	// MARK: Signing Options
	
	// Bundle edits
	
	// 0 == default, 1 == adhoc, 2 == modify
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
	
	// 0 == default, unchanged
	@Preference(key: "Feather.signing.forceMinimumRequirement", defaultValue: 0)
	internal static var forceMinimumRequirement: Int
	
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
