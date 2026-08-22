//
//  AccessTokenService.swift
//  KinoPubAppleClient
//

import Foundation

nonisolated protocol Token: Codable, Sendable {
  var accessToken: String { get }
  var refreshToken: String { get }
  var expiresIn: Int { get }
}

nonisolated protocol AccessTokenService: Sendable {
  func set<T>(token: T) where T: Token
  func token<T>() -> T? where T: Token
  func clear()
}


nonisolated struct AccessTokenServiceMock: AccessTokenService {
  
  func set<T>(token: T) where T: Token {
    
  }
  
  func token<T>() -> T? where T: Token {
    nil
  }
  
  func clear() {
    
  }
}
