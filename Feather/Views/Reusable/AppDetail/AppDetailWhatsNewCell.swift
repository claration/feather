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
		return v
	}()
	
	// MARK: Setup
	
	#warning("TODO: stack private lets")
	
	internal override init(frame: CGRect) {
		super.init(frame: frame)
		
		dateLabel.textAlignment = .right
		dateLabel.setContentHuggingPriority(.required, for: .horizontal)
		
		let topRow = UIStackView(arrangedSubviews: [versionLabel, dateLabel])
		topRow.spacing = 8
		
		let stack = UIStackView(arrangedSubviews: [topRow, textView])
		stack.axis = .vertical
		stack.spacing = 8
		
		let insets = UIEdgeInsets(top: 0, left: Self.sideInset, bottom: 16, right: Self.sideInset)
		stack.translatesAutoresizingMaskIntoConstraints = false
		self.contentView.addSubview(stack)
		
		let bottom = stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -insets.bottom)
		bottom.priority = UILayoutPriority(999)
		
		NSLayoutConstraint.activate([
			stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: insets.top),
			stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: insets.left),
			stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -insets.right),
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

