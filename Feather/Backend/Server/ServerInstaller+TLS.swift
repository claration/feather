//
//  Server+TLS.swift
//  feather
//
//  Created by samara on 22.08.2024.
//  Copyright © 2024 Lakr Aream. All Rights Reserved.
//  ORIGINALLY LICENSED UNDER GPL-3.0, MODIFIED FOR USE FOR FEATHER
//

import Foundation
import NIOSSL
import NIOTLS
import Vapor
import SystemConfiguration.CaptiveNetwork

// MARK: - Class extension: TLS/Setup
extension ServerInstaller {
	// MARK: Setup
	static let env: Environment = {
		var env = try! Environment.detect()
		try! LoggingSystem.bootstrap(from: &env)
		return env
	}()
	
	func setupApp(port: Int) throws -> Application {
		let app = Application(Self.env)
		app.threadPool = .init(numberOfThreads: 1)
		
		// Vapor binds `configuration.hostname` and ignores the host inside
		// `address`. Fully Local has to listen on loopback. The name in the
		// manifest is a *.backloop.dev host, which is a different string.
		let listenHost: String
		if getServerMethod() != 1 {
			guard let tls = try tls() else {
				throw ServerInstallerError.missingCertificates
			}
			app.http.server.configuration.tlsConfiguration = tls
			listenHost = "127.0.0.1"
		} else {
			listenHost = sni()
		}
		
		app.http.server.configuration.hostname = listenHost
		app.http.server.configuration.tcpNoDelay = true
		app.http.server.configuration.address = .hostname(listenHost, port: port)
		app.http.server.configuration.port = port
		app.routes.defaultMaxBodySize = "128mb"
		app.routes.caseInsensitive = false
		
		return app
	}
	
	// MARK: Files/IP
	func sni() -> String {
		let localhost = "127.0.0.1"
		
		if getServerMethod() == 1 {
			return !self.getIPFix()
				? (Self.getLocalAddress() ?? localhost)
				: localhost
		} else {
			return Self.installHost(from: readCommonName()) ?? localhost
		}
	}

	/// `*.backloop.dev` is the certificate name, not a host installd can open.
	/// Any single label under that wildcard resolves to 127.0.0.1.
	static func installHost(from commonName: String?) -> String? {
		guard
			var name = commonName?.trimmingCharacters(in: .whitespacesAndNewlines),
			!name.isEmpty
		else {
			return nil
		}
		if name.hasPrefix("*.") {
			name = "feather." + name.dropFirst(2)
		}
		return name
	}

	static func hasLocalCertificates() -> Bool {
		getUrl("server", ext: "crt") != nil
			&& getUrl("server", ext: "pem") != nil
			&& installHost(from: commonName(at: getUrl("commonName", ext: "txt"))) != nil
	}

	private static func commonName(at url: URL?) -> String? {
		guard let url else { return nil }
		return try? String(contentsOf: url, encoding: .utf8)
	}
	
	func tls() throws -> TLSConfiguration? {
		guard
			let crt = Self.getUrl("server", ext: "crt"),
			let pem = Self.getUrl("server", ext: "pem")
		else {
			return nil
		}
		
		return try TLSConfiguration.makeServerConfiguration(
			certificateChain: NIOSSLCertificate.fromPEMFile(crt.path).map {
				NIOSSLCertificateSource.certificate($0)
			},
			privateKey: .privateKey(
				try NIOSSLPrivateKey(file: pem.path, format: .pem)
			)
		)
	}
	
	func readCommonName() -> String? {
		guard let url = Self.getUrl("commonName", ext: "txt") else {
			return nil
		}
		
		return try? String(contentsOf: url, encoding: .utf8)
			.trimmingCharacters(in: .whitespacesAndNewlines)
	}
}

enum ServerInstallerError: LocalizedError {
	case missingCertificates

	var errorDescription: String? {
		switch self {
		case .missingCertificates:
			"Fully Local install needs the SSL certificates. Update them in Settings → Installation and try again."
		}
	}
}

extension ServerInstaller {
	static func getUrl(_ name: String, ext: String) -> URL? {
		let fileManager = FileManager.default
		
		let documentsURL = URL.documentsDirectory.appendingPathComponent("\(name).\(ext)")
		let bundlesURL = Bundle.main.url(forResource: name, withExtension: ext)
		
		if fileManager.fileExists(atPath: documentsURL.path) {
			return documentsURL
		}
		
		if let bundlesURL, fileManager.fileExists(atPath: bundlesURL.path) {
			return bundlesURL
		}
		
		return nil
	}
	
	static func getLocalAddress() -> String? {
		var address: String?
		var ifaddr: UnsafeMutablePointer<ifaddrs>?
		
		if getifaddrs(&ifaddr) == 0 {
			var ptr = ifaddr
			while ptr != nil {
				let interface = ptr!.pointee
				let addrFamily = interface.ifa_addr.pointee.sa_family
				
				if addrFamily == UInt8(AF_INET) {
					
					let name = String(cString: interface.ifa_name)
					if name == "en0" || name == "pdp_ip0" {
						
						var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
						if getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len),
						               &hostname, socklen_t(hostname.count),
						               nil, socklen_t(0), NI_NUMERICHOST) == 0 {
							address = String(cString: hostname)
						}
						
					}
				}
				ptr = ptr!.pointee.ifa_next
			}
			freeifaddrs(ifaddr)
		}
		
		return address
	}
}
