//
//  +UIUserInterfaceStyle.swift
//  Feather
//
//  Created by samsam on 12/26/26.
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
