//
//  CarouselImageCell.swift
//  Feather
//
//  Created by samsam on 11/30/26.
//


import UIKit
import Nuke

internal final class CarouselImageCell: UICollectionViewCell {
	internal static let reuseIdentifier = String(describing: CarouselImageCell.self)
	
	private var imageTask: ImageTask?
	
	// MARK: Views
	
	private let imageView: BorderedImageView = {
		let v = BorderedImageView()
		v.layer.cornerRadius = 20
		return v
	}()
	
	// MARK: Setup
	
	internal override init(frame: CGRect) {
		super.init(frame: frame)
		contentView.addSubview(imageView)
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	internal override func layoutSubviews() {
		super.layoutSubviews()
		updateImageFrame()
	}

	internal override func prepareForReuse() {
		super.prepareForReuse()
		imageTask?.cancel()
		imageTask = nil
		imageView.image = nil
	}
	
	// MARK: Configuration
	
	internal func configure(url: URL) {
		imageTask?.cancel()
		imageView.image = nil
		imageTask = ImagePipeline.shared.loadImage(with: url) { [weak self] result in
			if case .success(let response) = result {
				self?.imageView.image = response.image
				self?.setNeedsLayout()
			}
		}
	}
	
	private func updateImageFrame() {
		guard let image = imageView.image, image.size.width > 0, image.size.height > 0 else {
			imageView.frame = contentView.bounds.insetBy(dx: 8, dy: 8)
			return
		}
		
		let bounds = contentView.bounds
		let widthRatio = bounds.width / image.size.width
		let heightRatio = bounds.height / image.size.height
		let scale = min(widthRatio, heightRatio)
		
		let fittedWidth = image.size.width * scale
		let fittedHeight = image.size.height * scale
		
		imageView.frame = CGRect(
			x: (bounds.width - fittedWidth) / 2.0,
			y: (bounds.height - fittedHeight) / 2.0,
			width: fittedWidth,
			height: fittedHeight
		)
	}
}
