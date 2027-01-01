//
//  OrbisDesignSettingsView.swift
//  OrbisSign
//
//  Design settings: Liquid Glass, Apple Intelligence colors, True Black,
//  animations and haptics.
//  Based on Feather by Samara (GPL-3.0). Modified for OrbisSign.
//

import SwiftUI
import NimbleViews

struct OrbisDesignSettingsView: View {
	@AppStorage(OrbisPreferences.colorConceptKey) private var _conceptRaw: String = OrbisColorConcept.intelligence.rawValue
	@AppStorage(OrbisPreferences.trueBlackKey) private var _trueBlack: Bool = true
	@AppStorage(OrbisPreferences.liquidGlassKey) private var _liquidGlass: Bool = true
	@AppStorage(OrbisPreferences.animationsKey) private var _animations: Bool = true
	@AppStorage(OrbisPreferences.hapticsKey) private var _haptics: Bool = true
	@Environment(\.accessibilityReduceMotion) private var _reduceMotion

	private var _supportsNativeGlass: Bool {
		if #available(iOS 26.0, *) { return true }
		return false
	}

	// MARK: - Body

	var body: some View {
		NBList(.localized("Design")) {
			_previewSection()

			Section {
				ForEach(OrbisColorConcept.allCases) { concept in
					Button {
						withAnimation(OrbisMotion.spring) {
							_conceptRaw = concept.rawValue
						}
						OrbisHaptics.selection()
					} label: {
						HStack(spacing: 12) {
							Circle()
								.fill(concept == .intelligence ? AnyShapeStyle(OrbisPalette.intelligenceFullGradient) : AnyShapeStyle(OrbisPalette.intelligenceGradient))
								.frame(width: 28, height: 28)
							VStack(alignment: .leading, spacing: 2) {
								Text(concept.title)
									.font(.subheadline.weight(.semibold))
									.foregroundStyle(.primary)
								Text(concept.subtitle)
									.font(.caption)
									.foregroundStyle(.secondary)
									.fixedSize(horizontal: false, vertical: true)
							}
							Spacer(minLength: 6)
							if _conceptRaw == concept.rawValue {
								Image(systemName: "checkmark.circle.fill")
									.foregroundStyle(OrbisPalette.violet)
							}
						}
					}
					.buttonStyle(.plain)
				}
			} header: {
				Text(.localized("Color Concept"))
			} footer: {
				Text(.localized("Apple Intelligence uses violet, blue, cyan and pink gradients with soft light accents. Classic Feather follows your custom theme color from Appearance."))
			}

			Section {
				Toggle(.localized("True Black"), isOn: $_trueBlack)
				Toggle(.localized("Liquid Glass"), isOn: $_liquidGlass)
			} header: {
				Text(.localized("Surfaces"))
			} footer: {
				Text(.localized("True Black paints the background with pure #000000 for OLED displays and keeps cards dark and layered. Liquid Glass uses Apple's native glass APIs on iOS 26 or later; older versions use translucent materials instead."))
			}

			Section {
				Toggle(.localized("Animations"), isOn: $_animations)
				Toggle(.localized("Haptic Feedback"), isOn: $_haptics)
			} header: {
				Text(.localized("Motion & Feedback"))
			} footer: {
				Text(_reduceMotion
					? .localized("Reduce Motion is enabled in system settings. Background motion and large animations stay calm.")
					: .localized("Spring animations, progress effects and haptics can be turned off here. Reduce Motion in system settings is always respected."))
			}
		}
		.onChange(of: _trueBlack) { _ in
			OrbisAppearance.applyWindowStyle()
		}
		.onChange(of: _conceptRaw) { _ in
			OrbisHaptics.selection()
		}
	}

	// MARK: - Preview

	@ViewBuilder
	private func _previewSection() -> some View {
		Section {
			VStack(alignment: .leading, spacing: 14) {
				HStack(spacing: 12) {
					OrbisIconBadge(systemName: "sparkles", tint: OrbisPalette.violet, size: 42)
					VStack(alignment: .leading, spacing: 2) {
						Text(.localized("OrbisSign Design Preview"))
							.font(.subheadline.weight(.semibold))
							.foregroundStyle(.primary)
						Text(.localized("Glass card, gradient accents and status pills."))
							.font(.caption)
							.foregroundStyle(.secondary)
					}
				}

				HStack(spacing: 8) {
					OrbisStatusPill(title: .localized("Glass"), systemImage: "circle.hexagongrid.fill", color: OrbisPalette.violet)
					OrbisStatusPill(title: .localized("OLED"), systemImage: "circle.lefthalf.filled", color: OrbisPalette.cyan)
					OrbisStatusPill(title: .localized("Lively"), systemImage: "bolt.fill", color: OrbisPalette.pink, isPulsing: true)
				}

				OrbisProgressBar(value: 0.68)
			}
			.padding(16)
			.orbisGlassCard(cornerRadius: 24, glow: true)
			.listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
			.listRowBackground(EmptyView())
		}
		.listRowBackground(EmptyView())
	}
}
