//
//  AppSeparatorView.swift
//  Feather
//
//  Created by samsam on 12/3/26.
//

import UIKit

internal final class AppDetailSeparatorView: UICollectionReusableView {
	
	// MARK: Views
	
	private let seperatorView: UIView = {
		let v = UIView()
		v.backgroundColor = .separator
		v.translatesAutoresizingMaskIntoConstraints = false
		return v
	}()
	
	// MARK: Setup
	
	internal override init(frame: CGRect) {
		super.init(frame: frame)

		self.addSubview(seperatorView)
		
		NSLayoutConstraint.activate([
			seperatorView.topAnchor.constraint(equalTo: topAnchor),
			seperatorView.bottomAnchor.constraint(equalTo: bottomAnchor),
			seperatorView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
			seperatorView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20)
		])
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
}
