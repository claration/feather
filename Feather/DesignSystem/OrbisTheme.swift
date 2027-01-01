//
//  OrbisTheme.swift
//  OrbisSign
//
//  Design tokens, preferences and backgrounds for the OrbisSign redesign.
//  Based on Feather by Samara (GPL-3.0). Modified for OrbisSign.
//

import SwiftUI
import UIKit
import NimbleExtensions

// MARK: - Preferences

/// Central defaults keys and helpers for OrbisSign design and behavior settings.
enum OrbisPreferences {
	static let trueBlackKey = "Orbis.trueBlack"
	static let liquidGlassKey = "Orbis.liquidGlass"
	static let colorConceptKey = "Orbis.colorConcept"
	static let animationsKey = "Orbis.animations"
	static let hapticsKey = "Orbis.haptics"
	static let smartCompatibilityKey = "Orbis.smartCompatibilityMode"

	/// True Black is enabled by default and paints the main surfaces with #000000.
	static var trueBlack: Bool {
		UserDefaults.standard.object(forKey: trueBlackKey) as? Bool ?? true
	}

	/// Native Liquid Glass is enabled by default on iOS 26 and later.
	static var liquidGlass: Bool {
		UserDefaults.standard.object(forKey: liquidGlassKey) as? Bool ?? true
	}

	static var animations: Bool {
		UserDefaults.standard.object(forKey: animationsKey) as? Bool ?? true
	}

	static var haptics: Bool {
		UserDefaults.standard.object(forKey: hapticsKey) as? Bool ?? true
	}

	static var smartCompatibilityMode: Bool {
		UserDefaults.standard.object(forKey: smartCompatibilityKey) as? Bool ?? true
	}

	static var colorConcept: OrbisColorConcept {
		let raw = UserDefaults.standard.string(forKey: colorConceptKey) ?? ""
		return OrbisColorConcept(rawValue: raw) ?? .intelligence
	}
}

// MARK: - Color concept

enum OrbisColorConcept: String, CaseIterable, Identifiable {
	case intelligence
	case classic

	var id: String { rawValue }

	var title: String {
		switch self {
		case .intelligence: return .localized("Apple Intelligence")
		case .classic: return .localized("Classic Feather")
		}
	}

	var subtitle: String {
		switch self {
		case .intelligence: return .localized("Violet, blue, cyan and pink gradients with soft light accents.")
		case .classic: return .localized("Uses your custom theme color from Appearance.")
		}
	}
}

// MARK: - Palette

enum OrbisPalette {
	// Apple Intelligence inspired palette
	static let violet = Color(.sRGB, red: 0.659, green: 0.333, blue: 0.969, opacity: 1)   // #A855F7
	static let indigo = Color(.sRGB, red: 0.388, green: 0.400, blue: 0.945, opacity: 1)   // #6366F1
	static let blue = Color(.sRGB, red: 0.231, green: 0.510, blue: 0.965, opacity: 1)     // #3B82F6
	static let cyan = Color(.sRGB, red: 0.133, green: 0.827, blue: 0.933, opacity: 1)     // #22D3EE
	static let pink = Color(.sRGB, red: 0.925, green: 0.282, blue: 0.600, opacity: 1)     // #EC4899
	static let magenta = Color(.sRGB, red: 0.851, green: 0.275, blue: 0.937, opacity: 1)  // #D946EF
	static let mint = Color(.sRGB, red: 0.204, green: 0.780, blue: 0.349, opacity: 1)     // #34C759
	static let amber = Color(.sRGB, red: 0.961, green: 0.620, blue: 0.043, opacity: 1)    // #F59E0B

	// True Black OLED surfaces
	static let trueBlack = Color(.sRGB, red: 0, green: 0, blue: 0, opacity: 1)            // #000000
	static let card = Color(.sRGB, red: 0.055, green: 0.055, blue: 0.075, opacity: 1)
	static let cardElevated = Color(.sRGB, red: 0.086, green: 0.086, blue: 0.110, opacity: 1)
	static let hairline = Color.white.opacity(0.08)

	static let intelligenceGradient = LinearGradient(
		colors: [violet, blue, cyan],
		startPoint: .topLeading,
		endPoint: .bottomTrailing
	)

	static let intelligenceWarmGradient = LinearGradient(
		colors: [pink, violet, blue],
		startPoint: .topLeading,
		endPoint: .bottomTrailing
	)

	static let intelligenceFullGradient = LinearGradient(
		colors: [pink, violet, blue, cyan],
		startPoint: .topLeading,
		endPoint: .bottomTrailing
	)

	static let cardGradient = LinearGradient(
		colors: [Color.white.opacity(0.08), Color.white.opacity(0.015)],
		startPoint: .topLeading,
		endPoint: .bottomTrailing
	)

	static func accent(concept: OrbisColorConcept, tintHex: String) -> Color {
		switch concept {
		case .intelligence:
			return violet
		case .classic:
			return color(fromHex: tintHex) ?? blue
		}
	}

