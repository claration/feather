//
//  Server+Compute.swift
//  feather
//
//  Created by samara on 22.08.2024.
//  Copyright © 2024 Lakr Aream. All Rights Reserved.
//  ORIGINALLY LICENSED UNDER GPL-3.0, MODIFIED FOR USE FOR FEATHER
//

import Foundation
import UIKit.UIGraphicsImageRenderer

extension ServerInstaller {
	private var _serverScheme: String {
		return self.getServerMethod() == 1 ? "http" : "https"
	}
	
	var plistEndpoint: URL {
		var comps = URLComponents()
		comps.scheme = _serverScheme
		comps.host = sni()
		comps.path = "/\(id).plist"
		comps.port = port
		return comps.url!
	}

	var payloadEndpoint: URL {
		var comps = URLComponents()
		comps.scheme = _serverScheme
		comps.host = sni()
		comps.path = "/\(id).ipa"
		comps.port = port
		return comps.url!
	}
	
	var pageEndpoint: URL {
		var comps = URLComponents()
		comps.scheme = _serverScheme
		comps.host = sni()
		comps.path = "/install"
		comps.port = port
		return comps.url!
	}
	
	var externalServerLink: String {
		let bundleID = app.identifier ?? ""
		let name = app.name ?? ""
		let version = app.version ?? ""
		let baseUrl = "https://api.palera.in/genPlist?bundleid=\(bundleID)&name=\(name)&version=\(version)&fetchurl=\(self.payloadEndpoint.absoluteString)"
		return baseUrl.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? self.plistEndpoint.absoluteString
	}

	var iTunesLink: String {
		// The manifest URL must be percent-encoded inside the itms-services link.
		let raw = plistEndpoint.absoluteString
		let encoded = raw.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? raw
		return _iTunesLink(with: encoded)
	}
	
	var iTunesLinkExternal: String {
		_iTunesLink(with: externalServerLink)
	}
	
	private func _iTunesLink(with url: String) -> String {
		return "itms-services://?action=download-manifest&url=\(url)"
	}

	var displayImageSmallEndpoint: URL {
		var comps = URLComponents()
		comps.scheme = _serverScheme
		comps.host = sni()
		comps.path = "/app57x57.png"
		comps.port = port
		return comps.url ?? payloadEndpoint
	}

	var displayImageLargeEndpoint: URL {
		var comps = URLComponents()
		comps.scheme = _serverScheme
		comps.host = sni()
		comps.path = "/app512x512.png"
		comps.port = port
		return comps.url ?? payloadEndpoint
	}
	
	var displayImageSmallData: Data {
		_createIcon(57)
	}
	
	var displayImageLargeData: Data {
		_createIcon(512)
	}
	
	private func _createIcon(_ r: CGFloat) -> Data {
		let renderer = UIGraphicsImageRenderer(size: .init(width: r, height: r))
		let image = renderer.image { ctx in
			// Prefer the real app icon so the OTA manifest shows the correct artwork.
			if let appDirectory = Storage.shared.getAppDirectory(for: app), let icon = iconTest(appDirectory) {
				icon.draw(in: CGRect(x: 0, y: 0, width: r, height: r))
				return
			}
			
			let colors = [
				UIColor(red: 0.659, green: 0.333, blue: 0.969, alpha: 1).cgColor,
				UIColor(red: 0.231, green: 0.510, blue: 0.965, alpha: 1).cgColor
			]
			if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1]) {
				ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: r, y: r), options: [])
			} else {
				UIColor.tintColor.setFill()
				ctx.fill(.init(x: 0, y: 0, width: r, height: r))
			}
		}
		return image.pngData() ?? Data()
	}

	var html: String {
		"""
		<html style="background-color: black;">
		<script type="text/javascript">window.location="\(iTunesLinkExternal)"</script>
		</html>
		"""
	}

	var installManifest: [String: Any] {[
		"items": [[
			"assets": [
				[
					"kind": "software-package",
					"url": payloadEndpoint.absoluteString,
				],
				[
					"kind": "display-image",
					"url": displayImageSmallEndpoint.absoluteString,
				],
				[
					"kind": "full-size-image",
					"url": displayImageLargeEndpoint.absoluteString,
				],
			],
			"metadata": [
				"bundle-identifier": app.identifier,
				"bundle-version": app.version,
				"kind": "software",
				"title": app.name,
			],
		],],
	]}

	var installManifestData: Data {
		(try? PropertyListSerialization.data(
			fromPropertyList: installManifest,
			format: .xml,
			options: .zero
		)) ?? .init()
	}
}
