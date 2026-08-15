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

  public init(
    id: Int,
    seriesId: Int? = nil,
    episodeFull: String? = nil,
    episodeInt: Double? = nil,
    episodeTitle: String? = nil,
    episodeType: String? = nil,
    firstUploadedDateTime: String? = nil,
    isActive: Int? = nil,
    isFirstUploaded: Int? = nil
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
  }
}
