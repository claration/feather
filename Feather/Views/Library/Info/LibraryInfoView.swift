//
//  LibraryInfoView.swift
//  Feather
//
//  Created by samara on 14.04.2025.
//

import SwiftUI
import NimbleViews
import Zsign

// MARK: - View
struct LibraryInfoView: View {
	var app: AppInfoPresentable
	@State private var _appSize: Int64?
	@State private var _signingIssues: [SigningIssue]?
	
	// MARK: Body
	var body: some View {
		NBNavigationView(app.name ?? "", displayMode: .inline) {
			List {
				Section {} header: {
					FRAppIconView(app: app)
						.frame(maxWidth: .infinity, alignment: .center)
				}
				
				_infoSection(for: app)
				_certSection(for: app)
				_signingStatusSection()
				_bundleSection(for: app)
				_executableSection(for: app)
				
				Section {
					#if targetEnvironment(macCatalyst)
					Button(.localized("Open in Finder"), systemImage: "folder") {
						UIApplication.open(Storage.shared.getUuidDirectory(for: app)!)
					}
					#else
					Button(.localized("Open in Files"), systemImage: "folder") {
						UIApplication.open(Storage.shared.getUuidDirectory(for: app)!.toSharedDocumentsURL()!)
					}
					#endif
				}
			}
			.toolbar {
				NBToolbarButton(role: .close)
			}
		}
		.task(id: app.uuid) {
			await _loadDetails()
		}
	}
}

// MARK: - Extension: View
extension LibraryInfoView {
	@ViewBuilder
	private func _infoSection(for app: AppInfoPresentable) -> some View {
		NBSection(.localized("Info")) {
			if let name = app.name {
				_infoCell(.localized("Name"), desc: name)
			}
			
			if let ver = app.version {
				_infoCell(.localized("Version"), desc: ver)
			}
			
			if let id = app.identifier {
				_infoCell(.localized("Identifier"), desc: id)
			}
			
			if let date = app.date {
				_infoCell(.localized("Date Added"), desc: date.formatted())
			}
			
			if let size = _appSize {
				_infoCell(.localized("Size"), desc: _formatBytes(size))
			}
			
			if 
				let name = app.name, 
				let appDirectory = Storage.shared.getAppDirectory(for: app),
				let appMinimumOS = Bundle(url: appDirectory)?.minimumOSVersion
			{
				_infoCell(.localized("Minimum OS"), desc: appMinimumOS)
			}
		}
	}
	
	@ViewBuilder
	private func _certSection(for app: AppInfoPresentable) -> some View {
		if let cert = Storage.shared.getCertificate(from: app) {
			NBSection(.localized("Certificate")) {
				CertificatesCellView(
					cert: cert
				)
			}
		}
	}
	
	@ViewBuilder
	private func _signingStatusSection() -> some View {
		if app.isSigned {
			NBSection(.localized("Signing Status")) {
				if let issues = _signingIssues {
					if issues.isEmpty {
						HStack(alignment: .top, spacing: 10) {
							Image(systemName: "checkmark.seal.fill")
								.foregroundStyle(OrbisPalette.mint)
							Text(.localized("Code signature and provisioning profile are valid."))
								.font(.footnote)
								.foregroundStyle(.secondary)
						}
					} else {
						ForEach(issues) { issue in
							OrbisIssueRow(
								title: issue.title,
								message: issue.message,
								solution: issue.solution,
								color: issue.severity == .error
									? Color(red: 1.0, green: 0.27, blue: 0.23)
									: OrbisPalette.amber,
								systemImage: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill"
							)
						}
					}
				} else {
					HStack(spacing: 10) {
						OrbisPulseRing()
							.scaleEffect(0.6)
							.frame(width: 18, height: 18)
						Text(.localized("Inspecting signature…"))
							.font(.footnote)
							.foregroundStyle(.secondary)
					}
				}
			}
		}
	}
	
	private func _loadDetails() async {
		let directory = Storage.shared.getAppDirectory(for: app)
		let size = await Task.detached(priority: .utility) {
			guard let directory else { return Int64(0) }
			return Self._directorySize(directory)
		}.value
		_appSize = size
		
		if app.isSigned {
			_signingIssues = SmartSigningEngine.inspectSignedApp(app: app)
		}
	}
	
	private static func _directorySize(_ url: URL) -> Int64 {
		let fm = FileManager.default
		guard let enumerator = fm.enumerator(
			at: url,
			includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
			options: [.skipsHiddenFiles]
		) else {
			return 0
		}
		var total: Int64 = 0
		for case let fileURL as URL in enumerator {
			let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
			if values?.isRegularFile == true {
				total += Int64(values?.fileSize ?? 0)
			}
		}
		return total
	}
	
	private func _formatBytes(_ value: Int64) -> String {
		let formatter = ByteCountFormatter()
		formatter.countStyle = .file
		return formatter.string(fromByteCount: value)
	}
	
	@ViewBuilder
	private func _bundleSection(for app: AppInfoPresentable) -> some View {
		NBSection(.localized("Bundle")) {
			NavigationLink(.localized("Alternative Icons")) {
				SigningAlternativeIconView(app: app, appIcon: .constant(nil), isModifing: .constant(false))
			}
			NavigationLink(.localized("Frameworks & PlugIns")) {
				SigningFrameworksView(app: app, options: .constant(nil))
			}
		}
	}
	
	@ViewBuilder
	private func _executableSection(for app: AppInfoPresentable) -> some View {
		NBSection(.localized("Executable")) {
			NavigationLink(.localized("Dylibs")) {
				SigningDylibView(app: app, options: .constant(nil))
			}
			NavigationLink(.localized("Entitlements")) {
				if 
					let path = Bundle(url: Storage.shared.getAppDirectory(for: app)!)?.executableURL?.path,
					let data = LCGetMachOEntitlements(path),
					let rawDict = (try? PropertyListSerialization.propertyList(
						from: data,
						options: [],
						format: nil
					)) as? [String: Any] 
				{
					let binaryEntitlementsDict = rawDict.mapValues { AnyCodable($0) }
					CertificatesInfoEntitlementView(entitlements: binaryEntitlementsDict)
				} else {
					Text(.localized("No Entitlements listed."))
						.font(.footnote)
						.foregroundColor(.disabled())
				}
			}
		}
	}
	
	@ViewBuilder
	private func _infoCell(_ title: String, desc: String) -> some View {
		LabeledContent(title) {
			Text(desc)
		}
		.copyableText(desc)
	}
}
