//
//  Value1TableViewCell.swift
//  Feather
//
//  Created by samsam on 12/15/26.
//

import UIKit

internal final class TableCell: UITableViewCell {
	internal static let reuseIdentifier = String(describing: TableCell.self)
	
	internal override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
		super.init(style: .value1, reuseIdentifier: reuseIdentifier)
	}

	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
}
