//
//  OrbisComponents.swift
//  OrbisSign
//
//  Shared building blocks for the OrbisSign dashboard and feature screens.
//  Based on Feather by Samara (GPL-3.0). Modified for OrbisSign.
//

import SwiftUI
import NimbleExtensions

// MARK: - Section header

struct OrbisSectionHeader: View {
	let title: String
	var subtitle: String?
	var systemImage: String?
	var tint: Color = OrbisPalette.violet

	var body: some View {
		HStack(spacing: 12) {
			if let systemImage {
				OrbisIconBadge(systemName: systemImage, tint: tint, size: 36)
			}
			VStack(alignment: .leading, spacing: 2) {
				Text(title)
					.font(.headline)
					.foregroundStyle(.primary)
				if let subtitle {
					Text(subtitle)
						.font(.caption)
						.foregroundStyle(.secondary)
				}
			}
			Spacer(minLength: 0)
		}
	}
}

// MARK: - Card title

struct OrbisCardTitle: View {
	let title: String
	var subtitle: String?
	var systemImage: String
	var tint: Color = OrbisPalette.violet
	var trailingText: String?

	var body: some View {
		HStack(alignment: .center, spacing: 12) {
			OrbisIconBadge(systemName: systemImage, tint: tint, size: 38)
			VStack(alignment: .leading, spacing: 2) {
				Text(title)
					.font(.subheadline.weight(.semibold))
					.foregroundStyle(.primary)
				if let subtitle {
					Text(subtitle)
						.font(.caption)
						.foregroundStyle(.secondary)
						.lineLimit(2)
				}
			}
			Spacer(minLength: 6)
			if let trailingText {
				Text(trailingText)
					.font(.caption.weight(.semibold))
					.foregroundStyle(tint)
			}
		}
	}
}

// MARK: - Info row

struct OrbisInfoRow: View {
	let title: String
	let value: String
	var systemImage: String?
	var valueColor: Color?

	var body: some View {
		HStack(alignment: .top, spacing: 10) {
			if let systemImage {
				Image(systemName: systemImage)
					.font(.footnote.weight(.semibold))
					.foregroundStyle(OrbisPalette.violet)
					.frame(width: 18)
			}
			Text(title)
				.font(.subheadline)
				.foregroundStyle(.secondary)
			Spacer(minLength: 8)
			Text(value)
				.font(.subheadline.weight(.medium))
				.foregroundStyle(valueColor ?? Color.primary)
				.multilineTextAlignment(.trailing)
		}
	}
}

// MARK: - Stat tile

struct OrbisStatTile: View {
	let title: String
	let value: String
	let systemImage: String
	var tint: Color = OrbisPalette.violet

	var body: some View {
		VStack(alignment: .leading, spacing: 10) {
			HStack {
				OrbisIconBadge(systemName: systemImage, tint: tint, size: 32)
				Spacer(minLength: 0)
			}
			Text(value)
				.font(.system(size: 28, weight: .bold, design: .rounded))
				.foregroundStyle(.primary)
				.contentTransition(.numericText())
			Text(title)
				.font(.caption)
				.foregroundStyle(.secondary)
				.lineLimit(1)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
		.padding(14)
		.orbisGlassCard(cornerRadius: 22, tint: tint)
	}
}

// MARK: - Quick action

struct OrbisQuickActionButton: View {
	let title: String
	let systemImage: String
	var tint: Color = OrbisPalette.violet
	let action: () -> Void

	var body: some View {
		Button {
			OrbisHaptics.impact(.light)
			action()
		} label: {
			VStack(spacing: 10) {
				OrbisIconBadge(systemName: systemImage, tint: tint, size: 42)
				Text(title)
					.font(.caption.weight(.semibold))
					.foregroundStyle(.primary)
					.multilineTextAlignment(.center)
					.lineLimit(2)
					.minimumScaleFactor(0.8)
					.frame(height: 30, alignment: .top)
			}
			.frame(maxWidth: .infinity)
			.padding(.vertical, 14)
			.padding(.horizontal, 6)
			.orbisGlassCard(cornerRadius: 22, tint: tint)
		}
		.buttonStyle(OrbisPressStyle())
		.accessibilityLabel(Text(title))
	}
}

// MARK: - Activity row

struct OrbisActivityRow: View {
	let activity: OrbisActivity

	var body: some View {
		HStack(spacing: 12) {
			OrbisIconBadge(systemName: activity.systemImage, tint: activity.tintColor, size: 34)
			VStack(alignment: .leading, spacing: 2) {
				Text(activity.title)
					.font(.subheadline.weight(.semibold))
					.foregroundStyle(.primary)
					.lineLimit(1)
				if !activity.detail.isEmpty {
					Text(activity.detail)
						.font(.caption)
						.foregroundStyle(.secondary)
						.lineLimit(2)
				}
			}
			Spacer(minLength: 0)
			Text(activity.relativeDate)
				.font(.caption2)
				.foregroundStyle(.tertiary)
		}
		.padding(.vertical, 4)
	}
}

// MARK: - Empty state

struct OrbisEmptyState: View {
	let title: String
	let message: String
	let systemImage: String
	var tint: Color = OrbisPalette.violet

	var body: some View {
		VStack(spacing: 12) {
			OrbisIconBadge(systemName: systemImage, tint: tint, size: 52)
			Text(title)
				.font(.headline)
				.foregroundStyle(.primary)
			Text(message)
				.font(.subheadline)
				.foregroundStyle(.secondary)
				.multilineTextAlignment(.center)
		}
		.frame(maxWidth: .infinity)
		.padding(.vertical, 26)
		.padding(.horizontal, 16)
	}
}

// MARK: - Issue row

struct OrbisIssueRow: View {
	let title: String
	let message: String
	var solution: String?
	var color: Color = OrbisPalette.violet
	var systemImage: String = "exclamationmark.triangle.fill"

	var body: some View {
		HStack(alignment: .top, spacing: 12) {
			Image(systemName: systemImage)
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(color)
				.frame(width: 22)
			VStack(alignment: .leading, spacing: 4) {
				Text(title)
					.font(.subheadline.weight(.semibold))
					.foregroundStyle(.primary)
				Text(message)
					.font(.footnote)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
				if let solution, !solution.isEmpty {
					Text(solution)
						.font(.footnote.weight(.medium))
						.foregroundStyle(color.opacity(0.95))
						.fixedSize(horizontal: false, vertical: true)
				}
			}
			Spacer(minLength: 0)
		}
		.padding(.vertical, 4)
	}
}
