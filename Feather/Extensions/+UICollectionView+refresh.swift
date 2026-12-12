//
//  +UICollectionView+refresh.swift
//  Feather
//
//  Created by samsam on 11/25/26.
//

import UIKit

extension UICollectionView {
	internal func animatedReloadData() {
		UIView.transition(with: self, duration: 0.3, options: .transitionCrossDissolve) {
			self.reloadData()
		}
	}
}

extension UITableView {
	internal func animatedReloadData() {
		UIView.transition(with: self, duration: 0.3, options: .transitionCrossDissolve) {
			self.reloadData()
		}
	}
}

