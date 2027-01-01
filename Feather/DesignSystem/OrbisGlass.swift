//
//  OrbisGlass.swift
//  OrbisSign
//
//  Liquid Glass surfaces, motion helpers, haptics and small design components.
//  Based on Feather by Samara (GPL-3.0). Modified for OrbisSign.
//

import SwiftUI
import UIKit
import NimbleExtensions

// MARK: - Haptics

enum OrbisHaptics {
	static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
		guard OrbisPreferences.haptics else { return }
		let generator = UIImpactFeedbackGenerator(style: style)
		generator.prepare()
		generator.impactOccurred()
	}

	static func selection() {
		guard OrbisPreferences.haptics else { return }
		let generator = UISelectionFeedbackGenerator()
		generator.prepare()
		generator.selectionChanged()
	}

	static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
		guard OrbisPreferences.haptics else { return }
		let generator = UINotificationFeedbackGenerator()
		generator.prepare()
		generator.notificationOccurred(type)
	}
}

// MARK: - Motion

enum OrbisMotion {
	static let spring = Animation.spring(response: 0.45, dampingFraction: 0.82)
	static let bouncy = Animation.spring(response: 0.5, dampingFraction: 0.72)
	static let smooth = Animation.easeInOut(duration: 0.28)

	/// Returns an animation unless animations are disabled by the user or reduce motion is active.
	static func animation(_ animation: Animation, reduceMotion: Bool) -> Animation? {
		(reduceMotion || !OrbisPreferences.animations) ? nil : animation
	}
}

// MARK: - Glass group

/// Wraps content in a native Liquid Glass container on iOS 26 when enabled.
struct OrbisGlassGroup<Content: View>: View {
	@AppStorage(OrbisPreferences.liquidGlassKey) private var liquidGlassEnabled: Bool = true

	let spacing: CGFloat
	let content: Content

	init(spacing: CGFloat = 16, @ViewBuilder content: () -> Content) {
		self.spacing = spacing
		self.content = content()
	}

	var body: some View {
		if #available(iOS 26.0, *), liquidGlassEnabled {
			GlassEffectContainer(spacing: spacing) {
				content
			}
		} else {
			content
		}
	}
}

// MARK: - Glass card

struct OrbisGlassCardModifier: ViewModifier {
	@AppStorage(OrbisPreferences.liquidGlassKey) private var liquidGlassEnabled: Bool = true
	@AppStorage(OrbisPreferences.trueBlackKey) private var trueBlackEnabled: Bool = true
	@AppStorage(OrbisPreferences.colorConceptKey) private var conceptRaw: String = OrbisColorConcept.intelligence.rawValue
	@AppStorage("Feather.userTintColor") private var tintHex: String = "#848ef9"

	var cornerRadius: CGFloat = 24
	var tint: Color?
	var glow: Bool = false

	private var accent: Color {
		if let tint { return tint }
		let concept = OrbisColorConcept(rawValue: conceptRaw) ?? .intelligence
		return OrbisPalette.accent(concept: concept, tintHex: tintHex)
	}

	func body(content: Content) -> some View {
		let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
		content
			.background { _background(shape: shape) }
			.overlay { _border(shape: shape) }
	}

	@ViewBuilder
	private func _background(shape: RoundedRectangle) -> some View {
		if #available(iOS 26.0, *), liquidGlassEnabled {
			Color.clear
				.glassEffect(
					.regular.tint(accent.opacity(0.38)),
					in: .rect(cornerRadius: cornerRadius, style: .continuous)
				)
		} else if liquidGlassEnabled {
			ZStack {
				shape.fill(.ultraThinMaterial)
				shape.fill(trueBlackEnabled ? OrbisPalette.card.opacity(0.78) : Color(uiColor: .secondarySystemBackground).opacity(0.72))
				shape.fill(OrbisPalette.cardGradient)
			}
		} else {
			ZStack {
				shape.fill(trueBlackEnabled ? OrbisPalette.card : Color(uiColor: .secondarySystemBackground))
				shape.fill(OrbisPalette.cardGradient)
			}
		}
	}

	@ViewBuilder
	private func _border(shape: RoundedRectangle) -> some View {
		shape
			.strokeBorder(
				LinearGradient(
					colors: [Color.white.opacity(0.24), accent.opacity(0.35), Color.white.opacity(0.04)],
					startPoint: .topLeading,
					endPoint: .bottomTrailing
				),
				lineWidth: 1
			)
			.shadow(color: glow ? accent.opacity(0.45) : Color.clear, radius: glow ? 14 : 0)
	}
}

extension View {
	func orbisGlassCard(cornerRadius: CGFloat = 24, tint: Color? = nil, glow: Bool = false) -> some View {
		modifier(OrbisGlassCardModifier(cornerRadius: cornerRadius, tint: tint, glow: glow))
	}
}

// MARK: - Press style

struct OrbisPressStyle: ButtonStyle {
	var scale: CGFloat = 0.96

