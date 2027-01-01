//
//  OTADistribution.swift
//  OrbisSign
//
//  Self-hosted OTA distribution helpers: IPA inspection, manifest generation,
//  URL validation, reachability checks, manifest verification and uploads.
//  This extends Feather's built-in OTA server; it does not replace it.
//  Based on Feather by Samara (GPL-3.0). Modified for OrbisSign.
//

import Foundation
import UIKit
import Zip
import NimbleExtensions

// MARK: - Errors

enum OTADistributionError: LocalizedError {
	case invalidURL(String)
	case httpsRequired(String)
	case fileNotFound(String)
	case inspectionFailed(String)
	case invalidIPA(String)
	case missingPlistValue(String)
	case uploadFailed(String)

	var errorDescription: String? {
		switch self {
		case .invalidURL:
			return .localized("The URL is not valid. Enter a complete address such as https://example.com/app.ipa.")
		case .httpsRequired:
			return .localized("OTA installation requires HTTPS. HTTP links are not accepted by iOS.")
		case .fileNotFound(let name):
			return String.localized("File not found: %@", arguments: name)
		case .inspectionFailed(let reason):
			return String.localized("The IPA could not be inspected: %@", arguments: reason)
		case .invalidIPA(let reason):
			return String.localized("Not a valid IPA file: %@", arguments: reason)
		case .missingPlistValue(let key):
			return String.localized("The IPA is missing %@ in its Info.plist.", arguments: key)
		case .uploadFailed(let reason):
			return String.localized("Upload failed: %@", arguments: reason)
		}
	}
}

// MARK: - Configuration

enum OTAUploadMethod: String, Codable, CaseIterable, Identifiable {
	case put
	case postMultipart

	var id: String { rawValue }

	var title: String {
		switch self {
		case .put: return "HTTP PUT"
		case .postMultipart: return "HTTP POST (multipart)"
		}
	}
}

struct SelfHostedOTAConfiguration: Codable, Equatable {
	var ipaURLString: String = ""
	var manifestURLString: String = ""
	var iconURLString: String = ""
	var uploadEndpointString: String = ""
	var uploadMethod: OTAUploadMethod = .put
	var uploadFieldName: String = "file"
}

/// Stores the self-hosted OTA settings. The upload token lives in the Keychain.
final class OTAConfigurationStore: ObservableObject {
	static let shared = OTAConfigurationStore()
	static let uploadTokenKey = "ota.upload-token"

	private let _key = "Orbis.ota.selfHosted"

	@Published var configuration: SelfHostedOTAConfiguration {
		didSet { _persist() }
	}

	@Published var uploadToken: String {
		didSet {
			if uploadToken.isEmpty {
				KeychainStore.delete(Self.uploadTokenKey)
			} else {
				KeychainStore.set(uploadToken, for: Self.uploadTokenKey)
			}
		}
	}

	private init() {
		if
			let data = UserDefaults.standard.data(forKey: _key),
			let decoded = try? JSONDecoder().decode(SelfHostedOTAConfiguration.self, from: data)
		{
			configuration = decoded
		} else {
			configuration = SelfHostedOTAConfiguration()
		}
		uploadToken = KeychainStore.get(Self.uploadTokenKey) ?? ""
	}

	private func _persist() {
		if let data = try? JSONEncoder().encode(configuration) {
			UserDefaults.standard.set(data, forKey: _key)
		}
	}
}

// MARK: - URL validation

enum OTAURLValidator {
	static func url(from string: String, requireHTTPS: Bool = true) throws -> URL {
		let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
		guard
			!trimmed.isEmpty,
			let components = URLComponents(string: trimmed),
			let scheme = components.scheme?.lowercased(),
			let host = components.host,
			!host.isEmpty
		else {
			throw OTADistributionError.invalidURL(trimmed)
		}

		if requireHTTPS && scheme != "https" {
			throw OTADistributionError.httpsRequired(trimmed)
		}

		guard let url = components.url else {
			throw OTADistributionError.invalidURL(trimmed)
		}
		return url
	}
}

