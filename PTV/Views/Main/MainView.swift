//
//  MainView.swift
//  PTV
//
import SwiftUI
import PTVUI
import PTVDomain

struct MainView: View {
  @EnvironmentObject var navigationState: NavigationState
  @EnvironmentObject var errorHandler: ErrorHandler
  @EnvironmentObject var authState: AuthState
  @Environment(\.featureFactories) private var injectedFeatures
  private var features: FeatureFactories { injectedFeatures.requiredFeatureFactories }

  @StateObject private var catalog: MediaCatalog
  @State private var showFilterPicker: Bool = false
  // Local path: each category catalog owns its navigation so two stacks never share a binding
  // (sharing navigationState.mainRoutes with Home crashed when switching sidebar sections).
  @State private var path: [Route] = []
  @Environment(\.sectionEmbedded) private var sectionEmbedded

  init(catalog: @autoclosure @escaping () -> MediaCatalog) {
    _catalog = StateObject(wrappedValue: catalog())
  }

  var toolbarItemPlacement: ToolbarItemPlacement {
#if os(iOS)
    .primaryAction
#else
    .navigation
#endif
  }

  @ViewBuilder
  var body: some View {
    if sectionEmbedded {
      screenContent.routeDestinations()
    } else {
      NavigationStack(path: $path) {
        screenContent.routeDestinations()
      }
    }
  }

  private var screenContent: some View {
    VStack {
      if catalog.items.isEmpty && !catalog.query.isEmpty {
        emptyView
      } else {
        catalogView
      }
    }
    .searchable(text: $catalog.query, placement: .automatic)
    .kinoScreen(catalog.title.localized)
    .moreBackButton()
    .toolbar {
#if os(iOS)
      ToolbarItem(placement: toolbarItemPlacement) {
        CatalogActionsMenu(
          sort: $catalog.sort,
          activeFilterCount: catalog.activeFilterCount,
          showFilters: { showFilterPicker = true })
      }
#else
      ToolbarItem(placement: toolbarItemPlacement) {
        CatalogSortMenu(sort: $catalog.sort)
      }

      ToolbarItem(placement: toolbarItemPlacement) {
        Button {
          showFilterPicker = true
        } label: {
          FilterBadgeIcon(count: catalog.activeFilterCount)
        }
        .accessibilityLabel("Filter")
        .accessibilityValue("\(catalog.activeFilterCount) active filters")
      }
#endif
    }
    .background(Color.PTV.background)
    .sheet(
      isPresented: $showFilterPicker,
      content: {
        FilterView(
          model: features.browse.makeFilterModel(
            kind: catalog.kind ?? .movie,
            initialFilter: catalog.activeFilter),
          onApply: { filter in
            catalog.apply(filter: filter)
          },
          onClear: {
            catalog.clearFilter()
          })
      }
    )
    .handleError(state: $errorHandler.state)
    // The deep-link filter is already captured by the catalog above; clear it so a later
    // manual selection of this section isn't unexpectedly pre-filtered.
    .onAppear {
      navigationState.pendingCategoryFilter = nil
    }
  }

  var catalogView: some View {
    GeometryReader { geometryProxy in
      ContentItemsListView(
        width: geometryProxy.size.width, items: $catalog.items,
        onLoadMoreContent: { item in
          catalog.loadMoreContent(after: item)
        },
        onRefresh: {
          await catalog.refresh()
        },
        navigationLinkProvider: { item in
          Route.content(item.id)
        }, statusOverlay: { MediaCardStatusBadge(summary: $0) })
    }
  }

  var emptyView: some View {
    EmptyStateView(
      systemImage: "magnifyingglass",
      title: "No results".localized,
      message: "Try a different search.".localized,
      actionTitle: "Clear search".localized
    ) {
      catalog.query = ""
    }
  }
}

struct MainView_Previews: PreviewProvider {
  static var previews: some View {
    let dependencies = AppDependencies.preview()
    return MainView(catalog: dependencies.featureFactories.browse.makeCatalog())
      .appPreviewEnvironment(dependencies)
  }
}

// MARK: - Filtered catalog destination

