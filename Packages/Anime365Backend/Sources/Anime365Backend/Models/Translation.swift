import Foundation

/// A fan translation of a series as returned by `/translations`.
public struct Translation: Codable, Identifiable, Hashable, Sendable {
  public let id: Int
  public let seriesId: Int?
  public let addedDateTime: String?
  public let activeDateTime: String?
  public let updatedDateTime: String?
  public let authorsList: [String]?
  public let fansubsTranslationId: Int?
  public let isActive: Int?
  public let priority: Int?
  public let qualityType: String?
  public let type: String?
  public let typeKind: String?
  public let typeLang: String?
  public let title: String?

  public init(
    id: Int,
    seriesId: Int? = nil,
    addedDateTime: String? = nil,
    activeDateTime: String? = nil,
    updatedDateTime: String? = nil,
    authorsList: [String]? = nil,
    fansubsTranslationId: Int? = nil,
    isActive: Int? = nil,
    priority: Int? = nil,
    qualityType: String? = nil,
    type: String? = nil,
    typeKind: String? = nil,
    typeLang: String? = nil,
    title: String? = nil
  ) {
    self.id = id
    self.seriesId = seriesId
    self.addedDateTime = addedDateTime
    self.activeDateTime = activeDateTime
    self.updatedDateTime = updatedDateTime
    self.authorsList = authorsList
    self.fansubsTranslationId = fansubsTranslationId
    self.isActive = isActive
    self.priority = priority
    self.qualityType = qualityType
    self.type = type
    self.typeKind = typeKind
    self.typeLang = typeLang
    self.title = title
  }
}
