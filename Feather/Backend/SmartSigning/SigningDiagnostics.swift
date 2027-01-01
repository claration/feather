//
//  SigningDiagnostics.swift
//  OrbisSign
//
//  Smart Compatibility Mode: analyzes app, certificate and provisioning profile
//  before signing, collects every issue and suggests compatible combinations.
//  All evaluations use value snapshots so they can run off the main thread
//  without touching Core Data objects.
//  Based on Feather by Samara (GPL-3.0). Modified for OrbisSign.
//

import Foundation
import UIKit
import Zsign
import ZsignC
import NimbleExtensions

// MARK: - Models

enum SigningIssueSeverity: String {
	case error
	case warning
	case info
}

enum SigningIssueCode: String {
	case signingEngineUnavailable
	case appBundleNotFound
	case missingCertificate
	case missingCertificateFiles
	case certificateKeyUnreadable
	case certificateExpired
	case certificateRevoked
	case profileExpired
	case profileUnreadable
	case teamIDMismatch
	case certificateNotInProfile
	case bundleIDNotAllowed
	case appExtensionBundleIDNotAllowed
	case appExtensionNeedsWildcardProfile
	case entitlementsMismatch
	case signatureVerificationFailed
}

struct SigningIssue: Identifiable, Equatable {
	let id: UUID
	let code: SigningIssueCode
	let severity: SigningIssueSeverity
	let title: String
	let message: String
	let solution: String?

	init(
		id: UUID = UUID(),
		code: SigningIssueCode,
		severity: SigningIssueSeverity,
		title: String,
		message: String,
		solution: String? = nil
	) {
		self.id = id
		self.code = code
		self.severity = severity
		self.title = title
		self.message = message
		self.solution = solution
	}

	static func == (lhs: SigningIssue, rhs: SigningIssue) -> Bool {
		lhs.code == rhs.code &&
		lhs.severity == rhs.severity &&
		lhs.title == rhs.title &&
		lhs.message == rhs.message
	}
}

struct SmartSigningFix: Identifiable, Equatable {
	let id: UUID
	let title: String
	let detail: String
	let systemImage: String
	let certificateUUID: String?
	let bundleIdentifier: String?
	let appliesEntitlements: Bool

	init(
		id: UUID = UUID(),
		title: String,
		detail: String,
		systemImage: String = "wand.and.stars",
		certificateUUID: String? = nil,
		bundleIdentifier: String? = nil,
		appliesEntitlements: Bool = false
	) {
		self.id = id
		self.title = title
		self.detail = detail
		self.systemImage = systemImage
		self.certificateUUID = certificateUUID
		self.bundleIdentifier = bundleIdentifier
		self.appliesEntitlements = appliesEntitlements
	}

	static func == (lhs: SmartSigningFix, rhs: SmartSigningFix) -> Bool {
		lhs.title == rhs.title &&
		lhs.certificateUUID == rhs.certificateUUID &&
		lhs.bundleIdentifier == rhs.bundleIdentifier &&
		lhs.appliesEntitlements == rhs.appliesEntitlements
	}
}

struct CertificateMatch: Identifiable, Equatable {
	let certificateUUID: String?
	let certificateIndex: Int
	let certificateName: String
	let profileName: String
	let teamIdentifier: String?
	let commonName: String?
	let issues: [SigningIssue]
	let suggestedBundleIdentifier: String?
	let score: Int

	var id: String {
		certificateUUID ?? "certificate-\(certificateIndex)"
	}

	var isCompatible: Bool {
		!issues.contains { $0.severity == .error }
	}
}

struct SigningDiagnosisReport {
	let issues: [SigningIssue]
	let fixes: [SmartSigningFix]
	let matches: [CertificateMatch]
	let selectedCertificateIndex: Int
	let evaluatedAt: Date

	var blockingIssues: [SigningIssue] {
		issues.filter { $0.severity == .error }
	}

	var warnings: [SigningIssue] {
		issues.filter { $0.severity == .warning }
	}

	var infos: [SigningIssue] {
		issues.filter { $0.severity == .info }
	}

	var isCompatible: Bool {
		blockingIssues.isEmpty
	}
}

struct AppExtensionInfo: Identifiable, Equatable {
	let id: String
	let path: String
	let bundleIdentifier: String?
	let name: String
}

