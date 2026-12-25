//
//  ShareViewController.swift
//  ShareExtension
//
//  Created by samsam on 11/29/26.
//

import SwiftUI
import UIKit

internal final class ShareViewController: UIViewController {
	internal override func viewDidLoad() {
		super.viewDidLoad()
		
		guard let context = extensionContext else { 
			return 
		}

		let items = context.inputItems as? [NSExtensionItem] ?? []
		let content = ShareView(providers: items.flatMap { $0.attachments ?? [] }) { [weak context] in
			context?.completeRequest(returningItems: nil)
		}

		let host = UIHostingController(rootView: content)
		addChild(host)
		host.view.frame = view.bounds
		host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
		view.addSubview(host.view)
		host.didMove(toParent: self)
		preferredContentSize = CGSize(width: 380, height: 200)
	}
}
