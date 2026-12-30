//
//  DownloadTaskManager.swift
//  Feather
//
//  Created by samsam on 11/24/26.
//

import Foundation
import AVFoundation
import BackgroundTasks
import CsignKit

internal actor DownloadTaskManager: NSObject, URLSessionDownloadDelegate {
	static let shared = DownloadTaskManager()

	internal struct DownloadState: Sendable {
		var progress: Double
		var status: Status
	}

	internal enum Status: Sendable {
		case idle, downloading, failed
	}

	private struct ActiveDownload {
		var progress: Double
		var status: Status
		var downloadTask: URLSessionDownloadTask?
		var notifiedProgress: Double = 0
	}

	private var downloads: [String: ActiveDownload] = [:]
	private var observers: [String: [UUID: @Sendable (Double, Status) -> Void]] = [:]
	
	private lazy var urlSession: URLSession = {
		let config = URLSessionConfiguration.default
		config.waitsForConnectivity = true
		let queue = OperationQueue()
		queue.maxConcurrentOperationCount = 1
		queue.qualityOfService = .utility
		return URLSession(configuration: config, delegate: self, delegateQueue: queue)
	}()
	
	private var audioEngine: AVAudioEngine?

	internal func state(for uniqueID: String) -> DownloadState {
		let task = downloads[uniqueID]
		return DownloadState(progress: task?.progress ?? 0.0, status: task?.status ?? .idle)
	}

	@discardableResult
	internal func observe(uniqueID: String, onChange: @escaping @Sendable (Double, Status) -> Void) -> UUID {
		let token = UUID()
		observers[uniqueID, default: [:]][token] = onChange
		let current = downloads[uniqueID]
		onChange(current?.progress ?? 0.0, current?.status ?? .idle)
		return token
	}

	internal func removeObserver(uniqueID: String, token: UUID) {
		observers[uniqueID]?[token] = nil
		if observers[uniqueID]?.isEmpty == true {
			observers[uniqueID] = nil
		}
	}

	internal func startDownload(uniqueID: String, from url: URL) {
		guard downloads[uniqueID]?.status != .downloading else { return }

		#if !targetEnvironment(macCatalyst)
		if #available(iOS 26.0, *) {
			let request = BGAppRefreshTaskRequest(identifier: "\(Bundle.main.bundleIdentifier!).download.\(uniqueID)")
			request.earliestBeginDate = Date(timeIntervalSinceNow: 1)
			try? BGTaskScheduler.shared.submit(request)
		} else {
			startBackgroundAudioIfNeeded()
		}
		#endif

		let downloadTask = urlSession.downloadTask(with: url)
		downloadTask.taskDescription = uniqueID

		downloads[uniqueID] = ActiveDownload(progress: 0.0, status: .downloading, downloadTask: downloadTask)
		notify(uniqueID, progress: 0.0, status: .downloading)
		
		downloadTask.resume()
	}

	internal func cancelDownload(uniqueID: String) {
		guard let activeDownload = downloads[uniqueID] else { return }
		activeDownload.downloadTask?.cancel()
		downloads[uniqueID] = nil
		notify(uniqueID, progress: 0.0, status: .idle)
		#if !targetEnvironment(macCatalyst)
		stopBackgroundAudioIfNeeded()
		#endif
	}

	nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
		let taskDesc = downloadTask.taskDescription
		let progress = totalBytesExpectedToWrite > 0 ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) : 0.0
		Task {
			await updateProgress(taskDescription: taskDesc, progress: progress)
		}
	}

	nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
		guard let uniqueID = downloadTask.taskDescription else { return }
		
		do {
			let destinationURL = FileManager.default.temporaryDirectory
				.appendingPathComponent(uniqueID + ".ipa")
			
			if FileManager.default.fileExists(atPath: destinationURL.path) {
				try FileManager.default.removeItem(at: destinationURL)
			}
			
			try FileManager.default.moveItem(at: location, to: destinationURL)
			
			Task {
				await processCompletion(uniqueID: uniqueID, destinationURL: destinationURL)
			}
		} catch {
			Task {
				await handleError(taskDescription: uniqueID, error: error)
			}
		}
	}

	nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
		if let error = error {
			let nsError = error as NSError
			if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
				return
			}
			let taskDesc = task.taskDescription
			Task {
				await handleError(taskDescription: taskDesc, error: error)
			}
		}
	}

	private func updateProgress(taskDescription: String?, progress: Double) {
		guard let uniqueID = taskDescription, let current = downloads[uniqueID] else { return }
		downloads[uniqueID]?.progress = progress
		
		guard progress >= 1.0 || progress - current.notifiedProgress >= 0.01 else { return }
		downloads[uniqueID]?.notifiedProgress = progress
		notify(uniqueID, progress: progress, status: .downloading)
	}

	private func processCompletion(uniqueID: String, destinationURL: URL) {
		downloads[uniqueID] = nil
		notify(uniqueID, progress: 1.0, status: .idle)
		#if !targetEnvironment(macCatalyst)
		stopBackgroundAudioIfNeeded()
		#endif

		Task { @MainActor in
			do {
				try Storage.shared.addImported(fileURL: destinationURL)
			} catch {
				print(error)
			}
		}
	}

	private func handleError(taskDescription: String?, error: Error) {
		guard 
			let uniqueID = taskDescription, 
			var activeDownload = downloads[uniqueID] 
		else { 
			return 
		}
		
		activeDownload.status = .failed
		downloads[uniqueID] = activeDownload
		notify(uniqueID, progress: activeDownload.progress, status: .failed)
		print("Download error: \(error.localizedDescription)")
		#if !targetEnvironment(macCatalyst)
		stopBackgroundAudioIfNeeded()
		#endif
	}

	private func notify(_ uniqueID: String, progress: Double, status: Status) {
		observers[uniqueID]?.values.forEach { $0(progress, status) }
	}

	#if !targetEnvironment(macCatalyst)
	private func startBackgroundAudioIfNeeded() {
		guard audioEngine == nil else { return }
		do {
			let session = AVAudioSession.sharedInstance()
			try session.setCategory(.playback, options: [.mixWithOthers])
			try session.setActive(true)

			let engine = AVAudioEngine()
			let format = engine.outputNode.outputFormat(forBus: 0)
			
			let silenceNode = AVAudioSourceNode { _, _, _, audioBufferList -> OSStatus in
				UnsafeMutableAudioBufferListPointer(audioBufferList).forEach { buffer in
					if let mData = buffer.mData { 
						memset(mData, 0, Int(buffer.mDataByteSize)) 
					}
				}
				return noErr
			}

			engine.attach(silenceNode)
			engine.connect(silenceNode, to: engine.mainMixerNode, format: format)
			
			try engine.start()
			audioEngine = engine
		} catch {
			print("Audio session error: \(error)")
		}
	}

	private func stopBackgroundAudioIfNeeded() {
		guard downloads.values.allSatisfy({ $0.status != .downloading }) else { return }
		audioEngine?.stop()
		audioEngine = nil
		try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
	}
	#endif
}
