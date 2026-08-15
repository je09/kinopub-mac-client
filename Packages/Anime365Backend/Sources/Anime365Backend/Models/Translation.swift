import Foundation

/// A fan translation of a series as returned by `/translations`.
public struct Translation: Codable, Identifiable, Hashable, Sendable {
  public let id: Int
  public let seriesId: Int?
  public let addedDateTime: String?
  public let activeDateTime: String?
  public let updatedDateTime: String?
  public let authorsList: [String]?
  /// Concise studio/fansub name ("Оканэ", "NetFlix").
  public let authorsSummary: String?
  public let fansubsTranslationId: Int?
  public let isActive: Int?
  public let priority: Int?
  public let qualityType: String?
  public let type: String?
  public let typeKind: String?
  public let typeLang: String?
  public let title: String?
  /// The episode this translation belongs to (the list covers the whole series).
  public let episodeId: Int?
  /// Runtime in seconds (the live API reports it as a numeric string).
  public let duration: Double?

  public init(
    id: Int,
    seriesId: Int? = nil,
    addedDateTime: String? = nil,
    activeDateTime: String? = nil,
    updatedDateTime: String? = nil,
    authorsList: [String]? = nil,
    authorsSummary: String? = nil,
    fansubsTranslationId: Int? = nil,
    isActive: Int? = nil,
    priority: Int? = nil,
    qualityType: String? = nil,
    type: String? = nil,
    typeKind: String? = nil,
    typeLang: String? = nil,
    title: String? = nil,
    episodeId: Int? = nil,
    duration: Double? = nil
  ) {
    self.id = id
    self.seriesId = seriesId
    self.addedDateTime = addedDateTime
    self.activeDateTime = activeDateTime
    self.updatedDateTime = updatedDateTime
    self.authorsList = authorsList
    self.authorsSummary = authorsSummary
    self.fansubsTranslationId = fansubsTranslationId
    self.isActive = isActive
    self.priority = priority
    self.qualityType = qualityType
    self.type = type
    self.typeKind = typeKind
    self.typeLang = typeLang
    self.title = title
    self.episodeId = episodeId
    self.duration = duration
  }

  private enum CodingKeys: String, CodingKey {
    case id
    case seriesId = "seriesId"
    case addedDateTime = "addedDateTime"
    case activeDateTime = "activeDateTime"
    case updatedDateTime = "updatedDateTime"
    case authorsList = "authorsList"
    case authorsSummary = "authorsSummary"
    case fansubsTranslationId = "fansubsTranslationId"
    case isActive = "isActive"
    case priority
    case qualityType = "qualityType"
    case type
    case typeKind = "typeKind"
    case typeLang = "typeLang"
    case title
    case episodeId = "episodeId"
    case duration
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(Int.self, forKey: .id)
    seriesId = try container.decodeIfPresent(Int.self, forKey: .seriesId)
    addedDateTime = try container.decodeIfPresent(String.self, forKey: .addedDateTime)
    activeDateTime = try container.decodeIfPresent(String.self, forKey: .activeDateTime)
    updatedDateTime = try container.decodeIfPresent(String.self, forKey: .updatedDateTime)
    authorsList = try container.decodeIfPresent([String].self, forKey: .authorsList)
    authorsSummary = try container.decodeIfPresent(String.self, forKey: .authorsSummary)
    fansubsTranslationId = try container.decodeIfPresent(Int.self, forKey: .fansubsTranslationId)
    isActive = try container.decodeIfPresent(Int.self, forKey: .isActive)
    priority = try container.decodeIfPresent(Int.self, forKey: .priority)
    qualityType = try container.decodeIfPresent(String.self, forKey: .qualityType)
    type = try container.decodeIfPresent(String.self, forKey: .type)
    typeKind = try container.decodeIfPresent(String.self, forKey: .typeKind)
    typeLang = try container.decodeIfPresent(String.self, forKey: .typeLang)
    title = try container.decodeIfPresent(String.self, forKey: .title)
    episodeId = try container.decodeIfPresent(Int.self, forKey: .episodeId)
    duration = try container.decodeIfPresent(TolerantDouble.self, forKey: .duration)?.value
  }
}
