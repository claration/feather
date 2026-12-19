//
//  IconCell.swift
//  Feather
//
//  Created by samsam on 12/16/26.
//

import UIKit

internal final class IconCell: UITableViewCell {
	internal static let reuseIdentifier = String(describing: IconCell.self)

	private static let iconSize: CGFloat = 54
	private static let iconSpacing: CGFloat = 12

	private let iconImageView: BorderedImageView = {
		let v = BorderedImageView()
		if #available(iOS 26, *) {
			v.layer.cornerRadius = IconCell.iconSize * 0.2677
		} else {
			v.layer.cornerRadius = IconCell.iconSize * 0.2337
		}
		return v
	}()

	internal override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
		super.init(style: .default, reuseIdentifier: reuseIdentifier)

		self.contentView.addSubview(iconImageView)
		
		[textLabel, iconImageView].compactMap { $0 }.forEach {
			$0.translatesAutoresizingMaskIntoConstraints = false
		}

		var constraints = [
			iconImageView.leadingAnchor.constraint(equalTo: self.contentView.layoutMarginsGuide.leadingAnchor),
			iconImageView.centerYAnchor.constraint(equalTo: self.contentView.centerYAnchor),
			iconImageView.widthAnchor.constraint(equalToConstant: Self.iconSize),
			iconImageView.heightAnchor.constraint(equalToConstant: Self.iconSize),
			self.contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.iconSize + 28),
		]

		if let titleLabel = textLabel {
			constraints += [
				titleLabel.leadingAnchor.constraint(equalTo: iconImageView.trailingAnchor, constant: Self.iconSpacing),
				titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: self.contentView.layoutMarginsGuide.trailingAnchor),
				titleLabel.centerYAnchor.constraint(equalTo: self.contentView.centerYAnchor),
			]
		}

		NSLayoutConstraint.activate(constraints)
	}

	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	internal func configure(image: UIImage?, title: String?) {
		iconImageView.image = image
		self.textLabel?.text = title
	}
}
