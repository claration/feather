//
//  SourceAppStatsCell.swift
//  Feather
//
//  Created by samsam on 12/4/26.
//

import UIKit

internal final class AppDetailStatsCell: UICollectionViewCell {
	
	// MARK: Views
	
	private let stack: UIStackView = {
		let v = UIStackView()
		v.distribution = .fillEqually
		v.alignment = .top
		v.translatesAutoresizingMaskIntoConstraints = false
		return v
	}()
	
	// MARK: Setup
	
	internal override init(frame: CGRect) {
		super.init(frame: frame)
		
		let insets = UIEdgeInsets(top: 12, left: 20, bottom: 12, right: 20)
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
	
	internal func configure(rows: [(title: String, value: String)]) {
		stack.arrangedSubviews.forEach { 
			$0.removeFromSuperview() 
		}
		
		rows.forEach {
			stack.addArrangedSubview(Self.column(
				title: $0.title, 
				value: $0.value
			)) 
		}
	}
	
	private static func column(title: String, value: String) -> UIView {
		let titleLabel: UILabel = {
			let v = UILabel()
			v.font = .preferredFont(forTextStyle: .caption2)
			v.adjustsFontForContentSizeCategory = true
			v.textColor = .secondaryLabel
			v.numberOfLines = 1
			v.textAlignment = .center
			v.text = title.uppercased()
			return v
		}()
		
		let valueLabel: UILabel = {
			let v = UILabel()
			v.font = .preferredFont(forTextStyle: .headline)
			v.adjustsFontForContentSizeCategory = true
			v.numberOfLines = 1
			v.textAlignment = .center
			v.adjustsFontSizeToFitWidth = true
			v.minimumScaleFactor = 0.7
			v.text = value
			return v
		}()
		
		let c = UIStackView(arrangedSubviews: [titleLabel, valueLabel])
		c.axis = .vertical
		c.spacing = 4
		return c
	}
}
