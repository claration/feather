//
//  SectionHeaderView.swift
//  Feather
//
//  Created by samsam on 11/25/26.
//


import UIKit

internal final class SectionHeaderView: UICollectionReusableView {
	internal static let reuseIdentifier = String(describing: SectionHeaderView.self)
	
	// MARK: Views
	
	private let label = UILabel()
	
	// MARK: Setup
	
	internal override init(frame: CGRect) {
		super.init(frame: frame)
		label.font = .preferredFont(forTextStyle: .headline)
		label.textColor = .label
		addSubview(label)
		label.translatesAutoresizingMaskIntoConstraints = false
		NSLayoutConstraint.activate([
			label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
			label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
			label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
			label.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 12)
		])
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) { 
		fatalError("init(coder:) has not been implemented") 
	}
	
	// MARK: Configuration
	
	internal func configure(title: String) {
		label.text = title
	}
}
