//
//  InstallationDiagnostics.swift
//  OrbisSign
//
//  Installation diagnosis for both Feather installation modes (built-in server
//  and idevice). Produces concrete causes and suggested solutions instead of a
//  generic "Installation failed".
//  Based on Feather by Samara (GPL-3.0). Modified for OrbisSign.
//

import Foundation
import Network
import SwiftUI
import Zsign
import IDeviceSwift
import NimbleExtensions

// MARK: - Models

enum InstallationDiagnosisMode {
	case server
	case idevice

	var title: String {
		switch self {
		case .server: return .localized("Server")
		case .idevice: return .localized("idevice")
		}
	}
}

enum InstallationCheckStatus: String {
	case passed
	case warning
	case failed
	case skipped

	var color: Color {
		switch self {
		case .passed: return OrbisPalette.mint
		case .warning: return OrbisPalette.amber
		case .failed: return Color(red: 1.0, green: 0.27, blue: 0.23)
		case .skipped: return Color.gray
		}
	}

	var systemImage: String {
		switch self {
		case .passed: return "checkmark.circle.fill"
		case .warning: return "exclamationmark.triangle.fill"
		case .failed: return "xmark.octagon.fill"
		case .skipped: return "minus.circle.fill"
		}
	}

	var title: String {
		switch self {
		case .passed: return .localized("Passed")
		case .warning: return .localized("Warning")
		case .failed: return .localized("Failed")
		case .skipped: return .localized("Skipped")
		}
	}
}

struct InstallationCheck: Identifiable, Equatable {
	let id: UUID
	let title: String
	let status: InstallationCheckStatus
	let detail: String
	let solution: String?

	init(id: UUID = UUID(), title: String, status: InstallationCheckStatus, detail: String, solution: String? = nil) {
		self.id = id
		self.title = title
		self.status = status
		self.detail = detail
		self.solution = solution
	}
}

struct InstallationDiagnosis {
	let mode: InstallationDiagnosisMode
	let checks: [InstallationCheck]
	let evaluatedAt: Date

	var failures: [InstallationCheck] {
		checks.filter { $0.status == .failed }
	}

	var warnings: [InstallationCheck] {
		checks.filter { $0.status == .warning }
	}

	var isHealthy: Bool {
		failures.isEmpty
	}

	var summary: String {
		if let first = failures.first {
			return String.localized("Installation blocked: %@ — %@", arguments: first.title, first.detail)
		}
		if let first = warnings.first {
			return String.localized("Installation possible with warnings: %@", arguments: first.title)
		}
		return .localized("All installation checks passed.")
	}
}

// MARK: - Network availability

struct NetworkStatusInfo {
	let isConnected: Bool
	let isExpensive: Bool
	let isConstrained: Bool
	let interface: String
}

enum NetworkReachability {
	static func current(timeout: TimeInterval = 2.5) async -> NetworkStatusInfo {
		await withCheckedContinuation { (continuation: CheckedContinuation<NetworkStatusInfo, Never>) in
			let monitor = NWPathMonitor()
			let queue = DispatchQueue(label: "com.orbissign.network.monitor")
			let once = OnceBox()

			monitor.pathUpdateHandler = { path in
				guard once.tryFinish() else { return }

				let interface: String
				if path.usesInterfaceType(.wifi) {
					interface = "Wi-Fi"
				} else if path.usesInterfaceType(.cellular) {
					interface = .localized("Cellular")
				} else if path.usesInterfaceType(.wiredEthernet) {
					interface = "Ethernet"
				} else if path.usesInterfaceType(.loopback) {
					interface = "Loopback"
				} else {
					interface = .localized("Unknown")
				}

				continuation.resume(returning: NetworkStatusInfo(
					isConnected: path.status == .satisfied,
					isExpensive: path.isExpensive,
					isConstrained: path.isConstrained,
					interface: interface
				))
				monitor.cancel()
			}

			monitor.start(queue: queue)

			queue.asyncAfter(deadline: .now() + timeout) {
				guard once.tryFinish() else { return }
				continuation.resume(returning: NetworkStatusInfo(
					isConnected: false,
					isExpensive: false,
					isConstrained: false,
					interface: .localized("Unknown")
				))
				monitor.cancel()
			}
		}
	}

