//
//  SignView.swift
//  OrbisSign
//
//  Dedicated signing tab: pick an app, check the certificate and start signing.
//  Based on Feather by Samara (GPL-3.0). Modified for OrbisSign.
//

import SwiftUI
import CoreData
import NimbleViews
import NimbleExtensions

struct SignView: View {
	@ObservedObject private var _optionsManager = OptionsManager.shared
	@StateObject private var _downloadManager = DownloadManager.shared

	@AppStorage("feather.selectedCert") private var _storedSelectedCert: Int = 0
	@AppStorage(OrbisPreferences.smartCompatibilityKey) private var _smartMode: Bool = true

	@State private var _selectedSigningApp: AnyApp?
	@State private var _isImportingPresenting = false
	@State private var _isCertificatesPresenting = false
	@State private var _searchText = ""

	@FetchRequest(
		entity: Imported.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \Imported.date, ascending: false)],
		animation: .easeInOut(duration: 0.25)
	) private var _importedApps: FetchedResults<Imported>

	@FetchRequest(
		entity: Signed.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \Signed.date, ascending: false)],
		animation: .easeInOut(duration: 0.25)
	) private var _signedApps: FetchedResults<Signed>

	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .easeInOut(duration: 0.25)
	) private var _certificates: FetchedResults<CertificatePair>

	private var _selectedCertificate: CertificatePair? {
		guard _storedSelectedCert >= 0, _storedSelectedCert < _certificates.count else { return nil }
		return _certificates[_storedSelectedCert]
	}

	private var _filteredImported: [Imported] {
		guard !_searchText.isEmpty else { return Array(_importedApps) }
		return _importedApps.filter { ($0.name ?? "").localizedCaseInsensitiveContains(_searchText) }
	}

	private var _filteredSigned: [Signed] {
		guard !_searchText.isEmpty else { return Array(_signedApps) }
		return _signedApps.filter { ($0.name ?? "").localizedCaseInsensitiveContains(_searchText) }
	}

	// MARK: - Body

	var body: some View {
		NBNavigationView(.localized("Sign")) {
			ScrollView {
				VStack(spacing: 18) {
					_certificateCard()
					_smartModeCard()
					_appsSection()
				}
				.padding(.horizontal, 16)
				.padding(.top, 6)
				.padding(.bottom, 110)
			}
			.scrollIndicators(.hidden)
			.searchable(text: $_searchText, placement: .platform())
			.background { OrbisBackground() }
			.toolbar {
				NBToolbarButton(systemImage: "plus", style: .icon, placement: .topBarTrailing) {
					_isImportingPresenting = true
				}
			}
			.sheet(isPresented: $_isCertificatesPresenting) {
				NBNavigationView(.localized("Certificates")) {
					CertificatesView()
				}
			}
			.fullScreenCover(item: $_selectedSigningApp) { app in
				SigningView(app: app.base)
			}
			#if targetEnvironment(macCatalyst)
			.fileImporter(
				isPresented: $_isImportingPresenting,
				allowedContentTypes: [.ipa, .tipa],
				allowsMultipleSelection: true
			) { result in
				guard let urls = try? result.get() else { return }
				_handleImport(urls)
			}
			#else
			.sheet(isPresented: $_isImportingPresenting) {
				FileImporterRepresentableView(
					allowedContentTypes: [.ipa, .tipa],
					allowsMultipleSelection: true,
					onDocumentsPicked: { urls in
						_handleImport(urls)
					}
				)
				.ignoresSafeArea()
			}
			#endif
		}
	}

	// MARK: - Certificate

	@ViewBuilder
	private func _certificateCard() -> some View {
		VStack(alignment: .leading, spacing: 12) {
			OrbisSectionHeader(
				title: .localized("Signing Certificate"),
				subtitle: _optionsManager.options.signingOption == .default
					? .localized("Used for on-device signing with Zsign.")
					: .localized("Modify-only mode is active. No certificate is needed."),
				systemImage: "key.fill",
				tint: OrbisPalette.violet
			)

			if let cert = _selectedCertificate {
				HStack(alignment: .center, spacing: 12) {
					OrbisIconBadge(systemName: "checkmark.seal.fill", tint: cert.revoked ? OrbisPalette.pink : OrbisPalette.mint, size: 40)
					VStack(alignment: .leading, spacing: 2) {
						Text(cert.nickname ?? .localized("Imported Certificate"))
							.font(.subheadline.weight(.semibold))
							.foregroundStyle(.primary)
							.lineLimit(1)
						if let expiration = cert.expiration {
							Text(String.localized("Expires %@", arguments: expiration.formatted(date: .abbreviated, time: .omitted)))
								.font(.caption)
								.foregroundStyle(.secondary)
						}
					}
					Spacer(minLength: 6)
					if cert.revoked {
						OrbisStatusPill(title: .localized("Revoked"), systemImage: "xmark.octagon.fill", color: OrbisPalette.pink)
					} else if let expiration = cert.expiration, expiration < Date() {
						OrbisStatusPill(title: .localized("Expired"), systemImage: "clock.badge.xmark.fill", color: OrbisPalette.pink)
					} else {
						OrbisStatusPill(title: .localized("Active"), systemImage: "checkmark.circle.fill", color: OrbisPalette.mint)
					}
				}
			} else {
				HStack(alignment: .top, spacing: 10) {
					Image(systemName: "exclamationmark.triangle.fill")
						.font(.subheadline)
						.foregroundStyle(OrbisPalette.amber)
					Text(.localized("No certificate selected yet. Import a .p12 file together with its .mobileprovision."))
						.font(.footnote)
						.foregroundStyle(.secondary)
						.fixedSize(horizontal: false, vertical: true)
				}
			}

			OrbisGlassButton(title: .localized("Manage Certificates"), systemImage: "checkmark.seal", tint: OrbisPalette.cyan) {
				_isCertificatesPresenting = true
			}
		}
		.padding(16)
		.orbisGlassCard(cornerRadius: 24)
	}

	// MARK: - Smart mode

	@ViewBuilder
	private func _smartModeCard() -> some View {
		VStack(alignment: .leading, spacing: 10) {
			HStack(spacing: 12) {
				OrbisIconBadge(systemName: "sparkles", tint: OrbisPalette.violet, size: 36)
				VStack(alignment: .leading, spacing: 2) {
					Text(.localized("Smart Compatibility Mode"))
						.font(.subheadline.weight(.semibold))
						.foregroundStyle(.primary)
					Text(_smartMode
						? .localized("Checks app, profile and certificate together and fixes clear problems before signing.")
						: .localized("Off: signing starts directly and stops at the first error."))
						.font(.caption)
						.foregroundStyle(.secondary)
						.fixedSize(horizontal: false, vertical: true)
				}
				Spacer(minLength: 0)
				Toggle("", isOn: $_smartMode)
					.labelsHidden()
					.tint(OrbisPalette.violet)
					.onChange(of: _smartMode) { _ in
						OrbisHaptics.selection()
					}
			}
		}
		.padding(16)
		.orbisGlassCard(cornerRadius: 24, tint: OrbisPalette.violet)
	}

	// MARK: - Apps

	@ViewBuilder
	private func _appsSection() -> some View {
		VStack(alignment: .leading, spacing: 12) {
			OrbisSectionHeader(
				title: .localized("Choose an App to Sign"),
				subtitle: .localized("Imported apps are signed for the first time. Signed apps can be re-signed."),
				systemImage: "signature",
				tint: OrbisPalette.blue
			)

			if _filteredImported.isEmpty && _filteredSigned.isEmpty {
				VStack(spacing: 14) {
					OrbisEmptyState(
						title: .localized("No Apps Yet"),
						message: .localized("Import an IPA file to start signing. Everything runs locally on this device."),
						systemImage: "tray.and.arrow.down.fill",
						tint: OrbisPalette.blue
					)
					OrbisGlassButton(title: .localized("Import IPA"), systemImage: "square.and.arrow.down.fill", tint: OrbisPalette.violet) {
						_isImportingPresenting = true
					}
				}
				.padding(16)
				.orbisGlassCard(cornerRadius: 24)
			} else {
				if !_filteredImported.isEmpty {
					_appsCard(title: .localized("Imported"), apps: _filteredImported.map { $0 as AppInfoPresentable }, pill: .localized("Sign"), tint: OrbisPalette.blue)
				}
				if !_filteredSigned.isEmpty {
					_appsCard(title: .localized("Signed"), apps: _filteredSigned.map { $0 as AppInfoPresentable }, pill: .localized("Re-sign"), tint: OrbisPalette.violet)
				}
			}
		}
	}

	@ViewBuilder
	private func _appsCard(title: String, apps: [AppInfoPresentable], pill: String, tint: Color) -> some View {
		VStack(alignment: .leading, spacing: 10) {
			Text(String.localized("%@ (%lld)", arguments: title, Int64(apps.count)))
				.font(.caption.weight(.semibold))
				.foregroundStyle(.secondary)
				.textCase(.uppercase)

			VStack(spacing: 10) {
				ForEach(apps, id: \.uuid) { app in
					Button {
						OrbisHaptics.impact(.light)
						_selectedSigningApp = AnyApp(base: app)
					} label: {
						HStack(spacing: 12) {
							FRAppIconView(app: app, size: 46)
							VStack(alignment: .leading, spacing: 2) {
								Text(app.name ?? .localized("Unknown"))
									.font(.subheadline.weight(.semibold))
									.foregroundStyle(.primary)
									.lineLimit(1)
								Text(_subtitle(for: app))
									.font(.caption)
									.foregroundStyle(.secondary)
									.lineLimit(1)
							}
							Spacer(minLength: 6)
							OrbisStatusPill(title: pill, systemImage: "signature", color: tint)
						}
						.contentShape(Rectangle())
					}
					.buttonStyle(OrbisPressStyle(scale: 0.98))

					if app.uuid != apps.last?.uuid {
						Divider().overlay(OrbisPalette.hairline)
					}
				}
			}
		}
		.padding(14)
		.orbisGlassCard(cornerRadius: 24)
	}

	private func _subtitle(for app: AppInfoPresentable) -> String {
		if let version = app.version, let identifier = app.identifier {
			return "\(version) • \(identifier)"
		}
		return app.identifier ?? app.version ?? .localized("Unknown")
	}

	private func _handleImport(_ urls: [URL]) {
		guard !urls.isEmpty else { return }
		for url in urls {
			let id = "FeatherManualDownload_\(UUID().uuidString)"
			let download = _downloadManager.startArchive(from: url, id: id)
			try? _downloadManager.handlePachageFile(url: url, dl: download)
		}
	}
}