struct DiagnosisContext {
	let app: AppInfoPresentable
	let appDirectory: URL
	let originalBundleID: String
	let targetBundleID: String
	let extensions: [AppExtensionInfo]
}

// MARK: - Certificate snapshot

/// Immutable copy of a stored certificate. Create it on the main thread, then
/// use it freely from background tasks without touching Core Data objects.
struct CertificateSnapshot {
	let uuid: String?
	let certificateName: String
	let revoked: Bool
	let expiration: Date?
	let p12URL: URL?
	let provisionURL: URL?
	let password: String
	let profile: Certificate?

	@MainActor
	init(cert: CertificatePair) {
		let profile = Storage.shared.getProvisionFileDecoded(for: cert)
		self.uuid = cert.uuid
		self.revoked = cert.revoked
		self.expiration = cert.expiration
		self.p12URL = Storage.shared.getFile(.certificate, from: cert)
		self.provisionURL = Storage.shared.getFile(.provision, from: cert)
		self.password = Storage.shared.password(for: cert)
		self.profile = profile
		self.certificateName = cert.nickname ?? profile?.Name ?? .localized("Unknown")
	}
}

// MARK: - Engine

enum SmartSigningEngine {

	// MARK: Engine probe

	struct EngineStatus {
		let isAvailable: Bool
		let title: String
		let detail: String
	}

	/// Checks whether the local Zsign signing engine can run. No remote service is involved.
	static func engineStatus(certificate: CertificateSnapshot? = nil) -> EngineStatus {
		let fm = FileManager.default
		let documents = URL.documentsDirectory

		guard fm.isWritableFile(atPath: documents.path) else {
			return EngineStatus(
				isAvailable: false,
				title: .localized("Signing storage unavailable"),
				detail: .localized("OrbisSign cannot write to its documents folder. Check device storage and try again.")
			)
		}

		guard let certificate else {
			return EngineStatus(
				isAvailable: true,
				title: .localized("Zsign engine ready"),
				detail: .localized("Signing runs locally on this device with Zsign. No remote signing service is required.")
			)
		}

		guard
			let p12 = certificate.p12URL,
			let provision = certificate.provisionURL,
			fm.fileExists(atPath: p12.path),
			fm.fileExists(atPath: provision.path)
		else {
			return EngineStatus(
				isAvailable: true,
				title: .localized("Zsign engine ready"),
				detail: .localized("The selected certificate is missing its .p12 or .mobileprovision file.")
			)
		}

		guard p12_password_check(p12.path, certificate.password) else {
			return EngineStatus(
				isAvailable: true,
				title: .localized("Zsign engine ready"),
				detail: .localized("The certificate key could not be unlocked with the stored password.")
			)
		}

		return EngineStatus(
			isAvailable: true,
			title: .localized("Zsign engine ready"),
			detail: .localized("Signing runs locally on this device with Zsign. The selected certificate unlocks correctly.")
		)
	}

	// MARK: Diagnosis