// MARK: - IPA metadata

struct IPAMetadata: Equatable {
	let fileName: String
	let fileSize: Int64
	let bundleIdentifier: String
	let version: String
	let build: String?
	let title: String
	let minimumOSVersion: String?
	let hasCodeSignature: Bool
	let hasProvisioningProfile: Bool
	let iconData: Data?
	let inspectedAt: Date
}

/// Extracts app metadata from an actual IPA file. Extraction streams to a temp
/// folder on a background queue and is removed right after inspection.
final class IPAInspector {
	static let shared = IPAInspector()

	private final class MetadataBox: NSObject {
		let metadata: IPAMetadata
		init(_ metadata: IPAMetadata) { self.metadata = metadata }
	}

	private let _cache = NSCache<NSString, MetadataBox>()

	private init() {}

	private func _cacheKey(for url: URL) -> NSString {
		let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
		let modified = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
		let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
		return "\(url.path)#\(modified)#\(size)" as NSString
	}

	func cachedMetadata(for url: URL) -> IPAMetadata? {
		_cache.object(forKey: _cacheKey(for: url))?.metadata
	}

	func inspect(url: URL) async throws -> IPAMetadata {
		let key = _cacheKey(for: url)
		if let cached = _cache.object(forKey: key) {
			return cached.metadata
		}

		let metadata = try await Task.detached(priority: .userInitiated) {
			try Self._inspect(url: url)
		}.value

		_cache.setObject(MetadataBox(metadata), forKey: key)
		return metadata
	}

