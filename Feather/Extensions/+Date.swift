//
//  +Date.swift
//  Feather
//
//  Created by samsam on 12/4/26.
//

import Foundation

extension Date {
	fileprivate static let dateFormatter: DateFormatter = {
		let formatter = DateFormatter()
		formatter.dateStyle = .medium
		formatter.timeStyle = .none
		return formatter
	}()
	
	internal var mediumFormatted: String {
		Self.dateFormatter.string(from: self)
	}
}
