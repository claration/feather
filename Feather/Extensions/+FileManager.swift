//
//  FileManager+documents.swift
//  Feather
//
//  Created by samara on 11.04.2025.
//

import Foundation.NSFileManager

extension FileManager {
	/// Documents directory path.
	internal var documents: URL {
		self.urls(for: .documentDirectory, in: .userDomainMask).first!
	}
	
	internal var imports: URL {
		documents.appendingPathComponent("Imports", isDirectory: true)
	}

	/// Gives apps Signed directory.
	internal var archives: URL {
		documents.appendingPathComponent("Archives")
	}
	
	/// Gives apps Signed directory.
	internal var signed: URL {
		documents.appendingPathComponent("Signed")
	}
	
	/// Gives apps Signed directory with a UUID appending path.
	internal func signed(_ uuid: String) -> URL {
		signed.appendingPathComponent(uuid)
	}
	
	/// Gives apps Unsigned directory.
	internal var unsigned: URL {
		documents.appendingPathComponent("Unsigned")
	}
	
	/// Gives apps Unsigned directory with a UUID appending path.
	internal func unsigned(_ uuid: String) -> URL {
		unsigned.appendingPathComponent(uuid)
	}
	
	/// Gives apps Certificates directory.
	internal var certificates: URL {
		documents.appendingPathComponent("Certificates")
	}
	
	/// Gives apps Certificates directory with a UUID appending path.
	internal func certificates(_ uuid: String) -> URL {
		certificates.appendingPathComponent(uuid)
	}
	
	internal func pairingFile() -> URL {
		documents.appendingPathComponent("pairingFile.plist")
	}
}

extension FileManager {
	internal func removeFileIfNeeded(at url: URL) throws {
		if self.fileExists(atPath: url.path) {
			try self.removeItem(at: url)
		}
	}
	
	internal func getPath(in directory: URL, for pathExtension: String) -> URL? {
		guard let contents = try? contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
			return nil
		}
		
		return contents.first(where: { $0.pathExtension == pathExtension })
	}
}
