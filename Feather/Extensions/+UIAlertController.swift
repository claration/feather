//
//  +NSAlert.swift
//  SDII
//
//  Created by samsam on 11/12/26.
//

import UIKit

extension UIAlertController {
	@MainActor
	internal static func showAlert(
		title: String,
		message: String,
		preferredStyle: UIAlertController.Style = .alert,
		on viewController: UIViewController
	) {
		let alertController = UIAlertController(title: title, message: message, preferredStyle: preferredStyle)
		alertController.addAction(UIAlertAction(title: "OK", style: .default, handler: nil))
		
		viewController.present(alertController, animated: true, completion: nil)
	}
	
	@MainActor
	internal static func showAlertWithCancel(
		title: String,
		message: String,
		preferredStyle: UIAlertController.Style = .alert,
		actions: [UIAlertAction],
		on viewController: UIViewController
	) {
		let alertController = UIAlertController(title: title, message: message, preferredStyle: preferredStyle)
		alertController.addAction(UIAlertAction(title: "Cancel", style: .cancel, handler: nil))
		
		for action in actions {
			alertController.addAction(action)
		}
		
		viewController.present(alertController, animated: true, completion: nil)
	}
}