/// A standalone, paginated catalog showing the results of a single preset
/// `MediaItemsFilter` (e.g. tapping a genre/country/year on a detail page).
/// It pushes detail links onto whichever NavigationStack already contains it,
/// via the supplied `linkProvider`.
struct FilteredCatalogView: View {
  @EnvironmentObject var errorHandler: ErrorHandler
  @Environment(\.featureFactories) private var injectedFeatures
  private var features: FeatureFactories { injectedFeatures.requiredFeatureFactories }
  @StateObject private var catalog: MediaCatalog
  private let title: String
  private let genreID: Int?
  @State private var showFilterPicker: Bool = false

  init(
    catalog: @autoclosure @escaping () -> MediaCatalog,
    title: String,
    genreID: Int? = nil
  ) {
    _catalog = StateObject(wrappedValue: catalog())
    self.title = title
    self.genreID = genreID
  }

  private var toolbarItemPlacement: ToolbarItemPlacement {
#if os(iOS)
    .primaryAction
#else
    .navigation
#endif
  }

  // Lands on the actual section catalog (e.g. Serials) pre-filtered, with the section's own
  // sort/filter/search chrome — a deep link into the section, not a one-off page.
  var body: some View {
    VStack(spacing: 0) {
      if genreID != nil {
        FilterChipBar(
          items: [
            FilterChipItem(id: "movie", title: "Movies".localized),
            FilterChipItem(id: "serial", title: "TV Shows".localized)
          ],
          selection: Binding(
            get: { catalog.kind == .serial ? "serial" : "movie" },
            set: { value in
              catalog.select(kind: MediaKind(rawType: value))
            }))
        .padding(.bottom, 4)
        .accessibilityIdentifier("genre.content-type")
      }

      GeometryReader { geometryProxy in
        ContentItemsListView(
          width: geometryProxy.size.width, items: $catalog.items,
          onLoadMoreContent: { item in
            catalog.loadMoreContent(after: item)
          },
          onRefresh: {
            await catalog.refresh()
          },
          navigationLinkProvider: { item in
            Route.content(item.id)
          }, statusOverlay: { MediaCardStatusBadge(summary: $0) })
      }
    }
    .searchable(text: $catalog.query, placement: .automatic)
    .kinoScreen(title.localized)
    .moreBackButton()
    .toolbar {
#if os(iOS)
      ToolbarItem(placement: toolbarItemPlacement) {
        CatalogActionsMenu(
          sort: $catalog.sort,
          activeFilterCount: catalog.activeFilterCount,
          showFilters: { showFilterPicker = true })
      }
#else
      ToolbarItem(placement: toolbarItemPlacement) {
        CatalogSortMenu(sort: $catalog.sort)
      }
      ToolbarItem(placement: toolbarItemPlacement) {
        Button {
          showFilterPicker = true
        } label: {
          FilterBadgeIcon(count: catalog.activeFilterCount)
        }
      }
#endif
    }
    .sheet(isPresented: $showFilterPicker) {
      // Seed the sheet with the section's active filter (e.g. a preset's genre), so opening Filters
      // on Cartoons/Stand-up shows that genre selected instead of "Any".
          FilterView(
            model: features.browse.makeFilterModel(
              kind: catalog.kind ?? .movie,
              initialFilter: catalog.activeFilter),
            onApply: { filter in
              catalog.apply(filter: filter)
            },
            onClear: {
              catalog.clearFilter()
            })
    }
    .handleError(state: $errorHandler.state)
  }
}

// MARK: - Person search destination

/// A standalone results screen for a preset person search (actor/director).
/// Runs the query against the given `field` ("cast"/"director") on appear and
/// pushes detail links via the supplied `linkProvider`.
struct PersonSearchView: View {
  @EnvironmentObject var errorHandler: ErrorHandler
  @StateObject private var model: SearchModel
  @State private var sort: MediaItemsSort = .default
  private let query: String
  private let field: String
  private let title: String
  private let linkProvider: NavigationLinkProvider

  init(
    model: @autoclosure @escaping () -> SearchModel,
    query: String,
    field: String,
    title: String,
    linkProvider: NavigationLinkProvider
  ) {
    _model = StateObject(wrappedValue: model())
    self.query = query
    self.field = field
    self.title = title
    self.linkProvider = linkProvider
  }

