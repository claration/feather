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
	internal var ipa: csign.AppInfo = .init()
	
	private var isExpanded = false
	
	private enum ButtonStyle { case filled, gray }
	private var secondaryButtons: [UIButton] = []
	
	private let stackView: UIStackView = {
		let v = UIStackView()
		v.axis = .vertical
		v.spacing = 10
		return v
	}()
	
	private lazy var tableView: UITableView = {
		let v = UITableView(frame: .zero, style: .insetGrouped)
		v.dataSource = self
		v.delegate = self
		v.register(TableCell.self, forCellReuseIdentifier: TableCell.reuseIdentifier)
		v.register(IconCell.self, forCellReuseIdentifier: IconCell.reuseIdentifier)
		v.alpha = 0
		v.isHidden = true
		return v
	}()
	
	private let headerIconView: UIImageView = {
		let v = UIImageView(image: UIImage(named: "Glyph"))
		v.contentMode = .scaleAspectFit
		v.tintColor = .label
		v.translatesAutoresizingMaskIntoConstraints = false
		NSLayoutConstraint.activate([
			v.widthAnchor.constraint(equalToConstant: 42),
			v.heightAnchor.constraint(equalToConstant: 42),
		])
		return v
	}()
	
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
		
		self.navigationItem.titleView = headerIconView
		self.navigationItem.largeTitleDisplayMode = .never
		self.navigationItem.rightBarButtonItem = UIBarButtonItem.init(
			barButtonSystemItem: .close, 
			target: self, 
			action: #selector(closeSheet)
		)
		
		[tableView, stackView].forEach {
			$0.translatesAutoresizingMaskIntoConstraints = false
			self.view.addSubview($0)
		}
		
		stackView.addArrangedSubview(
			makeButton("Sign \(String(ipa.name))", style: .filled, action: #selector(primaryTapped))
		)

		secondaryButtons.forEach { stackView.addArrangedSubview($0) }
		
		compactButtonsTop = stackView.topAnchor.constraint(equalTo: view.topAnchor, constant: 16)
		expandedButtonsBottom = stackView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16)
		compactTableBottom = tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
		expandedTableBottom = tableView.bottomAnchor.constraint(equalTo: stackView.topAnchor, constant: -12)
		
		let guide = view.safeAreaLayoutGuide
		NSLayoutConstraint.activate([
			stackView.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
			stackView.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
			compactButtonsTop,
			
			tableView.topAnchor.constraint(equalTo: view.topAnchor),
			tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			compactTableBottom,
		])
	}
	
	internal override func viewWillAppear(_ animated: Bool) {
		super.viewWillAppear(animated)
		self.navigationController?.setNavigationBarHidden(!isExpanded, animated: false)
	}
	
	private func makeButton(_ title: String, style: ButtonStyle, action: Selector) -> UIButton {
		var config: UIButton.Configuration = style == .filled ? .filled() : .gray()
		if #available(iOS 26.0, *) {
			config = .prominentGlass()
			config.title = title
			config.buttonSize = .large
		} else {
			config.title = title
			config.buttonSize = .large
			config.cornerStyle = .large
		}
		config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
			var outgoing = incoming
			outgoing.font = UIFont.boldSystemFont(ofSize: UIFont.labelFontSize)
			return outgoing
		}
		
		let button = UIButton(configuration: config)
		button.addTarget(self, action: action, for: .touchUpInside)
		return button
	}
	
	private func expandSheet() {
		guard !isExpanded else { return }
		isExpanded = true
		
		tableView.isHidden = false
		
		compactButtonsTop.isActive = false
		compactTableBottom.isActive = false
		expandedButtonsBottom.isActive = true
		expandedTableBottom.isActive = true
		
		self.navigationController?.setNavigationBarHidden(false, animated: true)
		
		if let sheet = self.navigationController?.sheetPresentationController {
			sheet.animateChanges {
				sheet.detents = [.large()]
				sheet.selectedDetentIdentifier = .large
				sheet.prefersScrollingExpandsWhenScrolledToEdge = true
				sheet.prefersGrabberVisible = false
				sheet.preferredCornerRadius = nil
			}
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
		expandSheet() 
	}
	
	@objc private func primaryTapped() {
		if isExpanded {
			performPrimaryAction()
		} else {
			expandSheet()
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
		let cell: UITableViewCell

		switch (indexPath.section, indexPath.row) {
		case (0, 0):
			cell = tableView.dequeueReusableCell(
				withIdentifier: IconCell.reuseIdentifier,
				for: indexPath
			)
		default:
			cell = tableView.dequeueReusableCell(
				withIdentifier: TableCell.reuseIdentifier,
				for: indexPath
			)
		}

		cell.selectionStyle = .default
		cell.accessoryType = .disclosureIndicator

		switch (indexPath.section, indexPath.row) {
		case (0, 0):
			if let iconCell = cell as? IconCell {
				iconCell.configure(
					image: nil,
					title: nil
				)
			}
		default:
			var content = cell.defaultContentConfiguration()
			content.prefersSideBySideTextAndSecondaryText = true

			switch (indexPath.section, indexPath.row) {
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
		}

		return cell
	}
	
	internal func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
		switch section {
		case 1: "Signing"
		case 2: "Advanced"
		default: nil
		}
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
