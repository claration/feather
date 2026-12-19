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
}
