import Foundation

/// An episode of a series as returned by `/episodes`.
public struct Episode: Codable, Identifiable, Hashable, Sendable {
  public let id: Int
  public let seriesId: Int?
  public let episodeFull: String?
  public let episodeInt: Double?
  public let episodeTitle: String?
  public let episodeType: String?
  public let firstUploadedDateTime: String?
  public let isActive: Int?
  public let isFirstUploaded: Int?
  /// Translations included by the `/episodes/{id}` detail (the series list omits some episodes).
  public let translations: [Translation]?

  private enum CodingKeys: String, CodingKey {
    case id
    case seriesId = "seriesId"
    case episodeFull = "episodeFull"
    case episodeInt = "episodeInt"
    case episodeTitle = "episodeTitle"
    case episodeType = "episodeType"
    case firstUploadedDateTime = "firstUploadedDateTime"
    case isActive = "isActive"
    case isFirstUploaded = "isFirstUploaded"
    case translations
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(Int.self, forKey: .id)
    seriesId = try container.decodeIfPresent(Int.self, forKey: .seriesId)
    episodeFull = try container.decodeIfPresent(String.self, forKey: .episodeFull)
    // The live API sends episode numbers as strings ("1").
    episodeInt = try container.decodeIfPresent(TolerantDouble.self, forKey: .episodeInt)?.value
    episodeTitle = try container.decodeIfPresent(String.self, forKey: .episodeTitle)
    episodeType = try container.decodeIfPresent(String.self, forKey: .episodeType)
    firstUploadedDateTime = try container.decodeIfPresent(String.self, forKey: .firstUploadedDateTime)
    isActive = try container.decodeIfPresent(Int.self, forKey: .isActive)
    isFirstUploaded = try container.decodeIfPresent(Int.self, forKey: .isFirstUploaded)
    translations = try container.decodeIfPresent([Translation].self, forKey: .translations)
  }

  public init(
    id: Int,
    seriesId: Int? = nil,
    episodeFull: String? = nil,
    episodeInt: Double? = nil,
    episodeTitle: String? = nil,
    episodeType: String? = nil,
    firstUploadedDateTime: String? = nil,
    isActive: Int? = nil,
    isFirstUploaded: Int? = nil,
    translations: [Translation]? = nil
  ) {
    self.id = id
    self.seriesId = seriesId
    self.episodeFull = episodeFull
    self.episodeInt = episodeInt
    self.episodeTitle = episodeTitle
    self.episodeType = episodeType
    self.firstUploadedDateTime = firstUploadedDateTime
    self.isActive = isActive
    self.isFirstUploaded = isFirstUploaded
    self.translations = translations
  }
}
