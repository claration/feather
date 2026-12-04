//
//  UIUserInterfaceStyle+cases.swift
//  Feather
//
//  Created by samara on 14.06.2025.
//

import UIKit

extension UIUserInterfaceStyle: @retroactive CaseIterable {
	public static var allCases: [UIUserInterfaceStyle] {
		[.unspecified, .dark, .light]
	}
	
	internal var label: String {
		switch self {
		case .unspecified:	"Default"
		case .dark:			"Dark"
		case .light:		"Light"
		@unknown default:	"Unknown"
		}
	}
}
