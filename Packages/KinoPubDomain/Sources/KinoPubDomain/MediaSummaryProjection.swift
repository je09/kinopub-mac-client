import Foundation

/// Domain-to-domain projection: a details payload → the summary shape the recommendation and
/// browse shelves consume. Provider transport mapping (DTOs → domain) stays in the data layer.
public enum MediaSummaryProjection {
  public static func summary(from details: MediaDetails) -> MediaSummary? {
    MediaSummary(
      id: details.contentID,
      title: details.localizedTitle,
      year: details.metadata.year ?? 0,
      type: details.kind.rawTypeValue,
      cast: details.metadata.cast ?? "",
      director: details.metadata.director ?? "",
      genres: details.metadata.genreFacets.compactMap { Genre(id: $0.id, title: $0.title) },
      posters: PosterSet(
        small: details.artwork.small?.absoluteString ?? "",
        medium: details.artwork.medium?.absoluteString ?? ""),
      kinopoiskRating: details.metadata.kinopoiskRating,
      imdbRating: details.metadata.imdbRating,
      malRating: details.metadata.malRating)
  }
}
