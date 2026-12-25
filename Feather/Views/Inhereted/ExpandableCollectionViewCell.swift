//
//  SourceAppExpandableCell.swift
//  Feather
//
//  Created by samsam on 12/4/26.
//

import UIKit

internal final class ExpandableTextView: UIView {
	private var fullText: String?
	private var collapsedLines = 3
	private var isExpanded = false
	private var isClamped = false
	private var onExpand: (() -> Void)?
	private var layoutKey: (width: CGFloat, fontSize: CGFloat)?
	
	// MARK: Views
	
	private let label: UILabel = {
		let v = UILabel()
		v.font = .preferredFont(forTextStyle: .body)
		v.adjustsFontForContentSizeCategory = true
		return v
	}()
	
	// MARK: Setup
	
	internal override init(frame: CGRect) {
		super.init(frame: frame)
		
		label.translatesAutoresizingMaskIntoConstraints = false
		addSubview(label)
		NSLayoutConstraint.activate([
			label.topAnchor.constraint(equalTo: topAnchor),
			label.bottomAnchor.constraint(equalTo: bottomAnchor),
			label.leadingAnchor.constraint(equalTo: leadingAnchor),
			label.trailingAnchor.constraint(equalTo: trailingAnchor)
		])
		
		addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	// MARK: Configuration
	
	internal func configure(
		text: String?, 
		collapsedLines: Int, 
		isExpanded: Bool, onExpand: @escaping () -> Void
	) {
		fullText = text
		self.collapsedLines = collapsedLines
		self.isExpanded = isExpanded
		self.onExpand = onExpand
		
		isClamped = false
		layoutKey = nil
		label.accessibilityLabel = text
		label.text = text
		label.numberOfLines = isExpanded ? 0 : collapsedLines
	}
	
	internal func updateTruncation(forWidth width: CGFloat) {
		guard !isExpanded, let fullText, width > 0 else { return }
		
		let font = UIFont.preferredFont(forTextStyle: .body, compatibleWith: traitCollection)
		if let key = layoutKey, key.width == width, key.fontSize == font.pointSize { return }
		layoutKey = (width, font.pointSize)
		
		if let clamped = clampedText(fullText, font: font, width: width) {
			label.attributedText = clamped
			label.numberOfLines = collapsedLines
			isClamped = true
		} else {
			label.text = fullText
			isClamped = false
		}
	}
	
	private func clampedText(_ text: String, font: UIFont, width: CGFloat) -> NSAttributedString? {
		let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.label]
		
		let storage = NSTextStorage(string: text, attributes: attributes)
		let layoutManager = NSLayoutManager()
		let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
		container.lineFragmentPadding = 0
		layoutManager.addTextContainer(container)
		storage.addLayoutManager(layoutManager)
		
		var lineCount = 0
		var lastVisibleLine = NSRange(location: 0, length: 0)
		var isCutOff = false
		layoutManager.enumerateLineFragments(forGlyphRange: layoutManager.glyphRange(for: container)) { _, _, _, glyphRange, stop in
			lineCount += 1
			if lineCount == self.collapsedLines {
				lastVisibleLine = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
			} else if lineCount > self.collapsedLines {
				isCutOff = true
				stop.pointee = true
			}
		}
		guard isCutOff else { return nil }
		
		let suffix = NSMutableAttributedString(string: "… ", attributes: attributes)
		suffix.append(NSAttributedString(string: "more", attributes: [.font: font, .foregroundColor: UIColor.tintColor]))
		let suffixWidth = suffix.size().width
		
		let nsText = text as NSString
		var end = lastVisibleLine.location + lastVisibleLine.length
		while end > lastVisibleLine.location {
			let line = nsText.substring(with: NSRange(location: lastVisibleLine.location, length: end - lastVisibleLine.location))
				.trimmingCharacters(in: .whitespacesAndNewlines)
			if NSAttributedString(string: line, attributes: attributes).size().width + suffixWidth <= width {
				break
			}
			end = nsText.rangeOfComposedCharacterSequence(at: end - 1).location
		}
		
		let visible = nsText.substring(to: end).trimmingCharacters(in: .whitespacesAndNewlines)
		let result = NSMutableAttributedString(string: visible, attributes: attributes)
		result.append(suffix)
		return result
	}
	
	@objc private func handleTap() {
		guard isClamped else {
			return
		}
		
		isExpanded = true
		isClamped = false
		label.attributedText = nil
		label.text = fullText
		label.numberOfLines = 0
		onExpand?()
	}
}

internal class ExpandableCollectionViewCell: UICollectionViewCell {
	internal static let sideInset: CGFloat = 20
	
	internal let textView = ExpandableTextView()
	
	internal override func preferredLayoutAttributesFitting(_ layoutAttributes: UICollectionViewLayoutAttributes) -> UICollectionViewLayoutAttributes {
		textView.updateTruncation(forWidth: layoutAttributes.size.width - Self.sideInset * 2)
		return super.preferredLayoutAttributesFitting(layoutAttributes)
	}
}
