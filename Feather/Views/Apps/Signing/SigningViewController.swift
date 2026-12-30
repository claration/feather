//
//  ActionSheetViewController.swift
//  Feather
//
//  Created by samsam on 11/23/26.
//

import UIKit
import CsignKit
import CoreData

internal final class SigningViewController: UIViewController {
	
	private lazy var fetchedResultsController = Storage.shared.makeFetchedResultsController(
		for: CertificatePair.self, 
		key: \.date, 
		delegate: self
	)
	
	private var isExpanded = false
	private var signingOptions = csign.SignOptions.defaults
	private var signingType = Preferences.signingType
	private var selectedCert = Preferences.selectedCert
	private var tweakPaths: [URL] = []

	private var selectedCertificate: CertificatePair? {
		guard 
			let certs = fetchedResultsController.fetchedObjects, 
			certs.indices.contains(selectedCert) 
		else { 
			return nil 
		}
		
		return certs[selectedCert]
	}

	private let app: AppInfoPresentable
	private let ipa: csign.AppInfo
	private let workspaceDirectory: URL

	// MARK: Views

	private lazy var primaryButton: ProgressButton = {
		let b = ProgressButton(
			title: app.name.map { "Sign \($0)" } ?? "Sign",
			style: .filled
		)
		b.addTarget(self, action: #selector(primaryTapped), for: .touchUpInside)
		return b
	}()
	
	private lazy var secondaryButton: ProgressButton = {
		let b = ProgressButton(
			title: app.name.map { "Install \($0)" } ?? "Install",
			style: .gray
		)
		b.addTarget(self, action: #selector(primaryTapped), for: .touchUpInside)
		return b
	}()
	
	private let stackView: UIStackView = {
		let v = UIStackView()
		v.axis = .vertical
		v.spacing = 10
		return v
	}()
	
	private let blurView: VariableBlurView = {
		let v = VariableBlurView()
		v.blurRadius = 30
		v.gradientMask = UIImage.verticalGradientMask(height: 160)
		v.isUserInteractionEnabled = false
		return v
	}()

	private lazy var tableView: UITableView = {
		let v = UITableView(frame: .zero, style: .insetGrouped)
		v.dataSource = self
		v.delegate = self
		v.register(TableCell.self, forCellReuseIdentifier: TableCell.reuseIdentifier)
		v.register(IconCell.self, forCellReuseIdentifier: IconCell.reuseIdentifier)
		v.register(
			CertificateCell.self, 
			forCellReuseIdentifier: CertificateCell.reuseIdentifier
		)
		v.alpha = 0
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
	
	// MARK: Setup
	
	internal init(app: AppInfoPresentable, info: csign.AppInfo) {
		self.app = app
		self.ipa = info
		
		self.workspaceDirectory = FileManager.default
			.temporaryDirectory
			.appendingPathComponent("build-\(UUID().uuidString)")
		
		try? FileManager.default.createDirectory(
			at: self.workspaceDirectory, 
			withIntermediateDirectories: true
		)
		
		super.init(nibName: nil, bundle: nil)
	}
	
	deinit {
		try? FileManager.default.removeItem(at: self.workspaceDirectory)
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
		
		[tableView, blurView, stackView].forEach {
			$0.translatesAutoresizingMaskIntoConstraints = false
			self.view.addSubview($0)
		}
		
		stackView.addArrangedSubview(primaryButton)
		stackView.addArrangedSubview(secondaryButton)

		compactButtonsTop = stackView.topAnchor.constraint(equalTo: self.view.topAnchor, constant: 16)
		expandedButtonsBottom = stackView.bottomAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.bottomAnchor, constant: -16)

		NSLayoutConstraint.activate([
			stackView.leadingAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
			stackView.trailingAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
			compactButtonsTop,
			
			tableView.topAnchor.constraint(equalTo: self.view.topAnchor),
			tableView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
			tableView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
			tableView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),

			blurView.topAnchor.constraint(equalTo: stackView.topAnchor),
			blurView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
			blurView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
			blurView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
		])
	}

	internal override func viewDidLayoutSubviews() {
		super.viewDidLayoutSubviews()
		guard isExpanded else { return }

		let inset = stackView.bounds.height + 32
		guard tableView.contentInset.bottom != inset else { return }
		tableView.contentInset.bottom = inset
		tableView.verticalScrollIndicatorInsets.bottom = inset
	}

	internal override func viewWillAppear(_ animated: Bool) {
		super.viewWillAppear(animated)
		self.navigationController?.setNavigationBarHidden(!isExpanded, animated: false)
	}
	
	private func expandSheet() {
		guard !isExpanded else { return }
		isExpanded = true
		secondaryButton.isHidden = true
		
		compactButtonsTop.isActive = false
		expandedButtonsBottom.isActive = true
		
		self.navigationController?.setNavigationBarHidden(false, animated: false)
		
		if let s = self.navigationController?.sheetPresentationController {
			s.animateChanges {
				s.detents = [.large()]
				s.selectedDetentIdentifier = .large
				s.prefersScrollingExpandsWhenScrolledToEdge = true
				s.prefersGrabberVisible = false
				s.preferredCornerRadius = nil
			}
		}
		
		UIView.animate(withDuration: 0.25) {
			self.tableView.alpha = 1
		}
	}
}

extension SigningViewController: @preconcurrency NSFetchedResultsControllerDelegate {
	
