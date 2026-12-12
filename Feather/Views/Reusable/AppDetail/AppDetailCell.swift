//
//  AppInfoCell.swift
//  Feather
//
//  Created by samsam on 11/25/26.
//

import UIKit
import AltSourceKit
import Nuke

internal final class AppDetailCell: UICollectionViewCell {
	private static let iconSize: CGFloat = 110
	
	private var imageTask: ImageTask?
	
	// MARK: Views

	private let iconImageView: BorderedImageView = {
		let v = BorderedImageView()
		if #available(iOS 26, *) {
			v.layer.cornerRadius = AppDetailCell.iconSize * 0.2677
		} else {
			v.layer.cornerRadius = AppDetailCell.iconSize * 0.2337
		}
		return v
	}()

	private let titleLabel: UILabel = {
		let v = UILabel()
		v.font = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .systemFont(ofSize: 22, weight: .bold))
		v.adjustsFontForContentSizeCategory = true
		v.numberOfLines = 2
		return v
	}()

	private let subtitleLabel: UILabel = {
		let v = UILabel()
		v.font = .preferredFont(forTextStyle: .subheadline)
		v.adjustsFontForContentSizeCategory = true
		v.textColor = .secondaryLabel
		v.numberOfLines = 2
		return v
	}()
	
	private let downloadButton = DownloadButton()
	
	private let spacer: UIView = {
		let v = UIView()
		v.setContentHuggingPriority(UILayoutPriority(1), for: .vertical)
		v.heightAnchor.constraint(greaterThanOrEqualToConstant: 8).isActive = true
		return v
	}()

	private lazy var textStack: UIStackView = {
		let v = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel, spacer, downloadButton])
		v.axis = .vertical
		v.alignment = .leading
		v.spacing = 2
		return v
	}()
	
	// MARK: Setup

	internal override init(frame: CGRect) {
		super.init(frame: frame)

		[iconImageView, textStack].forEach {
			$0.translatesAutoresizingMaskIntoConstraints = false
			contentView.addSubview($0)
		}
		
		let bottom = textStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16)
		bottom.priority = UILayoutPriority(999)

		NSLayoutConstraint.activate([
			iconImageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
			iconImageView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 16),
			iconImageView.widthAnchor.constraint(equalToConstant: Self.iconSize),
			iconImageView.heightAnchor.constraint(equalToConstant: Self.iconSize),
			
			textStack.leadingAnchor.constraint(equalTo: iconImageView.trailingAnchor, constant: 16),
			textStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
			textStack.topAnchor.constraint(equalTo: iconImageView.topAnchor),
			textStack.heightAnchor.constraint(greaterThanOrEqualTo: iconImageView.heightAnchor),
			bottom
		])
	}

	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	internal override func prepareForReuse() {
		super.prepareForReuse()
		imageTask?.cancel()
		imageTask = nil
		iconImageView.image = nil
		downloadButton.prepareForReuse()
	}
	
	// MARK: Configuration

	internal func configure(app: ASRepository.App) {
		titleLabel.text = app.currentName
		subtitleLabel.text = app.subtitle ?? app.developer
		subtitleLabel.isHidden = subtitleLabel.text == nil
		
		imageTask?.cancel()
		if let iconURL = app.iconURL {
			let request = ImageRequest(url: iconURL, processors: [
				ImageProcessors.Resize(size: CGSize(width: Self.iconSize, height: Self.iconSize), contentMode: .aspectFill, crop: true)
			])
			imageTask = ImagePipeline.shared.loadImage(with: request) { [weak self] result in
				if case .success(let response) = result {
					self?.iconImageView.image = response.image
				}
			}
		}
		
		downloadButton.isHidden = app.currentDownloadUrl == nil
		downloadButton.configure(uniqueID: app.currentUniqueId, downloadURL: app.currentDownloadUrl)
	}
}
