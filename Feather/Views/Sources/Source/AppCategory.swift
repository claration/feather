//
//  AppCategory.swift
//  Feather
//
//  Created by samsam on 11/28/26.
//

import UIKit

internal enum AppCategory: String, CaseIterable {
	case games
	case entertainment
	case utilities
	case social
	
	internal var title: String {
		rawValue.capitalized
	}
	
	internal var symbolName: String {
		switch self {
		case .games:			"gamecontroller.fill"
		case .entertainment:	"tv.fill"
		case .utilities:		"wrench.and.screwdriver.fill"
		case .social:			"bubble.left.and.bubble.right.fill"
		}
	}
	
	internal var color: UIColor {
		switch self {
		case .games: .systemIndigo
		case .entertainment: .systemOrange
		case .utilities: .systemTeal
		case .social: .systemBlue
		}
	}
}
