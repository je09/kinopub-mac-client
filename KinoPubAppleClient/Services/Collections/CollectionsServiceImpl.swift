//
//  CollectionsServiceImpl.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 24.06.2026.
//

import Foundation
import KinoPubBackend

final class CollectionsServiceImpl: CollectionsService {
  
  private var apiClient: APIClient
  
  init(apiClient: APIClient) {
    self.apiClient = apiClient
  }
  
  func fetchCollections(page: Int?, sort: String?) async throws -> CollectionsData {
    let request = CollectionsRequest(page: page, sort: sort)
    let response = try await apiClient.performRequest(
      with: request,
      decodingType: CollectionsData.self)
    return response
  }
  
  func fetchCollection(id: Int, page: Int?) async throws -> CollectionItemsData {
    try await apiClient.performRequest(
      with: CollectionViewRequest(id: id, page: page),
      decodingType: CollectionItemsData.self)
  }
  
}
