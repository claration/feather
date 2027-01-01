//
//  InstallationDiagnosisView.swift
//  OrbisSign
//
//  Shows concrete installation checks and solutions for the current install.
//  Based on Feather by Samara (GPL-3.0). Modified for OrbisSign.
//

import SwiftUI
import CoreData
import NimbleViews
import NimbleExtensions

struct InstallationDiagnosisView: View {
	@AppStorage("Feather.installationMethod") private var _installationMethod: Int = 0
	@AppStorage("Feather.serverMethod") private var _serverMethod: Int = 0

	let app: AppInfoPresentable
	var packageURL: URL?
	var manifestData: Data?
	var payloadURLString: String?

	@State private var _diagnosis: InstallationDiagnosis?
	@State private var _isRunning = false

	// MARK: - Body

	var body: some View {
		NBNavigationView(.localized("Installation Diagnosis"), displayMode: .inline) {
			ScrollView {
				VStack(spacing: 16) {
					_summaryCard()
					if let diagnosis = _diagnosis {
						_checksCard(diagnosis)
					} else if _isRunning {
						VStack(spacing: 12) {
							OrbisPulseRing()
							Text(.localized("Running installation checks…"))
								.font(.footnote)
								.foregroundStyle(.secondary)
						}
						.padding(24)
						.frame(maxWidth: .infinity)
						.orbisGlassCard(cornerRadius: 24)
					}
					OrbisGlassButton(
						title: _isRunning ? .localized("Checking…") : .localized("Run Diagnosis Again"),
						systemImage: "arrow.clockwise",
						tint: OrbisPalette.cyan,
						isDisabled: _isRunning,
						showsProgress: _isRunning
					) {
						_run()
					}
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
			if _diagnosis == nil {
				_run()
			}
		}
	}

	// MARK: - Summary

	@ViewBuilder
	private func _summaryCard() -> some View {
		VStack(alignment: .leading, spacing: 12) {
			HStack(spacing: 12) {
				FRAppIconView(app: app, size: 46)
				VStack(alignment: .leading, spacing: 2) {
					Text(app.name ?? .localized("Unknown"))
						.font(.headline)
						.foregroundStyle(.primary)
						.lineLimit(1)
					Text(app.identifier ?? .localized("Unknown"))
						.font(.caption)
						.foregroundStyle(.secondary)
						.lineLimit(1)
				}
				Spacer(minLength: 0)
				OrbisStatusPill(
					title: _installationMethod == 1 ? .localized("idevice") : .localized("Server"),
					systemImage: _installationMethod == 1 ? "cable.connector" : "server.rack",
					color: OrbisPalette.violet
				)
			}

			if let diagnosis = _diagnosis {
				let color: Color = diagnosis.isHealthy
					? (diagnosis.warnings.isEmpty ? OrbisPalette.mint : OrbisPalette.amber)
					: OrbisPalette.pink
				HStack(alignment: .top, spacing: 10) {
					Image(systemName: diagnosis.isHealthy ? (diagnosis.warnings.isEmpty ? "checkmark.seal.fill" : "exclamationmark.triangle.fill") : "xmark.octagon.fill")
						.font(.headline)
						.foregroundStyle(color)
					VStack(alignment: .leading, spacing: 3) {
						Text(diagnosis.isHealthy
							? (diagnosis.warnings.isEmpty ? .localized("Ready to Install") : .localized("Installation Possible with Warnings"))
							: .localized("Installation Blocked"))
							.font(.subheadline.weight(.semibold))
							.foregroundStyle(.primary)
						Text(diagnosis.summary)
							.font(.caption)
							.foregroundStyle(.secondary)
							.fixedSize(horizontal: false, vertical: true)
					}
				}
			} else {
				Text(.localized("Checks network, HTTPS server, manifest, IPA, code signature, provisioning profile and installation mode."))
					.font(.footnote)
					.foregroundStyle(.secondary)
			}
		}
		.padding(16)
		.orbisGlassCard(cornerRadius: 24, glow: true)
	}

	// MARK: - Checks

	@ViewBuilder
	private func _checksCard(_ diagnosis: InstallationDiagnosis) -> some View {
		VStack(alignment: .leading, spacing: 12) {
			let ordered = _orderedChecks(diagnosis.checks)
			OrbisSectionHeader(
				title: .localized("Checks"),
				subtitle: String.localized("%lld failed • %lld warnings", arguments: Int64(diagnosis.failures.count), Int64(diagnosis.warnings.count)),
				systemImage: "stethoscope",
				tint: diagnosis.isHealthy ? OrbisPalette.mint : OrbisPalette.amber
			)

			ForEach(ordered) { check in
				VStack(alignment: .leading, spacing: 6) {
					HStack(alignment: .center, spacing: 8) {
						Image(systemName: check.status.systemImage)
							.font(.subheadline.weight(.semibold))
							.foregroundStyle(check.status.color)
						Text(check.title)
							.font(.subheadline.weight(.semibold))
							.foregroundStyle(.primary)
						Spacer(minLength: 6)
						Text(check.status.title)
							.font(.caption2.weight(.bold))
							.foregroundStyle(check.status.color)
					}
					Text(check.detail)
						.font(.footnote)
						.foregroundStyle(.secondary)
						.fixedSize(horizontal: false, vertical: true)
					if let solution = check.solution, !solution.isEmpty {
						HStack(alignment: .top, spacing: 6) {
							Image(systemName: "lightbulb.fill")
								.font(.caption2)
								.foregroundStyle(OrbisPalette.amber)
							Text(solution)
								.font(.footnote.weight(.medium))
								.foregroundStyle(OrbisPalette.amber)
								.fixedSize(horizontal: false, vertical: true)
						}
					}
				}
				.padding(.vertical, 4)

				if check.id != ordered.last?.id {
					Divider().overlay(OrbisPalette.hairline)
				}
			}
		}
		.padding(16)
		.orbisGlassCard(cornerRadius: 24)
	}

	private func _orderedChecks(_ checks: [InstallationCheck]) -> [InstallationCheck] {
		let rank: (InstallationCheckStatus) -> Int = { status in
			switch status {
			case .failed: return 0
			case .warning: return 1
			case .passed: return 2
			case .skipped: return 3
			}
		}
		return checks.sorted { rank($0.status) < rank($1.status) }
	}

	// MARK: - Logic

	private func _run() {
		guard !_isRunning else { return }
		_isRunning = true

		let appDirectory = Storage.shared.getAppDirectory(for: app)
		let packageURL = self.packageURL
		let manifestData = self.manifestData
		let payloadURLString = self.payloadURLString
		let method = _installationMethod
		let serverMethod = _serverMethod

		Task {
			let diagnosis = await InstallationDiagnosisEngine.diagnose(
				appDirectory: appDirectory,
				packageURL: packageURL,
				manifestData: manifestData,
				payloadURLString: payloadURLString,
				installationMethod: method,
				serverMethod: serverMethod
			)
			await MainActor.run {
				_diagnosis = diagnosis
				_isRunning = false
				OrbisHaptics.notify(diagnosis.isHealthy ? .success : .warning)
			}
		}
	}
}

// MARK: - App picker

/// Lists signed apps and opens the installation diagnosis for the selected app.
struct InstallationDiagnosisHomeView: View {
	@FetchRequest(
		entity: Signed.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \Signed.date, ascending: false)],
		animation: .easeInOut(duration: 0.25)
	) private var _signedApps: FetchedResults<Signed>

