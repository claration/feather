//
//  SelfHostedOTAView.swift
//  OrbisSign
//
//  Self-hosted OTA distribution: inspect IPA, generate manifest.plist from real
//  IPA metadata, verify URLs, build itms-services links and upload optionally.
//  This is an addition to Feather's built-in installation server.
//  Based on Feather by Samara (GPL-3.0). Modified for OrbisSign.
//

import SwiftUI
import UIKit
import NimbleViews
import NimbleExtensions

struct SelfHostedOTAView: View {
	@StateObject private var _store = OTAConfigurationStore.shared

	@State private var _selectedIPA: URL?
	@State private var _securityScopedURL: URL?
	@State private var _metadata: IPAMetadata?
	@State private var _isInspecting = false
	@State private var _inspectError: String?
	@State private var _isImportingIPA = false

	@State private var _isCheckingIPA = false
	@State private var _ipaStatus: OTAURLStatus?

	@State private var _generatedManifest: String?
	@State private var _manifestError: String?

	@State private var _isVerifyingManifest = false
	@State private var _manifestVerification: ManifestVerification?

	@State private var _isShowingManifest = false
	@State private var _manifestToShow: String?

	@State private var _uploader = OTAFileUploader()
	@State private var _isUploading = false
	@State private var _uploadProgress: Double = 0
	@State private var _uploadMessage: String?

	@State private var _toastMessage: String?

	private var _installLink: String? {
		OTAManifestBuilder.installLink(manifestURLString: _store.configuration.manifestURLString)
	}

	// MARK: - Body

	var body: some View {
		NBList(.localized("Self-Hosted OTA")) {
			_ipaSection()
			_manifestSection()
			_hostSection()
			_linkSection()
			_uploadSection()
		}
		#if targetEnvironment(macCatalyst)
		.fileImporter(
			isPresented: $_isImportingIPA,
			allowedContentTypes: [.ipa, .tipa]
		) { result in
			if let url = try? result.get() {
				_selectIPA(url)
			}
		}
		#else
		.sheet(isPresented: $_isImportingIPA) {
			FileImporterRepresentableView(
				allowedContentTypes: [.ipa, .tipa],
				onDocumentsPicked: { urls in
					if let url = urls.first {
						_selectIPA(url)
					}
				}
			)
			.ignoresSafeArea()
		}
		#endif
		.sheet(isPresented: $_isShowingManifest) {
			_manifestSheet()
		}
		.overlay(alignment: .bottom) {
			if let toast = _toastMessage {
				Text(toast)
					.font(.footnote.weight(.semibold))
					.foregroundStyle(.white)
					.padding(.horizontal, 16)
					.padding(.vertical, 10)
					.background(OrbisPalette.violet.opacity(0.92), in: Capsule())
					.padding(.bottom, 20)
					.transition(.move(edge: .bottom).combined(with: .opacity))
			}
		}
	}

	// MARK: - 1. IPA

	@ViewBuilder
	private func _ipaSection() -> some View {
		Section {
			Button(.localized("Select IPA File"), systemImage: "doc.badge.plus") {
				_isImportingIPA = true
			}

			if _selectedIPA != nil {
				_localIPACard()
			}

			TextField(.localized("HTTPS IPA URL"), text: $_store.configuration.ipaURLString)
				.keyboardType(.URL)
				.textInputAutocapitalization(.never)
				.autocorrectionDisabled()

			Button {
				_checkIPAURL()
			} label: {
				Label(_isCheckingIPA ? .localized("Checking…") : .localized("Check IPA URL"), systemImage: "network")
			}
			.disabled(_isCheckingIPA)

			if let status = _ipaStatus {
				_statusRow(status.isReachable, message: status.message)
			}
		} header: {
			Text(.localized("1. Provide IPA"))
		} footer: {
			Text(.localized("Choose a signed IPA from Files to read its real metadata, or enter the HTTPS address where your IPA is already hosted."))
		}
	}

