import Foundation

/// A video rendition with its download/playback URLs as returned by `/videos/{id}`.
public struct Video: Codable, Identifiable, Hashable, Sendable {
  public let id: Int
  public let episodeId: Int?
  public let seriesId: Int?
  public let filename: String?
  public let type: String?
  public let typeKind: String?
  public let typeLang: String?
  public let urlList: [String]?

  public init(
    id: Int,
    episodeId: Int? = nil,
    seriesId: Int? = nil,
    filename: String? = nil,
    type: String? = nil,
    typeKind: String? = nil,
    typeLang: String? = nil,
    urlList: [String]? = nil
  ) {
    self.id = id
    self.episodeId = episodeId
    self.seriesId = seriesId
    self.filename = filename
    self.type = type
    self.typeKind = typeKind
    self.typeLang = typeLang
    self.urlList = urlList
  }
}
