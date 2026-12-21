//
//  SectionIcon.swift
//  Feather
//
//  Created by samsam on 11/23/26.
//

import UIKit

internal struct SectionIcon {
	nonisolated(unsafe) private static var cache = [String: UIImage]()
	
	private let symbolName: String
	private let color: UIColor
	
	internal init(symbolName: String, color: UIColor) {
		self.symbolName = symbolName
		self.color = color
	}
	
	internal func image(
		size: CGSize = CGSize(width: 30, height: 30),
		symbolScale: CGFloat = 0.80
	) -> UIImage? {
		
		let cacheKey = "\(symbolName)-\(color.description)-\(size)"
		
		if let cached = SectionIcon.cache[cacheKey] {
			return cached
		}
		
		let renderer = UIGraphicsImageRenderer(size: size)
		
		let image = renderer.image { context in
			
			let rect = CGRect(origin: .zero, size: size)
			
			var multiplier: CGFloat = 0.2337
			if #available(iOS 26.0, *) {
				multiplier = 0.2677
			}
			
			let radius =
			min(size.width, size.height) * multiplier
			
			let path = UIBezierPath(
				roundedRect: rect,
				cornerRadius: radius
			)
			
			context.cgContext.saveGState()
			path.addClip()
			
			let colors = color.appStoreGradientColors()
				.map(\.cgColor) as CFArray
			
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
			
			UIColor.label
				.withAlphaComponent(0.14)
				.setStroke()
			
			path.lineWidth = 1.0
			path.stroke()
			
			guard let symbol = UIImage(systemName: symbolName) else {
				return
			}
			
			let config = UIImage.SymbolConfiguration(
				hierarchicalColor: .white
			)
			
			let configuredSymbol =
			symbol.applyingSymbolConfiguration(config) ?? symbol
			
			let maxDim =
			min(size.width, size.height) * symbolScale
			
			let aspect =
			configuredSymbol.size.width /
			configuredSymbol.size.height
			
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
		
		SectionIcon.cache[cacheKey] = image
		
		
		
		return image
	}
}