	@ViewBuilder
	private func _localIPACard() -> some View {
		if _isInspecting {
			HStack(spacing: 10) {
				OrbisPulseRing()
				Text(.localized("Reading IPA…"))
					.font(.footnote)
					.foregroundStyle(.secondary)
			}
		} else if let error = _inspectError {
			OrbisIssueRow(
				title: .localized("IPA could not be read"),
				message: error,
				color: OrbisPalette.pink
			)
		} else if let metadata = _metadata {
			VStack(alignment: .leading, spacing: 10) {
				HStack(spacing: 12) {
					if let data = metadata.iconData, let image = UIImage(data: data) {
						Image(uiImage: image)
							.resizable()
							.scaledToFill()
							.frame(width: 46, height: 46)
							.clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
					} else {
						OrbisIconBadge(systemName: "shippingbox.fill", tint: OrbisPalette.blue, size: 46)
					}
					VStack(alignment: .leading, spacing: 2) {
						Text(metadata.title)
							.font(.subheadline.weight(.semibold))
							.lineLimit(1)
						Text("\(metadata.version) • \(metadata.bundleIdentifier)")
							.font(.caption)
							.foregroundStyle(.secondary)
							.lineLimit(1)
					}
				}

				HStack(spacing: 8) {
					OrbisStatusPill(
						title: metadata.hasCodeSignature ? .localized("Signed") : .localized("Not Signed"),
						systemImage: metadata.hasCodeSignature ? "checkmark.seal.fill" : "exclamationmark.triangle.fill",
						color: metadata.hasCodeSignature ? OrbisPalette.mint : OrbisPalette.amber
					)
					OrbisStatusPill(
						title: metadata.hasProvisioningProfile ? .localized("Profile Embedded") : .localized("No Profile"),
						systemImage: "doc.text.fill",
						color: metadata.hasProvisioningProfile ? OrbisPalette.cyan : OrbisPalette.amber
					)
				}

				Text(String.localized("File: %@ (%@)", arguments: metadata.fileName, _formatBytes(metadata.fileSize)))
					.font(.caption2)
					.foregroundStyle(.secondary)
			}
			.padding(.vertical, 4)
		}
	}

	// MARK: - 2. Manifest

	@ViewBuilder
	private func _manifestSection() -> some View {
		Section {
			TextField(.localized("Icon URL (optional, HTTPS)"), text: $_store.configuration.iconURLString)
				.keyboardType(.URL)
				.textInputAutocapitalization(.never)
				.autocorrectionDisabled()

			Button {
				_generateManifest()
			} label: {
				Label(.localized("Generate manifest.plist"), systemImage: "doc.badge.gearshape")
			}

			if let error = _manifestError {
				OrbisIssueRow(title: .localized("Manifest not created"), message: error, color: OrbisPalette.amber)
			}

			if let manifest = _generatedManifest, let metadata = _metadata {
				OrbisInfoRow(title: .localized("Title"), value: metadata.title, systemImage: "app")
				OrbisInfoRow(title: .localized("Bundle ID"), value: metadata.bundleIdentifier, systemImage: "number")
				OrbisInfoRow(title: .localized("Version"), value: metadata.version, systemImage: "tag")

				Button(.localized("Show Manifest"), systemImage: "doc.text") {
					_manifestToShow = manifest
					_isShowingManifest = true
				}
				Button(.localized("Copy Manifest"), systemImage: "doc.on.doc") {
					UIPasteboard.general.string = manifest
					OrbisHaptics.notify(.success)
					_showToast(.localized("Manifest copied."))
				}
				Button(.localized("Export manifest.plist"), systemImage: "square.and.arrow.up") {
					_exportManifest(manifest)
				}
			}
		} header: {
			Text(.localized("2. Generate Manifest"))
		} footer: {
			Text(.localized("The manifest is built from the selected IPA's Info.plist. Select an IPA file first and enter its public HTTPS address above."))
		}
	}

