//
//  Storage+Secrets.swift
//  OrbisSign
//
//  Moves certificate passwords from Core Data into the Keychain.
//  Based on Feather by Samara (GPL-3.0). Modified for OrbisSign.
//

import Foundation

extension Storage {
	private static let _certificatePasswordPrefix = "cert-password."

	/// Returns the p12 password for a certificate. New records keep it in the Keychain.
	func password(for cert: CertificatePair) -> String {
		guard let uuid = cert.uuid else { return cert.password ?? "" }
		if let stored = KeychainStore.get("\(Self._certificatePasswordPrefix)\(uuid)") {
			return stored
		}
		return cert.password ?? ""
	}

	/// Stores the p12 password for a certificate in the Keychain.
	func storePassword(_ password: String, for cert: CertificatePair) {
		guard let uuid = cert.uuid else { return }
		KeychainStore.set(password, for: "\(Self._certificatePasswordPrefix)\(uuid)")
	}

	/// Removes stored secrets for a certificate.
	func deleteSecrets(for cert: CertificatePair) {
		guard let uuid = cert.uuid else { return }
		KeychainStore.delete("\(Self._certificatePasswordPrefix)\(uuid)")
	}

	/// Moves legacy Core Data passwords into the Keychain once after launch.
	func migratePasswordsToKeychainIfNeeded() {
		let migrationKey = "Orbis.didMigratePasswordsToKeychain"
		guard !UserDefaults.standard.bool(forKey: migrationKey) else { return }

		var didChange = false
		for cert in getAllCertificates() {
			guard let uuid = cert.uuid else { continue }
			if let legacy = cert.password, !legacy.isEmpty {
				KeychainStore.set(legacy, for: "\(Self._certificatePasswordPrefix)\(uuid)")
				cert.password = nil
				didChange = true
			}
		}

		if didChange {
			try? context.save()
		}
		UserDefaults.standard.set(true, forKey: migrationKey)
	}
}
