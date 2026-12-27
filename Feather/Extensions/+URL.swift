//
//  +URL.swift
//  Feather
//
//  Created by samsam on 12/26/26.
//

import Foundation

extension URL {
	
	internal func toSharedDocumentsURL() -> URL? {
		let urlString = self.absoluteString
		
		guard urlString.hasPrefix("file://") else {
			return nil
		}
		
		let newURLString = "shareddocuments://" + urlString.dropFirst("file://".count)
		return URL(string: newURLString)
	}
}
