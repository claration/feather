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

@propertyWrapper
internal struct Preference<Value> {
	internal typealias Callback = (Value) -> Void

	internal let key: String
	internal let defaultValue: Value
	internal let callback: Callback?

	internal init(key: String, defaultValue: Value, callback: Callback? = nil) {
		self.key = key
		self.defaultValue = defaultValue
		self.callback = callback
	}
	
	internal var wrappedValue: Value {
		get {
			return UserDefaults.standard.object(forKey: key) as? Value ?? defaultValue
		}
		set {
			UserDefaults.standard.set(newValue, forKey: key)
			callback?(newValue)
		}
	}
}
