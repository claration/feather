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
}
