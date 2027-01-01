//
//  NBOrbisBackdrop.swift
//  NimbleKit
//
//  Shared backdrop for the OrbisSign True Black / Apple Intelligence design.
//  Keys match OrbisPreferences in the app target.
//

import SwiftUI

public struct NBOrbisBackdrop: View {
	@AppStorage("Orbis.trueBlack") private var trueBlack: Bool = true
	@AppStorage("Orbis.colorConcept") private var conceptRaw: String = "intelligence"
	@AppStorage("Orbis.animations") private var animationsEnabled: Bool = true
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	@State private var drift = false

	public init() {}

	public var body: some View {
		ZStack {
			(trueBlack ? Color.black : Color(uiColor: .systemGroupedBackground))

			GeometryReader { proxy in
				ZStack {
					_glow(Color(red: 0.659, green: 0.333, blue: 0.969), size: proxy.size.width, x: proxy.size.width * 0.1, y: -proxy.size.height * 0.02, opacity: 0.30)
					_glow(Color(red: 0.231, green: 0.510, blue: 0.965), size: proxy.size.width * 0.85, x: proxy.size.width * 0.95, y: proxy.size.height * 0.32, opacity: 0.22)
					_glow(Color(red: 0.133, green: 0.827, blue: 0.933), size: proxy.size.width * 0.7, x: proxy.size.width * 0.2, y: proxy.size.height * 0.98, opacity: 0.13)
					_glow(Color(red: 0.925, green: 0.282, blue: 0.600), size: proxy.size.width * 0.65, x: proxy.size.width * 0.92, y: proxy.size.height * 0.9, opacity: 0.13)
				}
				.blur(radius: 70)
				.opacity(conceptRaw == "classic" ? 0.5 : 1.0)
				.scaleEffect(drift ? 1.08 : 1.0)
				.frame(width: proxy.size.width, height: proxy.size.height)
			}
		}
		.ignoresSafeArea()
		.allowsHitTesting(false)
		.onAppear {
			guard !reduceMotion, animationsEnabled else { return }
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

private struct NBOrbisSurfaceModifier: ViewModifier {
	func body(content: Content) -> some View {
		content
			.scrollContentBackground(.hidden)
			.background { NBOrbisBackdrop() }
	}
}

public extension View {
	/// Hides the default grouped background and paints the OrbisSign backdrop.
	func nbOrbisSurface() -> some View {
		modifier(NBOrbisSurfaceModifier())
	}
}
