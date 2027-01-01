//
//  ZsignHandler.swift
//  Feather
//
//  Created by samara on 17.04.2025.
//

import Foundation
import Zsign
import ZsignC
import UIKit

final class ZsignHandler {
	var hadError: Error?
	
	private var _appUrl: URL
	private var _options: Options
	private var _certificate: CertificatePair?
	
	init(
		appUrl: URL,
		options: Options = OptionsManager.shared.options,
		cert: CertificatePair? = nil
	) {
		self._appUrl = appUrl
		self._options = options
		self._certificate = cert
	}
	
	func disinject() async throws {
		guard !_options.disInjectionFiles.isEmpty else {
			return
		}
		
		let bundle = Bundle(url: _appUrl)
		let execPath = _appUrl.appendingPathComponent(bundle?.exec ?? "").relativePath
		
		if !Zsign.removeDylibs(appExecutable: execPath, using: _options.disInjectionFiles) {
			throw SigningFileHandlerError.disinjectFailed
		}
	}
	
	func sign() async throws {
		guard let cert = _certificate else {
			throw SigningFileHandlerError.missingCertifcate
		}

		guard
			let provisionPath = Storage.shared.getFile(.provision, from: cert)?.path,
			FileManager.default.fileExists(atPath: provisionPath)
		else {
			throw SigningFileHandlerError.missingProvisioningProfile
		}

		guard
			let p12Path = Storage.shared.getFile(.certificate, from: cert)?.path,
			FileManager.default.fileExists(atPath: p12Path)
		else {
			throw SigningFileHandlerError.missingCertificateFile
		}

		let password = Storage.shared.password(for: cert)
		guard p12_password_check(p12Path, password) else {
			throw SigningFileHandlerError.invalidCertificatePassword
		}

		// Zsign reports success through its return value and the completion handler.
		// Feather ignored the return value, which caused silent signing failures.
		var completionSuccess = false
		let result = Zsign.sign(
			appPath: _appUrl.relativePath,
			provisionPath: provisionPath,
			p12Path: p12Path,
			p12Password: password,
			entitlementsPath: _options.appEntitlementsFile?.path ?? "",
			removeProvision: !_options.removeProvisioning,
			completion: { success in
				completionSuccess = success
				if !success {
					self.hadError = SigningFileHandlerError.signFailed
				}
			}
		)

		guard result, completionSuccess else {
			throw SigningFileHandlerError.signFailed
		}

		// Never pretend success: verify the Mach-O signature and the embedded profile.
		guard let executable = Bundle(url: _appUrl)?.executableURL else {
			throw SigningFileHandlerError.appNotFound
		}
		guard Zsign.checkSigned(appExecutable: executable.path) else {
			throw SigningFileHandlerError.signatureVerificationFailed
		}

		if !_options.removeProvisioning {
			let embedded = _appUrl.appendingPathComponent("embedded.mobileprovision")
			guard FileManager.default.fileExists(atPath: embedded.path), CertificateReader(embedded).decoded != nil else {
				throw SigningFileHandlerError.missingEmbeddedProvision
			}
		}
	}
	
	func adhocSign() async throws {
		let _ = Zsign.sign(
			appPath: _appUrl.relativePath,
			entitlementsPath: _options.appEntitlementsFile?.path ?? "",
			adhoc: true,
			removeProvision: !_options.removeProvisioning,
			completion: { success in
				if !success {
					self.hadError = SigningFileHandlerError.signFailed
				}
			}
		)
	}
}
