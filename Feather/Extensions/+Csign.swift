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
	internal static func readCertificate(
		certURL: URL,
		provURL: URL,
		password: String?
	) throws -> (csign.Identity, csign.Profile) {
		let cert = csign.readFile(std.string(certURL.path))
		guard cert.ok() else { throw StorageError.certificateInvalid(String(cert.error)) }

		let identity = csign.Identity.fromP12(cert.value, std.string(password ?? ""))
		guard identity.ok() else { throw StorageError.certificateInvalid(String(identity.error)) }

		let provision = csign.readFile(std.string(provURL.path))
		guard provision.ok() else { throw StorageError.certificateInvalid(String(provision.error)) }

		let profile = csign.Profile.load(provision.value)
		guard profile.ok() else { throw StorageError.certificateInvalid(String(profile.error)) }
		guard profile.value.allows(identity.value.certDer()) else {
			throw StorageError.certificateInvalid("The certificate doesn’t match the provisioning profile.")
		}

		return (identity.value, profile.value)
	}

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