	private static func _inspect(url: URL) throws -> IPAMetadata {
		let fm = FileManager.default

		guard fm.fileExists(atPath: url.path) else {
			throw OTADistributionError.fileNotFound(url.lastPathComponent)
		}
		guard url.pathExtension.lowercased() == "ipa" else {
			throw OTADistributionError.invalidIPA(.localized("The file extension must be .ipa."))
		}

		let fileSize = ((try? fm.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.int64Value ?? 0
		let workDir = fm.temporaryDirectory.appendingPathComponent("OrbisIPAInspect-\(UUID().uuidString)", isDirectory: true)
		try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
		defer { try? fm.removeItem(at: workDir) }

		Zip.addCustomFileExtension("ipa")
		do {
			try Zip.unzipFile(url, destination: workDir, overwrite: true, password: nil, progress: nil)
		} catch {
			throw OTADistributionError.inspectionFailed(error.localizedDescription)
		}

		let payload = workDir.appendingPathComponent("Payload")
		guard let children = try? fm.contentsOfDirectory(at: payload, includingPropertiesForKeys: nil) else {
			throw OTADistributionError.invalidIPA(.localized("The archive has no Payload folder."))
		}
		guard let appDir = children.first(where: { $0.pathExtension.lowercased() == "app" }) else {
			throw OTADistributionError.invalidIPA(.localized("The Payload folder has no .app bundle."))
		}

		let infoURL = appDir.appendingPathComponent("Info.plist")
		guard
			let infoData = try? Data(contentsOf: infoURL),
			let info = (try? PropertyListSerialization.propertyList(from: infoData, options: [], format: nil)) as? [String: Any]
		else {
			throw OTADistributionError.invalidIPA(.localized("Info.plist could not be read."))
		}

		guard let bundleID = info["CFBundleIdentifier"] as? String, !bundleID.isEmpty else {
			throw OTADistributionError.missingPlistValue("CFBundleIdentifier")
		}
		guard let version = info["CFBundleShortVersionString"] as? String, !version.isEmpty else {
			throw OTADistributionError.missingPlistValue("CFBundleShortVersionString")
		}

		let build = info["CFBundleVersion"] as? String
		let title = (info["CFBundleDisplayName"] as? String)
			?? (info["CFBundleName"] as? String)
			?? appDir.deletingPathExtension().lastPathComponent
		let minOS = info["MinimumOSVersion"] as? String

		let hasSignature = fm.fileExists(atPath: appDir.appendingPathComponent("_CodeSignature/CodeResources").path)
		let hasProvision = fm.fileExists(atPath: appDir.appendingPathComponent("embedded.mobileprovision").path)

		return IPAMetadata(
			fileName: url.lastPathComponent,
			fileSize: fileSize,
			bundleIdentifier: bundleID,
			version: version,
			build: build,
			title: title,
			minimumOSVersion: minOS,
			hasCodeSignature: hasSignature,
			hasProvisioningProfile: hasProvision,
			iconData: _iconData(in: appDir, info: info),
			inspectedAt: Date()
		)
	}

	private static func _iconData(in appDir: URL, info: [String: Any]) -> Data? {
		let fm = FileManager.default
		guard let files = try? fm.contentsOfDirectory(at: appDir, includingPropertiesForKeys: nil) else { return nil }
		let pngs = files.filter { $0.pathExtension.lowercased() == "png" }
		guard !pngs.isEmpty else { return nil }

		var candidates: [URL] = []

		if
			let icons = info["CFBundleIcons"] as? [String: Any],
			let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
			let iconFiles = primary["CFBundleIconFiles"] as? [String]
		{
			for name in iconFiles {
				let base = name.replacingOccurrences(of: ".png", with: "")
				candidates.append(contentsOf: pngs.filter { $0.lastPathComponent.hasPrefix(base) })
			}
		}

		if let iconFile = info["CFBundleIconFile"] as? String, !iconFile.isEmpty {
			let base = iconFile.replacingOccurrences(of: ".png", with: "")
			candidates.append(contentsOf: pngs.filter {
				$0.lastPathComponent.hasPrefix(base) || $0.lastPathComponent == iconFile || $0.lastPathComponent == base + ".png"
			})
		}

		if candidates.isEmpty {
			candidates = pngs.filter {
				$0.lastPathComponent.hasPrefix("AppIcon") || $0.lastPathComponent.localizedCaseInsensitiveContains("icon")
			}
		}

		guard let best = candidates.max(by: { _iconScore($0.lastPathComponent) < _iconScore($1.lastPathComponent) }) else {
			return nil
		}

		let size = ((try? fm.attributesOfItem(atPath: best.path)[.size]) as? NSNumber)?.int64Value ?? 0
		guard size > 0, size <= 4 * 1024 * 1024 else { return nil }
		return try? Data(contentsOf: best)
	}

	private static func _iconScore(_ name: String) -> Int {
		name.components(separatedBy: CharacterSet.decimalDigits.inverted)
			.compactMap { Int($0) }
			.reduce(0, +)
	}
}

// MARK: - Manifest

enum OTAManifestBuilder {
	static func manifest(metadata: IPAMetadata, ipaURL: String, iconURL: String? = nil) -> [String: Any] {
		var assets: [[String: String]] = [
			["kind": "software-package", "url": ipaURL]
		]

		if let iconURL, !iconURL.isEmpty {
			assets.append(["kind": "display-image", "url": iconURL])
			assets.append(["kind": "full-size-image", "url": iconURL])
		}

		return [
			"items": [[
				"assets": assets,
				"metadata": [
					"bundle-identifier": metadata.bundleIdentifier,
					"bundle-version": metadata.version,
					"kind": "software",
					"title": metadata.title
				]
			]]
		]
	}

	static func manifestData(metadata: IPAMetadata, ipaURL: String, iconURL: String? = nil) -> Data? {
		try? PropertyListSerialization.data(
			fromPropertyList: manifest(metadata: metadata, ipaURL: ipaURL, iconURL: iconURL),
			format: .xml,
			options: 0
		)
	}

	static func manifestString(metadata: IPAMetadata, ipaURL: String, iconURL: String? = nil) -> String? {
		manifestData(metadata: metadata, ipaURL: ipaURL, iconURL: iconURL)
			.flatMap { String(data: $0, encoding: .utf8) }
	}

	/// Builds itms-services://?action=download-manifest&url=... with the manifest URL percent-encoded.
	static func installLink(manifestURL: URL) -> String {
		let raw = manifestURL.absoluteString
		let encoded = raw.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? raw
		return "itms-services://?action=download-manifest&url=\(encoded)"
	}

	static func installLink(manifestURLString: String) -> String? {
		guard let url = try? OTAURLValidator.url(from: manifestURLString) else { return nil }
		return installLink(manifestURL: url)
	}
}

// MARK: - Network checks

struct OTAURLStatus {
	let isReachable: Bool
	let statusCode: Int?
	let contentType: String?
	let contentLength: Int64?
	let message: String
}

enum OTANetwork {
	static let session: URLSession = {
		let configuration = URLSessionConfiguration.ephemeral
		configuration.timeoutIntervalForRequest = 15
		configuration.timeoutIntervalForResource = 30
		configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
		return URLSession(configuration: configuration)
	}()

	static func describe(_ error: Error) -> String {
		let nsError = error as NSError
		if nsError.domain == NSURLErrorDomain {
			switch nsError.code {
			case NSURLErrorNotConnectedToInternet:
				return .localized("No internet connection.")
			case NSURLErrorTimedOut:
				return .localized("The server did not respond in time.")
			case NSURLErrorCannotFindHost:
				return .localized("The server host could not be found. Check the domain.")
			case NSURLErrorCannotConnectToHost:
				return .localized("Could not connect to the server. Check the port and that the server is running.")
			case NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasBadDate,
				 NSURLErrorServerCertificateHasUnknownRoot, NSURLErrorServerCertificateNotYetValid:
				return .localized("The server certificate is not trusted or is invalid.")
			case NSURLErrorSecureConnectionFailed:
				return .localized("The TLS handshake failed. Check the HTTPS certificate.")
			case NSURLErrorNetworkConnectionLost:
				return .localized("The network connection was lost.")
			case NSURLErrorAppTransportSecurityRequiresSecureConnection:
				return .localized("App Transport Security blocks this insecure connection. Use HTTPS.")
			default:
				return nsError.localizedDescription
			}
		}
		return error.localizedDescription
	}

	static func check(url: URL) async -> OTAURLStatus {
		var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 15)
		request.httpMethod = "HEAD"

		do {
			let (_, response) = try await session.data(for: request)
			guard let http = response as? HTTPURLResponse else {
				return OTAURLStatus(isReachable: false, statusCode: nil, contentType: nil, contentLength: nil, message: .localized("Unexpected response from the server."))
			}

			if http.statusCode == 405 || http.statusCode == 501 {
				return await _checkWithRange(url: url)
			}

			let ok = (200...299).contains(http.statusCode)
			var length: Int64?
			if let header = http.value(forHTTPHeaderField: "Content-Length").flatMap({ Int64($0) }) {
				length = header
			} else if http.expectedContentLength > 0 {
				length = http.expectedContentLength
			}

			return OTAURLStatus(
				isReachable: ok,
				statusCode: http.statusCode,
				contentType: http.value(forHTTPHeaderField: "Content-Type"),
				contentLength: length,
				message: ok
					? String.localized("Server reachable (HTTP %lld).", arguments: http.statusCode)
					: String.localized("Server responded with HTTP %lld.", arguments: http.statusCode)
			)
		} catch {
			return OTAURLStatus(isReachable: false, statusCode: nil, contentType: nil, contentLength: nil, message: describe(error))
		}
	}

	private static func _checkWithRange(url: URL) async -> OTAURLStatus {
		var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 15)
		request.httpMethod = "GET"
		request.setValue("bytes=0-0", forHTTPHeaderField: "Range")

		do {
			let (_, response) = try await session.data(for: request)
			guard let http = response as? HTTPURLResponse else {
				return OTAURLStatus(isReachable: false, statusCode: nil, contentType: nil, contentLength: nil, message: .localized("Unexpected response from the server."))
			}
			let ok = (200...299).contains(http.statusCode)
			return OTAURLStatus(
				isReachable: ok,
				statusCode: http.statusCode,
				contentType: http.value(forHTTPHeaderField: "Content-Type"),
				contentLength: nil,
				message: ok
					? String.localized("Server reachable (HTTP %lld).", arguments: http.statusCode)
					: String.localized("Server responded with HTTP %lld.", arguments: http.statusCode)
			)
		} catch {
			return OTAURLStatus(isReachable: false, statusCode: nil, contentType: nil, contentLength: nil, message: describe(error))
		}
	}
}

