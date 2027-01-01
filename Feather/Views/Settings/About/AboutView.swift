//
//  AboutView.swift
//  Feather
//
//  Created by samara on 30.04.2025.
//

import SwiftUI
import NimbleViews
import NimbleJSON

// MARK: - Extension: Model
extension AboutView {
	struct CreditsModel: Codable, Hashable {
		let name: String?
		let desc: String?
		let github: String
	}
}

// MARK: - View
struct AboutView: View {
	@State private var _credits: [CreditsModel] = [
		.init(name: "C", desc: "Developer", github: "claration"),
		.init(name: "Asami", desc: "Developer", github: "Nyasami"),
		.init(name: "Lakhan Lothiyi", desc: "AltStore Repositories", github: "llsc12"),
	]
	
	let pngURL = URL(string: "https://sponsors.claration.dev/sponsors.png")!
	
	// MARK: Body
	var body: some View {
		NBList(.localized("About")) {
			Section {
				VStack {
					FRAppIconView(size: 72)
					
					Text(verbatim: "OrbisSign")
						.font(.largeTitle)
						.bold()
						.foregroundStyle(OrbisPalette.intelligenceFullGradient)
					
					HStack(spacing: 4) {
						Text(.localized("Version"))
						Text(Bundle.main.version)
					}
					.font(.footnote)
					.foregroundStyle(.secondary)
				}
			}
			.frame(maxWidth: .infinity)
			.listRowBackground(EmptyView())
			
			NBSection(.localized("OrbisSign")) {
				Text(.localized("OrbisSign is a modern redesign built on Feather. It adds Liquid Glass surfaces, Apple Intelligence colors, True Black, Smart Compatibility Mode, self-hosted OTA tools and installation diagnostics while keeping Feather's signing engine, Zsign integration and local architecture."))
					.font(.footnote)
					.foregroundStyle(.secondary)
				Button(.localized("Feather on GitHub"), systemImage: "safari") {
					UIApplication.open("https://github.com/claration/Feather")
				}
				Button(.localized("GNU GPL-3.0 License"), systemImage: "doc.text") {
					UIApplication.open("https://www.gnu.org/licenses/gpl-3.0.html")
				}
			} footer: {
				Text(.localized("Feather by Samara and contributors is licensed under GPL-3.0. OrbisSign keeps the same license and all copyright notices."))
			}
			
			NBSection(.localized("Credits")) {
				ForEach(_credits, id: \.github) { credit in
					_credit(name: credit.name, desc: credit.desc, github: credit.github)
				}
				.transition(.slide)
			}
			
			NBSection(.localized("Sponsors")) {
				Text(.localized("💜 This couldn't of been done without my sponsors!"))
					.foregroundStyle(.secondary)
					.padding(.vertical, 2)
				AsyncImage(url: pngURL) { phase in
					switch phase {
					case .empty:
						ProgressView()
							.frame(maxWidth: .infinity)
							.frame(height: 120)
					case .success(let image):
						image
							.resizable()
							.scaledToFit()
							.frame(maxWidth: .infinity)
							.listRowInsets(EdgeInsets())
					case .failure:
						Image(systemName: "photo")
							.resizable()
							.scaledToFit()
							.frame(maxWidth: .infinity)
							.foregroundColor(.gray)
							.frame(height: 120)
						
					@unknown default:
						EmptyView()
					}
				}
			}
		}
	}
}

// MARK: - Extension: view
extension AboutView {
	@ViewBuilder
	private func _credit(
		name: String?,
		desc: String?,
		github: String
	) -> some View {
		Button {
			UIApplication.open("https://github.com/\(github)")
		} label: {
			HStack {
				FRIconCellView(
					title: name ?? github,
					subtitle: desc ?? "",
					iconUrl: URL(string: "https://github.com/\(github).png")!,
					size: 45,
					isCircle: true
				)
				
				Image(systemName: "arrow.up.right")
					.foregroundColor(.secondary.opacity(0.65))
			}
		}
	}
}
