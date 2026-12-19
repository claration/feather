//
//  SettingsAboutViewController.swift
//  Feather
//
//  Created by samsam on 12/18/26.
//

import UIKit

internal final class SettingsAboutViewController: UIViewController {
	
	private static let iconSize: CGFloat = 72
	
	// MARK: Views
	
	private let iconImageView: BorderedImageView = {
		let v = BorderedImageView()
		if #available(iOS 26, *) {
			v.layer.cornerRadius = SettingsAboutViewController.iconSize * 0.2677
		} else {
			v.layer.cornerRadius = SettingsAboutViewController.iconSize * 0.2337
		}
		return v
	}()
	
	private let titleLabel: UILabel = {
		let v = UILabel()
		v.font = .systemFont(ofSize: 40, weight: .bold)
		v.textAlignment = .center
		v.textColor = .tintColor
		return v
	}()
	
	private lazy var stackView: UIStackView = {
		let v = UIStackView(arrangedSubviews: [iconImageView, titleLabel])
		v.translatesAutoresizingMaskIntoConstraints = false
		v.axis = .vertical
		v.alignment = .center
		v.spacing = 12
		return v
	}()
	
	// MARK: Setup
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		self.title = "About"
		
		self.view.backgroundColor = .systemBackground
		self.navigationItem.largeTitleDisplayMode = .never
		
		#warning("TODO: this needs to be looked at, asap")
		
		iconImageView.image = UIImage(named: "App_Unknown")
		titleLabel.text = "Feather"
		
		stackView.translatesAutoresizingMaskIntoConstraints = false
		self.view.addSubview(stackView)
		
		NSLayoutConstraint.activate([
			iconImageView.widthAnchor.constraint(equalToConstant: Self.iconSize),
			iconImageView.heightAnchor.constraint(equalToConstant: Self.iconSize),
			
			stackView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
			stackView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
			stackView.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
			stackView.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: 24)
		])
	}
}