// MARK: - Manifest verification

struct ManifestVerification {
	let isValid: Bool
	let issues: [String]
	let bundleIdentifier: String?
	let version: String?
	let title: String?
	let ipaURLString: String?
	let iconURLString: String?
}

enum OTAManifestVerifier {
	static func verify(manifestURL: URL) async -> ManifestVerification {
		var request = URLRequest(url: manifestURL, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 15)
		request.httpMethod = "GET"

		do {
			let (data, response) = try await OTANetwork.session.data(for: request)
			guard let http = response as? HTTPURLResponse else {
				return _failure(.localized("Unexpected response from the server."))
			}
			guard (200...299).contains(http.statusCode) else {
				return _failure(String.localized("The manifest URL responded with HTTP %lld.", arguments: http.statusCode))
			}
			guard let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] else {
				return _failure(.localized("The file is not a valid property list (manifest.plist)."))
			}
			guard
				let items = plist["items"] as? [[String: Any]],
				let first = items.first,
				let assets = first["assets"] as? [[String: Any]]
			else {
				return _failure(.localized("The manifest has no items or assets."))
			}

			var issues: [String] = []

			let package = assets.first(where: { ($0["kind"] as? String) == "software-package" })
			let ipaString = package?["url"] as? String
			if let ipaString, !ipaString.isEmpty {
				if (try? OTAURLValidator.url(from: ipaString)) == nil {
					issues.append(.localized("The software-package URL is not a valid HTTPS URL."))
				}
			} else {
				issues.append(.localized("The software-package asset is missing."))
			}

			let metadata = first["metadata"] as? [String: Any]
			if ((metadata?["bundle-identifier"] as? String) ?? "").isEmpty {
				issues.append(.localized("bundle-identifier is missing."))
			}
			if ((metadata?["bundle-version"] as? String) ?? "").isEmpty {
				issues.append(.localized("bundle-version is missing."))
			}
			if ((metadata?["title"] as? String) ?? "").isEmpty {
				issues.append(.localized("title is missing."))
			}

			let iconString = assets.first(where: { ($0["kind"] as? String) == "display-image" })?["url"] as? String

			return ManifestVerification(
				isValid: issues.isEmpty,
				issues: issues,
				bundleIdentifier: metadata?["bundle-identifier"] as? String,
				version: metadata?["bundle-version"] as? String,
				title: metadata?["title"] as? String,
				ipaURLString: ipaString,
				iconURLString: iconString
			)
		} catch {
			return _failure(OTANetwork.describe(error))
		}
	}

	private static func _failure(_ message: String) -> ManifestVerification {
		ManifestVerification(
			isValid: false,
			issues: [message],
			bundleIdentifier: nil,
			version: nil,
			title: nil,
			ipaURLString: nil,
			iconURLString: nil
		)
	}
}

