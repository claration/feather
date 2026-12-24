//
//  ShareView.swift
//  ShareExtension
//
//  Created by samsam on 11/29/26.
//

import SwiftUI
import UniformTypeIdentifiers

internal struct ShareView: View {
	let providers: [NSItemProvider]
	let close: () -> Void

	@AppStorage("Feather.importsFolder") private var bookmark: Data?
	@State private var showingPicker = false
	@State private var error: String?

	var body: some View {
		VStack(spacing: 12) {
			if let error {
				Text(error)
				Button("Close", action: close)
			} else if bookmark == nil {
				Text("Select Feather → Imports in Files once to enable sharing.")
				Button("Choose Folder") { showingPicker = true }
					.buttonStyle(.borderedProminent)
				Button("Cancel", action: close)
			} else {
				ProgressView("Importing into Feather…")
			}
		}
		.padding()
		.multilineTextAlignment(.center)
		.fileImporter(isPresented: $showingPicker, allowedContentTypes: [.folder]) { result in
			do {
				let folder = try result.get()
				Task { await importFiles(in: folder) }
			} catch {
				self.error = error.localizedDescription
			}
		}
		.task {
			guard let bookmark else { 
				return 
			}
			
			var stale = false
			
			if let folder = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale) {
				await importFiles(in: folder)
			} else {
				self.bookmark = nil
			}
		}
	}

	private func importFiles(in folder: URL) async {
		guard folder.startAccessingSecurityScopedResource() else {
			bookmark = nil
			return
		}
		
		defer { 
			folder.stopAccessingSecurityScopedResource() 
		}

		guard FileManager.default.fileExists(atPath: folder.appendingPathComponent(".feather-imports").path) else {
			bookmark = nil
			return
		}

		do {
			bookmark = try folder.bookmarkData(options: .minimalBookmark)
			
			let types = [
				"thewonderofyou.Feather.ipa", 
				"thewonderofyou.Feather.tipa", 
				"com.apple.itunes.ipa"
			]
			
			for provider in providers {
				guard 
					let type = types.first(
						where: provider.hasItemConformingToTypeIdentifier
					)
				else { 
					continue 
				}
				
				try await copy(provider, type: type, to: folder)
			}
			
			close()
		} catch {
			self.error = error.localizedDescription
		}
	}

	private func copy(_ provider: NSItemProvider, type: String, to folder: URL) async throws {
		try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
			provider.loadFileRepresentation(forTypeIdentifier: type) { @Sendable url, error in
				continuation.resume(with: Result {
					guard
						let url,
						try url.resourceValues(forKeys: [.isRegularFileKey])
							.isRegularFile == true 
					else {
						throw CocoaError(.fileReadCorruptFile)
					}
					
					let file = folder.appendingPathComponent(UUID().uuidString)
					
					defer { 
						try? FileManager.default.removeItem(at: file) 
					}
					
					try FileManager.default.copyItem(at: url, to: file)
					try FileManager.default.moveItem(at: file, to: file.appendingPathExtension("ipa"))
				})
			}
		}
	}
}
