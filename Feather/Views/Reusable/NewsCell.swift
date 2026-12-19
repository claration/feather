//
//  NewsCollectionViewCell.swift
//  Feather
//
//  Created by samsam on 11/29/26.
//

import UIKit
import Nuke
import AltSourceKit

internal final class NewsCell: UICollectionViewCell {
	internal static let reuseIdentifier = String(describing: NewsCell.self)
	
	internal static let size = CGSize(width: 300, height: 170)
	
	private var imageTask: ImageTask?
	
	private let cardView: UIView = {
		let v = UIView()
		v.backgroundColor = .systemGray
		v.layer.cornerCurve = .continuous
		v.layer.cornerRadius = 20
		v.layer.borderWidth = 1
		v.clipsToBounds = true
		return v
	}()
	
	private let imageView: UIImageView = {
		let v = UIImageView()
		v.contentMode = .scaleAspectFill
		return v
	}()
	
	private let blurView: VariableBlurView = {
		let v = VariableBlurView()
		v.blurRadius = 20
		v.gradientMask = UIImage.verticalGradientMask(height: 100)
		return v
	}()
	
	private let scrimView: UIImageView = {
		let v = UIImageView(image: UIImage.verticalGradientMask(height: 100))
		v.alpha = 0.4
		return v
	}()
	
	private let titleLabel: UILabel = {
		let v = UILabel()
		v.font = .preferredFont(forTextStyle: .headline)
		v.textColor = .white
		v.numberOfLines = 1
		return v
	}()
	
	private let captionLabel: UILabel = {
		let v = UILabel()
		v.font = .preferredFont(forTextStyle: .subheadline)
		v.textColor = UIColor.white.withAlphaComponent(0.8)
		v.numberOfLines = 2
		return v
	}()
	
	private lazy var stackView: UIStackView = {
		let v = UIStackView(arrangedSubviews: [titleLabel, captionLabel])
		v.axis = .vertical
		v.spacing = 2
		return v
	}()
	
	internal override init(frame: CGRect) {
		super.init(frame: frame)
		
		contentView.addSubview(cardView)
		cardView.translatesAutoresizingMaskIntoConstraints = false
		
		[imageView, blurView, scrimView, stackView].forEach {
			$0.translatesAutoresizingMaskIntoConstraints = false
			cardView.addSubview($0)
		}
		
		NSLayoutConstraint.activate([
			cardView.topAnchor.constraint(equalTo: contentView.topAnchor),
			cardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
			cardView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
			cardView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
			
			imageView.topAnchor.constraint(equalTo: cardView.topAnchor),
			imageView.bottomAnchor.constraint(equalTo: cardView.bottomAnchor),
			imageView.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
			imageView.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
			
			stackView.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 16),
			stackView.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -16),
			stackView.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -16)
		])
		
		[blurView, scrimView].forEach {
			NSLayoutConstraint.activate([
				$0.topAnchor.constraint(equalTo: stackView.topAnchor, constant: -40),
				$0.bottomAnchor.constraint(equalTo: cardView.bottomAnchor),
				$0.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
				$0.trailingAnchor.constraint(equalTo: cardView.trailingAnchor)
			])
		}
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	internal override func layoutSubviews() {
		super.layoutSubviews()
		cardView.layer.borderColor = UIColor.label.withAlphaComponent(0.15).resolvedColor(with: traitCollection).cgColor
	}
	
	internal override func updateConfiguration(using state: UICellConfigurationState) {
		super.updateConfiguration(using: state)
		
		UIView.animate(withDuration: 0.15) {
			self.alpha = (state.isHighlighted || state.isSelected) ? 0.8 : 1.0
		}
	}
	
	internal override func prepareForReuse() {
		super.prepareForReuse()
		imageTask?.cancel()
		imageTask = nil
		imageView.image = nil
		titleLabel.text = nil
		captionLabel.text = nil
	}
	
	internal func configure(with news: ASRepository.News) {
		titleLabel.text = news.title
		captionLabel.text = news.caption
		
		if let tintColor = news.tintColor {
			cardView.backgroundColor = UIColor(tintColor) 
		}
		
		imageTask?.cancel()
		
		if let imageURL = news.imageURL {
			let request = ImageRequest(url: imageURL, processors: [
				ImageProcessors.Resize(size: Self.size, contentMode: .aspectFill, crop: true)
			])
			
			imageTask = ImagePipeline.shared.loadImage(with: request) { [weak self] result in
				if case .success(let response) = result {
					self?.imageView.image = response.image
				}
			}
		}
	}
}
