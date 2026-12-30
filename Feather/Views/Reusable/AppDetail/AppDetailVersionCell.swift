//
//  AppDetailVersionCell.swift
//  Feather
//
//  Created by samsam on 11/30/26.
//

import UIKit
import AltSourceKit

internal final class AppDetailVersionCell: UITableViewCell {
	internal static let reuseIdentifier = String(describing: AppDetailVersionCell.self)
	
	// MARK: Views
	
	private let titleLabel: UILabel = {
		let v = UILabel()
		v.font = .preferredFont(forTextStyle: .headline)
		v.adjustsFontForContentSizeCategory = true
		return v
	}()

	private let detailLabel: UILabel = {
		let v = UILabel()
		v.font = .preferredFont(forTextStyle: .footnote)
		v.adjustsFontForContentSizeCategory = true
		v.textColor = .secondaryLabel
		return v
	}()

	private let notesLabel: UILabel = {
		let v = UILabel()
		v.font = .preferredFont(forTextStyle: .subheadline)
		v.adjustsFontForContentSizeCategory = true
		v.numberOfLines = 0
		return v
	}()
	
	private let downloadButton: DownloadButton = {
		let v = DownloadButton()
		v.setContentHuggingPriority(.required, for: .horizontal)
		v.setContentCompressionResistancePriority(.required, for: .horizontal)
		return v
	}()
	
	private lazy var titleStack: UIStackView = {
		let v = UIStackView(arrangedSubviews: [titleLabel, detailLabel])
		v.axis = .vertical
		v.spacing = 2
		return v
	}()
	
	private lazy var topStack: UIStackView = {
		let v = UIStackView(arrangedSubviews: [titleStack, downloadButton])
		v.axis = .horizontal
		v.alignment = .top
		v.spacing = 12
		return v
	}()
	
	private lazy var mainStack: UIStackView = {
		let v = UIStackView(arrangedSubviews: [topStack, notesLabel])
		v.axis = .vertical
		v.spacing = 8
		return v
	}()
	
	// MARK: Setup
	
	internal override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
		super.init(style: style, reuseIdentifier: reuseIdentifier)
		self.selectionStyle = .none
		
		mainStack.translatesAutoresizingMaskIntoConstraints = false
		contentView.addSubview(mainStack)
		
		let margins = contentView.layoutMarginsGuide
		
		let bottom = mainStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12)
		bottom.priority = UILayoutPriority(999)
		
		NSLayoutConstraint.activate([
			mainStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
			mainStack.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
			mainStack.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
			bottom
		])
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	internal override func prepareForReuse() {
		super.prepareForReuse()
		downloadButton.prepareForReuse()
	}
	
	// MARK: Configuration
	
	internal func configure(version: ASRepository.App.Version, uniqueID: String, downloadURL: URL?) {
		titleLabel.text = "Version \(version.version)"
		detailLabel.text = version.date?.date.mediumFormatted
		
		notesLabel.text = version.localizedDescription
		notesLabel.isHidden = version.localizedDescription == nil
		
		downloadButton.isHidden = downloadURL == nil
		downloadButton.configure(uniqueID: uniqueID, downloadURL: downloadURL)
	}
}
