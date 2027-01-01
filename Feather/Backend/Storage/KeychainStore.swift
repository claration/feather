//
//  KeychainStore.swift
//  OrbisSign
//
//  Small Keychain wrapper for secrets that must not live in plain files or logs.
//  Based on Feather by Samara (GPL-3.0). Modified for OrbisSign.
//

import Foundation
import Security

enum KeychainStore {
	private static let service = "com.orbissign.secrets"

	/// Stores or updates a string value for a key. Values stay on this device.
	@discardableResult
	static func set(_ value: String, for key: String) -> Bool {
		guard let data = value.data(using: .utf8) else { return false }

		let baseQuery: [String: Any] = [
			kSecClass as String: kSecClassGenericPassword,
			kSecAttrService as String: service,
			kSecAttrAccount as String: key
		]

		let attributes: [String: Any] = [
			kSecValueData as String: data,
			kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
		]

		let status = SecItemCopyMatching(baseQuery as CFDictionary, nil)
		if status == errSecSuccess {
			return SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary) == errSecSuccess
		}

		var addQuery = baseQuery
		for (key, value) in attributes {
			addQuery[key] = value
		}
		return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
	}

	/// Reads a stored string value. Returns nil when no value exists.
	static func get(_ key: String) -> String? {
		let query: [String: Any] = [
			kSecClass as String: kSecClassGenericPassword,
			kSecAttrService as String: service,
			kSecAttrAccount as String: key,
			kSecReturnData as String: true,
			kSecMatchLimit as String: kSecMatchLimitOne
		]

		var result: AnyObject?
		let status = SecItemCopyMatching(query as CFDictionary, &result)
		guard status == errSecSuccess, let data = result as? Data else { return nil }
		return String(data: data, encoding: .utf8)
	}

	static func delete(_ key: String) {
		let query: [String: Any] = [
			kSecClass as String: kSecClassGenericPassword,
			kSecAttrService as String: service,
			kSecAttrAccount as String: key
		]
		SecItemDelete(query as CFDictionary)
	}

	/// Deletes every secret owned by OrbisSign.
	static func deleteAll() {
		let query: [String: Any] = [
			kSecClass as String: kSecClassGenericPassword,
			kSecAttrService as String: service
		]
		SecItemDelete(query as CFDictionary)
	}
}