	// MARK: - 3. Host

	@ViewBuilder
	private func _hostSection() -> some View {
		Section {
			TextField(.localized("HTTPS Manifest URL"), text: $_store.configuration.manifestURLString)
				.keyboardType(.URL)
				.textInputAutocapitalization(.never)
				.autocorrectionDisabled()

			Button {
				_verifyManifest()
			} label: {
				Label(_isVerifyingManifest ? .localized("Checking…") : .localized("Verify Manifest URL"), systemImage: "checkmark.shield")
			}
			.disabled(_isVerifyingManifest)

			if let verification = _manifestVerification {
				_statusRow(verification.isValid, message: verification.isValid
					? String.localized("The manifest is reachable and valid.")
					: verification.issues.joined(separator: "\n"))

				if verification.isValid {
					if let title = verification.title {
						OrbisInfoRow(title: .localized("Title"), value: title, systemImage: "app")
					}
					if let bundleID = verification.bundleIdentifier {
						OrbisInfoRow(title: .localized("Bundle ID"), value: bundleID, systemImage: "number")
					}
					if let version = verification.version {
						OrbisInfoRow(title: .localized("Version"), value: version, systemImage: "tag")
					}
					if let ipa = verification.ipaURLString {
						OrbisInfoRow(title: .localized("IPA URL"), value: ipa, systemImage: "link")
					}
				}
			}
		} header: {
			Text(.localized("3. Host & Verify"))
		} footer: {
			Text(.localized("Upload manifest.plist to your own HTTPS server, then enter its public address here. OrbisSign checks that the URL really returns a valid manifest."))
		}
	}

	// MARK: - 4. Install link

	@ViewBuilder
	private func _linkSection() -> some View {
		Section {
			if let link = _installLink {
				Text(link)
					.font(.system(.footnote, design: .monospaced))
					.foregroundStyle(.primary)
					.textSelection(.enabled)

				Button(.localized("Copy Link"), systemImage: "doc.on.doc") {
					UIPasteboard.general.string = link
					OrbisHaptics.notify(.success)
					_showToast(.localized("Install link copied."))
				}
				Button(.localized("Share Link"), systemImage: "square.and.arrow.up") {
					UIActivityViewController.show(activityItems: [link])
				}
				Button(.localized("Open Link"), systemImage: "arrow.up.forward.app") {
					UIApplication.open(link)
				}
				Button(.localized("Show Manifest"), systemImage: "doc.text.magnifyingglass") {
					if let manifest = _generatedManifest {
						_manifestToShow = manifest
						_isShowingManifest = true
					} else {
						_showToast(.localized("Generate the manifest first."))
					}
				}
				if let verification = _manifestVerification, let ipa = verification.ipaURLString {
					OrbisInfoRow(title: .localized("IPA on server"), value: ipa, systemImage: "link")
				}
			} else {
				Text(.localized("Enter a valid HTTPS manifest URL above to create the itms-services:// install link."))
					.font(.footnote)
					.foregroundStyle(.secondary)
			}
		} header: {
			Text(.localized("4. Installation Link"))
		} footer: {
			Text(.localized("The manifest URL is percent-encoded inside the link: itms-services://?action=download-manifest&url=…"))
		}
	}

	// MARK: - Upload