  /// Results sorted by the chosen option. Skeleton placeholders are kept in place (they sort to
  /// stable positions on empty fields), so loading still shows the grid.
  private var sortedResults: [MediaSummary] {
    let anyReal = model.results.contains { !$0.isSkeleton }
    return anyReal ? sort.sorted(model.results) : model.results
  }

  var body: some View {
    WidthReader { width in
      ScrollView {
        LazyVGrid(columns: PosterGridLayout.columns(width: width), spacing: 16) {
          ForEach(sortedResults, id: \.id) { item in
            if item.isSkeleton {
              PosterCard.placeholder(width: nil)
            } else {
              NavigationLink(value: Route.content(item.id)) {
                PosterCard(media: item, width: nil)
              }
              .buttonStyle(.plain)
            }
          }
        }
        .padding(16)
      }
    }
    .kinoScreen(title)
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Menu {
          ForEach(MediaItemsSort.allCases) { option in
            Button {
              sort = option
            } label: {
              if sort == option {
                Label(option.localizedTitle, systemImage: "checkmark")
              } else {
                Text(option.localizedTitle)
              }
            }
          }
        } label: {
          SortDotIcon(active: sort != .default)
        }
      }
    }
    .task {
      model.preset(query: query, field: SearchField(rawValue: field))
    }
    .handleError(state: $errorHandler.state)
  }
}

// MARK: - Toolbar indicators

private struct CatalogActionsMenu: View {
  @Binding var sort: SortOption
  let activeFilterCount: Int
  let showFilters: () -> Void

  var body: some View {
    Menu {
      Section("Sort".localized) {
        ForEach(SortOption.allCases) { option in
          Button {
            sort = option
          } label: {
            if sort == option {
              Label(option.titleKey.localized, systemImage: "checkmark")
            } else {
              Text(option.titleKey.localized)
            }
          }
        }
      }
      Button(action: showFilters) {
        Label("Filter".localized, systemImage: "line.3.horizontal.decrease")
      }
    } label: {
      FilterBadgeIcon(count: activeFilterCount)
    }
    .accessibilityLabel("Catalog options".localized)
    .accessibilityValue("\(activeFilterCount) active filters")
  }
}

/// Filter icon with a count badge when filters are active. macOS 26+ uses the system `.badge`
/// (not clipped by the toolbar group); older OSes fall back to a corner overlay. No padding
/// is applied to the icon itself, so the toolbar icons keep their native alignment.
private struct FilterBadgeIcon: View {
  let count: Int
  var body: some View {
    if #available(macOS 26.0, iOS 26.0, *) {
      Image(systemName: "line.3.horizontal.decrease.circle")
        .foregroundStyle(count > 0 ? Color.accentColor : Color.PTV.text)
        .modifier(SystemCountBadge(count: count))
    } else {
      ZStack(alignment: .topTrailing) {
        Image(systemName: "line.3.horizontal.decrease.circle")
          .foregroundStyle(count > 0 ? Color.accentColor : Color.PTV.text)
        if count > 0 {
          Text("\(count)")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, count >= 10 ? 3 : 0)
            .frame(minWidth: 14, minHeight: 14)
            .background(Capsule(style: .continuous).fill(Color.accentColor))
            .offset(x: 6, y: -6)
        }
      }
    }
  }
}

/// Sort icon with a small dot when the sort differs from the default (corner overlay; no padding).
private struct SortDotIcon: View {
  let active: Bool
  var body: some View {
    ZStack(alignment: .topTrailing) {
      Image(systemName: "arrow.up.arrow.down")
      if active {
        Circle()
          .fill(Color.accentColor)
          .frame(width: 7, height: 7)
          .offset(x: 5, y: -4)
      }
    }
  }
}

/// macOS 26+ system badge on a toolbar label (stable `.id` so Liquid Glass rebuilds it on change).
@available(macOS 26.0, *)
private struct SystemCountBadge: ViewModifier {
  let count: Int
  func body(content: Content) -> some View {
    Group {
      if count > 0 {
        content.badge(Text(verbatim: "\(count)"))
      } else {
        content
      }
    }
    .id("ptv-filter-badge-\(count)")
  }
}
