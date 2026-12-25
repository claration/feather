//
//  IconImageView.swift
//  Feather
//
//  Created by samsam on 12/3/26.
//

import UIKit

internal final class BorderedImageView: UIImageView {
	
	// MARK: Setup
	
	internal init() {
		super.init(frame: .zero)
		
		self.contentMode = .scaleAspectFill
		self.clipsToBounds = true
		self.layer.cornerCurve = .continuous
		self.layer.borderWidth = 1
		self.backgroundColor = .secondarySystemFill
		self.image = UIImage(named: "App_Unknown")
		self.layer.borderColor = UIColor.label.withAlphaComponent(0.15).cgColor
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	internal override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
		super.traitCollectionDidChange(previousTraitCollection)
		
		if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
			self.layer.borderColor = UIColor.label.withAlphaComponent(0.15)
				.resolvedColor(with: traitCollection).cgColor
		}
	}

}