	// MARK: NSFetchedResultsControllerDelegate
	
	internal func controllerDidChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
		self.tableView.reloadSections(IndexSet([1]), with: .automatic)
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
		case 2: 3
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
		case (1, 0):
			cell = tableView.dequeueReusableCell(
				withIdentifier: CertificateCell.reuseIdentifier,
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
					image: ipa.iconImage,
					title: nil
				)
			}
		case (1, 0):
			cell.accessoryType = .none
			cell.selectionStyle = .none

			if cell.contentView.gestureRecognizers?.contains(where: { 
				$0 is UISwipeGestureRecognizer 
			}) != true {
				for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
					let swipe = UISwipeGestureRecognizer(
						target: self, 
						action: #selector(swipeCertificate(_:))
					)
					
					swipe.direction = direction
					cell.contentView.addGestureRecognizer(swipe)
				}
			}
			
			if let certificateCell = cell as? CertificateCell, let selectedCertificate {
				certificateCell.configure(
					with: selectedCertificate,
					isSelected: selectedCert == Preferences.selectedCert
				)
			}
		default:
			var content = cell.defaultContentConfiguration()
			content.prefersSideBySideTextAndSecondaryText = true

			switch (indexPath.section, indexPath.row) {
			case (0, 1):
				content.text = "Name"
				content.secondaryText = String(signingOptions.bundleName).isEmpty 
				? app.name
				: String(signingOptions.bundleName)
			case (0, 2):
				content.text = "Identifier"
				content.secondaryText = String(signingOptions.bundleId).isEmpty 
				? app.identifier
				: String(signingOptions.bundleId)
			case (0, 3):
				content.text = "Version"
				content.secondaryText = String(signingOptions.bundleVersion).isEmpty 
				? app.version
				: String(signingOptions.bundleVersion)
			case (2, 0):
				content.text = "Frameworks & PlugIns"
			case (2, 1):
				content.text = "Tweaks"
			case (2, 2):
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
		case (0, 1):
			showChangeAlert(
				title: "Change Name",
				currentValue: String(signingOptions.bundleName)
			) { newValue in
				self.signingOptions.bundleName = std.string(newValue)
				self.tableView.animatedReloadData()
			}
		case (0, 2):
			showChangeAlert(
				title: "Change Identifier",
				currentValue: String(signingOptions.bundleId)
			) { newValue in
				self.signingOptions.bundleId = std.string(newValue)
				self.tableView.animatedReloadData()
			}
		case (0, 3):
			showChangeAlert(
				title: "Change Version",
				currentValue: String(signingOptions.bundleVersion)
			) { newValue in
				self.signingOptions.bundleVersion = std.string(newValue)
				self.tableView.animatedReloadData()
			}
		case (2, 0):
			guard let slice = ipa.slices.first else { return }
			let controller = SigningFrameworksViewController(
				macho: slice, 
				mode: .session(signingOptions)
			{ [weak self] options in
				self?.signingOptions = options
			})
			self.navigationController?.pushViewController(controller, animated: true)
		case (2, 1):
			let controller = SigningTweaksViewController(
				tweakPaths: tweakPaths,
				using: workspaceDirectory
			) { [weak self] paths in
				self?.tweakPaths = paths
			}
			self.navigationController?.pushViewController(controller, animated: true)
		case (2, 2):
			let controller = SigningOptionsViewController(
				mode: .session(signingOptions, signingType: signingType) { [weak self] options, signingType in
					self?.signingOptions = options
					self?.signingType = signingType
				}
			)
			self.navigationController?.pushViewController(controller, animated: true)
		default:
			break
		}
	}
}

extension SigningViewController {
	
	// MARK: Actions
	
	@objc private func closeSheet() {
		self.dismiss(animated: true)
	}

	@objc private func swipeCertificate(_ swipe: UISwipeGestureRecognizer) {
		guard let certs = fetchedResultsController.fetchedObjects, !certs.isEmpty else { return }
		if certs.indices.contains(selectedCert) {
			guard certs.count > 1 else { return }
			let offset = swipe.direction == .left ? 1 : -1
			selectedCert = (selectedCert + offset + certs.count) % certs.count
		} else {
			selectedCert = 0
		}
		
		UIImpactFeedbackGenerator(style: .soft).impactOccurred()
		
		tableView.reloadRows(
			at: [IndexPath(row: 0, section: 1)], 
			with: swipe.direction == .left ? .left : .right
		)
	}
	