	@ViewBuilder
	private func _uploadSection() -> some View {
		Section {
			TextField(.localized("HTTPS Upload Endpoint"), text: $_store.configuration.uploadEndpointString)
				.keyboardType(.URL)
				.textInputAutocapitalization(.never)
				.autocorrectionDisabled()

			Picker(.localized("Upload Method"), selection: $_store.configuration.uploadMethod) {
				ForEach(OTAUploadMethod.allCases) { method in
					Text(method.title).tag(method)
				}
			}

			if _store.configuration.uploadMethod == .postMultipart {
				TextField(.localized("Form Field Name"), text: $_store.configuration.uploadFieldName)
					.textInputAutocapitalization(.never)
					.autocorrectionDisabled()
			}

			SecureField(.localized("Bearer Token (optional)"), text: $_store.uploadToken)

			if _isUploading {
				OrbisProgressBar(value: _uploadProgress)
					.padding(.vertical, 4)
				Text(String.localized("Uploading… %lld%%", arguments: Int64((_uploadProgress * 100).rounded())))
					.font(.caption)
					.foregroundStyle(.secondary)
				Button(.localized("Cancel Upload"), systemImage: "xmark.circle", role: .destructive) {
					_uploader.cancel()
				}
			} else {
				Button {
					_startUpload()
				} label: {
					Label(.localized("Upload Selected IPA"), systemImage: "arrow.up.circle")
				}
			}

			if let message = _uploadMessage {
				Text(message)
					.font(.footnote)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
			}
		} header: {
			Text(.localized("Upload (Optional)"))
		} footer: {
			Text(.localized("OrbisSign uploads only to the endpoint you enter here; there is no default upload endpoint. The token is stored in the Keychain and sent as a Bearer header."))
		}
	}

	// MARK: - Manifest sheet

	@ViewBuilder
	private func _manifestSheet() -> some View {
		NBNavigationView("manifest.plist", displayMode: .inline) {
			ScrollView {
				Text(_manifestToShow ?? "")
					.font(.system(.footnote, design: .monospaced))
					.foregroundStyle(.primary)
					.textSelection(.enabled)
					.frame(maxWidth: .infinity, alignment: .leading)
					.padding(16)
			}
			.background { OrbisBackground() }
			.toolbar {
				NBToolbarButton(role: .dismiss)
			}
		}
	}

	// MARK: - Status row

