//
//  TabEnum.swift
//  feather
//
//  Created by samara on 22.03.2025.
//

import SwiftUI
import NimbleViews

enum TabEnum: String, CaseIterable, Hashable {
	case home
	case library
	case sources
	case sign
	case settings
	case certificates
	
	var title: String {
		switch self {
		case .home:         	return .localized("Home")
		case .library:      	return .localized("Library")
		case .sources:      	return .localized("Sources")
		case .sign:         	return .localized("Sign")
		case .settings:     	return .localized("Settings")
		case .certificates: 	return .localized("Certificates")
		}
	}
	
	var icon: String {
		switch self {
		case .home:         	return "house.fill"
		case .library:      	return "square.grid.2x2"
		case .sources:      	return "globe.desk"
		case .sign:         	return "signature"
		case .settings:     	return "gearshape.2"
		case .certificates: return "person.text.rectangle"
		}
	}
	
	@ViewBuilder
	static func view(for tab: TabEnum) -> some View {
		switch tab {
		case .home: HomeView()
		case .library: LibraryView()
		case .sources: SourcesView()
		case .sign: SignView()
		case .settings: SettingsView()
		case .certificates: NBNavigationView(.localized("Certificates")) { CertificatesView() }
		}
	}
	
	static var defaultTabs: [TabEnum] {
		return [
			.home,
			.library,
			.sources,
			.sign,
			.settings
		]
	}
	
	static var customizableTabs: [TabEnum] {
		return [
			.certificates
		]
	}
}
