//
//  SmartSigningDiagnosisView.swift
//  OrbisSign
//
//  Smart Compatibility Mode diagnosis: collects every signing problem, suggests
//  fixes, applies them and re-checks automatically.
//  Based on Feather by Samara (GPL-3.0). Modified for OrbisSign.
//

import SwiftUI
import CoreData
import NimbleViews
import NimbleExtensions

struct SmartSigningDiagnosisView: View {
	@Environment(\.dismiss) private var _dismiss
	@AppStorage(OrbisPreferences.smartCompatibilityKey) private var _smartMode: Bool = true

	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .easeInOut(duration: 0.25)
	) private var _certificates: FetchedResults<CertificatePair>

	let app: AppInfoPresentable
	@Binding var options: Options
	@Binding var certificateIndex: Int
	var onProceed: (() -> Void)?

	@State private var _report: SigningDiagnosisReport?
	@State private var _engineStatus: SmartSigningEngine.EngineStatus?
	@State private var _isDiagnosing = false
	@State private var _lastAppliedTitle: String?
	@State private var _appliedCount = 0

	private var _effectiveBundleID: String {
		options.appIdentifier ?? app.identifier ?? "—"
	}

	// MARK: - Body

	var body: some View {
		NBNavigationView(.localized("Smart Signing"), displayMode: .inline) {
			ScrollView {
				VStack(spacing: 16) {
					_statusCard()
					if !_smartMode {
						_smartModeNotice()
					}
					if let report = _report {
						if !report.issues.isEmpty {
							_issuesCard(report)
						}
						if !report.fixes.isEmpty {
							_fixesCard(report)
						}
						if !report.matches.isEmpty {
							_matchesCard(report)
						}
						if report.issues.isEmpty && report.fixes.isEmpty {
							_allGoodCard()
						}
					} else {
						HStack(spacing: 12) {
							OrbisPulseRing()
							Text(.localized("Checking certificate, profile and app…"))
								.font(.subheadline)
								.foregroundStyle(.secondary)
						}
						.padding(24)
						.frame(maxWidth: .infinity)
						.orbisGlassCard(cornerRadius: 24)
					}
					_actions()
				}
				.padding(16)
				.padding(.bottom, 30)
			}
			.background { OrbisBackground() }
			.toolbar {
				NBToolbarButton(role: .dismiss)
			}
		}
		.onAppear {
			_diagnose()
		}
	}

	// MARK: - Status

	@ViewBuilder
	private func _statusCard() -> some View {
		VStack(alignment: .leading, spacing: 12) {
			HStack(spacing: 12) {
				FRAppIconView(app: app, size: 46)
				VStack(alignment: .leading, spacing: 2) {
					Text(app.name ?? .localized("Unknown"))
						.font(.headline)
						.foregroundStyle(.primary)
						.lineLimit(1)
					Text(_effectiveBundleID)
						.font(.caption)
						.foregroundStyle(.secondary)
						.lineLimit(1)
				}
				Spacer(minLength: 6)
				if _isDiagnosing {
					OrbisPulseRing()
				} else if let report = _report {
					OrbisStatusPill(
						title: report.isCompatible ? .localized("Compatible") : .localized("Needs Attention"),
						systemImage: report.isCompatible ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
						color: report.isCompatible ? OrbisPalette.mint : OrbisPalette.amber
					)
				}
			}

			if let engine = _engineStatus {
				VStack(alignment: .leading, spacing: 4) {
					OrbisInfoRow(
						title: .localized("Signing engine"),
						value: engine.title,
						systemImage: "cpu",
						valueColor: engine.isAvailable ? OrbisPalette.mint : OrbisPalette.amber
					)
					Text(engine.detail)
						.font(.caption)
						.foregroundStyle(.secondary)
						.fixedSize(horizontal: false, vertical: true)
				}
			}

			if let title = _lastAppliedTitle {
				HStack(spacing: 8) {
					Image(systemName: "checkmark.circle.fill")
						.font(.caption)
						.foregroundStyle(OrbisPalette.mint)
					Text(String.localized("Applied: %@", arguments: title))
						.font(.caption.weight(.medium))
						.foregroundStyle(.secondary)
						.lineLimit(2)
				}
			}
		}
		.padding(16)
		.orbisGlassCard(cornerRadius: 24, glow: true)
	}

	@ViewBuilder
	private func _smartModeNotice() -> some View {
		HStack(alignment: .top, spacing: 10) {
			Image(systemName: "info.circle.fill")
				.font(.subheadline)
				.foregroundStyle(OrbisPalette.amber)
			VStack(alignment: .leading, spacing: 6) {
				Text(.localized("Smart Compatibility Mode is off"))
					.font(.subheadline.weight(.semibold))
				Text(.localized("The diagnosis still lists every problem, but automatic fixes and re-checks stay disabled. Enable the mode to let OrbisSign repair clear problems."))
					.font(.caption)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
				Toggle(.localized("Enable Smart Compatibility Mode"), isOn: $_smartMode)
					.font(.caption.weight(.semibold))
					.tint(OrbisPalette.violet)
			}
		}
		.padding(14)
		.orbisGlassCard(cornerRadius: 20, tint: OrbisPalette.amber)
	}

	// MARK: - Issues

	@ViewBuilder
	private func _issuesCard(_ report: SigningDiagnosisReport) -> some View {
		VStack(alignment: .leading, spacing: 12) {
			OrbisSectionHeader(
				title: .localized("Problems Found"),
				subtitle: String.localized("%lld issue(s) found", arguments: Int64(report.issues.count)),
				systemImage: "exclamationmark.triangle.fill",
				tint: OrbisPalette.amber
			)

			ForEach(report.issues) { issue in
				OrbisIssueRow(
					title: issue.title,
					message: issue.message,
					solution: issue.solution,
					color: issue.severity == .error
						? Color(red: 1.0, green: 0.27, blue: 0.23)
						: OrbisPalette.amber,
					systemImage: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill"
				)
				if issue.id != report.issues.last?.id {
					Divider().overlay(OrbisPalette.hairline)
				}
			}
		}
		.padding(16)
		.orbisGlassCard(cornerRadius: 24)
	}

	// MARK: - Fixes

	@ViewBuilder
	private func _fixesCard(_ report: SigningDiagnosisReport) -> some View {
		VStack(alignment: .leading, spacing: 12) {
			OrbisSectionHeader(
				title: .localized("Suggested Fixes"),
				subtitle: .localized("Every applied fix is checked again automatically."),
				systemImage: "wand.and.stars",
				tint: OrbisPalette.violet
			)

			ForEach(report.fixes) { fix in
				VStack(alignment: .leading, spacing: 10) {
					HStack(alignment: .top, spacing: 10) {
						Image(systemName: fix.systemImage)
							.font(.subheadline.weight(.semibold))
							.foregroundStyle(OrbisPalette.violet)
							.frame(width: 22)
						VStack(alignment: .leading, spacing: 3) {
							Text(fix.title)
								.font(.subheadline.weight(.semibold))
								.foregroundStyle(.primary)
							Text(fix.detail)
								.font(.caption)
								.foregroundStyle(.secondary)
								.fixedSize(horizontal: false, vertical: true)
						}
					}

					Button {
						_apply(fix)
					} label: {
						HStack(spacing: 6) {
							Image(systemName: "wand.and.stars")
							Text(.localized("Apply Fix"))
						}
						.font(.caption.weight(.bold))
						.foregroundStyle(.white)
						.padding(.horizontal, 14)
						.padding(.vertical, 8)
						.background(OrbisPalette.intelligenceGradient, in: Capsule())
					}
					.buttonStyle(OrbisPressStyle())
					.disabled(_isDiagnosing || !_smartMode)
					.opacity(_smartMode ? 1 : 0.45)
				}
				.padding(12)
				.frame(maxWidth: .infinity, alignment: .leading)
				.background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
			}
		}
		.padding(16)
		.orbisGlassCard(cornerRadius: 24)
	}

	// MARK: - Matches

	@ViewBuilder
	private func _matchesCard(_ report: SigningDiagnosisReport) -> some View {
		VStack(alignment: .leading, spacing: 12) {
			OrbisSectionHeader(
				title: .localized("Certificate & Profile Matches"),
				subtitle: .localized("Imported certificates checked against this app."),
				systemImage: "checkmark.seal.fill",
				tint: OrbisPalette.cyan
			)

			ForEach(report.matches) { match in
				let isSelected = match.certificateIndex == certificateIndex
				VStack(alignment: .leading, spacing: 8) {
					HStack(alignment: .top, spacing: 8) {
						VStack(alignment: .leading, spacing: 2) {
							Text(match.certificateName)
								.font(.subheadline.weight(.semibold))
								.foregroundStyle(.primary)
								.lineLimit(1)
							if let team = match.teamIdentifier {
								Text(String.localized("Team %@", arguments: team))
									.font(.caption2)
									.foregroundStyle(.secondary)
							}
							Text(match.profileName)
								.font(.caption)
								.foregroundStyle(.secondary)
								.lineLimit(1)
						}
						Spacer(minLength: 4)
						OrbisStatusPill(
							title: match.isCompatible
								? String.localized("Compatible")
								: String.localized("%lld issue(s)", arguments: Int64(match.issues.count)),
							systemImage: match.isCompatible ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
							color: match.isCompatible ? OrbisPalette.mint : OrbisPalette.amber
						)
					}

					if let suggestion = match.suggestedBundleIdentifier, match.isCompatible {
						Text(String.localized("Allowed Bundle ID: %@", arguments: suggestion))
							.font(.caption)
							.foregroundStyle(.secondary)
							.lineLimit(1)
					}

					if isSelected {
						Text(.localized("Currently selected"))
							.font(.caption2.weight(.semibold))
							.foregroundStyle(OrbisPalette.violet)
					} else if match.isCompatible {
						Button {
							_apply(SmartSigningFix(
								title: match.certificateName,
								detail: match.profileName,
								systemImage: "checkmark.seal.fill",
								certificateUUID: match.certificateUUID,
								bundleIdentifier: match.suggestedBundleIdentifier,
								appliesEntitlements: match.suggestedBundleIdentifier != nil
							))
						} label: {
							Text(.localized("Use This Certificate"))
								.font(.caption.weight(.bold))
								.foregroundStyle(.white)
								.padding(.horizontal, 14)
								.padding(.vertical, 8)
								.background(OrbisPalette.intelligenceGradient, in: Capsule())
						}
						.buttonStyle(OrbisPressStyle())
						.disabled(_isDiagnosing || !_smartMode)
						.opacity(_smartMode ? 1 : 0.45)
					}
				}
				.padding(12)
				.frame(maxWidth: .infinity, alignment: .leading)
				.background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
			}
		}
		.padding(16)
		.orbisGlassCard(cornerRadius: 24)
	}

	// MARK: - All good

	@ViewBuilder
	private func _allGoodCard() -> some View {
		VStack(spacing: 12) {
			OrbisIconBadge(systemName: "checkmark.seal.fill", tint: OrbisPalette.mint, size: 52)
			Text(.localized("Ready to Sign"))
				.font(.headline)
				.foregroundStyle(.primary)
			Text(.localized("No problems found. The certificate, provisioning profile, Bundle ID and entitlements match this app."))
				.font(.footnote)
				.foregroundStyle(.secondary)
				.multilineTextAlignment(.center)
				.fixedSize(horizontal: false, vertical: true)
		}
		.padding(20)
		.frame(maxWidth: .infinity)
		.orbisGlassCard(cornerRadius: 24, tint: OrbisPalette.mint)
	}

	// MARK: - Actions

	@ViewBuilder
	private func _actions() -> some View {
		VStack(spacing: 10) {
			OrbisGlassButton(
				title: _isDiagnosing ? .localized("Checking…") : .localized("Check Again"),
				systemImage: "arrow.clockwise",
				tint: OrbisPalette.cyan,
				isDisabled: _isDiagnosing,
				showsProgress: _isDiagnosing
			) {
				_diagnose()
			}

			if let onProceed, _report?.isCompatible == true {
				Button {
					OrbisHaptics.impact(.medium)
					onProceed()
				} label: {
					HStack(spacing: 8) {
						Image(systemName: "signature")
						Text(.localized("Continue to Signing"))
							.font(.subheadline.weight(.bold))
					}
					.foregroundStyle(.white)
					.frame(maxWidth: .infinity)
					.padding(.vertical, 14)
					.background(OrbisPalette.intelligenceGradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
					.shadow(color: OrbisPalette.violet.opacity(0.4), radius: 12, y: 4)
				}
				.buttonStyle(OrbisPressStyle())
			}
		}
	}

	// MARK: - Logic

	private func _diagnose() {
		guard !_isDiagnosing else { return }
		let app = self.app
		let options = self.options
		let index = self.certificateIndex
		let certificates = _certificates.map { CertificateSnapshot(cert: $0) }
		let selected = certificates.indices.contains(index) ? certificates[index] : nil

		_isDiagnosing = true

		Task.detached(priority: .userInitiated) {
			let engine = SmartSigningEngine.engineStatus(certificate: selected)
			let report = SmartSigningEngine.diagnose(
				app: app,
				options: options,
				selectedCertificate: selected,
				selectedIndex: index,
				allCertificates: certificates
			)
			await MainActor.run {
				_engineStatus = engine
				_report = report
				_isDiagnosing = false
			}
		}
	}

	private func _apply(_ fix: SmartSigningFix) {
		guard _smartMode else { return }
		OrbisHaptics.impact(.medium)

		let certificates = Array(_certificates)
		if let uuid = fix.certificateUUID, let newIndex = certificates.firstIndex(where: { $0.uuid == uuid }) {
			certificateIndex = newIndex
		}

		if let bundleID = fix.bundleIdentifier {
			options.appIdentifier = bundleID
		}

		if fix.appliesEntitlements {
			let index = certificateIndex
			if certificates.indices.contains(index),
			   let profile = Storage.shared.getProvisionFileDecoded(for: certificates[index]) {
				let effectiveID = fix.bundleIdentifier ?? options.appIdentifier ?? app.identifier ?? ""
				if let data = SmartSigningEngine.entitlementsData(for: profile, bundleIdentifier: effectiveID) {
					let url = FileManager.default.temporaryDirectory
						.appendingPathComponent("OrbisEntitlements-\(UUID().uuidString).plist")
					if (try? data.write(to: url, options: .atomic)) != nil {
						options.appEntitlementsFile = url
					}
				}
			}
		}

		_lastAppliedTitle = fix.title
		_appliedCount += 1

		// Re-check after every correction.
		_diagnose()
	}
}