	static func gradient(concept: OrbisColorConcept, tintHex: String) -> LinearGradient {
		switch concept {
		case .intelligence:
			return intelligenceGradient
		case .classic:
			let base = color(fromHex: tintHex) ?? blue
			return LinearGradient(
				colors: [base, violet, cyan],
				startPoint: .topLeading,
				endPoint: .bottomTrailing
			)
		}
	}

	/// Converts a hex string (RRGGBB or RRGGBBAA, with or without #) into a Color.
	static func color(fromHex hex: String) -> Color? {
		var sanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
		sanitized = sanitized.replacingOccurrences(of: "#", with: "")

		var value: UInt64 = 0
		guard Scanner(string: sanitized).scanHexInt64(&value) else { return nil }

		switch sanitized.count {
		case 6:
			return Color(
				.sRGB,
				red: Double((value & 0xFF0000) >> 16) / 255.0,
				green: Double((value & 0x00FF00) >> 8) / 255.0,
				blue: Double(value & 0x0000FF) / 255.0,
				opacity: 1.0
			)
		case 8:
			return Color(
				.sRGB,
				red: Double((value & 0xFF00_0000) >> 24) / 255.0,
				green: Double((value & 0x00FF_0000) >> 16) / 255.0,
				blue: Double((value & 0x0000_FF00) >> 8) / 255.0,
				opacity: Double(value & 0x0000_00FF) / 255.0
			)
		default:
			return nil
		}
	}
}

// MARK: - App level appearance

enum OrbisAppearance {
	/// Applies the window interface style. True Black always resolves to dark.
	static func applyWindowStyle() {
		let rawStyle = UserDefaults.standard.integer(forKey: "Feather.userInterfaceStyle")
		let style = UIUserInterfaceStyle(rawValue: rawStyle) ?? .unspecified
		let resolved: UIUserInterfaceStyle = OrbisPreferences.trueBlack ? .dark : style

		DispatchQueue.main.async {
			UIApplication.topViewController()?.view.window?.overrideUserInterfaceStyle = resolved
		}
	}

	/// Applies the tint color selected in Appearance.
	static func applyTint() {
		let hex = UserDefaults.standard.string(forKey: "Feather.userTintColor") ?? "#848ef9"
		guard let color = OrbisPalette.color(fromHex: hex) else { return }

		DispatchQueue.main.async {
			UIApplication.topViewController()?.view.window?.tintColor = UIColor(color)
		}
	}
}

// MARK: - Background

/// True Black background with subtle Apple Intelligence light accents.
struct OrbisBackground: View {
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	@AppStorage(OrbisPreferences.trueBlackKey) private var trueBlack: Bool = true
	@AppStorage(OrbisPreferences.colorConceptKey) private var conceptRaw: String = OrbisColorConcept.intelligence.rawValue
	@AppStorage(OrbisPreferences.animationsKey) private var animationsEnabled: Bool = true
	@State private var drift = false

	private var isClassic: Bool {
		conceptRaw == OrbisColorConcept.classic.rawValue
	}

	private var shouldAnimate: Bool {
		!reduceMotion && animationsEnabled
	}

	var body: some View {
		ZStack {
			(trueBlack ? OrbisPalette.trueBlack : Color(uiColor: .systemBackground))

			GeometryReader { proxy in
				ZStack {
					_glow(OrbisPalette.violet, size: proxy.size.width * 1.0, x: proxy.size.width * 0.1, y: -proxy.size.height * 0.03, opacity: 0.32)
					_glow(OrbisPalette.blue, size: proxy.size.width * 0.85, x: proxy.size.width * 0.95, y: proxy.size.height * 0.3, opacity: 0.24)
					_glow(OrbisPalette.cyan, size: proxy.size.width * 0.7, x: proxy.size.width * 0.2, y: proxy.size.height * 0.98, opacity: 0.15)
					_glow(OrbisPalette.pink, size: proxy.size.width * 0.65, x: proxy.size.width * 0.92, y: proxy.size.height * 0.88, opacity: 0.15)
				}
				.blur(radius: 70)
				.opacity(isClassic ? 0.5 : 1.0)
				.scaleEffect(drift ? 1.08 : 1.0)
				.frame(width: proxy.size.width, height: proxy.size.height)
			}
		}
		.ignoresSafeArea()
		.allowsHitTesting(false)
		.onAppear {
			guard shouldAnimate else { return }
			withAnimation(.easeInOut(duration: 10).repeatForever(autoreverses: true)) {
				drift = true
			}
		}
	}

	private func _glow(_ color: Color, size: CGFloat, x: CGFloat, y: CGFloat, opacity: Double) -> some View {
		Circle()
			.fill(color.opacity(opacity))
			.frame(width: size, height: size)
			.position(x: x, y: y)
	}
}
