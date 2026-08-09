//
//  AuthorizationService.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 26.07.2023.
//

import Foundation
import KinoPubBackend

enum MockError: Error {
  case mock
}

nonisolated protocol AuthorizationService: Sendable {
  func fetchDeviceCode() async throws -> VerificationResponse
  func fetchToken(by verification: VerificationResponse) async throws
  func refreshToken() async throws
  func logout()
}


nonisolated struct AuthorizationServiceMock: AuthorizationService {
  
  func fetchDeviceCode() async throws -> VerificationResponse {
    throw MockError.mock
  }
  
  func fetchToken(by verification: VerificationResponse) async throws {
    throw MockError.mock
  }
  
  func refreshToken() async throws {
    throw MockError.mock
  }
  
  func logout() {
    
  }
  
}
