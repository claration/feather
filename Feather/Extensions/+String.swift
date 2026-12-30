//
//  +String.swift
//  Feather
//
//  Created by samsam on 12/26/26.
//

import Foundation

extension String {
	nonisolated(unsafe) 
	private static let basicISO8601Formatter = ISO8601DateFormatter()

	internal var iso8601Date: Date? {
		Self.basicISO8601Formatter.date(from: self)
	}
}
