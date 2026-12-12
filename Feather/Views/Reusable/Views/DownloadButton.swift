//
//  AppStoreDownloadButton.swift
//  Feather
//
//  Created by samsam on 11/25/26.
//

import UIKit

internal final class DownloadButton: UIControl {
	
	private var uniqueID: String?
	private var downloadURL: URL?
	
	private var widthConstraint: NSLayoutConstraint?
	private var observationTask: Task<Void, Never>?
	private var observerToken: (uniqueID: String, token: UUID)?

	private var isShowingDownloading: Bool?
	
	private let progressTrackLayer = CAShapeLayer()
	private let progressFillLayer = CAShapeLayer()
	
	private static let arrowImage: UIImage? = UIImage(
		systemName: "arrow.down",
		withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)
	)
	private static let squareImage: UIImage? = UIImage(
		systemName: "square.fill",
		withConfiguration: UIImage.SymbolConfiguration(pointSize: 9, weight: .bold)
	)
	
	// MARK: Views
	
	private let buttonImageView: UIImageView = {
		let imageView = UIImageView()
		imageView.contentMode = .center
		imageView.tintColor = .tintColor
		imageView.isUserInteractionEnabled = false
		return imageView
	}()
	
	// MARK: Setup
	
	internal override init(frame: CGRect) {
		super.init(frame: frame)
		setupView()
	}
	
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	private func setupView() {
		layer.cornerRadius = 15
		layer.cornerCurve = .continuous
		backgroundColor = .quaternarySystemFill
		
		addSubview(buttonImageView)
		buttonImageView.translatesAutoresizingMaskIntoConstraints = false
		
		widthConstraint = widthAnchor.constraint(equalToConstant: 70)
		
		NSLayoutConstraint.activate([
			buttonImageView.centerXAnchor.constraint(equalTo: centerXAnchor),
			buttonImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
			buttonImageView.widthAnchor.constraint(equalTo: widthAnchor),
			buttonImageView.heightAnchor.constraint(equalTo: heightAnchor),
			
			widthConstraint!,
			heightAnchor.constraint(equalToConstant: 30)
		])
		
		setupProgressLayers()
		buttonImageView.image = Self.arrowImage
		addTarget(self, action: #selector(handleTap), for: .touchUpInside)
	}
	
	private func setupProgressLayers() {
		progressTrackLayer.strokeColor = UIColor.systemFill.cgColor
		progressTrackLayer.fillColor = UIColor.clear.cgColor
		progressTrackLayer.lineWidth = 3.0
		progressTrackLayer.isHidden = true
		layer.addSublayer(progressTrackLayer)
		
		progressFillLayer.strokeColor = UIColor.tintColor.cgColor
		progressFillLayer.fillColor = UIColor.clear.cgColor
		progressFillLayer.lineWidth = 3.0
		progressFillLayer.lineCap = .round
		progressFillLayer.strokeEnd = 0
		progressFillLayer.isHidden = true
		layer.addSublayer(progressFillLayer)
	}
	
	internal override func layoutSubviews() {
		super.layoutSubviews()
		updateProgressLayerPaths()
	}

	private func updateProgressLayerPaths() {
		let roundedPath = UIBezierPath(roundedRect: bounds, cornerRadius: 15).cgPath
		progressTrackLayer.path = roundedPath
		progressFillLayer.path = roundedPath
	}
	
	// MARK: Configuration

	internal func configure(uniqueID: String, downloadURL: URL?) {
		releaseObserver()
		
		self.uniqueID = uniqueID
		self.downloadURL = downloadURL
		
		observationTask = Task { [weak self] in
			let state = await DownloadTaskManager.shared.state(for: uniqueID)
			guard !Task.isCancelled else { return }
			
			await MainActor.run {
				guard let self, self.uniqueID == uniqueID else { return }
				self.updateUI(progress: state.progress, status: state.status, animated: false)
			}
			
			guard !Task.isCancelled else { return }
			
			let token = await DownloadTaskManager.shared.observe(uniqueID: uniqueID) { [weak self] progress, status in
				Task { @MainActor in
					guard let self, self.uniqueID == uniqueID else { return }
					self.updateUI(progress: progress, status: status, animated: true)
				}
			}
			
			let keep = await MainActor.run { () -> Bool in
				guard let self, self.uniqueID == uniqueID, !Task.isCancelled else { return false }
				self.observerToken = (uniqueID, token)
				return true
			}
			if !keep {
				await DownloadTaskManager.shared.removeObserver(uniqueID: uniqueID, token: token)
			}
		}
	}
	
	internal func prepareForReuse() {
		releaseObserver()
		uniqueID = nil
		downloadURL = nil
		updateUI(progress: 0, status: .idle, animated: false)
	}
	
	private func releaseObserver() {
		observationTask?.cancel()
		observationTask = nil
		
		guard let observer = observerToken else { return }
		observerToken = nil
		Task {
			await DownloadTaskManager.shared.removeObserver(uniqueID: observer.uniqueID, token: observer.token)
		}
	}
	
	@objc private func handleTap() {
		guard let uniqueID else { return }
		
		Task {
			let state = await DownloadTaskManager.shared.state(for: uniqueID)
			switch state.status {
			case .idle, .failed:
				if let downloadURL {
					await DownloadTaskManager.shared.startDownload(uniqueID: uniqueID, from: downloadURL)
				}
			case .downloading:
				await DownloadTaskManager.shared.cancelDownload(uniqueID: uniqueID)
			}
		}
	}
	
	private func updateUI(progress: Double, status: DownloadTaskManager.Status, animated: Bool) {
		let isDownloading = (status == .downloading)
		
		progressFillLayer.strokeEnd = isDownloading ? CGFloat(progress) : 0
		
		guard isShowingDownloading != isDownloading else { return }
		isShowingDownloading = isDownloading
		
		let applyChanges = {
			if isDownloading {
				self.widthConstraint?.constant = 30
				self.backgroundColor = .clear
				self.progressTrackLayer.isHidden = false
				self.progressFillLayer.isHidden = false
				self.buttonImageView.image = Self.squareImage
			} else {
				self.widthConstraint?.constant = 70
				self.backgroundColor = .quaternarySystemFill
				self.progressTrackLayer.isHidden = true
				self.progressFillLayer.isHidden = true
				self.buttonImageView.image = Self.arrowImage
			}
		}
		
		if animated {
			UIView.animate(
				withDuration: 0.3,
				delay: 0,
				usingSpringWithDamping: 1.0,
				initialSpringVelocity: 0.0,
				options: [.allowUserInteraction, .beginFromCurrentState],
				animations: {
					applyChanges()
					self.superview?.layoutIfNeeded()
				},
				completion: nil
			)
		} else {
			applyChanges()
		}
	}
}