// MARK: - Upload

enum OTAMultipartBuilder {
	/// Streams a multipart/form-data body into a temporary file so large IPAs are not held in memory.
	static func build(fileURL: URL, fieldName: String, boundary: String) throws -> URL {
		let fm = FileManager.default
		let outputURL = fm.temporaryDirectory.appendingPathComponent("OrbisUpload-\(UUID().uuidString).multipart")

		guard fm.createFile(atPath: outputURL.path, contents: nil), let output = try? FileHandle(forWritingTo: outputURL) else {
			throw OTADistributionError.uploadFailed(.localized("Could not create the upload body file."))
		}
		defer { try? output.close() }

		guard let input = try? FileHandle(forReadingFrom: fileURL) else {
			throw OTADistributionError.fileNotFound(fileURL.lastPathComponent)
		}
		defer { try? input.close() }

		let safeName = fileURL.lastPathComponent.replacingOccurrences(of: "\"", with: "")
		var header = "--\(boundary)\r\n"
		header += "Content-Disposition: form-data; name=\"\(fieldName)\"; filename=\"\(safeName)\"\r\n"
		header += "Content-Type: application/octet-stream\r\n\r\n"
		try output.write(contentsOf: Data(header.utf8))

		while true {
			let chunk = try input.read(upToCount: 1024 * 1024) ?? Data()
			if chunk.isEmpty { break }
			try output.write(contentsOf: chunk)
		}

		try output.write(contentsOf: Data("\r\n--\(boundary)--\r\n".utf8))
		return outputURL
	}
}

