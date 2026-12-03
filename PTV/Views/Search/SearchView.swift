//
//  SearchView.swift
//  PTV
//
//  Native macOS toolbar search with live results and sectioned results after submission.
//  Composition only: state lives in `SearchModel`, section rendering in `Subviews/`.
//

import SwiftUI
import PTVUI
import PTVDomain

struct SearchView: View {
  @EnvironmentObject var navigationState: NavigationState
  @EnvironmentObject var errorHandler: ErrorHandler
  @Environment(\.featureFactories) private var injectedFeatures
  private var features: FeatureFactories { injectedFeatures.requiredFeatureFactories }
  @StateObject private var model: SearchModel

  @State private var bookmarkTarget: BookmarkTarget?
  init(model: @autoclosure @escaping () -> SearchModel) {
    _model = StateObject(wrappedValue: model())
  }

  private var trimmedQuery: String { model.query.trimmingCharacters(in: .whitespaces) }
  private var searchContentID: String {
    trimmedQuery.isEmpty ? "browse" : "results:\(trimmedQuery.lowercased())"
  }

  var body: some View {
    NavigationStack(path: $navigationState.searchRoutes) {
      WidthReader { width in
        ScrollView {
            if trimmedQuery.isEmpty {
              SearchDiscoverySection(model: model, availableWidth: width)
            } else {
              SearchSectionsSection(
                model: model,
                onBookmark: { bookmarkTarget = BookmarkTarget(item: $0) })
            }
          }
        .id(searchContentID)
        .searchContentMargins()
      }
#if os(iOS)
      .searchable(
        text: $model.query,
        placement: .navigationBarDrawer(displayMode: .always),
        prompt: "Search".localized)
      .navigationTitle("Search".localized)
      .navigationBarTitleDisplayMode(.inline)
      .toolbarBackground(Color.PTV.background, for: .navigationBar)
      .toolbarBackground(.visible, for: .navigationBar)
      .toolbarColorScheme(.dark, for: .navigationBar)
#else
      .searchable(
        text: $model.query,
        placement: .toolbarPrincipal,
        prompt: "Search".localized)
      .navigationTitle(Text(verbatim: "\u{200B}"))
#endif
      .background(Color.PTV.background)
      .accessibilityIdentifier(AccessibilityID.searchScreen)
      .routeDestinations()
      .handleError(state: $errorHandler.state)
      .task { await model.loadGenres(previewLimit: AppleTVBrowseArtwork.browseGenreIDs.count) }
      .sheet(item: $bookmarkTarget) { target in
        BookmarkActionSheet(
          model: features.library.makeBookmarkActionModel(item: target.item))
      }
    }
  }

}

private extension View {
  @ViewBuilder
  func searchContentMargins() -> some View {
    contentMargins(0, for: .scrollContent)
  }
}

struct SearchView_Previews: PreviewProvider {
  static var previews: some View {
    let dependencies = AppDependencies.preview()
    return SearchView(model: dependencies.featureFactories.browse.makeSearchModel())
      .appPreviewEnvironment(dependencies)
  }
}
