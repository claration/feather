//
//  SourceCollectionViewCell.swift
//  Feather
//
//  Created by samsam on 11/24/26.
//

import UIKit
import Nuke
import NukeUI

internal final class SourceCell: UICollectionViewCell {
	internal static let reuseIdentifier = String(describing: SourceCell.self)

	private static let iconSize: CGFloat = 32
	
	private var imageTask: ImageTask?
	
	// MARK: Views
	
	private let cardView: UIView = {
		let v = UIView()
		v.layer.cornerCurve = .continuous
		v.layer.cornerRadius = 20
		v.clipsToBounds = true
		v.layer.borderWidth = 1.0
		v.layer.borderColor = UIColor.label.withAlphaComponent(0.15).cgColor
		return v
	}()

	private let gradientView = _GradientView()
	
	private var gradientLayer: CAGradientLayer {
		gradientView.gradientLayer
	}

	private let iconImageView: BorderedImageView = {
		let v = BorderedImageView()
		if #available(iOS 26, *) {
			v.layer.cornerRadius = SourceCell.iconSize * 0.2677
		} else {
			v.layer.cornerRadius = SourceCell.iconSize * 0.2337
		}
		return v
	}()

	private let titleLabel: UILabel = {
		let v = UILabel()
		v.font = .preferredFont(forTextStyle: .headline)
		v.textColor = .white
		v.numberOfLines = 1
		v.lineBreakMode = .byTruncatingTail
		return v
	}()

	private let subtitleLabel: UILabel = {
		let v = UILabel()
		v.font = .preferredFont(forTextStyle: .subheadline)
		v.textColor = UIColor.white.withAlphaComponent(0.8)
		v.numberOfLines = 1
		return v
	}()

	private let stackView: UIStackView = {
		let v = UIStackView()
		v.axis = .vertical
		v.alignment = .leading
		v.spacing = 2
		return v
	}()
	
	// MARK: Setup
	
	internal override init(frame: CGRect) {
		super.init(frame: frame)
		
		contentView.addSubview(cardView)
		cardView.translatesAutoresizingMaskIntoConstraints = false
		cardView.addSubview(gradientView)
		gradientView.translatesAutoresizingMaskIntoConstraints = false
		
		[iconImageView, stackView].forEach {
			$0.translatesAutoresizingMaskIntoConstraints = false
			cardView.addSubview($0)
		}
		
		[titleLabel, subtitleLabel].forEach {
			$0.translatesAutoresizingMaskIntoConstraints = false
			stackView.addArrangedSubview($0)
		}

		let stackBottomConstraint = stackView.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -16)
		stackBottomConstraint.priority = .defaultHigh

		NSLayoutConstraint.activate([
			cardView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
			cardView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
			cardView.topAnchor.constraint(equalTo: contentView.topAnchor),
			cardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

			gradientView.topAnchor.constraint(equalTo: cardView.topAnchor),
			gradientView.bottomAnchor.constraint(equalTo: cardView.bottomAnchor),
			gradientView.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
			gradientView.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),

			iconImageView.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 16),
			iconImageView.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 16),
			iconImageView.widthAnchor.constraint(equalToConstant: Self.iconSize),
			iconImageView.heightAnchor.constraint(equalToConstant: Self.iconSize),

			stackView.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 16),
			stackView.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -16),
			stackView.topAnchor.constraint(equalTo: iconImageView.bottomAnchor, constant: 12),
			stackBottomConstraint
		])
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	internal override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
		super.traitCollectionDidChange(previousTraitCollection)
		if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
			cardView.layer.borderColor = UIColor.label.withAlphaComponent(0.15).cgColor
		}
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
		iconImageView.image = nil
		iconImageView.contentMode = .scaleAspectFill
		iconImageView.tintColor = nil
		titleLabel.text = nil
		subtitleLabel.text = nil
		subtitleLabel.isHidden = false
		applyDefaultGradient(animated: false)
	}
	
	// MARK: Configuration
	
	internal func configure(with source: AltSource) {
		titleLabel.text = source.name ?? "???"
		subtitleLabel.text = source.sourceURL?.host ?? "???"
		applyDefaultGradient(animated: false)
		
		imageTask?.cancel()

		if let iconURL = source.iconURL {
			imageTask = ImagePipeline.shared.loadImage(with: iconURL) { [weak self] result in
				if case .success(let response) = result {
					self?.iconImageView.image = response.image
					self?.applyDynamicGradient(from: response.image)
				}
			}
		}
	}
	
	internal func configure(symbol: String, color: UIColor, title: String) {
		imageTask?.cancel()
		
		titleLabel.text = title
		subtitleLabel.isHidden = true
		
		iconImageView.contentMode = .center
		iconImageView.tintColor = .white
		iconImageView.image = UIImage(
			systemName: symbol,
			withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold)
		)
		
		gradientLayer.colors = color.appStoreGradientColors().map(\.cgColor)
	}
	
	private func applyDynamicGradient(from image: UIImage) {
		let targetColors: [CGColor]
		if let primaryColor = image.primaryColor {
			targetColors = primaryColor.appStoreGradientColors().map { $0.cgColor }
		} else {
			targetColors = defaultGradientCGColors()
		}
		
		animateGradient(to: targetColors)
	}
	
	private func applyDefaultGradient(animated: Bool) {
		let targetColors = defaultGradientCGColors()
		if animated {
			animateGradient(to: targetColors)
		} else {
			gradientLayer.colors = targetColors
		}
	}
	
	private func defaultGradientCGColors() -> [CGColor] {
		[
			UIColor.systemGray.withAlphaComponent(0.8).cgColor,
			UIColor.systemGray3.withAlphaComponent(0.8).cgColor
		]
	}
	
	private func animateGradient(to newColors: [CGColor]) {
		let animation = CABasicAnimation(keyPath: "colors")
		animation.fromValue = gradientLayer.colors
		animation.toValue = newColors
		animation.duration = 0.3
		animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
		
		gradientLayer.add(animation, forKey: "gradientColorChange")
		gradientLayer.colors = newColors
	}
}

private final class _GradientView: UIView {
	internal override class var layerClass: AnyClass {
		CAGradientLayer.self
	}
	
	internal var gradientLayer: CAGradientLayer {
		layer as! CAGradientLayer
	}
	
	internal override init(frame: CGRect) {
		super.init(frame: frame)
		gradientLayer.startPoint = CGPoint(x: 0, y: 0)
		gradientLayer.endPoint = CGPoint(x: 1, y: 1)
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
}
