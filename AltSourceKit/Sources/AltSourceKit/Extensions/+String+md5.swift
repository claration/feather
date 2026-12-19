//
//  +String+md5.swift
//  AltSourceKit
//
//  Created by samsam on 11/25/26.
//

import CryptoKit
import Foundation

extension String {
	var md5: String {
		Insecure.MD5.hash(data: Data(self.utf8)).map { String(format: "%02hhx", $0) }.joined()
	}
}
