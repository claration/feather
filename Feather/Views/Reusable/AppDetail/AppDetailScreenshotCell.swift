//
//  SourceAppScreenshotCell.swift
//  Feather
//
//  Created by samsam on 12/4/26.
//

import UIKit
import Nuke

internal final class AppDetailScreenshotCell: UICollectionViewCell {
	internal static let height: CGFloat = 400
	
	internal static let placeholderAspectRatio: CGFloat = 0.5
	
	private var aspectRatio = AppDetailScreenshotCell.placeholderAspectRatio
	private var imageTask: ImageTask?
	
	// MARK: Views
	
	private let imageView: UIImageView = {
		let iv = UIImageView()
		iv.contentMode = .scaleAspectFill
		iv.clipsToBounds = true
		iv.backgroundColor = .secondarySystemFill
		iv.layer.cornerRadius = 16
		iv.layer.cornerCurve = .continuous
		iv.layer.borderWidth = 1
		return iv
	}()
	
	// MARK: Setup
	
	internal override init(frame: CGRect) {
		super.init(frame: frame)
		
		imageView.translatesAutoresizingMaskIntoConstraints = false
		self.contentView.addSubview(imageView)
		
		NSLayoutConstraint.activate([
			imageView.topAnchor.constraint(equalTo: contentView.topAnchor),
			imageView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
			imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
			imageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
		])
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	internal override func layoutSubviews() {
		super.layoutSubviews()
		imageView.layer.borderColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
	}
	
	internal override func preferredLayoutAttributesFitting(_ layoutAttributes: UICollectionViewLayoutAttributes) -> UICollectionViewLayoutAttributes {
		let attributes = super.preferredLayoutAttributesFitting(layoutAttributes)
		attributes.size = CGSize(width: Self.height * aspectRatio, height: Self.height)
		return attributes
	}
	
	internal override func prepareForReuse() {
		super.prepareForReuse()
		imageTask?.cancel()
		imageTask = nil
		imageView.image = nil
		aspectRatio = Self.placeholderAspectRatio
	}
	
	// MARK: Configuration
	
	internal func configure(
		url: URL, 
		aspectRatio: CGFloat?, 
		onAspectRatio: @escaping (CGFloat) -> Void
	) {
		self.aspectRatio = aspectRatio ?? Self.placeholderAspectRatio
		
		imageTask?.cancel()
		imageView.image = nil
		
		let request = ImageRequest(url: url, processors: [
			ImageProcessors.Resize(height: Self.height)
		])
		
		imageTask = ImagePipeline.shared.loadImage(with: request) { [weak self] result in
			guard 
				let self, 
				case .success(let response) = result 
			else { 
				return 
			}
			
			let size = response.image.size
			self.imageView.image = response.image
			
			guard size.height > 0 else { return }
			let ratio = size.width / size.height
			if abs(ratio - self.aspectRatio) > 0.01 {
				self.aspectRatio = ratio
				onAspectRatio(ratio)
			}
		}
	}
}