final class OTAFileUploader: NSObject, URLSessionTaskDelegate {
	struct UploadResult {
		let statusCode: Int
	}

	private var _continuation: CheckedContinuation<UploadResult, Error>?
	private var _progress: ((Double) -> Void)?
	private var _session: URLSession?
	private var _task: URLSessionUploadTask?

	/// Uploads a file to a user-configured endpoint. Supports HTTP PUT or multipart POST.
	func upload(
		fileURL: URL,
		endpoint: URL,
		method: OTAUploadMethod,
		fieldName: String,
		token: String?,
		progress: @escaping (Double) -> Void
	) async throws -> UploadResult {
		var request = URLRequest(url: endpoint)
		request.httpMethod = method == .put ? "PUT" : "POST"
		request.timeoutInterval = 300

		if let token, !token.isEmpty {
			request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
		}

		var uploadFile = fileURL
		var temporaryBody: URL?

		switch method {
		case .put:
			request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
		case .postMultipart:
			let boundary = "OrbisSign-\(UUID().uuidString)"
			request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
			let bodyURL = try OTAMultipartBuilder.build(
				fileURL: fileURL,
				fieldName: fieldName.isEmpty ? "file" : fieldName,
				boundary: boundary
			)
			temporaryBody = bodyURL
			uploadFile = bodyURL
		}

		let configuration = URLSessionConfiguration.ephemeral
		configuration.timeoutIntervalForRequest = 300
		configuration.timeoutIntervalForResource = 1800
		configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData

		let delegateQueue = OperationQueue()
		delegateQueue.maxConcurrentOperationCount = 1
		let session = URLSession(configuration: configuration, delegate: self, delegateQueue: delegateQueue)
		_session = session
		_progress = progress

		defer {
			if let temporaryBody {
				try? FileManager.default.removeItem(at: temporaryBody)
			}
			session.finishTasksAndInvalidate()
		}

		return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<UploadResult, Error>) in
			_continuation = continuation
			let task = session.uploadTask(with: request, fromFile: uploadFile)
			_task = task
			task.resume()
		}
	}

	func cancel() {
		_task?.cancel()
	}

	func urlSession(
		_ session: URLSession,
		task: URLSessionTask,
		didSendBodyData bytesSent: Int64,
		totalBytesSent: Int64,
		totalBytesExpectedToSend: Int64
	) {
		guard totalBytesExpectedToSend > 0 else { return }
		let value = Double(totalBytesSent) / Double(totalBytesExpectedToSend)
		_progress?(min(1.0, max(0.0, value)))
	}

	func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
		guard let continuation = _continuation else { return }
		_continuation = nil

		if let error {
			let nsError = error as NSError
			if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
				continuation.resume(throwing: CancellationError())
			} else {
				continuation.resume(throwing: OTADistributionError.uploadFailed(OTANetwork.describe(error)))
			}
			return
		}

		let status = (task.response as? HTTPURLResponse)?.statusCode ?? -1
		if (200...299).contains(status) {
			continuation.resume(returning: UploadResult(statusCode: status))
		} else {
			continuation.resume(throwing: OTADistributionError.uploadFailed(String.localized("The server responded with HTTP %lld.", arguments: Int64(status))))
		}
	}
}
