//
//  +UIColor.swift
//  Feather
//
//  Created by samsam on 11/24/26.
//

import UIKit
import CoreImage

extension UIColor {
	private func adjust(brightness: CGFloat) -> UIColor {
		var h: CGFloat = 0
		var s: CGFloat = 0
		var b: CGFloat = 0
		var a: CGFloat = 0
		
		guard getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
			return self
		}
		
		return UIColor(
			hue: h,
			saturation: s,
			brightness: max(min(b * brightness, 1), 0),
			alpha: a
		)
	}
	
	private func lighter(_ amount: CGFloat = 0.1) -> UIColor {
		adjust(brightness: 1 + amount)
	}
	
	internal func darker(_ amount: CGFloat = 0.1) -> UIColor {
		adjust(brightness: 1 - amount)
	}
	
	internal func appStoreGradientColors() -> [UIColor] {
		[self.lighter(0.2), self.darker(0.1)]
	}
}

extension UIImage {
#warning("TODO: rewrite, because of a license requiring me to ask for permission :fr:")
	
	internal var primaryColor: UIColor? {
		guard let cgImage = cgImage else { return nil }
		let w = 24, h = 24
		var pixels = [UInt8](repeating: 0, count: w * h * 4)
		
		guard let ctx = CGContext(
			data: &pixels, width: w, height: h,
			bitsPerComponent: 8, bytesPerRow: w * 4,
			space: CGColorSpaceCreateDeviceRGB(),
			bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
		) else { return nil }
		
		ctx.interpolationQuality = .medium
		ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
		
		let cx = CGFloat(w - 1) / 2
		let cy = CGFloat(h - 1) / 2
		let maxDist = sqrt(cx * cx + cy * cy)
		
		var bestScore: CGFloat = -1
		var best = UIColor.gray
		
		for y in 0..<h {
			for x in 0..<w {
				let i = (y * w + x) * 4
				let a = CGFloat(pixels[i + 3]) / 255
				guard a > 0.5 else { continue }
				
				let r = CGFloat(pixels[i])     / 255
				let g = CGFloat(pixels[i + 1]) / 255
				let b = CGFloat(pixels[i + 2]) / 255
				
				let c = UIColor(red: r, green: g, blue: b, alpha: 1)
				var hue: CGFloat = 0, sat: CGFloat = 0, bri: CGFloat = 0, al: CGFloat = 0
				c.getHue(&hue, saturation: &sat, brightness: &bri, alpha: &al)
				
				let brightnessWeight = max(0, 1 - abs(bri - 0.55) * 1.5)
				
				let dx = CGFloat(x) - cx
				let dy = CGFloat(y) - cy
				let edgeWeight = sqrt(dx * dx + dy * dy) / maxDist
				
				let score = sat * brightnessWeight * edgeWeight
				
				if score > bestScore {
					bestScore = score
					best = c
				}
			}
		}
		
		var hue: CGFloat = 0, sat: CGFloat = 0, bri: CGFloat = 0, al: CGFloat = 0
		best.getHue(&hue, saturation: &sat, brightness: &bri, alpha: &al)
		return UIColor(hue: hue, saturation: min(1, max(sat, 0.4)), brightness: min(max(bri, 0.5), 0.85), alpha: 1)
	}
}