	@ViewBuilder
	private func _statusRow(_ ok: Bool, message: String) -> some View {
		HStack(alignment: .top, spacing: 8) {
			Image(systemName: ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
				.font(.footnote.weight(.semibold))
				.foregroundStyle(ok ? OrbisPalette.mint : OrbisPalette.pink)
			Text(message)
				.font(.footnote)
				.foregroundStyle(.secondary)
				.fixedSize(horizontal: false, vertical: true)
		}
	}

	// MARK: - Actions

	private func _selectIPA(_ url: URL) {
		_securityScopedURL?.stopAccessingSecurityScopedResource()
		let didStart = url.startAccessingSecurityScopedResource()
		_securityScopedURL = didStart ? url : nil
		_selectedIPA = url
		_metadata = nil
		_inspectError = nil
		_ipaStatus = nil
		_generatedManifest = nil
		_manifestError = nil
		_manifestVerification = nil
		_uploadMessage = nil
		_uploadProgress = 0

		if let cached = IPAInspector.shared.cachedMetadata(for: url) {
			_metadata = cached
			return
		}

		_isInspecting = true
		Task {
			do {
				let metadata = try await IPAInspector.shared.inspect(url: url)
				await MainActor.run {
					_metadata = metadata
					_isInspecting = false
				}
			} catch {
				await MainActor.run {
					_inspectError = error.localizedDescription
					_isInspecting = false
				}
			}
		}
	}

	private func _checkIPAURL() {
		do {
			let url = try OTAURLValidator.url(from: _store.configuration.ipaURLString)
			_isCheckingIPA = true
			_ipaStatus = nil
			Task {
				let status = await OTANetwork.check(url: url)
				await MainActor.run {
					_ipaStatus = status
					_isCheckingIPA = false
					OrbisHaptics.notify(status.isReachable ? .success : .error)
				}
			}
		} catch {
			_ipaStatus = OTAURLStatus(isReachable: false, statusCode: nil, contentType: nil, contentLength: nil, message: error.localizedDescription)
		}
	}

	private func _generateManifest() {
		guard let metadata = _metadata else {
			_manifestError = .localized("Select an IPA file first. Manifest values come from the actual IPA.")
			return
		}

		do {
			let ipaURL = try OTAURLValidator.url(from: _store.configuration.ipaURLString)
			var iconURL: String?
			let trimmedIcon = _store.configuration.iconURLString.trimmingCharacters(in: .whitespacesAndNewlines)
			if !trimmedIcon.isEmpty {
				_ = try OTAURLValidator.url(from: trimmedIcon)
				iconURL = trimmedIcon
			}

			guard
				let data = OTAManifestBuilder.manifestData(metadata: metadata, ipaURL: ipaURL.absoluteString, iconURL: iconURL),
				let xml = String(data: data, encoding: .utf8)
			else {
				_manifestError = .localized("The manifest could not be created.")
				return
			}

			_generatedManifest = xml
			_manifestError = nil
			OrbisHaptics.notify(.success)
			_showToast(.localized("manifest.plist generated."))
		} catch {
			_manifestError = error.localizedDescription
		}
	}

	private func _verifyManifest() {
		do {
			let url = try OTAURLValidator.url(from: _store.configuration.manifestURLString)
			_isVerifyingManifest = true
			_manifestVerification = nil
			Task {
				let verification = await OTAManifestVerifier.verify(manifestURL: url)
				await MainActor.run {
					_manifestVerification = verification
					_isVerifyingManifest = false
					OrbisHaptics.notify(verification.isValid ? .success : .error)
				}
			}
		} catch {
			_manifestVerification = ManifestVerification(
				isValid: false,
				issues: [error.localizedDescription],
				bundleIdentifier: nil,
				version: nil,
				title: nil,
				ipaURLString: nil,
				iconURLString: nil
			)
		}
	}

	private func _exportManifest(_ xml: String) {
		guard let data = xml.data(using: .utf8) else { return }
		let url = FileManager.default.temporaryDirectory.appendingPathComponent("manifest.plist")
		do {
			try data.write(to: url, options: .atomic)
			UIActivityViewController.show(activityItems: [url])
		} catch {
			_showToast(error.localizedDescription)
		}
	}

	private func _startUpload() {
		guard let ipa = _selectedIPA else {
			_uploadMessage = .localized("Select an IPA file first.")
			return
		}

		do {
			let endpoint = try OTAURLValidator.url(from: _store.configuration.uploadEndpointString)
			_isUploading = true
			_uploadProgress = 0
			_uploadMessage = nil

			let method = _store.configuration.uploadMethod
			let fieldName = _store.configuration.uploadFieldName
			let token = _store.uploadToken
			let uploader = _uploader

			Task {
				do {
					let result = try await uploader.upload(
						fileURL: ipa,
						endpoint: endpoint,
						method: method,
						fieldName: fieldName,
						token: token,
						progress: { value in
							Task { @MainActor in
								_uploadProgress = value
							}
						}
					)
					await MainActor.run {
						_isUploading = false
						_uploadProgress = 1
						_uploadMessage = String.localized("Upload finished with HTTP %lld. Enter the public IPA URL above if it differs from the upload endpoint.", arguments: Int64(result.statusCode))
						OrbisHaptics.notify(.success)
					}
				} catch is CancellationError {
					await MainActor.run {
						_isUploading = false
						_uploadMessage = .localized("Upload cancelled.")
					}
				} catch {
					await MainActor.run {
						_isUploading = false
						_uploadMessage = error.localizedDescription
						OrbisHaptics.notify(.error)
					}
				}
			}
		} catch {
			_uploadMessage = error.localizedDescription
		}
	}

	private func _showToast(_ text: String) {
		withAnimation(OrbisMotion.spring) {
			_toastMessage = text
		}
		let message = text
		DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
			if _toastMessage == message {
				withAnimation(.easeOut(duration: 0.25)) {
					_toastMessage = nil
				}
			}
		}
	}

	private func _formatBytes(_ value: Int64) -> String {
		let formatter = ByteCountFormatter()
		formatter.countStyle = .file
		return formatter.string(fromByteCount: value)
	}
}
