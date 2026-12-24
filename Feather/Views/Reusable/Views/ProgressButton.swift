//
//  ProgressButton.swift
//  Feather
//
//  Created by samsam on 12/24/26.
//

import UIKit

internal final class ProgressButton: UIButton {
	internal enum ProgressButtonStyle {
		case filled
		case gray
		case white
		case x
	}

	private enum ProgressButtonContent {
		case title(String)
		case symbol(String, configuration: UIImage.SymbolConfiguration?)
	}

	private let style: ProgressButtonStyle
	private var content: ProgressButtonContent
	private let fillButton = UIButton()
	private let fillMask = UIView()

	internal var title: String? {
		if case .title(let text) = content {
			return text
		}
		return nil
	}

	internal var progress: CGFloat = 0 {
		didSet {
			let clamped = min(max(progress, 0), 1)
			if clamped != progress {
				progress = clamped
			}
			if (oldValue > 0) != (progress > 0) {
				updateAppearance()
			}
			self.setNeedsLayout()
		}
	}

	internal func setTitle(_ newTitle: String) {
		guard case .title = content else { return }
		content = .title(newTitle)
		updateAppearance()
	}

	internal func setProgress(_ value: CGFloat, animated: Bool) {
		let clamped = min(max(value, 0), 1)
		layoutIfNeeded()
		progress = clamped

		let updates = {
			self.layoutIfNeeded()
		}

		if animated {
			UIView.animate(
				withDuration: 0.2,
				delay: 0,
				options: [.beginFromCurrentState, .curveEaseInOut],
				animations: updates
			)
		} else {
			updates()
		}
	}

	internal init(
		title: String,
		style: ProgressButtonStyle = .filled
	) {
		self.style = style
		self.content = .title(title)
		super.init(frame: .zero)
		commonInit()
	}

	internal init(
		systemName: String,
		symbolConfiguration: UIImage.SymbolConfiguration? = nil,
		style: ProgressButtonStyle = .filled
	) {
		self.style = style
		self.content = .symbol(systemName, configuration: symbolConfiguration)
		super.init(frame: .zero)
		commonInit()
	}

	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	private func commonInit() {
		fillMask.backgroundColor = .black
		fillButton.mask = fillMask
		fillButton.isAccessibilityElement = false
		fillButton.isUserInteractionEnabled = false
		updateAppearance()
		addSubview(fillButton)
	}

	internal override func layoutSubviews() {
		super.layoutSubviews()
		fillButton.frame = bounds
		fillMask.frame = CGRect(x: 0, y: 0, width: bounds.width * progress, height: bounds.height)
	}

	internal override func tintColorDidChange() {
		super.tintColorDidChange()
		if progress > 0 { updateAppearance() }
	}

	private func updateAppearance() {
		var config = makeConfiguration()
		fillButton.configuration = config
		fillButton.isHidden = progress == 0
		if progress > 0 {
			let color: UIColor
			switch style {
			case .filled:
				color = tintColor
			case .gray, .x:
				color = .systemGray
			case .white:
				color = .white
			}
			config.baseBackgroundColor = color.darker(0.65)
		}
		self.configuration = config
	}

	private func makeConfiguration() -> UIButton.Configuration {
		var config: UIButton.Configuration

		switch style {
		case .filled:
			if #available(iOS 26.0, *) {
				config = .prominentGlass()
			} else {
				config = .filled()
				config.cornerStyle = .large
			}
			config.buttonSize = .large
		case .gray:
			if #available(iOS 26.0, *) {
				config = .glass()
			} else {
				config = .gray()
				config.cornerStyle = .large
			}
			config.buttonSize = .large
		case .white:
			if #available(iOS 26.0, *) {
				config = .prominentGlass()
			} else {
				config = .filled()
				config.cornerStyle = .large
			}
			config.baseBackgroundColor = .white
			config.baseForegroundColor = .black
			config.buttonSize = .large
		case .x:
			if #available(iOS 26.0, *) {
				config = .glass()
			} else {
				config = .gray()
			}
			config.cornerStyle = .capsule
			config.buttonSize = .medium
			config.baseForegroundColor = .white
			config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8)
		}

		if style == .x {
			config.title = nil
			let symbolConfig = UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)
			config.image = UIImage(systemName: "xmark", withConfiguration: symbolConfig)
			return config
		}

		switch content {
		case .title(let title):
			config.title = title
			config.image = nil
			config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
				var outgoing = incoming
				outgoing.font = UIFont.boldSystemFont(ofSize: UIFont.labelFontSize)
				return outgoing
			}
		case .symbol(let name, let symbolConfig):
			config.title = nil
			config.image = UIImage(systemName: name, withConfiguration: symbolConfig)
		}

		return config
	}
}