	@State private var _selectedApp: AnyApp?

	var body: some View {
		NBList(.localized("Installation Diagnosis")) {
			if _signedApps.isEmpty {
				Section {
					OrbisEmptyState(
						title: .localized("No Signed Apps"),
						message: .localized("Sign an app first, then run the installation diagnosis here."),
						systemImage: "stethoscope",
						tint: OrbisPalette.cyan
					)
				}
			} else {
				Section {
					ForEach(Array(_signedApps), id: \.uuid) { app in
						Button {
							OrbisHaptics.impact(.light)
							_selectedApp = AnyApp(base: app)
						} label: {
							HStack(spacing: 12) {
								FRAppIconView(app: app, size: 48)
								VStack(alignment: .leading, spacing: 2) {
									Text(app.name ?? .localized("Unknown"))
										.font(.subheadline.weight(.semibold))
										.foregroundStyle(.primary)
										.lineLimit(1)
									Text(app.identifier ?? .localized("Unknown"))
										.font(.caption)
										.foregroundStyle(.secondary)
										.lineLimit(1)
								}
								Spacer(minLength: 6)
								OrbisStatusPill(title: .localized("Diagnose"), systemImage: "stethoscope", color: OrbisPalette.cyan)
							}
						}
						.buttonStyle(.plain)
					}
				} footer: {
					Text(.localized("Choose an app to check network, HTTPS server, manifest, signature, provisioning profile and installation mode."))
				}
			}
		}
		.sheet(item: $_selectedApp) { app in
			InstallationDiagnosisView(app: app.base)
		}
	}
}
