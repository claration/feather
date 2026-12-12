//
//  SourceRepositoryCache.swift
//  Feather
//
//  Created by samsam on 11/24/26.
//

import Foundation
import AltSourceKit

internal actor SourceRepositoryCache {
	internal static let shared = SourceRepositoryCache()
	
	private var cache: [URL: ASRepository] = [:]
	private var inFlightRequests: [URL: Task<ASRepository, Error>] = [:]
	
	internal func repository(for url: URL) async throws -> ASRepository {
		if let cached = cache[url] {
			return cached
		}
		
		if let existingTask = inFlightRequests[url] {
			return try await existingTask.value
		}
		
		let task = Task<ASRepository, Error> {
			let (data, response) = try await URLSession.shared.data(from: url)
			
			guard 
				let httpResponse = response as? HTTPURLResponse,
				(200...299).contains(httpResponse.statusCode) 
			else {
				throw URLError(.badServerResponse)
			}
			
			let repository = try JSONDecoder().decode(ASRepository.self, from: data)
			return repository
		}
		
		inFlightRequests[url] = task
		
		do {
			let repository = try await task.value
			cache[url] = repository
			inFlightRequests[url] = nil
			return repository
		} catch {
			inFlightRequests[url] = nil
			throw error
		}
	}
	
	internal func clearCache() {
		cache.removeAll()
	}
}

