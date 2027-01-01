//
//  CertificatesInfoView.swift
//  Feather
//
//  Created by samara on 20.04.2025.
//

import SwiftUI
import NimbleViews
import Zsign

// MARK: - View
struct CertificatesInfoView: View {
	@Environment(\.dismiss) var dismiss
	@State var data: Certificate?
	@State private var _identity: CertificateIdentityInfo?
	@State private var _isReplacingPresenting = false
	
	var cert: CertificatePair
	
	// MARK: Body
	var body: some View {
		NBNavigationView(cert.nickname ?? "", displayMode: .inline) {
			Form {
				Section {} header: {
					Image("Cert")
						.resizable()
						.scaledToFit()
						.frame(width: 107, height: 107)
						.frame(maxWidth: .infinity, alignment: .center)
				}
				
				Section {
					_info(.localized("Default"), description: cert.isDefault ? "✓" : "✗")
					if let identity = _identity {
						if !identity.commonName.isEmpty {
							_info(.localized("Common Name"), description: identity.commonName)
						}
						if let team = identity.teamIdentifier {
							_info(.localized("Certificate Team ID"), description: team)
						}
					}
					if let team = data?.TeamIdentifier.first {
						_info(.localized("Profile Team ID"), description: team)
					}
					if cert.isDefault != true {
						Button(.localized("Set as Default"), systemImage: "star") {
							Storage.shared.setDefaultCertificate(cert)
							OrbisHaptics.notify(.success)
						}
					}
					Button(.localized("Replace Files"), systemImage: "arrow.triangle.2.circlepath") {
						_isReplacingPresenting = true
					}
				} header: {
					Text(.localized("Certificate"))
				}
				
				if let data {
					_infoSection(data: data)
					_entitlementsSection(data: data)
					_miscSection(data: data)
				}
				
				Section {
					Button(.localized("Open in Files"), systemImage: "folder") {
						UIApplication.open(Storage.shared.getUuidDirectory(for: cert)!.toSharedDocumentsURL()!)
					}
				}
			}
			.toolbar {
				NBToolbarButton(role: .close)
			}
		}
		.sheet(isPresented: $_isReplacingPresenting) {
			CertificatesAddView(replaceTarget: cert)
		}
		.onAppear {
			data = Storage.shared.getProvisionFileDecoded(for: cert)
		}
		.task(id: cert.uuid) {
			guard let url = Storage.shared.getFile(.certificate, from: cert) else { return }
			let password = Storage.shared.password(for: cert)
			let identity = await Task.detached(priority: .utility) {
				CertificateInspector.inspect(p12URL: url, password: password)
			}.value
			_identity = identity
		}
	}
}

// MARK: - Extension: View
extension CertificatesInfoView {
	@ViewBuilder
	private func _infoSection(data: Certificate) -> some View {
		NBSection(.localized("Info")) {
			_info(.localized("Name"), description: data.Name)
			_info(.localized("AppID Name"), description: data.AppIDName)
			_info(.localized("Team Name"), description: data.TeamName)
		}
		
		Section {
			_info(.localized("Expires"), description: data.ExpirationDate.expirationInfo().formatted)
				.foregroundStyle(data.ExpirationDate.expirationInfo().color)
			
			_info(.localized("Revoked"), description: cert.revoked ? "✓" : "✗")
			
			if let ppq = data.PPQCheck {
				_info(.localized("PPQCheck"), description: ppq ? "✓" : "✗")
			}
		}
	}
	
	@ViewBuilder
	private func _entitlementsSection(data: Certificate) -> some View {
		if let entitlements = data.Entitlements {
			Section {
				NavigationLink(.localized("View Entitlements")) {
					CertificatesInfoEntitlementView(entitlements: entitlements)
				}
			}
		}
	}
	
	@ViewBuilder
	private func _miscSection(data: Certificate) -> some View {
		NBSection(.localized("Misc")) {
			_disclosure(.localized("Platform"), keys: data.Platform)
			
			if let all = data.ProvisionsAllDevices {
				_info(.localized("Provision All Devices"), description: all.description)
			}
			
			if let devices = data.ProvisionedDevices {
				_disclosure(.localized("Provisioned Devices"), keys: devices)
			}
			
			_disclosure(.localized("Team Identifiers"), keys: data.TeamIdentifier)
			
			if let prefix = data.ApplicationIdentifierPrefix{
				_disclosure(.localized("Identifier Prefix"), keys: prefix)
			}
		}
	}
	
	@ViewBuilder
	private func _info(_ title: String, description: String) -> some View {
		LabeledContent(title) {
			Text(description)
		}
		.copyableText(description)
	}
	
	@ViewBuilder
	private func _disclosure(_ title: String, keys: [String]) -> some View {
		DisclosureGroup(title) {
			ForEach(keys, id: \.self) { key in
				Text(key)
					.foregroundStyle(.secondary)
					.copyableText(key)
			}
		}
	}
}
