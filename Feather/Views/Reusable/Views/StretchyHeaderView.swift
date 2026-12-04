//
//  StretchyHeaderView.swift
//  Feather
//
//  Created by samsam on 11/25/26.
//

import UIKit
import Nuke

internal final class StretchyHeaderView: UIView {
	private var imageTask: ImageTask?
	
	// MARK: Views

	private let headerImageView: UIImageView = {
		let v = UIImageView()
		v.backgroundColor = .systemBackground
		v.contentMode = .scaleAspectFill
		return v
	}()
	
	private let gradientOverlayView: UIView = {
		let v = UIView()
		v.isUserInteractionEnabled = false
		return v
	}()
	
	private let gradientLayer: CAGradientLayer = {
		let l = CAGradientLayer()
		l.colors = [UIColor.black.withAlphaComponent(0.8).cgColor, UIColor.clear.cgColor]
		l.locations = [0.0, 1.0]
		return l
	}()
	
	private let blurView: VariableBlurView = {
		let v = VariableBlurView()
		v.blurRadius = 30
		v.gradientMask = UIImage.verticalGradientMask(height: 200)
		return v
	}()
	
	internal override init(frame: CGRect) {
		super.init(frame: frame)
		self.clipsToBounds = true
		
		gradientOverlayView.layer.addSublayer(gradientLayer)
		
		[headerImageView, gradientOverlayView, blurView].forEach {
			$0.translatesAutoresizingMaskIntoConstraints = false
			self.addSubview($0)
		}
		
		NSLayoutConstraint.activate([
			headerImageView.topAnchor.constraint(equalTo: topAnchor),
			headerImageView.bottomAnchor.constraint(equalTo: bottomAnchor),
			headerImageView.leadingAnchor.constraint(equalTo: leadingAnchor),
			headerImageView.trailingAnchor.constraint(equalTo: trailingAnchor),

			gradientOverlayView.topAnchor.constraint(equalTo: topAnchor),
			gradientOverlayView.bottomAnchor.constraint(equalTo: bottomAnchor),
			gradientOverlayView.leadingAnchor.constraint(equalTo: leadingAnchor),
			gradientOverlayView.trailingAnchor.constraint(equalTo: trailingAnchor),

			blurView.topAnchor.constraint(equalTo: topAnchor),
			blurView.bottomAnchor.constraint(equalTo: bottomAnchor),
			blurView.leadingAnchor.constraint(equalTo: leadingAnchor),
			blurView.trailingAnchor.constraint(equalTo: trailingAnchor)
		])
	}
	
	// MARK: Setup
	
	internal override func layoutSubviews() {
		super.layoutSubviews()
		gradientLayer.frame = gradientOverlayView.bounds
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	// MARK: Configuration
	
	internal func configure(with url: URL?) {
		headerImageView.image = UIImage(named: "App_Unknown")
		imageTask?.cancel()

		if let url {
			imageTask = ImagePipeline.shared.loadImage(with: url) { [weak self] result in
				if case .success(let response) = result {
					self?.headerImageView.image = response.image
				}
			}
		}
	}
}

// MARK: - Gradient mask

extension UIImage {
	internal static func verticalGradientMask(height: CGFloat) -> UIImage? {
		let size = CGSize(width: 1, height: height)
		let renderer = UIGraphicsImageRenderer(size: size)
		return renderer.image { context in
			let colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
			guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0.0, 1.0]) else {
				return
			}
			context.cgContext.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: height), options: [])
		}
	}
}
