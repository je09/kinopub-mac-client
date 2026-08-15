//
//  KinoPubFilterOptionsProvider.swift
//  KinoPubAppleClient
//
//  kino.pub implementation of the filter modal's option lists (genres scoped to a section kind,
//  all countries), mapping the transport DTOs to domain values. Lives in Services so the filter
//  modal stays provider-type-free.
//

import KinoPubBackend
import KinoPubDomain

nonisolated struct KinoPubFilterOptionsProvider: FilterOptionsProviding {
  private let contentService: VideoContentService

  init(contentService: VideoContentService) {
    self.contentService = contentService
  }

  func genres(kind: MediaKind) async throws -> [Genre] {
    let dtos = try await contentService.fetchGenres(type: KinoPubFilterMapping.mediaType(from: kind))
    return dtos.compactMap { Genre(id: $0.id, title: $0.title) }
  }

  func countries() async throws -> [KinoPubDomain.Country] {
    let dtos = try await contentService.fetchCountries()
    return dtos.compactMap { KinoPubDomain.Country(id: $0.id, title: $0.title) }
  }
}
