//
//  WrapperServer.swift
//  Feather
//
//  Created by samsam on 11/24/26.
//

//import FlyingFox
//import FlyingFoxMacros

//@HTTPHandler
//internal struct WrapperServer {
//
//	@HTTPRoute("/ping")
//	internal func ping() { }
//
//	@HTTPRoute("/pong")
//	internal func getPong(_ request: HTTPRequest) -> HTTPResponse {
//		HTTPResponse(statusCode: .accepted)
//	}

//	@JSONRoute("POST /account")
//	internal func createAccount(body: AccountRequest) -> AccountResponse {
//		AccountResponse(id: UUID(), balance: body.balance)
//	}
//}

//import UserNotifications
//@preconcurrency import IDeviceObjc
//
//extension PairableHostCancelToken: @unchecked @retroactive Sendable {}
//
//internal func hi() async throws {
//	let token = PairableHostCancelToken()
//
//	let task = Task.detached {
//		try PairableHost.acceptPairing(
//			withName: "My Mac",
//			model: nil,
//			port: 0,
//			allowsPinlessPairing: false,
//			cancelToken: token
//		) { pin in
//			print("PIN: \(pin)")
//			
//			let content = UNMutableNotificationContent()
//			content.title = "iOS Pairing PIN"
//			content.body = "Your pairing PIN is \(pin)"
//			content.sound = .default
//			
//			let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
//			
//			UNUserNotificationCenter.current().add(request) { error in
//				if let error = error {
//					print("Failed to schedule notification: \(error.localizedDescription)")
//				}
//			}
//		}
//	}
//
//	let result = try await task.value
//	
//	let destinationPath = FileManager.default.temporaryDirectory
//		.appendingPathComponent("hi.plist")
//		.path
//		
//	try result.pairingFile.write(toPath: destinationPath)
//}
