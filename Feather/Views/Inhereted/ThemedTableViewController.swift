//
//  ThemedTableViewController.swift
//  Feather
//
//  Created by samsam on 11/23/26.
//

import UIKit

internal class ThemedTableViewController: UITableViewController {
	internal init() {
		#if os(iOS)
		super.init(style: .insetGrouped)
		#else
		super.init(style: .grouped)
		#endif
	}
	
	@available(*, unavailable)
	internal required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	internal override func viewDidLoad() {
		super.viewDidLoad()
		
		#if os(iOS)
		if self.navigationController?.viewControllers.first === self {
			self.navigationItem.largeTitleDisplayMode = .always
			self.navigationController?.navigationBar.prefersLargeTitles = true
		} else {
			self.navigationItem.largeTitleDisplayMode = .never
		}
		#endif
		
		self.tableView.register(TableCell.self, forCellReuseIdentifier: TableCell.reuseIdentifier)
		self.tableView.register(IconCell.self, forCellReuseIdentifier: IconCell.reuseIdentifier)
	}
}
