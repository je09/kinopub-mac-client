//
//  CollectionsService.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 24.06.2026.
//

import Foundation
import KinoPubBackend

protocol CollectionsService {
  func fetchCollections(page: Int?, sort: String?) async throws -> CollectionsData
  func fetchCollection(id: Int, page: Int?) async throws -> CollectionItemsData
}


struct CollectionsServiceMock: CollectionsService {
  
  func fetchCollections(page: Int?, sort: String?) async throws -> CollectionsData {
    return .mock(data: [])
  }
  
  func fetchCollection(id: Int, page: Int?) async throws -> CollectionItemsData {
    .mock(collection: Collection.mock(id: id))
  }
  
}
