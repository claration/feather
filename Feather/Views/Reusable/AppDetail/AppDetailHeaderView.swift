//
//  AppDetailHeaderView.swift
//  Feather
//
//  Created by samsam on 11/27/26.
//

import UIKit
import Nuke

internal final class AppDetailHeaderView: UICollectionReusableView {
	private var action: (() -> Void)?
	
	// MARK: Views
	
	private let titleLabel: UILabel = {
		let v = UILabel()
		v.font = UIFontMetrics(forTextStyle: .title3).scaledFont(for: .systemFont(ofSize: 20, weight: .bold))
		v.adjustsFontForContentSizeCategory = true
		v.numberOfLines = 0
		return v
	}()
	
	private let button: UIButton = {
		let v = UIButton(type: .system)
		v.titleLabel?.font = .preferredFont(forTextStyle: .body)
		v.titleLabel?.adjustsFontForContentSizeCategory = true
		v.setContentHuggingPriority(.required, for: .horizontal)
		return v
	}()
	
	private lazy var stack: UIStackView = {
		let v = UIStackView(arrangedSubviews: [titleLabel, button])
		v.alignment = .center
		v.translatesAutoresizingMaskIntoConstraints = false
		return v
	}()
	
	// MARK: Setup
	
	internal override init(frame: CGRect) {
		super.init(frame: frame)
		
		button.addAction(UIAction { [weak self] _ in self?.action?() }, for: .touchUpInside)
		
		self.addSubview(stack)
		
		let bottom = stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8)
		bottom.priority = UILayoutPriority(999)
		
		NSLayoutConstraint.activate([
			stack.topAnchor.constraint(equalTo: topAnchor, constant: 16),
			stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
			stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
			bottom
		])
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	// MARK: Configuration
	
	internal func configure(title: String, buttonTitle: String? = nil, action: (() -> Void)? = nil) {
		titleLabel.text = title
		button.setTitle(buttonTitle, for: .normal)
		button.isHidden = buttonTitle == nil
		self.action = action
	}
}
