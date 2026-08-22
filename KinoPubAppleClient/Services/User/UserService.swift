//
//  UserService.swift
//  KinoPubAppleClient
//

import Foundation
import KinoPubBackend

protocol UserService {
  func fetchUserData() async throws -> UserData
}


struct UserServiceMock: UserService {
  func fetchUserData() async throws -> UserData {
    return UserData.mock()
  }
}
