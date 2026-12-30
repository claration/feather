//
//  Array+safe.swift
//  Feather
//
//  Created by Lakhan Lothiyi on 19/04/2025.
//

import Foundation

extension Array {
	/// Returns the element at the specified index if it is within bounds, otherwise nil.
	///
	/// - Parameter index: The index of the element to return.
	/// - Returns: The element at the specified index, or nil if the index is out of bounds.
	subscript(safe index: Int) -> Element? {
		if indices.contains(index) {
			return self[index]
		}
		return nil
	}
}

extension Array where Element: Comparable {
	/// Sorts an array using key paths.
	func sorted<T: Comparable>(path keyPath: KeyPath<Element, T>) -> [Element] {
		self.sorted { $0[keyPath: keyPath] < $1[keyPath: keyPath] }
	}
}
