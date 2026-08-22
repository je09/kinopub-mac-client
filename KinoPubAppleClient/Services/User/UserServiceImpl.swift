//
//  UserServiceImpl.swift
//  KinoPubAppleClient
//

import Foundation
import KinoPubBackend

final class UserServiceImpl: UserService {
  
  private let apiClient: any HTTPClient
  
  init(apiClient: any HTTPClient) {
    self.apiClient = apiClient
  }
  
  func fetchUserData() async throws -> UserData {
    let request = UserDataRequest()
    let response = try await apiClient.performRequest(
      with: request,
      decodingType: UserDataResponse.self)
    return response.user
  }
  
}
