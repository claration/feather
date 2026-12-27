//
//  AppDetailWhatsNewCell.swift
//  Feather
//
//  Created by samsam on 12/4/26.
//

import UIKit

internal final class AppDetailWhatsNewCell: ExpandableCollectionViewCell {
	
	// MARK: Views
	
	private let versionLabel: UILabel = {
		let v = UILabel()
		v.font = .preferredFont(forTextStyle: .subheadline)
		v.adjustsFontForContentSizeCategory = true
		v.textColor = .secondaryLabel
		v.numberOfLines = 1
		return v
	}()
	
	private let dateLabel: UILabel = {
		let v = UILabel()
		v.font = .preferredFont(forTextStyle: .subheadline)
		v.adjustsFontForContentSizeCategory = true
		v.textColor = .secondaryLabel
		v.numberOfLines = 1
		v.textAlignment = .right
		v.setContentHuggingPriority(.required, for: .horizontal)
		return v
	}()
	
	private lazy var topRowStackView: UIStackView = {
		let v = UIStackView(arrangedSubviews: [versionLabel, dateLabel])
		v.axis = .horizontal
		v.spacing = 8
		return v
	}()
	
	private lazy var contentStackView: UIStackView = {
		let v = UIStackView(arrangedSubviews: [topRowStackView, textView])
		v.axis = .vertical
		v.spacing = 8
		return v
	}()
	
	// MARK: Setup
	
	internal override init(frame: CGRect) {
		super.init(frame: frame)
		
		let insets = UIEdgeInsets(top: 0, left: Self.sideInset, bottom: 16, right: Self.sideInset)
		contentStackView.translatesAutoresizingMaskIntoConstraints = false
		self.contentView.addSubview(contentStackView)
		
		let bottom = contentStackView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -insets.bottom)
		bottom.priority = UILayoutPriority(999)
		
		NSLayoutConstraint.activate([
			contentStackView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: insets.top),
			contentStackView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: insets.left),
			contentStackView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -insets.right),
			bottom
		])
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	// MARK: Configuration
	
	internal func configure(
		version: String, 
		date: String?, 
		notes: String?, 
		isExpanded: Bool, 
		onExpand: @escaping () -> Void
	) {
		versionLabel.text = "Version \(version)"
		dateLabel.text = date
		textView.isHidden = notes == nil
		
		textView.configure(
			text: notes, 
			collapsedLines: 3, 
			isExpanded: isExpanded, 
			onExpand: onExpand
		)
	}
}
