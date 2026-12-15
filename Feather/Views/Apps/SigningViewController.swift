//
//  ActionSheetViewController.swift
//  Feather
//
//  Created by samsam on 11/23/26.
//

import UIKit
import CsignKit

internal final class SigningViewController: UIViewController {
	internal let app: AppInfoPresentable
	internal var ipa: csign.AppInfo
	
	private var isExpanded = false
	
	private enum ButtonStyle { case filled, gray }
	
	private let buttonStack = UIStackView()
	private var secondaryButtons: [UIButton] = []
	private let tableView = UITableView(frame: .zero, style: .insetGrouped)
	
	private var compactButtonsTop: NSLayoutConstraint!
	private var expandedButtonsBottom: NSLayoutConstraint!
	private var compactTableBottom: NSLayoutConstraint!
	private var expandedTableBottom: NSLayoutConstraint!
	
	// MARK: Setup
	
	internal init(app: AppInfoPresentable) {
		self.app = app
		
		if let fileURL = Storage.shared.getAppDirectory(for: app) {
			var ipa = csign.Package.open(std.string(fileURL.relativePath))
			if !ipa.ok() { self.ipa = csign.AppInfo.init() }
			let ipaInfo = csign.readAppInfo(&ipa.value)
			if !ipaInfo.ok() { self.ipa = csign.AppInfo.init() }
			self.ipa = ipaInfo.value
		} else {
			self.ipa = csign.AppInfo.init()
		}
		
		super.init(nibName: nil, bundle: nil)
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		self.view.backgroundColor = .systemGroupedBackground
		
		let l = UIImageView(image: UIImage(named: "Glyph"))
		l.contentMode = .scaleAspectFit
		self.navigationItem.titleView = l
		self.navigationItem.largeTitleDisplayMode = .never
		self.navigationItem.rightBarButtonItem = UIBarButtonItem.init(
			barButtonSystemItem: .close, 
			target: self, 
			action: #selector(closeSheet)
		)
		
		setupTable()
		setupButtons()
		setupConstraints()
	}
	
	internal override func viewWillAppear(_ animated: Bool) {
		super.viewWillAppear(animated)
		navigationController?.setNavigationBarHidden(!isExpanded, animated: false)
	}
	
	private func setupTable() {
		tableView.dataSource = self
		tableView.delegate = self
		tableView.register(TableCell.self, forCellReuseIdentifier: "cell")
		tableView.alpha = 0
		tableView.isHidden = true
		tableView.translatesAutoresizingMaskIntoConstraints = false
		self.view.addSubview(tableView)
	}
	
	private func setupButtons() {
		buttonStack.axis = .vertical
		buttonStack.spacing = 10
		buttonStack.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(buttonStack)
		
		buttonStack.addArrangedSubview(
			makeButton("Sign \(String(ipa.name))", style: .filled, action: #selector(primaryTapped))
		)

		secondaryButtons.forEach { buttonStack.addArrangedSubview($0) }
	}
	
	private func setupConstraints() {
		compactButtonsTop = buttonStack.topAnchor.constraint(equalTo: view.topAnchor, constant: 16)
		expandedButtonsBottom = buttonStack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16)
		compactTableBottom = tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
		expandedTableBottom = tableView.bottomAnchor.constraint(equalTo: buttonStack.topAnchor, constant: -12)
		
		let guide = view.safeAreaLayoutGuide
		NSLayoutConstraint.activate([
			buttonStack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
			buttonStack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
			compactButtonsTop,
			
			tableView.topAnchor.constraint(equalTo: view.topAnchor),
			tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			compactTableBottom,
		])
	}
	
	private func makeButton(_ title: String, style: ButtonStyle, action: Selector) -> UIButton {
		var config: UIButton.Configuration = style == .filled ? .filled() : .gray()
		config.title = title
		config.cornerStyle = .large
		config.buttonSize = .large
		config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
			var outgoing = incoming
			outgoing.font = UIFont.boldSystemFont(ofSize: UIFont.labelFontSize)
			return outgoing
		}
		
		let button = UIButton(configuration: config)
		button.addTarget(self, action: action, for: .touchUpInside)
		return button
	}
	
	private func expandToTable() {
		guard !isExpanded else { return }
		isExpanded = true
		
		tableView.isHidden = false
		
		compactButtonsTop.isActive = false
		compactTableBottom.isActive = false
		expandedButtonsBottom.isActive = true
		expandedTableBottom.isActive = true
		
		self.navigationController?.setNavigationBarHidden(false, animated: true)
		let sheet = self.navigationController?.sheetPresentationController
		
		sheet?.animateChanges {
			sheet?.detents = [.large()]
			sheet?.selectedDetentIdentifier = .large
			sheet?.prefersScrollingExpandsWhenScrolledToEdge = true
			sheet?.prefersGrabberVisible = false
			sheet?.preferredCornerRadius = nil
		}
		
		UIView.animate(
			withDuration: 0.45,
			delay: 0,
			usingSpringWithDamping: 0.9,
			initialSpringVelocity: 0,
			options: [.beginFromCurrentState]
		) {
			self.tableView.alpha = 1
			self.secondaryButtons.forEach {
				$0.isHidden = true
				$0.alpha = 0
			}
			self.view.layoutIfNeeded()
		}
	}
}

extension SigningViewController {
	
	// MARK: Actions
	
	@objc private func closeSheet() {
		self.dismiss(animated: true)
	}
	
	@objc private func expandTapped() { 
		expandToTable() 
	}
	
	@objc private func primaryTapped() {
		if isExpanded {
			performPrimaryAction()
		} else {
			expandToTable()
		}
	}
	
	private func performPrimaryAction() {
		print("signing")
	}
}

extension SigningViewController: UITableViewDataSource, UITableViewDelegate {
	
	// MARK: Overrides
	
	internal func numberOfSections(in tableView: UITableView) -> Int {
		3
	}
	
	internal func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		switch section {
		case 0: 4
		case 1: 1
		case 2: 2
		default: 0
		}
	}
	
	internal func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(
			withIdentifier: "cell",
			for: indexPath
		)
		
		cell.selectionStyle = .default
		cell.accessoryType = .disclosureIndicator
		
		var content = cell.defaultContentConfiguration()
		content.prefersSideBySideTextAndSecondaryText = true
		
		switch (indexPath.section, indexPath.row) {
		case (0, 0):
			content.text = "Icon"
		case (0, 1):
			content.text = "Name"
			content.secondaryText = String(ipa.name)
		case (0, 2):
			content.text = "Identifier"
			content.secondaryText = String(ipa.bundleId)
		case (0, 3):
			content.text = "Version"
			content.secondaryText = String(ipa.version)
		case (1, 0):
			content.text = "Signing"
		case (2, 0):
			content.text = "Frameworks & PlugIns"
		case (2, 1):
			content.text = "Properties"
		default:
			break
		}
		
		cell.contentConfiguration = content
		return cell
	}
	
	internal func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: true)
		
		switch (indexPath.section, indexPath.row) {
		case (0, 0):
			break
		default:
			break
		}
	}
}
