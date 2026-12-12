//
//  NewsViewController.swift
//  Feather
//
//  Created by samsam on 11/29/26.
//

import UIKit
import Nuke
import struct SwiftUI.Color
import AltSourceKit

internal final class NewsViewController: UIViewController {
	private let news: ASRepository.News
	private let transition: NewsTransition
	private var imageTask: ImageTask?
	
	// MARK: Views
	
	private let imageView: UIImageView = {
		let v = UIImageView()
		v.contentMode = .scaleAspectFill
		v.clipsToBounds = true
		return v
	}()
	
	private let blurView: VariableBlurView = {
		let v = VariableBlurView()
		v.blurRadius = 30
		v.gradientMask = UIImage.verticalGradientMask(height: 200)
		return v
	}()
	
	private let scrimView: UIImageView = {
		let v = UIImageView(image: UIImage.verticalGradientMask(height: 200))
		v.alpha = 0.6
		return v
	}()
	
	private let dimView: UIView = {
		let v = UIView()
		v.backgroundColor = .black
		v.alpha = 0
		return v
	}()
	
	private let scrollView: UIScrollView = {
		let v = UIScrollView()
		v.contentInsetAdjustmentBehavior = .never
		v.showsVerticalScrollIndicator = false
		return v
	}()
	
	private let spacerView = UIView()
	
	private let dateLabel: UILabel = {
		let v = UILabel()
		v.font = .preferredFont(forTextStyle: .footnote)
		v.adjustsFontForContentSizeCategory = true
		v.textColor = UIColor.white.withAlphaComponent(0.7)
		return v
	}()

