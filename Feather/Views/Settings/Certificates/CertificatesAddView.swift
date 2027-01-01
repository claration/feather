//
//  CertificatesAddView.swift
//  Feather
//
//  Created by samara on 15.04.2025.
//

import SwiftUI
import NimbleViews
import UniformTypeIdentifiers

// MARK: - View
struct CertificatesAddView: View {
	@Environment(\.dismiss) private var dismiss
	
	@State private var _p12URL: URL? = nil
	@State private var _provisionURL: URL? = nil
	@State private var _p12Password: String = ""
	@State private var _certificateName: String = ""
	
	@State private var _isImportingP12Presenting = false
	@State private var _isImportingMobileProvisionPresenting = false
	
	var replaceTarget: CertificatePair? = nil
	
	init(replaceTarget: CertificatePair? = nil) {
		self.replaceTarget = replaceTarget
	}
	
	var saveButtonDisabled: Bool {
		_p12URL == nil || _provisionURL == nil
	}
	
	// MARK: Body
	var body: some View {
		NBNavigationView(replaceTarget == nil ? .localized("New Certificate") : .localized("Replace Certificate"), displayMode: .inline) {
			Form {
				NBSection(.localized("Files")) {
					_importButton(.localized("Import Certificate File"), file: _p12URL) {
						_isImportingP12Presenting = true
					}
					#if targetEnvironment(macCatalyst)
					.fileImporter(
						isPresented: $_isImportingP12Presenting,
						allowedContentTypes: [.p12]
					) { result in
						guard let url = try? result.get() else { return }
						_p12URL = url
					}
					#endif
					_importButton(.localized("Import Provisioning File"), file: _provisionURL) {
						_isImportingMobileProvisionPresenting = true
					}
					#if targetEnvironment(macCatalyst)
					.fileImporter(
						isPresented: $_isImportingMobileProvisionPresenting,
						allowedContentTypes: [.mobileProvision]
					) { result in
						guard let url = try? result.get() else { return }
						_provisionURL = url
					}
					#endif
				}
				NBSection(.localized("Password")) {
					SecureField(.localized("Enter Password"), text: $_p12Password)
				} footer: {
					Text(replaceTarget == nil
						? .localized("Enter the password associated with the private key. Leave it blank if theres no password required.")
						: .localized("Enter the password of the new .p12 file. The stored password is replaced safely in the Keychain."))
				}
				
				Section {
					TextField(.localized("Nickname (Optional)"), text: $_certificateName)
				}
			}
			.toolbar {
				NBToolbarButton(role: .cancel)
				
				NBToolbarButton(
					.localized("Save"),
					style: .text,
					placement: .confirmationAction,
					isDisabled: saveButtonDisabled
				) {
					_saveCertificate()
				}
			}
			#if !targetEnvironment(macCatalyst)
			.sheet(isPresented: $_isImportingP12Presenting) {
				FileImporterRepresentableView(
					allowedContentTypes: [.p12],
					onDocumentsPicked: { urls in
						guard let selectedFileURL = urls.first else { return }
						self._p12URL = selectedFileURL
					}
				)
				.ignoresSafeArea()
			}
			.sheet(isPresented: $_isImportingMobileProvisionPresenting) {
				FileImporterRepresentableView(
					allowedContentTypes: [.mobileProvision],
					onDocumentsPicked: { urls in
						guard let selectedFileURL = urls.first else { return }
						self._provisionURL = selectedFileURL
					}
				)
				.ignoresSafeArea()
			}
			#endif
		}
	}
}

// MARK: - Extension: View
extension CertificatesAddView {
	@ViewBuilder
	private func _importButton(
		_ title: String,
		file: URL?,
		action: @escaping () -> Void
	) -> some View {
		Button(title) {
			action()
		}
		.foregroundColor(file == nil ? .accentColor : .disabled())
		.disabled(file != nil)
		.animation(.easeInOut(duration: 0.3), value: file != nil)
	}
}

// MARK: - Extension: View (import)
extension CertificatesAddView {
	private func _saveCertificate() {
		guard
			let p12URL = _p12URL,
			let provisionURL = _provisionURL,
			FR.checkPasswordForCertificate(for: p12URL, with: _p12Password, using: provisionURL)
		else {
			UIAlertController.showAlertWithOk(
				title: .localized("Bad Password"),
				message: .localized("Please check the password and try again.")
			)
			return
		}
		
		if let target = replaceTarget {
			let replaced = Storage.shared.replaceCertificateFiles(
				for: target,
				p12URL: p12URL,
				provisionURL: provisionURL,
				password: _p12Password
			)
			if replaced {
				if !_certificateName.isEmpty {
					target.nickname = _certificateName
					Storage.shared.saveContext()
				}
				OrbisHaptics.notify(.success)
				ActivityCenter.shared.record(
					.localized("Certificate replaced"),
					detail: target.nickname ?? "",
					systemImage: "arrow.triangle.2.circlepath",
					tintHex: "A855F7"
				)
				dismiss()
			} else {
				UIAlertController.showAlertWithOk(
					title: .localized("Replace Certificate"),
					message: .localized("The certificate files could not be replaced. Check the files and try again.")
				)
			}
			return
		}
		
		FR.handleCertificateFiles(
			p12URL: p12URL,
			provisionURL: provisionURL,
			p12Password: _p12Password,
			certificateName: _certificateName
		) { _ in
			dismiss()
		}
	}
}

