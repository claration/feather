//
//  CertificateCellView.swift
//  Feather
//
//  Created by samara on 16.04.2025.
//

import SwiftUI
import NimbleViews

// MARK: - View
struct CertificatesCellView: View {
	@State var data: Certificate?
	@State private var _identity: CertificateIdentityInfo?
	
	@ObservedObject var cert: CertificatePair
	
	// MARK: Body
	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			let title = {
				var title = cert.nickname ?? data?.Name ?? .localized("Unknown")
				
				if let getTaskAllow = data?.Entitlements?["get-task-allow"]?.value as? Bool, getTaskAllow == true {
					title = "🐞 \(title)"
				}
				
				return title
			}()
			
			NBTitleWithSubtitleView(
				title: title,
				subtitle: data?.AppIDName ?? .localized("Unknown")
			)
			
			_certInfoPill(data: cert)
			
			if let identity = _identity {
				VStack(alignment: .leading, spacing: 2) {
					if !identity.commonName.isEmpty {
						Text(identity.commonName)
							.font(.caption2)
							.foregroundStyle(.secondary)
							.lineLimit(1)
					}
					if let team = identity.teamIdentifier ?? data?.TeamIdentifier.first {
						Text(String.localized("Team ID: %@", arguments: team))
							.font(.caption2.weight(.medium))
							.foregroundStyle(.secondary)
					}
				}
			}
		}
		.frame(minHeight: 80, alignment: .topLeading)
		.contentTransition(.opacity)
		.frame(maxWidth: .infinity, alignment: .leading)
		.onAppear {
			withAnimation {
				data = Storage.shared.getProvisionFileDecoded(for: cert)
			}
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
extension CertificatesCellView {
	@ViewBuilder
	private func _certInfoPill(data: CertificatePair) -> some View {
		let pillItems = _buildPills(from: data)
		HStack(spacing: 6) {
			ForEach(pillItems.indices, id: \.hashValue) { index in
				let pill = pillItems[index]
				NBPillView(
					title: pill.title,
					icon: pill.icon,
					color: pill.color,
					index: index,
					count: pillItems.count
				)
			}
		}
	}
	
	private func _buildPills(from cert: CertificatePair) -> [NBPillItem] {
		var pills: [NBPillItem] = []
		
		if cert.isDefault == true {
			pills.append(NBPillItem(title: .localized("Default"), icon: "star.fill", color: .yellow))
		}
		
		if cert.ppQCheck == true {
			pills.append(NBPillItem(title: .localized("PPQCheck"), icon: "checkmark.shield", color: .red))
		}
		
		if cert.revoked == true {
			pills.append(NBPillItem(title: .localized("Revoked"), icon: "xmark.octagon", color: .red))
		}
		
		if let info = cert.expiration?.expirationInfo() {
			pills.append(NBPillItem(
				title: info.formatted,
				icon: info.icon,
				color: info.color
			))
		}
		
		return pills
	}
}
