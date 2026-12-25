//
//  Preferences+propertyWrappers.swift
//  Feather
//
//  Created by samsam on 12/18/26.
//

import Foundation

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
