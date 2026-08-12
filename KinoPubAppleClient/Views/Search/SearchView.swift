//
//  SearchView.swift
//  KinoPubAppleClient
//
//  Native macOS toolbar search with live results and sectioned results after submission.
//  Composition only: state lives in `SearchModel`, section rendering in `Subviews/`.
//

import SwiftUI
import KinoPubUI
import KinoPubDomain

nonisolated enum SearchLayout {
  static let minimumWidth: CGFloat = 280
  static let idealWidth: CGFloat = 500
  static let maximumWidth: CGFloat = 620
}

struct SearchView: View {
  @EnvironmentObject var navigationState: NavigationState
  @EnvironmentObject var errorHandler: ErrorHandler
  @Environment(\.featureFactories) private var injectedFeatures
  private var features: FeatureFactories { injectedFeatures.requiredFeatureFactories }
  @StateObject private var model: SearchModel

  @State private var bookmarkTarget: BookmarkTarget?
  /// True after the user commits a search (Return or tapping a suggestion) → show the sectioned
  /// layout. It is NOT tied to raw focus: incidental focus loss (opening a row's "…" menu, scrolling)
  /// must keep the live list, otherwise a row appears to vanish the moment you interact with it.
  @State private var committed = false
  @FocusState private var searchFocused: Bool

  init(model: @autoclosure @escaping () -> SearchModel) {
    _model = StateObject(wrappedValue: model())
  }

  private var trimmedQuery: String { model.query.trimmingCharacters(in: .whitespaces) }

  var body: some View {
    NavigationStack(path: $navigationState.searchRoutes) {
      VStack(spacing: 0) {
        searchField
        WidthReader { width in
          ScrollView {
            if trimmedQuery.isEmpty {
              SearchDiscoverySection(model: model)
            } else if committed {
              SearchSectionsSection(model: model)
            } else {
              SearchLiveResultsSection(
                model: model,
                onBookmark: { bookmarkTarget = BookmarkTarget(item: $0) },
                onCommit: { committed = true }
              )
            }
          }
        }
      }
      .background(Color.KinoPub.background)
      .accessibilityIdentifier(AccessibilityID.searchScreen)
      .navigationTitle(Text(verbatim: "\u{200B}"))
      .routeDestinations()
      .handleError(state: $errorHandler.state)
      .onChange(of: model.query) { _ in committed = false }
      .task { await model.loadGenres() }
      .task { searchFocused = true }
      .sheet(item: $bookmarkTarget) { target in
        BookmarkActionSheet(
          model: features.library.makeBookmarkActionModel(item: target.item))
      }
    }
  }

  private var searchField: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass")
        .foregroundStyle(Color.KinoPub.subtitle)
        .accessibilityHidden(true)
      TextField("Search".localized, text: $model.query)
        .textFieldStyle(.plain)
        .focused($searchFocused)
        .onSubmit { committed = true }
      if !model.query.isEmpty {
        Button {
          model.query = ""
          committed = false
          searchFocused = true
        } label: {
          Image(systemName: "xmark.circle.fill")
            .foregroundStyle(Color.KinoPub.subtitle)
            .frame(width: 28, height: 28)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Clear search")
      }
    }
    .font(.system(size: 17, weight: .medium))
    .padding(.horizontal, 16)
    .frame(
      minWidth: SearchLayout.minimumWidth,
      idealWidth: SearchLayout.idealWidth,
      maxWidth: SearchLayout.maximumWidth,
      minHeight: 44,
      maxHeight: 44)
    .background(Color.KinoPub.surface, in: Capsule())
    .overlay {
      Capsule().stroke(
        searchFocused ? Color.accentColor.opacity(0.8) : Color.KinoPub.separator,
        lineWidth: searchFocused ? 3 : 1)
    }
    .padding(.horizontal, 24)
    .padding(.top, 14)
    .padding(.bottom, 22)
  }
}

struct SearchView_Previews: PreviewProvider {
  static var previews: some View {
    let dependencies = AppDependencies.preview()
    return SearchView(model: dependencies.featureFactories.browse.makeSearchModel())
      .appPreviewEnvironment(dependencies)
  }
}