	private final class OnceBox: @unchecked Sendable {
		private let lock = NSLock()
		private var finished = false

		func tryFinish() -> Bool {
			lock.lock()
			defer { lock.unlock() }
			if finished { return false }
			finished = true
			return true
		}
	}
}

// MARK: - Engine

enum InstallationDiagnosisEngine {
	/// Runs every installation check. Runs off the main thread when awaited from a view task.
	/// Pass the app directory resolved on the main thread so no Core Data object is touched here.
	static func diagnose(
		appDirectory: URL?,
		packageURL: URL?,
		manifestData: Data?,
		payloadURLString: String?,
		installationMethod: Int,
		serverMethod: Int
	) async -> InstallationDiagnosis {
		let mode: InstallationDiagnosisMode = installationMethod == 1 ? .idevice : .server
		var checks: [InstallationCheck] = []

		// Installation mode
		if mode == .server {
			checks.append(InstallationCheck(
				title: .localized("Installation mode"),
				status: .passed,
				detail: .localized("Server mode uses the built-in HTTPS server and itms-services://.")
			))
		} else {
			if FileManager.default.fileExists(atPath: HeartbeatManager.pairingFile()) {
				let isConnected = HeartbeatManager.shared.checkSocketConnection().isConnected
				if isConnected {
					checks.append(InstallationCheck(
						title: .localized("Pairing file and tunnel"),
						status: .passed,
						detail: .localized("Pairing file found and the local tunnel is connected.")
					))
				} else {
					checks.append(InstallationCheck(
						title: .localized("Tunnel connection"),
						status: .warning,
						detail: .localized("Pairing file found, but the local tunnel is not connected yet."),
						solution: .localized("Make sure LocalDevVPN is connected on this device, then restart Heartbeat in Installation → idevice.")
					))
				}
			} else {
				checks.append(InstallationCheck(
					title: .localized("Pairing file"),
					status: .failed,
					detail: .localized("idevice mode needs a pairing file to talk to this device."),
					solution: .localized("Open Installation → idevice and import your pairing file.")
				))
			}
		}

		// Network connection
		let network = await NetworkReachability.current()
		if network.isConnected {
			var detail = String.localized("Connected via %@.", arguments: network.interface)
			if network.isConstrained {
				detail += " " + .localized("Low Data Mode is active.")
			}
			checks.append(InstallationCheck(title: .localized("Network connection"), status: .passed, detail: detail))
		} else if mode == .server {
			checks.append(InstallationCheck(
				title: .localized("Network connection"),
				status: .failed,
				detail: .localized("No network connection is available, so the device cannot download the manifest and IPA."),
				solution: .localized("Connect to Wi-Fi or cellular data and try again.")
			))
		} else {
			checks.append(InstallationCheck(
				title: .localized("Network connection"),
				status: .skipped,
				detail: .localized("No network connection. idevice installation can still work over the local tunnel.")
			))
		}

		// Built-in HTTPS server
		if mode == .server {
			if serverMethod == 1 {
				checks.append(InstallationCheck(
					title: .localized("HTTPS server"),
					status: .warning,
					detail: .localized("Semi-local HTTP mode is active. iOS may refuse OTA installs from plain HTTP URLs."),
					solution: .localized("Switch Server Type to Fully Local (HTTPS) in Installation → Server & SSL.")
				))
			}

			let crt = ServerInstaller.getUrl("server", ext: "crt")
			let pem = ServerInstaller.getUrl("server", ext: "pem")
			let commonName = ServerInstaller.getUrl("commonName", ext: "txt")
				.flatMap { try? String(contentsOf: $0, encoding: .utf8) }?
				.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

			if crt == nil || pem == nil {
				checks.append(InstallationCheck(
					title: .localized("HTTPS certificate"),
					status: .failed,
					detail: .localized("server.crt or server.pem is missing. The built-in HTTPS server cannot start without them."),
					solution: .localized("Open Installation → Server & SSL and tap \"Update SSL Certificates\".")
				))
			} else if commonName.isEmpty {
				checks.append(InstallationCheck(
					title: .localized("HTTPS certificate"),
					status: .warning,
					detail: .localized("Certificate files exist, but commonName.txt is missing or empty. The server may not know which host name it serves."),
					solution: .localized("Update the SSL certificates in Installation → Server & SSL.")
				))
			} else {
				checks.append(InstallationCheck(
					title: .localized("HTTPS certificate"),
					status: .passed,
					detail: String.localized("Certificate files are present for host \"%@\".", arguments: commonName)
				))
			}
		}

		// App bundle, signature and provisioning profile
		if let appDirectory {
			if let executable = Bundle(url: appDirectory)?.executableURL, Zsign.checkSigned(appExecutable: executable.path) {
				checks.append(InstallationCheck(
					title: .localized("IPA signature"),
					status: .passed,
					detail: .localized("The app executable has a valid code signature.")
				))
			} else {
				checks.append(InstallationCheck(
					title: .localized("IPA signature"),
					status: .failed,
					detail: .localized("The app executable is not signed. iOS will reject this app during installation."),
					solution: .localized("Sign the app before installing it.")
				))
			}

			if !FileManager.default.fileExists(atPath: appDirectory.appendingPathComponent("_CodeSignature/CodeResources").path) {
				checks.append(InstallationCheck(
					title: .localized("Code signature resources"),
					status: .warning,
					detail: .localized("_CodeSignature/CodeResources is missing. The bundle may be incomplete."),
					solution: .localized("Sign the app again.")
				))
			}

			let embeddedURL = appDirectory.appendingPathComponent("embedded.mobileprovision")
			if FileManager.default.fileExists(atPath: embeddedURL.path) {
				if let profile = CertificateReader(embeddedURL).decoded {
					if profile.ExpirationDate < Date() {
						checks.append(InstallationCheck(
							title: .localized("Provisioning profile"),
							status: .failed,
							detail: String.localized("The embedded provisioning profile expired on %@.", arguments: profile.ExpirationDate.formatted(date: .abbreviated, time: .omitted)),
							solution: .localized("Re-sign the app with a valid certificate and profile.")
						))
					} else if profile.ProvisionsAllDevices == true {
						checks.append(InstallationCheck(
							title: .localized("Provisioning profile"),
							status: .passed,
							detail: .localized("The embedded profile is valid and provisions all devices.")
						))
					} else if let devices = profile.ProvisionedDevices, !devices.isEmpty {
						checks.append(InstallationCheck(
							title: .localized("Provisioning profile"),
							status: .warning,
							detail: String.localized("The profile is valid, but only installs on %lld registered device(s). This device's UDID must be included.", arguments: Int64(devices.count)),
							solution: .localized("Register this device's UDID in the provisioning profile, or use a profile that provisions all devices.")
						))
					} else {
						checks.append(InstallationCheck(
							title: .localized("Provisioning profile"),
							status: .passed,
							detail: .localized("The embedded provisioning profile is valid.")
						))
					}
				} else {
					checks.append(InstallationCheck(
						title: .localized("Provisioning profile"),
						status: .failed,
						detail: .localized("The embedded.mobileprovision file is damaged and cannot be read."),
						solution: .localized("Sign the app again with a valid provisioning profile.")
					))
				}
			} else {
				checks.append(InstallationCheck(
					title: .localized("Provisioning profile"),
					status: .failed,
					detail: .localized("embedded.mobileprovision is missing. iOS cannot verify the app's provisioning."),
					solution: .localized("Sign the app again without the \"Remove Provisioning\" option.")
				))
			}
		} else {
			checks.append(InstallationCheck(
				title: .localized("App bundle"),
				status: .failed,
				detail: .localized("The app files could not be found in the library."),
				solution: .localized("Import or sign the app again.")
			))
		}

		// Manifest, package and local server
		if mode == .server {
			if let manifestData {
				if _isManifestComplete(manifestData) {
					checks.append(InstallationCheck(
						title: .localized("Install manifest"),
						status: .passed,
						detail: .localized("manifest.plist contains a software-package URL and complete app metadata.")
					))
				} else {
					checks.append(InstallationCheck(
						title: .localized("Install manifest"),
						status: .failed,
						detail: .localized("The generated manifest is incomplete. It has no software-package URL or metadata."),
						solution: .localized("Restart the installation. If the problem stays, check the IPA's Info.plist.")
					))
				}
			} else {
				checks.append(InstallationCheck(
					title: .localized("Install manifest"),
					status: .warning,
					detail: .localized("No manifest is available yet. The server creates it while packaging starts."),
					solution: .localized("Wait until packaging finishes, then run the diagnosis again.")
				))
			}

			if let packageURL {
				if FileManager.default.fileExists(atPath: packageURL.path) {
					let size = ((try? FileManager.default.attributesOfItem(atPath: packageURL.path)[.size]) as? NSNumber)?.int64Value ?? 0
					if size > 0 {
						checks.append(InstallationCheck(
							title: .localized("IPA package"),
							status: .passed,
							detail: String.localized("The packaged IPA exists (%@).", arguments: _formatBytes(size))
						))
					} else {
						checks.append(InstallationCheck(
							title: .localized("IPA package"),
							status: .failed,
							detail: .localized("The packaged IPA is empty (0 bytes)."),
							solution: .localized("Retry the installation. Free device storage if the problem repeats.")
						))
					}
				} else {
					checks.append(InstallationCheck(
						title: .localized("IPA package"),
						status: .failed,
						detail: .localized("The packaged IPA file is missing on this device."),
						solution: .localized("Retry the installation. Free device storage if the problem repeats.")
					))
				}
			} else {
				checks.append(InstallationCheck(
					title: .localized("IPA package"),
					status: .warning,
					detail: .localized("The IPA has not been packaged yet."),
					solution: .localized("Wait until packaging finishes, then run the diagnosis again.")
				))
			}

			if let payloadURLString, let payloadURL = URL(string: payloadURLString) {
				let status = await OTANetwork.check(url: payloadURL)
				if status.isReachable {
					checks.append(InstallationCheck(
						title: .localized("Local server reachable"),
						status: .passed,
						detail: status.message
					))
				} else {
					checks.append(InstallationCheck(
						title: .localized("Local server reachable"),
						status: .failed,
						detail: status.message,
						solution: .localized("Keep OrbisSign in the foreground during installation and make sure no VPN blocks local connections.")
					))
				}
			} else {
				checks.append(InstallationCheck(
					title: .localized("Local server reachable"),
					status: .failed,
					detail: .localized("The local server address is not available yet."),
					solution: .localized("Wait until packaging finishes, then run the diagnosis again.")
				))
			}
		}

		return InstallationDiagnosis(mode: mode, checks: checks, evaluatedAt: Date())
	}

	private static func _isManifestComplete(_ data: Data) -> Bool {
		guard
			let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any],
			let items = plist["items"] as? [[String: Any]],
			let first = items.first,
			let assets = first["assets"] as? [[String: Any]],
			let package = assets.first(where: { ($0["kind"] as? String) == "software-package" }),
			let urlString = package["url"] as? String,
			!urlString.isEmpty,
			let metadata = first["metadata"] as? [String: Any]
		else {
			return false
		}

		return ((metadata["bundle-identifier"] as? String) ?? "").isEmpty == false
			&& ((metadata["bundle-version"] as? String) ?? "").isEmpty == false
			&& ((metadata["title"] as? String) ?? "").isEmpty == false
	}

	private static func _formatBytes(_ value: Int64) -> String {
		let formatter = ByteCountFormatter()
		formatter.countStyle = .file
		return formatter.string(fromByteCount: value)
	}
}
