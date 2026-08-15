//
//  UserServiceImpl.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 9.08.2023.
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