	static func makeContext(app: AppInfoPresentable, options: Options, appDirectory: URL) -> DiagnosisContext {
		let original = app.identifier ?? ""
		let target = (options.appIdentifier ?? app.identifier ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
		return DiagnosisContext(
			app: app,
			appDirectory: appDirectory,
			originalBundleID: original,
			targetBundleID: target,
			extensions: appExtensions(in: appDirectory)
		)
	}

	static func diagnose(
		app: AppInfoPresentable,
		options: Options,
		selectedCertificate: CertificateSnapshot?,
		selectedIndex: Int,
		allCertificates: [CertificateSnapshot]
	) -> SigningDiagnosisReport {
		var issues: [SigningIssue] = []
		var fixes: [SmartSigningFix] = []
		let fm = FileManager.default

		let engine = engineStatus(certificate: selectedCertificate)
		if !engine.isAvailable {
			issues.append(SigningIssue(
				code: .signingEngineUnavailable,
				severity: .error,
				title: engine.title,
				message: engine.detail,
				solution: .localized("Free device storage or restart OrbisSign, then try again. Signing works fully offline; no remote signing service is required.")
			))
		}

		guard
			let appDirectory = Storage.shared.getAppDirectory(for: app),
			fm.fileExists(atPath: appDirectory.path)
		else {
			issues.append(SigningIssue(
				code: .appBundleNotFound,
				severity: .error,
				title: .localized("App bundle not found"),
				message: .localized("OrbisSign cannot find the extracted app in your library."),
				solution: .localized("Remove this entry from your library and import the IPA again.")
			))
			return SigningDiagnosisReport(
				issues: issues,
				fixes: fixes,
				matches: [],
				selectedCertificateIndex: selectedIndex,
				evaluatedAt: Date()
			)
		}

		let context = makeContext(app: app, options: options, appDirectory: appDirectory)

		if options.signingOption == .default {
			if let certificate = selectedCertificate {
				issues.append(contentsOf: self.issues(for: certificate, context: context))

				if let bundleFix = bundleIDFix(for: certificate, context: context) {
					fixes.append(bundleFix)
				}
				if let entitlementsFix = entitlementsFix(for: certificate, options: options, context: context) {
					fixes.append(entitlementsFix)
				}
			} else {
				issues.append(SigningIssue(
					code: .missingCertificate,
					severity: .error,
					title: .localized("No certificate selected"),
					message: .localized("No signing certificate is selected, so Zsign has no identity to sign with."),
					solution: .localized("Import a .p12 file together with its .mobileprovision, then select the certificate.")
				))
			}
		}

		let matches = certificateMatches(
			context: context,
			certificates: allCertificates,
			selectedCertificate: selectedCertificate
		)

		let hasBlockingIssue = issues.contains { $0.severity == .error }
		if options.signingOption == .default, (selectedCertificate == nil || hasBlockingIssue) {
			if let best = matches.first(where: { $0.isCompatible && $0.certificateUUID != selectedCertificate?.uuid }) {
				let team = best.teamIdentifier.map { " (\($0))" } ?? ""
				var detail = String.localized("This imported certificate and profile match this app.")
				if let bundle = best.suggestedBundleIdentifier {
					detail += " " + String.localized("Bundle ID: %@", arguments: bundle)
				}
				fixes.append(SmartSigningFix(
					title: String.localized("Use %@%@", arguments: best.certificateName, team),
					detail: detail,
					systemImage: "checkmark.seal.fill",
					certificateUUID: best.certificateUUID,
					bundleIdentifier: best.suggestedBundleIdentifier,
					appliesEntitlements: best.suggestedBundleIdentifier != nil
				))
			}
		}

		return SigningDiagnosisReport(
			issues: issues,
			fixes: fixes,
			matches: matches,
			selectedCertificateIndex: selectedIndex,
			evaluatedAt: Date()
		)
	}

	// MARK: Certificate checks

	static func issues(for certificate: CertificateSnapshot, context: DiagnosisContext) -> [SigningIssue] {
		var issues: [SigningIssue] = []
		let fm = FileManager.default

		guard
			let provisionURL = certificate.provisionURL,
			let p12URL = certificate.p12URL,
			fm.fileExists(atPath: provisionURL.path),
			fm.fileExists(atPath: p12URL.path)
		else {
			issues.append(SigningIssue(
				code: .missingCertificateFiles,
				severity: .error,
				title: .localized("Certificate files are missing"),
				message: .localized("The .p12 or .mobileprovision file for the selected certificate is missing on this device."),
				solution: .localized("Import the certificate again with both files.")
			))
			return issues
		}

		guard let profile = certificate.profile else {
			issues.append(SigningIssue(
				code: .profileUnreadable,
				severity: .error,
				title: .localized("Provisioning profile could not be read"),
				message: .localized("The .mobileprovision file is damaged or not a valid provisioning profile."),
				solution: .localized("Download a fresh .mobileprovision from the Apple Developer portal and replace it.")
			))
			return issues
		}

		let now = Date()
		if profile.ExpirationDate < now {
			issues.append(SigningIssue(
				code: .profileExpired,
				severity: .error,
				title: .localized("Provisioning profile expired"),
				message: String.localized("This provisioning profile expired on %@.", arguments: profile.ExpirationDate.formatted(date: .abbreviated, time: .omitted)),
				solution: .localized("Renew the profile in the Apple Developer portal and import it again.")
			))
		}

		if certificate.revoked {
			issues.append(SigningIssue(
				code: .certificateRevoked,
				severity: .error,
				title: .localized("Certificate was revoked"),
				message: .localized("Apple revoked this signing certificate. Apps signed with it will not install or run."),
				solution: .localized("Create a new certificate and provisioning profile, then import them.")
			))
		} else if let expiration = certificate.expiration, expiration < now {
			issues.append(SigningIssue(
				code: .certificateExpired,
				severity: .error,
				title: .localized("Certificate expired"),
				message: String.localized("This signing certificate expired on %@.", arguments: expiration.formatted(date: .abbreviated, time: .omitted)),
				solution: .localized("Create a new certificate and provisioning profile, then import them.")
			))
		}

		guard let identity = CertificateInspector.inspect(p12URL: p12URL, password: certificate.password) else {
			issues.append(SigningIssue(
				code: .certificateKeyUnreadable,
				severity: .error,
				title: .localized("Certificate key could not be opened"),
				message: .localized("The .p12 file could not be unlocked with the stored password, so Zsign cannot use the private key."),
				solution: .localized("Replace the certificate and enter the correct .p12 password.")
			))
			return issues
		}

		let profileTeam = profile.TeamIdentifier.first
		let certificateTeam = identity.teamIdentifier
		let developerCertificates = profile.DeveloperCertificates ?? []
		let listedInProfile: Bool? = developerCertificates.isEmpty ? nil : developerCertificates.contains(identity.derData)

		if let profileTeam, let certificateTeam, profileTeam != certificateTeam {
			issues.append(SigningIssue(
				code: .teamIDMismatch,
				severity: .error,
				title: .localized("Team ID mismatch"),
				message: String.localized("The certificate belongs to %@, but the profile belongs to %@.", arguments: certificateTeam, profileTeam),
				solution: .localized("Use a matching .p12 and .mobileprovision pair. OrbisSign never changes team identifiers.")
			))
		} else if listedInProfile == false {
			issues.append(SigningIssue(
				code: .certificateNotInProfile,
				severity: .error,
				title: .localized("Certificate is not listed in the profile"),
				message: .localized("The profile's DeveloperCertificates do not include this certificate. Use a matching .p12 and .mobileprovision pair."),
				solution: .localized("Pick a certificate whose profile lists it, or import the matching profile.")
			))
		}

		if !context.targetBundleID.isEmpty, let pattern = profileApplicationIdentifier(from: profile) {
			if !bundleIdentifier(context.targetBundleID, matchesPattern: pattern) {
				let allowed = allowedBundleID(for: profile, current: context.targetBundleID) ?? pattern
				issues.append(SigningIssue(
					code: .bundleIDNotAllowed,
					severity: .error,
					title: .localized("Bundle ID not allowed by profile"),
					message: String.localized("The profile allows \"%@\", not \"%@\".", arguments: pattern, context.targetBundleID),
					solution: String.localized("Change the Bundle ID to \"%@\". Smart Compatibility Mode also updates app extensions and entitlements.", arguments: allowed)
				))
			}

			if !context.extensions.isEmpty {
				if !pattern.hasSuffix("*") {
					issues.append(SigningIssue(
						code: .appExtensionNeedsWildcardProfile,
						severity: .warning,
						title: .localized("Profile does not cover app extensions"),
						message: String.localized("This app contains %lld app extension(s), but the profile only allows the main bundle identifier \"%@\".", arguments: Int64(context.extensions.count), pattern),
						solution: String.localized("Use a wildcard profile such as \"%@.*\" that also covers the extensions.", arguments: pattern)
					))
				} else {
					for ext in context.extensions {
						guard let extID = ext.bundleIdentifier, !extID.isEmpty else { continue }
						let rewritten = rewrittenExtensionIdentifier(extID, oldMain: context.originalBundleID, newMain: context.targetBundleID)
						if !bundleIdentifier(rewritten, matchesPattern: pattern) {
							issues.append(SigningIssue(
								code: .appExtensionBundleIDNotAllowed,
								severity: .warning,
								title: .localized("Extension Bundle ID may not match"),
								message: String.localized("\"%@\" becomes \"%@\" and may not match the profile pattern \"%@\".", arguments: extID, rewritten, pattern),
								solution: .localized("Use a wildcard provisioning profile that covers all extension identifiers.")
							))
						}
					}
				}
			}
		}

		return issues
	}

	// MARK: Fixes

	static func bundleIDFix(for certificate: CertificateSnapshot, context: DiagnosisContext) -> SmartSigningFix? {
		guard
			let profile = certificate.profile,
			let suggested = allowedBundleID(for: profile, current: context.targetBundleID),
			suggested != context.targetBundleID
		else {
			return nil
		}

		var detail = String.localized("Updates Info.plist, app extensions and entitlements from the profile.")
		if !context.extensions.isEmpty {
			detail += " " + String.localized("%lld app extension(s) will be updated as well.", arguments: Int64(context.extensions.count))
		}

		return SmartSigningFix(
			title: String.localized("Use allowed Bundle ID \"%@\"", arguments: suggested),
			detail: detail,
			systemImage: "textformat.abc",
			bundleIdentifier: suggested,
			appliesEntitlements: true
		)
	}

	static func entitlementsFix(for certificate: CertificateSnapshot, options: Options, context: DiagnosisContext) -> SmartSigningFix? {
		guard let profile = certificate.profile else { return nil }

		let team = profile.TeamIdentifier.first ?? ""
		guard !team.isEmpty, !context.targetBundleID.isEmpty else { return nil }
		let expected = "\(team).\(context.targetBundleID)"

		if let entitlementsURL = options.appEntitlementsFile {
			guard
				let data = try? Data(contentsOf: entitlementsURL),
				let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
			else {
				return nil
			}

			if let current = plist["application-identifier"] as? String, current == expected {
				return nil
			}

			return SmartSigningFix(
				title: .localized("Rebuild entitlements from profile"),
				detail: String.localized("Creates a new entitlements file with team %@ and Bundle ID \"%@\".", arguments: team, context.targetBundleID),
				systemImage: "doc.badge.gearshape",
				appliesEntitlements: true
			)
		}

		return nil
	}

	// MARK: Certificate matching

	static func certificateMatches(
		context: DiagnosisContext,
		certificates: [CertificateSnapshot],
		selectedCertificate: CertificateSnapshot?
	) -> [CertificateMatch] {
		var results: [CertificateMatch] = []

		for (index, cert) in certificates.enumerated() {
			let certIssues = issues(for: cert, context: context)
			let errorCount = certIssues.filter { $0.severity == .error }.count
			let warningCount = certIssues.filter { $0.severity == .warning }.count

			var score = 100 - (errorCount * 40) - (warningCount * 5)
			if let selectedCertificate, cert.uuid == selectedCertificate.uuid {
				score -= 1
			}

			let identity = cert.p12URL.flatMap { CertificateInspector.inspect(p12URL: $0, password: cert.password) }
			let suggestion = cert.profile.flatMap { allowedBundleID(for: $0, current: context.targetBundleID) }

			results.append(CertificateMatch(
				certificateUUID: cert.uuid,
				certificateIndex: index,
				certificateName: cert.certificateName,
				profileName: cert.profile?.Name ?? .localized("Unknown"),
				teamIdentifier: cert.profile?.TeamIdentifier.first ?? identity?.teamIdentifier,
				commonName: identity?.commonName,
				issues: certIssues,
				suggestedBundleIdentifier: suggestion,
				score: score
			))
		}

		return results.sorted { $0.score > $1.score }
	}

	// MARK: Profile helpers

	/// Returns the bundle identifier pattern from a provisioning profile, without the team prefix.
	static func profileApplicationIdentifier(from profile: Certificate) -> String? {
		let raw = (profile.Entitlements?["application-identifier"]?.value as? String)
			?? (profile.Entitlements?["com.apple.application-identifier"]?.value as? String)
		guard let raw, !raw.isEmpty else { return nil }
		return pattern(from: raw, teamIdentifier: profile.TeamIdentifier.first)
	}

	static func pattern(from raw: String, teamIdentifier: String?) -> String {
		if let teamIdentifier, !teamIdentifier.isEmpty, raw.hasPrefix(teamIdentifier + ".") {
			return String(raw.dropFirst(teamIdentifier.count + 1))
		}

		let parts = raw.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
		if parts.count == 2 {
			let prefix = String(parts[0])
			let rest = String(parts[1])
			let looksLikeTeamID = prefix.count == 10
				&& prefix == prefix.uppercased()
				&& prefix != prefix.lowercased()
				&& prefix.allSatisfy { $0.isLetter || $0.isNumber }
			if looksLikeTeamID {
				return rest
			}
		}

		return raw
	}

	static func bundleIdentifier(_ bundleID: String, matchesPattern pattern: String) -> Bool {
		if pattern == "*" { return true }
		if pattern.hasSuffix("*") {
			let prefix = String(pattern.dropLast())
			return bundleID.hasPrefix(prefix)
		}
		return bundleID == pattern
	}

	/// Returns a bundle identifier that the profile allows. Returns nil when the current ID already matches.
	static func allowedBundleID(for profile: Certificate, current: String) -> String? {
		guard let pattern = profileApplicationIdentifier(from: profile) else { return nil }

		if !current.isEmpty, bundleIdentifier(current, matchesPattern: pattern) {
			return nil
		}

		if pattern == "*" { return nil }

		if pattern.hasSuffix("*") {
			let prefix = String(pattern.dropLast())
			if let last = current.split(separator: ".").last {
				let suffix = String(last)
				let validSuffix = !suffix.isEmpty && suffix.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
				if validSuffix {
					let candidate = prefix + suffix
					if bundleIdentifier(candidate, matchesPattern: pattern) {
						return candidate
					}
				}
			}
			return prefix + "app"
		}

		return pattern
	}

	static func rewrittenExtensionIdentifier(_ extensionID: String, oldMain: String, newMain: String) -> String {
		guard !oldMain.isEmpty else { return extensionID }
		if extensionID == oldMain { return newMain }
		if extensionID.hasPrefix(oldMain + ".") {
			return newMain + extensionID.dropFirst(oldMain.count)
		}
		return extensionID
	}

	/// Builds an entitlements plist from a provisioning profile for a concrete bundle identifier.
	static func entitlementsData(for profile: Certificate, bundleIdentifier: String) -> Data? {
		guard let profileEntitlements = profile.Entitlements else { return nil }
		let team = profile.TeamIdentifier.first ?? ""
		var result: [String: Any] = [:]

		for (key, value) in profileEntitlements {
			switch key {
			case "application-identifier", "com.apple.application-identifier":
				result[key] = "\(team).\(bundleIdentifier)"
			case "com.apple.developer.team-identifier":
				result[key] = value.value
			case "keychain-access-groups":
				if let groups = value.value as? [Any] {
					result[key] = groups.map { group -> Any in
						if let string = group as? String {
							return string.replacingOccurrences(of: "*", with: bundleIdentifier)
						}
						return group
					}
				} else {
					result[key] = value.value
				}
			default:
				result[key] = replaceWildcards(value.value, with: bundleIdentifier)
			}
		}

		if result["application-identifier"] == nil {
			result["application-identifier"] = "\(team).\(bundleIdentifier)"
		}

		return try? PropertyListSerialization.data(fromPropertyList: result, format: .xml, options: 0)
	}

	private static func replaceWildcards(_ value: Any, with bundleIdentifier: String) -> Any {
		if let string = value as? String {
			return string.replacingOccurrences(of: "*", with: bundleIdentifier)
		}
		if let array = value as? [Any] {
			return array.map { replaceWildcards($0, with: bundleIdentifier) }
		}
		if let dictionary = value as? [String: Any] {
			return dictionary.mapValues { replaceWildcards($0, with: bundleIdentifier) }
		}
		return value
	}

	// MARK: App helpers

	static func appExtensions(in appDirectory: URL) -> [AppExtensionInfo] {
		let fm = FileManager.default
		var results: [AppExtensionInfo] = []

		guard let enumerator = fm.enumerator(
			at: appDirectory,
			includingPropertiesForKeys: [.isDirectoryKey],
			options: [.skipsHiddenFiles]
		) else {
			return []
		}

		for case let url as URL in enumerator {
			guard url.pathExtension.lowercased() == "appex" else { continue }
			let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
			guard isDirectory else { continue }

			let infoURL = url.appendingPathComponent("Info.plist")
			let info = NSDictionary(contentsOf: infoURL)
			let bundleID = info?["CFBundleIdentifier"] as? String
			let name = (info?["CFBundleDisplayName"] as? String)
				?? (info?["CFBundleName"] as? String)
				?? url.deletingPathExtension().lastPathComponent
			let relativePath = url.path.replacingOccurrences(of: appDirectory.path, with: "")

			results.append(AppExtensionInfo(
				id: url.path,
				path: relativePath,
				bundleIdentifier: bundleID,
				name: name
			))
			enumerator.skipDescendants()
		}

		return results
	}

	// MARK: Signed app inspection

	/// Inspects a signed app in the library and returns every detectable signing problem.
	/// Call from the main thread: it reads the Core Data certificate relationship.
	static func inspectSignedApp(app: AppInfoPresentable) -> [SigningIssue] {
		var issues: [SigningIssue] = []

		guard let directory = Storage.shared.getAppDirectory(for: app) else {
			return [SigningIssue(
				code: .appBundleNotFound,
				severity: .error,
				title: .localized("App bundle not found"),
				message: .localized("The signed app files are missing from this device."),
				solution: .localized("Delete this entry and sign the app again.")
			)]
		}

		if let executable = Bundle(url: directory)?.executableURL {
			if !Zsign.checkSigned(appExecutable: executable.path) {
				issues.append(SigningIssue(
					code: .signatureVerificationFailed,
					severity: .error,
					title: .localized("Code signature missing or invalid"),
					message: .localized("The main executable is not signed. This app will not install."),
					solution: .localized("Sign the app again.")
				))
			}
		} else {
			issues.append(SigningIssue(
				code: .appBundleNotFound,
				severity: .warning,
				title: .localized("Executable not found"),
				message: .localized("The main executable of this app could not be located."),
				solution: .localized("Sign the app again.")
			))
		}

		let embeddedURL = directory.appendingPathComponent("embedded.mobileprovision")
		if FileManager.default.fileExists(atPath: embeddedURL.path) {
			if let profile = CertificateReader(embeddedURL).decoded {
				if profile.ExpirationDate < Date() {
					issues.append(SigningIssue(
						code: .profileExpired,
						severity: .error,
						title: .localized("Provisioning profile expired"),
						message: .localized("The embedded provisioning profile has expired. The app will stop opening."),
						solution: .localized("Sign the app again with a valid certificate.")
					))
				}
				if
					let bundleID = Bundle(url: directory)?.bundleIdentifier,
					let pattern = profileApplicationIdentifier(from: profile),
					!bundleIdentifier(bundleID, matchesPattern: pattern)
				{
					issues.append(SigningIssue(
						code: .bundleIDNotAllowed,
						severity: .error,
						title: .localized("Bundle ID not allowed by profile"),
						message: String.localized("The embedded profile allows \"%@\", not \"%@\".", arguments: pattern, bundleID),
						solution: .localized("Sign the app again with Smart Compatibility Mode enabled.")
					))
				}
			} else {
				issues.append(SigningIssue(
					code: .profileUnreadable,
					severity: .warning,
					title: .localized("Embedded profile could not be read"),
					message: .localized("The embedded.mobileprovision file is damaged."),
					solution: .localized("Sign the app again.")
				))
			}
		} else {
			issues.append(SigningIssue(
				code: .profileUnreadable,
				severity: .warning,
				title: .localized("No embedded provisioning profile"),
				message: .localized("This app has no embedded.mobileprovision. It may have been signed with the \"Remove Provisioning\" option."),
				solution: nil
			))
		}

		if let certificate = Storage.shared.getCertificate(from: app) {
			if certificate.revoked {
				issues.append(SigningIssue(
					code: .certificateRevoked,
					severity: .error,
					title: .localized("Certificate was revoked"),
					message: .localized("The certificate used for this app was revoked by Apple."),
					solution: .localized("Re-sign the app with a valid certificate.")
				))
			} else if let expiration = certificate.expiration, expiration < Date() {
				issues.append(SigningIssue(
					code: .certificateExpired,
					severity: .error,
					title: .localized("Certificate expired"),
					message: .localized("The certificate used for this app has expired."),
					solution: .localized("Re-sign the app with a valid certificate.")
				))
			}
		} else {
			issues.append(SigningIssue(
				code: .missingCertificate,
				severity: .warning,
				title: .localized("No certificate linked"),
				message: .localized("This app is not linked to an imported certificate. Re-signing needs a selected certificate."),
				solution: .localized("Select a certificate when re-signing.")
			))
		}

		return issues
	}
}
