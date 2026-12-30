//
//  UTType+ipa.swift
//  Feather
//
//  Created by samara on 11.04.2025.
//

import UniformTypeIdentifiers

extension UTType {
	internal static let dylib: UTType = .init(filenameExtension: "dylib")!
	internal static let deb: UTType = .init(filenameExtension: "deb")!
	internal static let ipa: UTType = .init(filenameExtension: "ipa")!
	internal static let tipa: UTType = .init(filenameExtension: "tipa")!
	internal static let entitlements: UTType = .init(filenameExtension: "entitlements", conformingTo: .data)!
	internal static let p12: UTType = .init(filenameExtension: "p12", conformingTo: .data)!
	internal static let mobileProvision: UTType = .init(filenameExtension: "mobileprovision", conformingTo: .data)!
}
