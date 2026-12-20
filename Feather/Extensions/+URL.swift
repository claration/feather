//
//  +URL.swift
//  Feather
//
//  Created by samsam on 12/19/26.
//

import struct Foundation.URL

extension URL {
	
	/// Convert normal url to one that can be opened with files app.
	internal func toSharedDocumentsURL() -> URL? {
		let urlString = self.absoluteString
		
		guard urlString.hasPrefix("file://") else {
			return nil
		}
		
		let newURLString = "shareddocuments://" + urlString.dropFirst("file://".count)
		return URL(string: newURLString)
	}
}
