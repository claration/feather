//
//  SmartSigningSettingsView.swift
//  OrbisSign
//
//  Settings and explanation for Smart Compatibility Mode.
//  Based on Feather by Samara (GPL-3.0). Modified for OrbisSign.
//

import SwiftUI
import CoreData
import NimbleViews

struct SmartSigningSettingsView: View {
	@AppStorage(OrbisPreferences.smartCompatibilityKey) private var _smartMode: Bool = true
	@AppStorage("feather.selectedCert") private var _storedSelectedCert: Int = 0

	@State private var _engineStatus: SmartSigningEngine.EngineStatus?

	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .easeInOut(duration: 0.25)
	) private var _certificates: FetchedResults<CertificatePair>

	// MARK: - Body

	var body: some View {
		NBList(.localized("Smart Compatibility")) {
			Section {
				Toggle(isOn: $_smartMode) {
					Label(.localized("Smart Compatibility Mode"), systemImage: "sparkles")
				}
				.tint(OrbisPalette.violet)
				.onChange(of: _smartMode) { _ in
					OrbisHaptics.selection()
				}
			} footer: {
				Text(.localized("When on, OrbisSign checks the certificate, provisioning profile, app extensions and entitlements together before signing. It collects every problem, suggests compatible combinations, applies clear fixes and checks again. Signing still runs locally with Zsign."))
			}

			Section {
				LabeledContent {
					Text("Zsign")
				} label: {
					Label(.localized("Signing Engine"), systemImage: "cpu")
				}
				if let status = _engineStatus {
					LabeledContent {
						Text(status.title)
							.foregroundStyle(status.isAvailable ? OrbisPalette.mint : OrbisPalette.amber)
					} label: {
						Label(.localized("Status"), systemImage: "waveform.path.ecg")
					}
					Text(status.detail)
						.font(.caption)
						.foregroundStyle(.secondary)
				} else {
					HStack(spacing: 10) {
						OrbisPulseRing()
							.scaleEffect(0.7)
							.frame(width: 20, height: 20)
						Text(.localized("Checking engine…"))
							.font(.footnote)
							.foregroundStyle(.secondary)
					}
				}
			} header: {
				Text(.localized("On-Device Engine"))
			} footer: {
				Text(.localized("OrbisSign signs locally on this device. There is no remote signing service, so no \"signing engine not connected\" error is shown while Zsign is available."))
			}

			Section {
				_checkRow(.localized("Signing engine"), .localized("Checks that Zsign can run, storage is writable and the .p12 key unlocks."), "cpu")
				_checkRow(.localized("Team ID match"), .localized("Compares the team identifier of the certificate with the provisioning profile. Team IDs are never changed."), "person.2.fill")
				_checkRow(.localized("Certificate listed in profile"), .localized("Compares the certificate with the profile's DeveloperCertificates."), "checkmark.seal.fill")
				_checkRow(.localized("Bundle ID and app extensions"), .localized("Finds the Bundle ID the profile allows and updates extensions and related identifiers consistently."), "textformat.abc")
				_checkRow(.localized("Entitlements"), .localized("Rebuilds entitlements from the profile with the correct team and Bundle ID."), "doc.badge.gearshape")
				_checkRow(.localized("Expiry and revocation"), .localized("Reports expired certificates, expired profiles and revoked certificates."), "clock.badge.exclamationmark")
			} header: {
				Text(.localized("What It Checks"))
			}

			Section {
				OrbisIssueRow(
					title: .localized("No security bypass"),
					message: .localized("Smart Compatibility Mode never changes team identifiers and never accepts invalid signatures or bypasses Apple's code signing checks."),
					color: OrbisPalette.cyan,
					systemImage: "lock.shield.fill"
				)
			} header: {
				Text(.localized("Safety"))
			}
		}
		.task {
			let index = _storedSelectedCert
			let certificates = _certificates.map { CertificateSnapshot(cert: $0) }
			let selected = certificates.indices.contains(index) ? certificates[index] : nil
			let status = await Task.detached(priority: .utility) {
				SmartSigningEngine.engineStatus(certificate: selected)
			}.value
			_engineStatus = status
		}
	}

	@ViewBuilder
	private func _checkRow(_ title: String, _ detail: String, _ systemImage: String) -> some View {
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
