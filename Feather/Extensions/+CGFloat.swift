//
//  ActionSheetViewController.swift
//  Feather
//
//  Created by samsam on 11/23/26.
//

import CoreGraphics

extension CGFloat {
	internal var appIconCornerRadius: CGFloat {
		if #available(iOS 26, *) {
			self * 0.2677
		} else {
			self * 0.2337
		}
	}
}
