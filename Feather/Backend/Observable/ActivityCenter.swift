//
//  ActivityCenter.swift
//  OrbisSign
//
//  Local, on-device activity history for the dashboard. No analytics or uploads.
//  Based on Feather by Samara (GPL-3.0). Modified for OrbisSign.
//

import Foundation
import SwiftUI

struct OrbisActivity: Codable, Identifiable, Equatable {
	let id: UUID
	let title: String
	let detail: String
	let systemImage: String
	let tintHex: String
	let date: Date

	init(
		id: UUID = UUID(),
		title: String,
		detail: String = "",
		systemImage: String,
		tintHex: String = "A855F7",
		date: Date = Date()
	) {
		self.id = id
		self.title = title
		self.detail = detail
		self.systemImage = systemImage
		self.tintHex = tintHex
		self.date = date
	}

	var tintColor: Color {
		OrbisPalette.color(fromHex: tintHex) ?? OrbisPalette.violet
	}

	var relativeDate: String {
		let formatter = RelativeDateTimeFormatter()
		formatter.unitsStyle = .short
		return formatter.localizedString(for: date, relativeTo: Date())
	}
}

final class ActivityCenter: ObservableObject {
	static let shared = ActivityCenter()

	private let _key = "Orbis.activityLog"
	private let _limit = 30

	@Published private(set) var activities: [OrbisActivity] = []

	private init() {
		_load()
	}

	/// Records a local activity entry. Call from the main thread.
	func record(_ title: String, detail: String = "", systemImage: String, tintHex: String = "A855F7") {
		let activity = OrbisActivity(
			title: title,
			detail: detail,
			systemImage: systemImage,
			tintHex: tintHex
		)

		var updated = activities
		updated.insert(activity, at: 0)
		if updated.count > _limit {
			updated = Array(updated.prefix(_limit))
		}
		activities = updated
		_persist(updated)
	}

	func clear() {
		activities = []
		_persist([])
	}

	private func _load() {
		guard
			let data = UserDefaults.standard.data(forKey: _key),
			let decoded = try? JSONDecoder().decode([OrbisActivity].self, from: data)
		else {
			return
		}
		activities = decoded
	}

	private func _persist(_ items: [OrbisActivity]) {
		if let data = try? JSONEncoder().encode(items) {
			UserDefaults.standard.set(data, forKey: _key)
		}
	}
}