	private let titleLabel: UILabel = {
		let v = UILabel()
		v.font = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: .systemFont(ofSize: 34, weight: .bold))
		v.adjustsFontForContentSizeCategory = true
		v.textColor = .white
		v.numberOfLines = 0
		return v
	}()

	private let captionLabel: UILabel = {
		let v = UILabel()
		v.font = .preferredFont(forTextStyle: .body)
		v.adjustsFontForContentSizeCategory = true
		v.textColor = UIColor.white.withAlphaComponent(0.9)
		v.numberOfLines = 0
		return v
	}()
	
	private lazy var closeButton: UIButton = {
		var configuration: UIButton.Configuration
		if #available(iOS 26.0, *) {
			configuration = .glass()
			configuration.image = UIImage(
				systemName: "xmark",
				withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)
			)
			configuration.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 9, bottom: 9, trailing: 9)
		} else {
			configuration = .filled()
			configuration.image = UIImage(
				systemName: "xmark",
				withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)
			)
			configuration.cornerStyle = .capsule
			configuration.baseForegroundColor = .white
			configuration.baseBackgroundColor = UIColor.black.withAlphaComponent(0.4)
			configuration.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 9, bottom: 9, trailing: 9)
		}
		
		return UIButton(
			configuration: configuration,
			primaryAction: UIAction { [weak self] _ in
				self?.dismiss(animated: true)
			}
		)
	}()

	private var linkButton: UIButton? {
		guard let url = news.url else { return nil }
		var configuration: UIButton.Configuration
		if #available(iOS 26.0, *) {
			configuration = .prominentGlass()
			configuration.title = "Open Link"
			configuration.buttonSize = .large
		} else {
			configuration = .filled()
			configuration.title = "Open Link"
			configuration.buttonSize = .large
			configuration.cornerStyle = .capsule
			configuration.baseBackgroundColor = .white
			configuration.baseForegroundColor = .black
		}
		
		return UIButton(
			configuration: configuration,
			primaryAction: UIAction { _ in
				UIApplication.shared.open(url)
			}
		)
	}
	
	private lazy var contentStackView: UIStackView = {
		dateLabel.text = news.date?.date.mediumFormatted
		dateLabel.isHidden = dateLabel.text == nil
		titleLabel.text = news.title
		captionLabel.text = news.caption
		
		var arrangedSubviews: [UIView] = [dateLabel, titleLabel, captionLabel]
		
		if let linkButton = linkButton {
			arrangedSubviews.append(linkButton)
		}
		
		let stack = UIStackView(arrangedSubviews: arrangedSubviews)
		stack.axis = .vertical
		stack.spacing = 8
		
		if news.url != nil {
			stack.setCustomSpacing(24, after: captionLabel)
		}
		
		return stack
	}()
	
	// MARK: Setup
	
	internal init(news: ASRepository.News, sourceView: UIView?) {
		self.news = news
		self.transition = NewsTransition(sourceView: sourceView)
		super.init(nibName: nil, bundle: nil)
		
		modalPresentationStyle = .custom
		transitioningDelegate = transition
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		
		self.view.layer.cornerRadius = NewsTransition.cardCornerRadius
		self.view.layer.cornerCurve = .continuous
		self.view.layer.borderWidth = 1
		self.view.clipsToBounds = true
		
		imageView.backgroundColor = news.tintColor.map { UIColor($0) } ?? .systemGray
		scrollView.delegate = self
		
		if let imageURL = news.imageURL {
			imageTask = ImagePipeline.shared.loadImage(with: imageURL) { [weak self] result in
				if case .success(let response) = result {
					self?.imageView.image = response.image
				}
			}
		}
		
		[
			imageView,
			blurView,
			scrimView,
			dimView,
			scrollView,
			closeButton
		].forEach {
			$0.translatesAutoresizingMaskIntoConstraints = false
			view.addSubview($0)
		}
		
		[
			spacerView,
			contentStackView
		].forEach {
			$0.translatesAutoresizingMaskIntoConstraints = false
			scrollView.addSubview($0)
		}
		
		setupConstraints()
	}
	
	internal override func viewDidLayoutSubviews() {
		super.viewDidLayoutSubviews()
		view.layer.borderColor = UIColor.label.withAlphaComponent(0.15).resolvedColor(with: traitCollection).cgColor
	}

	private func setupConstraints() {
		let content = scrollView.contentLayoutGuide
		let frame = scrollView.frameLayoutGuide
		
		let collapsedSpacer = spacerView.heightAnchor.constraint(equalToConstant: 0)
		collapsedSpacer.priority = .defaultLow
		
		[imageView, dimView, scrollView].forEach {
			NSLayoutConstraint.activate([
				$0.topAnchor.constraint(equalTo: view.topAnchor),
				$0.bottomAnchor.constraint(equalTo: view.bottomAnchor),
				$0.leadingAnchor.constraint(equalTo: view.leadingAnchor),
				$0.trailingAnchor.constraint(equalTo: view.trailingAnchor)
			])
		}
		
		NSLayoutConstraint.activate([
			spacerView.topAnchor.constraint(equalTo: content.topAnchor),
			spacerView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
			spacerView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
			spacerView.heightAnchor.constraint(greaterThanOrEqualTo: frame.heightAnchor, multiplier: 0.5),
			collapsedSpacer,
			
			contentStackView.topAnchor.constraint(equalTo: spacerView.bottomAnchor),
			contentStackView.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -28),
			contentStackView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
			contentStackView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
			contentStackView.widthAnchor.constraint(equalTo: frame.widthAnchor, constant: -40),
			content.heightAnchor.constraint(greaterThanOrEqualTo: frame.heightAnchor),
			
			closeButton.topAnchor.constraint(equalTo: view.topAnchor, constant: 16),
			closeButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16)
		])
		
		[blurView, scrimView].forEach {
			NSLayoutConstraint.activate([
				$0.bottomAnchor.constraint(equalTo: view.bottomAnchor),
				$0.leadingAnchor.constraint(equalTo: view.leadingAnchor),
				$0.trailingAnchor.constraint(equalTo: view.trailingAnchor),
				$0.heightAnchor.constraint(equalTo: view.heightAnchor, multiplier: 0.75)
			])
		}
	}
}

// MARK: - UIScrollViewDelegate

extension NewsViewController: UIScrollViewDelegate {
	internal func scrollViewDidScroll(_ scrollView: UIScrollView) {
		dimView.alpha = min(max(scrollView.contentOffset.y / 300, 0), 1) * 0.5
	}
}