	func makeBody(configuration: Configuration) -> some View {
		configuration.label
			.scaleEffect(configuration.isPressed && OrbisPreferences.animations ? scale : 1)
			.opacity(configuration.isPressed ? 0.88 : 1)
			.animation(
				OrbisPreferences.animations ? .spring(response: 0.3, dampingFraction: 0.72) : nil,
				value: configuration.isPressed
			)
	}
}

extension ButtonStyle where Self == OrbisPressStyle {
	static var orbisPress: OrbisPressStyle { OrbisPressStyle() }
}

// MARK: - Icon badge

struct OrbisIconBadge: View {
	let systemName: String
	var tint: Color = OrbisPalette.violet
	var size: CGFloat = 44

	var body: some View {
		ZStack {
			RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
				.fill(
					LinearGradient(
						colors: [tint, OrbisPalette.blue.opacity(0.85)],
						startPoint: .topLeading,
						endPoint: .bottomTrailing
					)
				)
			Image(systemName: systemName)
				.font(.system(size: size * 0.42, weight: .semibold))
				.foregroundStyle(.white)
		}
		.frame(width: size, height: size)
		.shadow(color: tint.opacity(0.45), radius: 10, y: 4)
		.accessibilityHidden(true)
	}
}

// MARK: - Glass button

struct OrbisGlassButton: View {
	let title: String
	var systemImage: String?
	var tint: Color = OrbisPalette.violet
	var isDisabled: Bool = false
	var showsProgress: Bool = false
	let action: () -> Void

	var body: some View {
		Button {
			OrbisHaptics.impact(.medium)
			action()
		} label: {
			HStack(spacing: 8) {
				if showsProgress {
					OrbisPulseRing(color: tint)
						.scaleEffect(0.7)
						.frame(width: 20, height: 20)
				} else if let systemImage {
					Image(systemName: systemImage)
						.font(.subheadline.weight(.semibold))
						.foregroundStyle(tint)
				}
				Text(title)
					.font(.subheadline.weight(.semibold))
					.foregroundStyle(.primary)
			}
			.frame(maxWidth: .infinity)
			.padding(.vertical, 13)
			.padding(.horizontal, 16)
			.orbisGlassCard(cornerRadius: 18, tint: tint)
		}
		.buttonStyle(OrbisPressStyle())
		.disabled(isDisabled)
		.opacity(isDisabled ? 0.5 : 1)
	}
}

// MARK: - Status pill

struct OrbisStatusPill: View {
	let title: String
	var systemImage: String?
	var color: Color = OrbisPalette.violet
	var isPulsing: Bool = false

	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	@State private var pulse = false

	var body: some View {
		HStack(spacing: 6) {
			if isPulsing {
				Circle()
					.fill(color)
					.frame(width: 7, height: 7)
					.scaleEffect(pulse ? 1.45 : 0.8)
					.opacity(pulse ? 0.5 : 1)
			} else if let systemImage {
				Image(systemName: systemImage)
					.font(.caption2.weight(.bold))
			}
			Text(title)
				.font(.caption.weight(.semibold))
				.lineLimit(1)
		}
		.foregroundStyle(color)
		.padding(.horizontal, 10)
		.padding(.vertical, 5)
		.background(color.opacity(0.14), in: Capsule())
		.overlay(
			Capsule()
				.strokeBorder(color.opacity(0.30), lineWidth: 1)
		)
		.onAppear {
			guard isPulsing, !reduceMotion, OrbisPreferences.animations else { return }
			withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
				pulse = true
			}
		}
	}
}

// MARK: - Pulse ring

struct OrbisPulseRing: View {
	var color: Color = OrbisPalette.violet
	var lineWidth: CGFloat = 4

	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	@State private var spin = false

	var body: some View {
		ZStack {
			Circle()
				.stroke(color.opacity(0.22), lineWidth: lineWidth)
			Circle()
				.trim(from: 0, to: 0.36)
				.stroke(
					AngularGradient(
						gradient: Gradient(colors: [OrbisPalette.cyan, OrbisPalette.violet, OrbisPalette.pink, OrbisPalette.cyan]),
						center: .center
					),
					style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
				)
				.rotationEffect(.degrees(spin ? 360 : 0))
				.animation(
					(reduceMotion || !OrbisPreferences.animations)
						? nil
						: .linear(duration: 1.1).repeatForever(autoreverses: false),
					value: spin
				)
		}
		.frame(width: 28, height: 28)
		.onAppear {
			spin = true
		}
	}
}

// MARK: - Progress bar

struct OrbisProgressBar: View {
	var value: Double

	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	var body: some View {
		GeometryReader { proxy in
			let clamped = CGFloat(max(0.0, min(1.0, value)))
			ZStack(alignment: .leading) {
				Capsule()
					.fill(Color.white.opacity(0.08))
				Capsule()
					.fill(OrbisPalette.intelligenceGradient)
					.frame(width: clamped * proxy.size.width)
					.shadow(color: OrbisPalette.violet.opacity(0.45), radius: 6)
			}
		}
		.frame(height: 8)
		.animation(reduceMotion ? nil : OrbisMotion.spring, value: value)
	}
}
