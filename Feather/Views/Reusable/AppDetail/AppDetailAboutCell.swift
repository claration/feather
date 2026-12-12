//
//  SourceAppAboutCell.swift
//  Feather
//
//  Created by samsam on 12/4/26.
//


import UIKit

internal final class AppDetailAboutCell: ExpandableCollectionViewCell {
	
	// MARK: Setup
	
	internal override init(frame: CGRect) {
		super.init(frame: frame)
		
		let insets = UIEdgeInsets(top: 0, left: Self.sideInset, bottom: 24, right: Self.sideInset)
		textView.translatesAutoresizingMaskIntoConstraints = false
		contentView.addSubview(textView)
		
		let bottom = textView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -insets.bottom)
		bottom.priority = UILayoutPriority(999)
		
		NSLayoutConstraint.activate([
			textView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: insets.top),
			textView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: insets.left),
			textView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -insets.right),
			bottom
		])
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	// MARK: Configuration
	
	internal func configure(
		text: String?, 
		isExpanded: Bool, 
		onExpand: @escaping () -> Void
	) {
		textView.configure(
			text: text, 
			collapsedLines: 4, 
			isExpanded: isExpanded, 
			onExpand: onExpand
		)
	}
}
