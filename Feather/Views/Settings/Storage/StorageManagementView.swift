//
//  StorageManagementView.swift
//  OrbisSign
//
//  Storage and cache overview with safe cleanup actions.
//  Based on Feather by Samara (GPL-3.0). Modified for OrbisSign.
//

import SwiftUI
import NimbleViews
import Nuke

struct StorageManagementView: View {
	enum StorageCategory: String, CaseIterable, Identifiable {
		case signed
		case imported
		case archives
		case certificates
		case temporary
		case networkCache
		case imageCache

		var id: String { rawValue }

		var title: String {
			switch self {
			case .signed: return .localized("Signed Apps")
			case .imported: return .localized("Imported Apps")
			case .archives: return .localized("Exported Archives")
			case .certificates: return .localized("Certificates")
			case .temporary: return .localized("Temporary Files")
			case .networkCache: return .localized("Network Cache")
			case .imageCache: return .localized("Image Cache")
			}
		}

		var systemImage: String {
			switch self {
			case .signed: return "checkmark.seal.fill"
			case .imported: return "tray.and.arrow.down.fill"
			case .archives: return "archivebox.fill"
			case .certificates: return "key.fill"
			case .temporary: return "hourglass"
			case .networkCache: return "network"
			case .imageCache: return "photo.stack.fill"
			}
		}

		var tint: Color {
			switch self {
			case .signed: return OrbisPalette.violet
			case .imported: return OrbisPalette.blue
			case .archives: return OrbisPalette.cyan
			case .certificates: return OrbisPalette.mint
			case .temporary: return OrbisPalette.amber
			case .networkCache: return OrbisPalette.indigo
			case .imageCache: return OrbisPalette.pink
			}
		}
	}

	@State private var _sizes: [StorageCategory: Int64] = [:]
	@State private var _isCalculating = true
	@State private var _message: String?

	// MARK: - Body

	var body: some View {
		NBList(.localized("Storage Management")) {
			Section {
				ForEach(StorageCategory.allCases) { category in
					HStack(spacing: 12) {
						OrbisIconBadge(systemName: category.systemImage, tint: category.tint, size: 30)
						Text(category.title)
							.font(.subheadline)
							.foregroundStyle(.primary)
						Spacer(minLength: 8)
						if _isCalculating {
							OrbisPulseRing()
								.scaleEffect(0.55)
								.frame(width: 16, height: 16)
						} else {
							Text(_format(_sizes[category] ?? 0))
								.font(.subheadline.weight(.medium))
								.foregroundStyle(.secondary)
								.monospacedDigit()
						}
					}
				}

				HStack {
					Text(.localized("Total"))
						.font(.subheadline.weight(.semibold))
					Spacer()
					if _isCalculating {
						OrbisPulseRing()
							.scaleEffect(0.55)
							.frame(width: 16, height: 16)
					} else {
						Text(_format(_sizes.values.reduce(0, +)))
							.font(.subheadline.weight(.semibold))
							.foregroundStyle(OrbisPalette.violet)
							.monospacedDigit()
					}
				}
			} header: {
				Text(.localized("Storage Breakdown"))
			} footer: {
				Text(.localized("App files, archives and certificates are only removed when you delete an app, reset a category or clear a cache below."))
			}

			Section {
				Button(.localized("Clear Temporary Files"), systemImage: "hourglass") {
					ResetView.clearWorkCache()
					_message = .localized("Temporary files cleared.")
					_calculate()
				}
				Button(.localized("Clear Network Cache"), systemImage: "network") {
					URLCache.shared.removeAllCachedResponses()
					HTTPCookieStorage.shared.removeCookies(since: .distantPast)
					_message = .localized("Network cache cleared.")
					_calculate()
				}
				Button(.localized("Clear Image Cache"), systemImage: "photo.stack") {
					if let dataCache = ImagePipeline.shared.configuration.dataCache as? DataCache {
						dataCache.removeAll()
					}
					if let imageCache = ImagePipeline.shared.configuration.imageCache as? Nuke.ImageCache {
						imageCache.removeAll()
					}
					_message = .localized("Image cache cleared.")
					_calculate()
				}
			} header: {
				Text(.localized("Cache & Temporary Files"))
			} footer: {
				if let message = _message {
					Text(message)
				} else {
					Text(.localized("Clearing caches never removes imported or signed apps and never touches stored certificates."))
				}
			}
		}
		.onAppear {
			_calculate()
		}
	}

	// MARK: - Logic

	private func _calculate() {
		_isCalculating = true
		Task.detached(priority: .utility) {
			let fm = FileManager.default
			var sizes: [StorageCategory: Int64] = [:]
			sizes[.signed] = Self._directorySize(fm.signed)
			sizes[.imported] = Self._directorySize(fm.unsigned)
			sizes[.archives] = Self._directorySize(fm.archives)
			sizes[.certificates] = Self._directorySize(fm.certificates)
			sizes[.temporary] = Self._directorySize(fm.temporaryDirectory)
			sizes[.networkCache] = Int64(URLCache.shared.currentDiskUsage)
			var imageCacheSize: Int64 = 0
			if let dataCache = ImagePipeline.shared.configuration.dataCache as? DataCache {
				imageCacheSize += Int64(dataCache.totalSize)
			}
			sizes[.imageCache] = imageCacheSize

			await MainActor.run {
				_sizes = sizes
				_isCalculating = false
			}
		}
	}

	private static func _directorySize(_ url: URL) -> Int64 {
		let fm = FileManager.default
		guard let enumerator = fm.enumerator(
			at: url,
			includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
			options: [.skipsHiddenFiles]
		) else {
			return 0
		}

		var total: Int64 = 0
		for case let fileURL as URL in enumerator {
			let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
			if values?.isRegularFile == true {
				total += Int64(values?.fileSize ?? 0)
			}
		}
		return total
	}

	private func _format(_ value: Int64) -> String {
		let formatter = ByteCountFormatter()
		formatter.countStyle = .file
		return formatter.string(fromByteCount: value)
	}
}
