//
//  PrivacyView.swift
//  OrbisSign
//
//  Privacy, data handling and license information.
//  Based on Feather by Samara (GPL-3.0). Modified for OrbisSign.
//

import SwiftUI
import NimbleViews
import NimbleExtensions

struct PrivacyView: View {
	private let _gplURL = "https://www.gnu.org/licenses/gpl-3.0.html"
	private let _featherURL = "https://github.com/claration/Feather"

	// MARK: - Body

	var body: some View {
		NBList(.localized("Privacy & License")) {
			Section {
				_privacyRow(.localized("On-device signing"), .localized("Zsign signs apps locally on this device. No remote signing backend is used."), "cpu")
				_privacyRow(.localized("No account required"), .localized("OrbisSign has no login, no Firebase and no cloud sync. The app works offline."), "person.crop.circle.badge.checkmark")
				_privacyRow(.localized("No analytics or telemetry"), .localized("OrbisSign does not collect usage data, identifiers or crash reports."), "chart.bar.xaxis")
				_privacyRow(.localized("Certificates stay local"), .localized("Certificates, provisioning profiles and private keys are stored only in the app's documents folder and the Keychain. They are never uploaded."), "key.fill")
				_privacyRow(.localized("Passwords in the Keychain"), .localized("Certificate passwords and the optional OTA upload token are stored in the iOS Keychain, protected by the device passcode."), "lock.shield.fill")
			} header: {
				Text(.localized("Privacy"))
			} footer: {
				Text(.localized("Network connections only happen for actions you start: loading repositories, checking certificate revocation, installing apps from your sources, and uploading to endpoints you configure. OTA links require HTTPS."))
			}

			Section {
				OrbisIssueRow(
					title: .localized("Sharing certificates"),
					message: .localized("Exporting a certificate (for example through feather://export-certificate or orbissign://export-certificate) gives the receiving app your signing identity. Only share certificates with apps you trust."),
					color: OrbisPalette.amber,
					systemImage: "exclamationmark.triangle.fill"
				)
				OrbisIssueRow(
					title: .localized("Self-hosted OTA"),
					message: .localized("Uploads go only to the HTTPS endpoint you enter. A signed IPA and a manifest contain your app and profile information; host them only on servers you control."),
					color: OrbisPalette.cyan,
					systemImage: "externaldrive.badge.icloud"
				)
			} header: {
				Text(.localized("Good to Know"))
			}

			Section {
				_privacyRow(.localized("OrbisSign"), .localized("A modern redesign built directly on Feather by Samara. Modified for OrbisSign."), "sparkles")
				_privacyRow(.localized("Feather"), .localized("Original project by Samara (khcrysalis / claration) and contributors. Licensed under GPL-3.0."), "bird.fill")
				Button {
					UIApplication.open(_featherURL)
				} label: {
					Label(.localized("Feather on GitHub"), systemImage: "safari")
				}
				Button {
					UIApplication.open(_gplURL)
				} label: {
					Label(.localized("GNU GPL-3.0 License"), systemImage: "doc.text")
				}
			} header: {
				Text(.localized("Origin & License"))
			} footer: {
				Text(.localized("OrbisSign keeps Feather's GPL-3.0 license, copyright notices and source code availability. Components: Zsign (signing engine), IDeviceSwift / IDeviceKit (idevice support), NimbleKit (NimbleViews, NimbleExtensions, NimbleJSON), AltSourceKit (repository models), Vapor and NIOSSL (local HTTPS server), Nuke and NukeUI (images), Zip and SWCompression (archive handling)."))
			}
		}
	}

	@ViewBuilder
	private func _privacyRow(_ title: String, _ detail: String, _ systemImage: String) -> some View {
		HStack(alignment: .top, spacing: 12) {
			OrbisIconBadge(systemName: systemImage, tint: OrbisPalette.violet, size: 32)
			VStack(alignment: .leading, spacing: 2) {
				Text(title)
					.font(.subheadline.weight(.semibold))
					.foregroundStyle(.primary)
				Text(detail)
					.font(.caption)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
			}
		}
		.padding(.vertical, 2)
	}
}
