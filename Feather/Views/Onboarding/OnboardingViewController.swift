//
//  OnboardingViewController.swift
//  Feather
//
//  Created by samsam on 12/24/26.
//

import UIKit
import QuartzCore

internal final class OnboardingViewController: UIViewController {
	private var page: Int = 0 {
		didSet {
			updateState(for: page)
			updateLabels(for: page)
		}
	}

	private let package: CAPackage
	private let stateController: CAStateController
	private var subtitleTopToTitle2: NSLayoutConstraint?
	private var subtitleTopToTitle: NSLayoutConstraint?

	private var maxPage: Int {
		package.rootLayer.states.count
	}

	// MARK: Views

	private let packageContainerView = UIView()

	private let topBlurView: VariableBlurView = {
		let v = VariableBlurView()
		v.blurRadius = 30
		v.gradientMask = UIImage.verticalGradientMask(height: 200)
		v.layer.transform = CATransform3DMakeRotation(.pi, 0, 0, 1)
		return v
	}()

	private let titleLabel: UILabel = {
		let v = UILabel()
		v.font = .systemFont(ofSize: 45, weight: .heavy)
		v.adjustsFontForContentSizeCategory = true
		v.numberOfLines = 2
		v.alpha = 0
		v.isHidden = true
		return v
	}()

	private let title2Label: UILabel = {
		let v = UILabel()
		v.font = .systemFont(ofSize: 45, weight: .heavy)
		v.adjustsFontForContentSizeCategory = true
		v.text = Bundle.main.name
		v.numberOfLines = 1
		v.textColor = .tintColor
		v.alpha = 0
		v.isHidden = true
		return v
	}()

	private let subtitleLabel: UILabel = {
		let v = UILabel()
		v.font = .preferredFont(forTextStyle: .headline)
		v.adjustsFontForContentSizeCategory = true
		v.textColor = .secondaryLabel
		v.numberOfLines = 0
		v.alpha = 0
		v.isHidden = true
		return v
	}()