	@objc private func expandTapped() { 
		expandSheet() 
	}
	
	@objc private func primaryTapped() {
		if isExpanded {
			performPrimaryAction()
		} else {
			UIImpactFeedbackGenerator(style: .soft).impactOccurred()
			expandSheet()
		}
	}
	
	private func showChangeAlert(
		title: String,
		currentValue: String,
		onConfirm: @escaping (String) -> Void
	) {
		let alert = UIAlertController(
			title: title,
			message: "",
			preferredStyle: .alert
		)

		alert.addTextField { textField in
			textField.text = currentValue
			textField.placeholder = currentValue
			textField.autocapitalizationType = .words
		}

		alert.addAction(UIAlertAction(title: "Confirm", style: .default) { [weak alert] _ in
			guard
				let text = alert?.textFields?.first?.text
			else {
				return
			}

			onConfirm(text)
		})

		alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
		self.present(alert, animated: true)
	}
	
	private func performPrimaryAction() {
		guard primaryButton.isEnabled else { return }
		primaryButton.isEnabled = false
		tableView.isUserInteractionEnabled = false

		Task {
			do {
				guard let url = Storage.shared.getAppDirectory(for: app) else {
					throw StorageError.appDoesntExist
				}

				var certificate: CertificatePair?
				var credentials: (URL, URL, String?)?
				if signingType != 1 {
					guard
						let cert = selectedCertificate,
						let certURL = Storage.shared.getFile(.certificate, from: cert),
						let provURL = Storage.shared.getFile(.provision, from: cert)
					else {
						throw StorageError.certificateInvalid("Select a certificate and provisioning profile in Settings.")
					}
					certificate = cert
					credentials = (certURL, provURL, cert.password)
				}

				let hasDebs = tweakPaths.contains { $0.pathExtension.lowercased() == "deb" }
				if hasDebs {
					primaryButton.setProgress(0.1, animated: true)
					primaryButton.setTitle("Extracting Tweaks...")
				}

				nonisolated(unsafe) let options = signingOptions
				let title = app.name.map { "Signing \($0)" } ?? "Signing"
				let output = try await Self.sign(
					url,
					options: options,
					credentials: credentials,
					tweaks: tweakPaths
				) { [primaryButton] progress in
					DispatchQueue.main.async {
						primaryButton.setProgress(hasDebs ? 0.1 + 0.9 * progress : progress, animated: true)
						if progress == 0 { primaryButton.setTitle(title) }
					}
				}

				try Storage.shared.addSigned(fileURL: output, certificate: certificate)
				closeSheet()
			} catch {
				primaryButton.isEnabled = true
				tableView.isUserInteractionEnabled = true
				primaryButton.setTitle(app.name.map { "Sign \($0)" } ?? "Sign")
				primaryButton.setProgress(0, animated: true)
				UIAlertController.showAlert(title: "Failed to sign app", message: error.localizedDescription, on: self)
			}
		}
	}

	@concurrent private static func sign(
		_ url: URL,
		options: consuming csign.SignOptions,
		credentials: (certURL: URL, provURL: URL, password: String?)?,
		tweaks: [URL],
		progress: @escaping @Sendable (Double) -> Void
	) async throws -> URL {
		if let credentials {
			let (identity, profile) = try csign.readCertificate(
				certURL: credentials.certURL,
				provURL: credentials.provURL,
				password: credentials.password
			)
			options.identity = identity
			options.profiles = .init([profile])
		}

		var paths = tweaks.map { [$0] }
		try await withThrowingTaskGroup(of: (Int, [URL]).self) { group in
			for (index, file) in tweaks.enumerated() where file.pathExtension.lowercased() == "deb" {
				group.addTask {
					try Task.checkCancellation()
					let directory = file.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
					return (index, try FEArchive.sharedInstance().extractTweaks(file, to: directory))
				}
			}

			for try await (index, extracted) in group {
				paths[index] = extracted
			}
		}

		var names = Set<String>()
		for path in paths.joined() where names.insert(path.lastPathComponent).inserted {
			options.injectPaths.push_back(std.string(path.path))
		}

		var ipa = csign.Package.open(std.string(url.relativePath))
		guard ipa.ok() else {
			throw StorageError.appUnreadable(String(ipa.error))
		}

		let result = csign.sign(&ipa.value, options, progress)
		guard result.ok() else {
			throw StorageError.appUnreadable(String(result.error))
		}

		let outPath = FileManager.default.temporaryDirectory.appendingPathComponent(url.lastPathComponent)
		let out = ipa.value.save(std.string(outPath.relativePath))
		guard out.ok() else {
			throw StorageError.appUnreadable(String(out.error))
		}

		return outPath
	}
}
