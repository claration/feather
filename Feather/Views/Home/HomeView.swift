//
//  HomeView.swift
//  OrbisSign
//
//  Home dashboard with overview, quick actions and recent activity.
//  Based on Feather by Samara (GPL-3.0). Modified for OrbisSign.
//

import SwiftUI
import CoreData
import IDeviceSwift
import NimbleViews
import NimbleExtensions

struct HomeView: View {
	@ObservedObject private var _activityCenter = ActivityCenter.shared
	@StateObject private var _downloadManager = DownloadManager.shared

	@AppStorage("feather.selectedCert") private var _storedSelectedCert: Int = 0
	@AppStorage(OrbisPreferences.smartCompatibilityKey) private var _smartMode: Bool = true
	@AppStorage("Feather.installationMethod") private var _installationMethod: Int = 0

	@State private var _isImportingPresenting = false
	@State private var _isCertificatesPresenting = false
	@State private var _isSourcesPresenting = false
	@State private var _isInstallationPresenting = false
	@State private var _isSigningPresenting = false
	@State private var _certificateNames: [String: String] = [:]

	@FetchRequest(
		entity: Imported.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \Imported.date, ascending: false)]
	) private var _importedApps: FetchedResults<Imported>

	@FetchRequest(
		entity: Signed.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \Signed.date, ascending: false)]
	) private var _signedApps: FetchedResults<Signed>

	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .easeInOut(duration: 0.25)
	) private var _certificates: FetchedResults<CertificatePair>

	// MARK: - Computed

	private var _selectedCertificate: CertificatePair? {
		guard _storedSelectedCert >= 0, _storedSelectedCert < _certificates.count else { return nil }
		return _certificates[_storedSelectedCert]
	}

	private var _greeting: String {
		let hour = Calendar.current.component(.hour, from: Date())
		switch hour {
		case 5..<12: return .localized("Good morning")
		case 12..<18: return .localized("Good afternoon")
		default: return .localized("Good evening")
		}
	}

	private var _signingStatus: (title: String, icon: String, color: Color) {
		guard let cert = _selectedCertificate else {
			return (.localized("No Certificate"), "key.slash.fill", OrbisPalette.amber)
		}
		if cert.revoked {
			return (.localized("Certificate Revoked"), "xmark.octagon.fill", OrbisPalette.pink)
		}
		if let expiration = cert.expiration, expiration < Date() {
			return (.localized("Certificate Expired"), "clock.badge.xmark.fill", OrbisPalette.pink)
		}
		return (.localized("Signing Ready"), "signature", OrbisPalette.mint)
	}

	private var _otaStatus: (title: String, icon: String, color: Color) {
		if _installationMethod == 0 {
			let hasCertificate = ServerInstaller.getUrl("server", ext: "crt") != nil
				&& ServerInstaller.getUrl("server", ext: "pem") != nil
			if hasCertificate {
				return (.localized("OTA Ready"), "checkmark.icloud.fill", OrbisPalette.mint)
			}
			return (.localized("OTA Setup Needed"), "exclamationmark.icloud.fill", OrbisPalette.amber)
		} else {
			if FileManager.default.fileExists(atPath: HeartbeatManager.pairingFile()) {
				return (.localized("Tunnel Mode"), "link.circle.fill", OrbisPalette.cyan)
			}
			return (.localized("Pairing Needed"), "exclamationmark.triangle.fill", OrbisPalette.amber)
		}
	}

	private func _certificateName(_ cert: CertificatePair) -> String {
		if let nickname = cert.nickname, !nickname.isEmpty {
			return nickname
		}
		if let uuid = cert.uuid, let name = _certificateNames[uuid] {
			return name
		}
		return .localized("Imported Certificate")
	}

	// MARK: - Body

	var body: some View {
		NBNavigationView(.localized("Home")) {
			ScrollView {
				VStack(spacing: 18) {
					_heroCard()
					_statsGrid()
					_quickActions()
					_activityCard()
				}
				.padding(.horizontal, 16)
				.padding(.top, 6)
				.padding(.bottom, 110)
			}
			.scrollIndicators(.hidden)
			.background { OrbisBackground() }
			.sheet(isPresented: $_isCertificatesPresenting) {
				NBNavigationView(.localized("Certificates")) {
					CertificatesView()
				}
			}
			.sheet(isPresented: $_isSourcesPresenting) {
				SourcesView()
			}
			.sheet(isPresented: $_isSigningPresenting) {
				SignView()
			}
			.sheet(isPresented: $_isInstallationPresenting) {
				NBNavigationView(.localized("Installation")) {
					InstallationView()
				}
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
		.onAppear {
			_loadCertificateNames()
		}
	}

	// MARK: - Hero

	@ViewBuilder
	private func _heroCard() -> some View {
		VStack(alignment: .leading, spacing: 16) {
			HStack(alignment: .top, spacing: 12) {
				VStack(alignment: .leading, spacing: 2) {
					Text(_greeting)
						.font(.subheadline.weight(.medium))
						.foregroundStyle(.secondary)
					Text(verbatim: "OrbisSign")
						.font(.system(size: 34, weight: .heavy, design: .rounded))
						.foregroundStyle(OrbisPalette.intelligenceFullGradient)
				}
				Spacer(minLength: 0)
				FRAppIconView(size: 46)
			}

			Divider()
				.overlay(OrbisPalette.hairline)

			_certificateBlock()

			ScrollView(.horizontal, showsIndicators: false) {
				HStack(spacing: 8) {
					OrbisStatusPill(title: _signingStatus.title, systemImage: _signingStatus.icon, color: _signingStatus.color)
					OrbisStatusPill(title: _otaStatus.title, systemImage: _otaStatus.icon, color: _otaStatus.color)
					OrbisStatusPill(
						title: _smartMode ? .localized("Smart Mode") : .localized("Smart Off"),
						systemImage: "sparkles",
						color: _smartMode ? OrbisPalette.violet : .gray
					)
				}
			}
		}
		.padding(18)
		.orbisGlassCard(cornerRadius: 28, glow: true)
	}

	@ViewBuilder
	private func _certificateBlock() -> some View {
		if let cert = _selectedCertificate {
			VStack(alignment: .leading, spacing: 5) {
				Text(.localized("Selected Certificate"))
					.font(.caption)
					.foregroundStyle(.secondary)
				Text(_certificateName(cert))
					.font(.headline)
					.foregroundStyle(.primary)
					.lineLimit(1)
				if let expiration = cert.expiration {
					let info = expiration.expirationInfo()
					HStack(spacing: 6) {
						Image(systemName: info.icon)
							.font(.caption)
						Text(String.localized("Expires %@", arguments: expiration.formatted(date: .abbreviated, time: .omitted)))
							.font(.caption)
					}
					.foregroundStyle(info.color)
				}
			}
		} else {
			HStack(alignment: .top, spacing: 10) {
				Image(systemName: "exclamationmark.triangle.fill")
					.font(.subheadline)
					.foregroundStyle(OrbisPalette.amber)
				Text(.localized("No certificate selected. Import a .p12 file and its .mobileprovision to start signing."))
					.font(.footnote)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
			}
		}
	}

	// MARK: - Stats

	@ViewBuilder
	private func _statsGrid() -> some View {
		LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
			OrbisStatTile(
				title: .localized("Imported Apps"),
				value: _importedApps.count.description,
				systemImage: "tray.and.arrow.down.fill",
				tint: OrbisPalette.blue
			)
			OrbisStatTile(
				title: .localized("Signed Apps"),
				value: _signedApps.count.description,
				systemImage: "checkmark.seal.fill",
				tint: OrbisPalette.violet
			)
			OrbisStatTile(
				title: .localized("Certificates"),
				value: _certificates.count.description,
				systemImage: "key.fill",
				tint: OrbisPalette.cyan
			)
			OrbisStatTile(
				title: .localized("Signing Engine"),
				value: "Zsign",
				systemImage: "cpu",
				tint: OrbisPalette.pink
			)
		}
	}

	// MARK: - Quick actions

	@ViewBuilder
	private func _quickActions() -> some View {
		VStack(alignment: .leading, spacing: 12) {
			OrbisSectionHeader(
				title: .localized("Quick Actions"),
				subtitle: .localized("Jump straight to the most used tools."),
				systemImage: "bolt.fill",
				tint: OrbisPalette.amber
			)
			LazyVGrid(
				columns: [
					GridItem(.flexible(), spacing: 10),
					GridItem(.flexible(), spacing: 10),
					GridItem(.flexible(), spacing: 10)
				],
				spacing: 10
			) {
				OrbisQuickActionButton(title: .localized("Import IPA"), systemImage: "square.and.arrow.down.fill", tint: OrbisPalette.blue) {
					_isImportingPresenting = true
				}
				OrbisQuickActionButton(title: .localized("Sign Apps"), systemImage: "signature", tint: OrbisPalette.violet) {
					_isSigningPresenting = true
				}
				OrbisQuickActionButton(title: .localized("Certificates"), systemImage: "checkmark.seal.fill", tint: OrbisPalette.cyan) {
					_isCertificatesPresenting = true
				}
				OrbisQuickActionButton(title: .localized("Repositories"), systemImage: "globe.desk.fill", tint: OrbisPalette.indigo) {
					_isSourcesPresenting = true
				}
				OrbisQuickActionButton(title: .localized("OTA Install"), systemImage: "arrow.down.app.fill", tint: OrbisPalette.pink) {
					_isInstallationPresenting = true
				}
			}
		}
	}

	// MARK: - Activity

	@ViewBuilder
	private func _activityCard() -> some View {
		VStack(alignment: .leading, spacing: 12) {
			HStack(alignment: .center) {
				OrbisSectionHeader(
					title: .localized("Recent Activity"),
					subtitle: .localized("Stored only on this device."),
					systemImage: "clock.arrow.circlepath",
					tint: OrbisPalette.violet
				)
				if !_activityCenter.activities.isEmpty {
					Button(.localized("Clear")) {
						withAnimation(reduceMotionAnimation) {
							_activityCenter.clear()
						}
					}
					.font(.caption.weight(.semibold))
					.foregroundStyle(OrbisPalette.violet)
				}
			}

			if _activityCenter.activities.isEmpty {
				Text(.localized("Your imports, signatures, certificate changes and uploads appear here. Nothing leaves this device."))
					.font(.footnote)
					.foregroundStyle(.secondary)
			} else {
				let recent = Array(_activityCenter.activities.prefix(5))
				VStack(spacing: 10) {
					ForEach(recent) { activity in
						OrbisActivityRow(activity: activity)
						if activity.id != recent.last?.id {
							Divider().overlay(OrbisPalette.hairline)
						}
					}
				}
			}
		}
		.padding(16)
		.orbisGlassCard(cornerRadius: 24)
	}

	private var reduceMotionAnimation: Animation? {
		OrbisPreferences.animations ? OrbisMotion.spring : nil
	}

	// MARK: - Helpers

	private func _handleImport(_ urls: [URL]) {
		guard !urls.isEmpty else { return }
		for url in urls {
			let id = "FeatherManualDownload_\(UUID().uuidString)"
			let download = _downloadManager.startArchive(from: url, id: id)
			try? _downloadManager.handlePachageFile(url: url, dl: download)
		}
	}

	private func _loadCertificateNames() {
		// Resolve Core Data and file locations on the main thread, decode off the main thread.
		let pairs: [(String, URL)] = _certificates.compactMap { cert in
			guard let uuid = cert.uuid, let url = Storage.shared.getFile(.provision, from: cert) else { return nil }
			return (uuid, url)
		}
		Task.detached(priority: .utility) {
			var names: [String: String] = [:]
			for (uuid, url) in pairs {
				if let profile = CertificateReader(url).decoded {
					names[uuid] = profile.Name
				}
			}
			await MainActor.run {
				_certificateNames = names
			}
		}
	}
}
