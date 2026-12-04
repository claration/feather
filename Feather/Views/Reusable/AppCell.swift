//
//  AppCollectionViewCell.swift
//  Feather
//
//  Created by samsam on 11/25/26.
//


import UIKit
import Nuke
import AltSourceKit
import CsignKit

internal final class AppCell: UICollectionViewCell {
	internal static let reuseIdentifier = String(describing: AppCell.self)
	
	private static let iconSize: CGFloat = 54
	private static let badgeSize: CGFloat = 20
	private static let subtitleMaxLines = 2

	private var imageTask: ImageTask?
	private var badgeImageTask: ImageTask?
	private var iconLoadTask: Task<Void, Never>?
	
	// MARK: Views
	
	private let iconImageView: BorderedImageView = {
		let v = BorderedImageView()
		if #available(iOS 26, *) {
			v.layer.cornerRadius = AppCell.iconSize * 0.2677
		} else {
			v.layer.cornerRadius = AppCell.iconSize * 0.2337
		}
		return v
	}()

	private let badgeImageView: BorderedImageView = {
		let v = BorderedImageView()
		v.layer.cornerRadius = AppCell.badgeSize / 2.0
		v.isHidden = true
		return v
	}()

	private let titleLabel: UILabel = {
		let v = UILabel()
		v.font = .preferredFont(forTextStyle: .headline)
		v.adjustsFontForContentSizeCategory = true
		v.textColor = .label
		v.numberOfLines = 0
		return v
	}()

	private let subtitleLabel: UILabel = {
		let v = UILabel()
		v.font = .preferredFont(forTextStyle: .subheadline)
		v.adjustsFontForContentSizeCategory = true
		v.textColor = .secondaryLabel
		v.numberOfLines = AppCell.subtitleMaxLines
		return v
	}()

	private let stackView: UIStackView = {
		let v = UIStackView()
		v.axis = .vertical
		v.spacing = 2
		return v
	}()
	
	private let downloadButton = DownloadButton()

	private let separatorView: UIView = {
		let v = UIView()
		v.backgroundColor = .separator
		return v
	}()
	
	// MARK: Setup
	
	internal override init(frame: CGRect) {
		super.init(frame: frame)
		
		[iconImageView, badgeImageView, stackView, downloadButton, separatorView].forEach {
			$0.translatesAutoresizingMaskIntoConstraints = false
			contentView.addSubview($0)
		}
		
		[titleLabel, subtitleLabel].forEach {
			$0.translatesAutoresizingMaskIntoConstraints = false
			stackView.addArrangedSubview($0)
		}
		
		downloadButton.setContentHuggingPriority(.required, for: .horizontal)
		downloadButton.setContentCompressionResistancePriority(.required, for: .horizontal)

		let verticalPadding = [
			iconImageView.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 12),
			iconImageView.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -12),
			stackView.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 12),
			stackView.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -12)
		]
		verticalPadding.forEach { 
			$0.priority = UILayoutPriority(UILayoutPriority.required.rawValue - 1) 
		}
		
		NSLayoutConstraint.activate(verticalPadding)
		NSLayoutConstraint.activate([
			iconImageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
			iconImageView.widthAnchor.constraint(equalToConstant: Self.iconSize),
			iconImageView.heightAnchor.constraint(equalToConstant: Self.iconSize),
			iconImageView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),

			badgeImageView.trailingAnchor.constraint(equalTo: iconImageView.trailingAnchor, constant: 4),
			badgeImageView.bottomAnchor.constraint(equalTo: iconImageView.bottomAnchor, constant: 4),
			badgeImageView.widthAnchor.constraint(equalToConstant: Self.badgeSize),
			badgeImageView.heightAnchor.constraint(equalToConstant: Self.badgeSize),

			stackView.leadingAnchor.constraint(equalTo: iconImageView.trailingAnchor, constant: 12),
			stackView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
			stackView.trailingAnchor.constraint(equalTo: downloadButton.leadingAnchor, constant: -12),

			downloadButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
			downloadButton.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),

			separatorView.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
			separatorView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
			separatorView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
			separatorView.heightAnchor.constraint(equalToConstant: 0.5)
		])
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	internal override func updateConfiguration(using state: UICellConfigurationState) {
		super.updateConfiguration(using: state)
		
		var backgroundConfig = UIBackgroundConfiguration.listGroupedCell().updated(for: state)
		
		if state.isHighlighted || state.isSelected {
			backgroundConfig.backgroundColor = .secondarySystemFill
		} else {
			backgroundConfig.backgroundColor = .clear
		}
		
		self.backgroundConfiguration = backgroundConfig
	}
	
	internal override func prepareForReuse() {
		super.prepareForReuse()
		imageTask?.cancel()
		imageTask = nil
		badgeImageTask?.cancel()
		badgeImageTask = nil
		iconLoadTask?.cancel()
		iconLoadTask = nil
		iconImageView.image = nil
		badgeImageView.isHidden = true
		titleLabel.text = nil
		subtitleLabel.text = nil
		downloadButton.prepareForReuse()
	}
	
	// MARK: Configuration
	
	internal func configure(using app: ASRepository.App, badgeURL: URL? = nil) {
		titleLabel.text = app.currentName
		subtitleLabel.text = [app.currentVersion, app.currentDescription].compactMap { 
			$0 
		}.joined(separator: " • ")
		
		imageTask?.cancel()
		if let iconURL = app.iconURL {
			let request = ImageRequest(url: iconURL, processors: [
				ImageProcessors.Resize(size: CGSize(width: Self.iconSize, height: Self.iconSize), contentMode: .aspectFill, crop: true)
			])
			
			imageTask = ImagePipeline.shared.loadImage(with: request) { [weak self] result in
				guard let self else { return }
				switch result {
				case .success(let response):
					self.iconImageView.image = response.image
				case .failure:
					break
				}
			}
		}

		badgeImageView.isHidden = badgeURL == nil
		badgeImageTask?.cancel()
		if let badgeURL {
			let request = ImageRequest(url: badgeURL, processors: [
				ImageProcessors.Resize(size: CGSize(width: Self.iconSize, height: Self.iconSize), contentMode: .aspectFill, crop: true)
			])
			
			badgeImageTask = ImagePipeline.shared.loadImage(with: request) { [weak self] result in
				guard let self else { return }
				switch result {
				case .success(let response):
					self.badgeImageView.image = response.image
				case .failure:
					break
				}
			}
		}
		
		downloadButton.configure(
			uniqueID: app.currentUniqueId, 
			downloadURL: app.currentDownloadUrl
		)
	}
	
	internal func configure(using app: AppInfoPresentable) {
		titleLabel.text = app.name ?? "???"
		subtitleLabel.text = (app.version ?? "???") + " • " + (app.identifier ?? "???")
		subtitleLabel.numberOfLines = 1
		downloadButton.isHidden = true
		iconImageView.image = nil
		
		iconLoadTask?.cancel()
		iconLoadTask = Task { [weak self] in
			guard let fileURL = Storage.shared.getAppDirectory(for: app) else { return }
			
			// we need caching, asap
			let extractedImage: UIImage? = await Task.detached(priority: .userInitiated) {
				var ipa = csign.Package.open(std.string(fileURL.relativePath))
				guard ipa.ok() else { return nil }
				let ipaInfo = csign.readAppInfo(&ipa.value)
				guard ipaInfo.ok() else { return nil }
				let bytes = Array(ipaInfo.value.icon)
				return UIImage(data: Data(bytes))
			}.value
			
			guard let self, !Task.isCancelled else { return }
			self.iconImageView.image = extractedImage
		}
	}
}