	private lazy var continueButton: ProgressButton = {
		let b = ProgressButton(title: "Continue", style: .filled)
		b.alpha = 0
		b.isHidden = true
		b.addTarget(self, action: #selector(nextPage), for: .touchUpInside)
		return b
	}()

	private let blurView: VariableBlurView = {
		let v = VariableBlurView()
		v.blurRadius = 30
		v.gradientMask = UIImage.verticalGradientMask(height: 150)
		return v
	}()

	// MARK: Setup

	internal init() {
		let url = Bundle.main.url(forResource: "FeatherOnboarding", withExtension: "ca")!
		self.package = CAPackage.package(
			withContentsOf: url,
			type: kCAPackageTypeCAMLBundle,
			options: [:],
			error: nil
		) as! CAPackage

		let rootLayer = package.rootLayer
		rootLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
		rootLayer.setValue(true, forKey: "geometryFlipped")

		let controller = CAStateController(layer: rootLayer)
		controller.setInitialStatesOfLayer(rootLayer, transitionSpeed: 0.0)
		self.stateController = controller

		super.init(nibName: nil, bundle: nil)
	}

	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	internal override func viewDidLoad() {
		super.viewDidLoad()
		self.view.backgroundColor = .systemBackground

		[
			packageContainerView, 
			topBlurView, 
			titleLabel, 
			title2Label, 
			subtitleLabel, 
			blurView, 
			continueButton
		].forEach {
			$0.translatesAutoresizingMaskIntoConstraints = false
			self.view.addSubview($0)
		}

		let topToTitle2 = subtitleLabel.topAnchor.constraint(equalTo: title2Label.bottomAnchor, constant: 4)
		let topToTitle = subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4)
		subtitleTopToTitle2 = topToTitle2
		subtitleTopToTitle = topToTitle
		topToTitle.isActive = true

		NSLayoutConstraint.activate([
			packageContainerView.topAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.topAnchor, constant: 16),
			packageContainerView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor, constant: 16),
			packageContainerView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor, constant: -16),
			packageContainerView.bottomAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.bottomAnchor, constant: -80),

			topBlurView.topAnchor.constraint(equalTo: self.view.topAnchor),
			topBlurView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
			topBlurView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
			topBlurView.heightAnchor.constraint(equalToConstant: 200),

			titleLabel.topAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.topAnchor, constant: 16),
			titleLabel.leadingAnchor.constraint(equalTo: self.view.leadingAnchor, constant: 20),
			titleLabel.trailingAnchor.constraint(equalTo: self.view.trailingAnchor, constant: -20),

			title2Label.topAnchor.constraint(equalTo: titleLabel.bottomAnchor),
			title2Label.leadingAnchor.constraint(equalTo: self.view.leadingAnchor, constant: 20),
			title2Label.trailingAnchor.constraint(equalTo: self.view.trailingAnchor, constant: -20),

			subtitleLabel.leadingAnchor.constraint(equalTo: self.view.leadingAnchor, constant: 20),
			subtitleLabel.trailingAnchor.constraint(equalTo: self.view.trailingAnchor, constant: -20),

			blurView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
			blurView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
			blurView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
			blurView.heightAnchor.constraint(equalToConstant: 150),

			continueButton.leadingAnchor.constraint(equalTo: self.view.leadingAnchor, constant: 20),
			continueButton.trailingAnchor.constraint(equalTo: self.view.trailingAnchor, constant: -20),
			continueButton.bottomAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.bottomAnchor, constant: -16)
		])

		packageContainerView.layer.addSublayer(package.rootLayer)
		updateState(for: page)
		updateLabels(for: page)

		DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
			guard let self else { return }
			self.nextPage()

			DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
				guard let self else { return }
				self.nextPage()
				self.revealContinueButton()
			}
		}
	}

	internal override func viewDidLayoutSubviews() {
		super.viewDidLayoutSubviews()
		layoutRootLayer()
	}

	// MARK: Configure

	private func revealContinueButton() {
		setViewVisible(continueButton, visible: true, duration: 0.25)
	}

	private func copyForPage(_ page: Int) -> (title: String, subtitle: String)? {
		switch page {
		case 2: ("Welcome to", "")
		case 3: ("Sources Support.", "Download apps from your favorite community sources!")
		case 4: ("Install Apps.", "Install apps completely from your device.")
		case 5: ("Customizable.", "Customize your apps before trying to install them.")
		default: page > 5 ? ("", "") : nil
		}
	}

	private func updateLabels(for page: Int) {
		let showTitle2 = page == 2
		subtitleTopToTitle?.isActive = !showTitle2
		subtitleTopToTitle2?.isActive = showTitle2
		setViewVisible(title2Label, visible: showTitle2, duration: 0.25)

		guard let copy = copyForPage(page) else {
			setViewVisible(titleLabel, visible: false, duration: 0.2)
			setViewVisible(subtitleLabel, visible: false, duration: 0.2)
			return
		}

		setText(copy.title, on: titleLabel)
		setText(copy.subtitle, on: subtitleLabel)
		setViewVisible(titleLabel, visible: true, duration: 0.25)
		setViewVisible(subtitleLabel, visible: true, duration: 0.25)
	}

	private func setText(_ text: String, on label: UILabel) {
		if !label.isHidden && label.alpha > 0 {
			UIView.transition(
				with: label,
				duration: 0.25,
				options: [.transitionCrossDissolve, .allowUserInteraction]
			) {
				label.text = text
			}
		} else {
			label.text = text
		}
	}

	private func setViewVisible(_ view: UIView, visible: Bool, duration: TimeInterval) {
		if visible {
			view.isHidden = false
		}
		
		UIView.animate(
			withDuration: duration,
			delay: 0,
			options: [.allowUserInteraction, .transitionCrossDissolve]
		) {
			view.alpha = visible ? 1 : 0
		} completion: { _ in
			if !visible && view.alpha == 0 {
				view.isHidden = true
			}
		}
	}

	private func layoutRootLayer() {
		let rootLayer = package.rootLayer
		let bounds = packageContainerView.bounds
		guard bounds.width > 0, bounds.height > 0 else { return }

		let sourceSize = rootLayer.bounds.size
		guard sourceSize.width > 0, sourceSize.height > 0 else { return }

		let scale = min(bounds.width / sourceSize.width, bounds.height / sourceSize.height)
		rootLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
		rootLayer.transform = CATransform3DMakeScale(scale, scale, 1)
	}

	private func updateState(for page: Int) {
		let rootLayer = package.rootLayer
		let stateIndex = page - 1

		if 
			page > 0, 
			package.rootLayer.states.indices.contains(stateIndex) 
		{
			stateController.setState(
				package.rootLayer.states[stateIndex] as AnyObject,
				ofLayer: rootLayer,
				transitionSpeed: 1.0
			)
		} else {
			stateController.setInitialStatesOfLayer(
				rootLayer,
				transitionSpeed: 1.0
			)
		}
	}
}

extension OnboardingViewController {

	// MARK: Actions

	@objc private func previousPage() {
		guard page > 0 else { return }
		page -= 1
	}

	@objc private func nextPage() {
		if page < maxPage {
			page += 1
		} else {
			Preferences.showOnboarding = false
			closeSheet()
		}
	}

	@objc private func closeSheet() {
		self.dismiss(animated: true)
	}
}
