//
//  CertificateCell.swift
//  Feather
//
//  Created by samsam on 12/24/26.
//

import UIKit
import CsignKit

internal final class CertificateCell: UITableViewCell {
	internal static let reuseIdentifier = String(describing: CertificateCell.self)
	
	internal var profile: csign.Profile? = nil
	
	// MARK: Views
	
	internal let titleLabel: UILabel = {
		let v = UILabel()
		v.font = .preferredFont(forTextStyle: .headline)
		v.adjustsFontForContentSizeCategory = true
		v.textColor = .label
		v.numberOfLines = 0
		return v
	}()

	private let subtitleLabel: UILabel = {
		let v = UILabel()
		v.font = .preferredFont(forTextStyle: .subheadline)
		v.adjustsFontForContentSizeCategory = true
		v.textColor = .secondaryLabel
		v.numberOfLines = 2
		return v
	}()
	
	private lazy var stackView: UIStackView = {
		let v = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
		v.axis = .vertical
		v.spacing = 2
		return v
	}()
	
	private let pillStackView: UIStackView = {
		let v = UIStackView()
		v.axis = .horizontal
		v.spacing = 4
		return v
	}()
	
	private let checkmarkImageView: UIImageView = {
		let v = UIImageView()
		v.contentMode = .scaleAspectFit
		v.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 20, weight: .regular)
		v.setContentHuggingPriority(.required, for: .horizontal)
		v.setContentCompressionResistancePriority(.required, for: .horizontal)
		return v
	}()
	
	// MARK: Setup
	
	internal override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
		super.init(style: .default, reuseIdentifier: reuseIdentifier)
		
		[stackView, pillStackView, checkmarkImageView].forEach {
			$0.translatesAutoresizingMaskIntoConstraints = false
			self.contentView.addSubview($0)
		}

		let bottom = pillStackView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12)
		bottom.priority = UILayoutPriority(999)

		NSLayoutConstraint.activate([
			checkmarkImageView.topAnchor.constraint(equalTo: self.contentView.topAnchor, constant: 12),
			checkmarkImageView.trailingAnchor.constraint(equalTo: self.contentView.trailingAnchor, constant: -16),
			checkmarkImageView.widthAnchor.constraint(equalToConstant: 24),
			checkmarkImageView.heightAnchor.constraint(equalToConstant: 24),

			stackView.topAnchor.constraint(equalTo: self.contentView.topAnchor, constant: 12),
			stackView.leadingAnchor.constraint(equalTo: self.contentView.leadingAnchor, constant: 16),
			stackView.trailingAnchor.constraint(equalTo: checkmarkImageView.leadingAnchor, constant: -12),

			pillStackView.topAnchor.constraint(equalTo: stackView.bottomAnchor, constant: 8),
			pillStackView.leadingAnchor.constraint(equalTo: self.contentView.leadingAnchor, constant: 16),
			pillStackView.trailingAnchor.constraint(equalTo: self.contentView.trailingAnchor, constant: -16),
			bottom
		])
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	internal override func prepareForReuse() {
		super.prepareForReuse()
		
		checkmarkImageView.image = nil
		pillStackView.arrangedSubviews.forEach {
			pillStackView.removeArrangedSubview($0)
			$0.removeFromSuperview()
		}
	}
	
	// MARK: Configuration
	
	internal func configure(
		with certificate: CertificatePair, 
		isSelected: Bool
	) {
		
		guard let provURL = Storage.shared.getFile(.provision, from: certificate) else {
			return
		}
		
		let provBytes = csign.readFile(std.string(provURL.relativePath))
		let provInfo = csign.Profile.load(provBytes.value)
		
		guard 
			provBytes.ok(),
			provInfo.ok()
		else {
			return
		}
		
		self.profile = provInfo.value
		
		let dict = Dictionary(
			uniqueKeysWithValues: provInfo.value.plist.dictionaryEntries().map { 
				(String($0.first), $0.second) 
			}
		)
		
		let name: String? = dict["Name"].map {
			String($0.s)
		}
		
		let appIDName: String? = dict["AppIDName"].map {
			String($0.s)
		}
		
		titleLabel.text = certificate.nickname ?? name ?? "???"
		subtitleLabel.text = appIDName ?? "???"
		
		let imageName = isSelected ? "checkmark.circle.fill" : "circle"
		checkmarkImageView.image = UIImage(systemName: imageName)
		checkmarkImageView.tintColor = isSelected ? .tintColor : .tertiaryLabel
		
		if certificate.ppQCheck {
			pillStackView.addArrangedSubview(
				PillView(
					title: "PPQCheck", 
					systemImage: "checkmark", 
					color: .systemRed
				)
			)
		}
		
		if let expirationDate = certificate.expiration {
			pillStackView.addArrangedSubview(
				PillView(
					title: expirationDate.timeUntilText(),
					systemImage: "clock",
					color: expirationDate > .now ? .gray : .systemRed
				)
			)
		}
	}
}

extension Date {
	fileprivate func timeUntilText(from referenceDate: Date = .now, expiredText: String = "Expired") -> String {
		guard self > referenceDate else {
			return expiredText
		}

		let formatter = RelativeDateTimeFormatter()
		formatter.unitsStyle = .short
		formatter.dateTimeStyle = .named

		return formatter.localizedString(for: self, relativeTo: referenceDate)
	}
}













#warning("TOOD: Move")

import UIKit

internal final class PillView: UIView {
	private let iconView: UIImageView = {
		let v = UIImageView()
		v.contentMode = .scaleAspectFit
		return v
	}()

	private let titleLabel: UILabel = {
		let v = UILabel()
		v.font = .preferredFont(forTextStyle: .subheadline)
		v.adjustsFontForContentSizeCategory = true
		v.textColor = .label
		v.numberOfLines = 1
		return v
	}()

	private lazy var stackView: UIStackView = {
		let v = UIStackView(arrangedSubviews: [iconView, titleLabel])
		v.axis = .horizontal
		v.spacing = 4
		v.alignment = .center
		return v
	}()

	internal init(title: String, systemImage: String, color: UIColor) {
		super.init(frame: .zero)
		
		self.backgroundColor = color.withAlphaComponent(0.15)
		self.clipsToBounds = true
		self.layer.cornerCurve = .continuous

		iconView.image = UIImage(
			systemName: systemImage, 
			withConfiguration: UIImage.SymbolConfiguration(
				font: .preferredFont(forTextStyle: .caption1), 
				scale: .medium
			)
		)
		iconView.tintColor = color

		titleLabel.text = title
		titleLabel.textColor = color
		
		stackView.translatesAutoresizingMaskIntoConstraints = false
		self.addSubview(stackView)

		NSLayoutConstraint.activate([
			stackView.topAnchor.constraint(equalTo: topAnchor, constant: 8),
			stackView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
			stackView.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 10),
			stackView.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),
			stackView.centerXAnchor.constraint(equalTo: centerXAnchor)
		])
	}

	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	internal override func layoutSubviews() {
		super.layoutSubviews()
		self.layer.cornerRadius = self.bounds.height / 2
	}
}
