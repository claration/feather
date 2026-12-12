//
//  SectionIcon.swift
//  Feather
//
//  Created by samsam on 11/23/26.
//

import UIKit
import CsignKit

private final class IconCacheBox: @unchecked Sendable {
	private let cache: NSCache<NSString, UIImage>
	
	internal init(countLimit: Int = 256) {
		let cache = NSCache<NSString, UIImage>()
		cache.countLimit = countLimit
		self.cache = cache
	}
	
	internal func image(forKey key: String) -> UIImage? {
		cache.object(forKey: key as NSString)
	}
	
	internal func setImage(_ image: UIImage, forKey key: String) {
		cache.setObject(image, forKey: key as NSString)
	}
	
	internal func removeAll() {
		cache.removeAllObjects()
	}
}

internal struct LocalIconCache {
	private static let cacheBox = IconCacheBox(countLimit: 256)
	
	private let symbolName: String
	private let color: UIColor
	
	internal init(symbolName: String, color: UIColor) {
		self.symbolName = symbolName
		self.color = color
	}
	
	internal static func clearCache() {
		cacheBox.removeAll()
	}
	
	private static func ipaCacheKey(
		for uuid: UUID,
		fileURL: URL,
		scale: CGFloat
	) -> String {
		let values = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
		let modTime = values?.contentModificationDate?.timeIntervalSince1970 ?? 0
		let size = values?.fileSize ?? 0
		return "ipa|\(uuid.uuidString)|mod:\(modTime)|size:\(size)|scale:\(scale)"
	}
	
	@MainActor internal static func image(
		from fileURL: URL, 
		uuid: UUID
	) async -> UIImage? {
		let scale = UIScreen.main.scale
		let key = ipaCacheKey(for: uuid, fileURL: fileURL, scale: scale)
		
		if let cached = cacheBox.image(forKey: key) {
			return cached
		}
		
		let path = fileURL.path
		let extractedImage: UIImage? = await Task.detached(priority: .userInitiated) {
			var ipa = csign.Package.open(std.string(path))
			guard ipa.ok() else { return nil }
			let ipaInfo = csign.readAppInfo(&ipa.value)
			guard ipaInfo.ok() else { return nil }
			let bytes = Array(ipaInfo.value.icon)
			return UIImage(data: Data(bytes))
		}.value
		
		if let extractedImage {
			cacheBox.setImage(extractedImage, forKey: key)
		}
		
		return extractedImage
	}
	
	@MainActor internal func image(
		size: CGSize = CGSize(width: 30, height: 30),
		symbolScale: CGFloat = 0.80
	) -> UIImage? {
		let scale = UIScreen.main.scale
		let cacheKey = "symbol|\(symbolName)|\(color.description)|\(Int(size.width))x\(Int(size.height))|s:\(symbolScale)|scale:\(scale)"
		
		if let cached = LocalIconCache.cacheBox.image(forKey: cacheKey) {
			return cached
		}
		
		let format = UIGraphicsImageRendererFormat()
		format.scale = scale
		let renderer = UIGraphicsImageRenderer(size: size, format: format)
		
		let image = renderer.image { context in
			let rect = CGRect(origin: .zero, size: size)
			
			var multiplier: CGFloat = 0.2337
			if #available(iOS 26.0, *) {
				multiplier = 0.2677
			}
			
			let radius = min(size.width, size.height) * multiplier
			let path = UIBezierPath(roundedRect: rect, cornerRadius: radius)
			
			context.cgContext.saveGState()
			path.addClip()
			
			let colors = color.appStoreGradientColors().map(\.cgColor) as CFArray
			if let gradient = CGGradient(
				colorsSpace: CGColorSpaceCreateDeviceRGB(),
				colors: colors,
				locations: [0, 1]
			) {
				context.cgContext.drawLinearGradient(
					gradient,
					start: CGPoint(x: size.width / 2, y: 0),
					end: CGPoint(x: size.width / 2, y: size.height),
					options: []
				)
			}
			
			context.cgContext.restoreGState()
			
			UIColor.label.withAlphaComponent(0.14).setStroke()
			path.lineWidth = 1.0
			path.stroke()
			
			guard let symbol = UIImage(systemName: symbolName) else {
				return
			}
			
			let config = UIImage.SymbolConfiguration(hierarchicalColor: .white)
			let configuredSymbol = symbol.applyingSymbolConfiguration(config) ?? symbol
			
			let maxDim = min(size.width, size.height) * symbolScale
			let symbolSize = configuredSymbol.size
			let aspect = symbolSize.height > 0 ? (symbolSize.width / symbolSize.height) : 1.0
			
			let drawSize = CGSize(
				width: maxDim * (aspect > 1 ? 1 : aspect),
				height: maxDim * (aspect > 1 ? 1 / aspect : 1)
			)
			
			let drawRect = CGRect(
				x: (size.width - drawSize.width) / 2,
				y: (size.height - drawSize.height) / 2,
				width: drawSize.width,
				height: drawSize.height
			)
			
			configuredSymbol.draw(in: drawRect)
		}
		
		LocalIconCache.cacheBox.setImage(image, forKey: cacheKey)
		return image
	}
}
