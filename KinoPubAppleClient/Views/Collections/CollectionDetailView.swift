//
//  CollectionDetailView.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 24.06.2026.
//

import SwiftUI
import KinoPubUI
import KinoPubDomain

struct CollectionDetailView: View {
  @EnvironmentObject var errorHandler: ErrorHandler
  @StateObject private var model: CollectionDetailModel

  init(model: @autoclosure @escaping () -> CollectionDetailModel) {
    _model = StateObject(wrappedValue: model())
  }

  var body: some View {
    content
      .navigationTitle(model.collection.title)
      .background(Color.KinoPub.background)
      .task { await model.fetchItems() }
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          sortMenu
        }
      }
  }

  @ViewBuilder
  private var content: some View {
    if model.isLoading {
      loading
    } else if model.items.isEmpty {
      emptyState
    } else {
      itemsGrid
    }
  }

  // MARK: - Meta header

  private var metaHeader: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 12) {
        metaItem(systemImage: "film", value: "\(model.itemsCountText)")
        if let watchers = model.collection.watchersCount {
          metaItem(systemImage: "person.2", value: Self.compact(watchers))
        }
        if let views = model.collection.viewsCount {
          metaItem(systemImage: "eye", value: Self.compact(views))
        }
        if let updated = model.collection.updatedAt {
          metaItem(systemImage: "clock", value: Self.dateText(from: updated))
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 20)
    .padding(.top, 12)
    .padding(.bottom, 4)
  }

  private func metaItem(systemImage: String, value: String) -> some View {
    HStack(spacing: 4) {
      Image(systemName: systemImage)
        .font(.system(size: 12))
      Text(value)
        .font(.system(size: 13, weight: .medium))
    }
    .foregroundStyle(Color.KinoPub.subtitle)
  }

  private var sortMenu: some View {
    Menu {
      ForEach(MediaItemsSort.allCases) { sort in
        Button {
          model.selectedSort = sort
        } label: {
          if model.selectedSort == sort {
            Label(sort.localizedTitle, systemImage: "checkmark")
          } else {
            Text(sort.localizedTitle)
          }
        }
      }
    } label: {
      // Icon-only toolbar control (a dot marks a non-default sort), matching the catalog screens.
      ZStack(alignment: .topTrailing) {
        Image(systemName: "arrow.up.arrow.down")
          .font(.system(size: 16))
        if model.selectedSort != .default {
          Circle()
            .fill(Color.accentColor)
            .frame(width: 7, height: 7)
            .offset(x: 5, y: -4)
        }
      }
      .foregroundStyle(Color.accentColor)
    }
    .menuStyle(.borderlessButton)
    .accessibilityLabel("Sort")
    .accessibilityValue(model.selectedSort.localizedTitle)
  }

  private var itemsGrid: some View {
    WidthReader { width in
      ScrollView {
        metaHeader
        LazyVGrid(columns: PosterGridLayout.columns(width: width), spacing: 16) {
          ForEach(model.items) { item in
            NavigationLink(value: Route.content(item.id)) {
              PosterCard(
                imageURL: item.posters.medium,
                title: item.localizedTitle,
                imdbRating: item.imdbRating,
                kinopoiskRating: item.kinopoiskRating,
                malRating: item.malRating,
                width: nil
              )
              .overlay(alignment: .topTrailing) { MediaCardStatusBadge(summary: item) }
            }
            .buttonStyle(.plain)
            .onAppear { model.loadMore(after: item) }
          }
        }
        .padding(16)
      }
      .refreshable { await model.refresh() }
    }
  }

  // MARK: - Formatting

  private static func compact(_ value: Int) -> String {
    value.formatted(
      .number
        .notation(.compactName)
        .precision(.fractionLength(0...1)))
  }

  private static func dateText(from date: Date) -> String {
    date.formatted(date: .abbreviated, time: .omitted)
  }

  // MARK: - States

  private var loading: some View {
    VStack {
      Spacer()
      ProgressView()
      Spacer()
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var emptyState: some View {
    VStack(spacing: 10) {
      Spacer()
      Image(systemName: "rectangle.stack")
        .font(.system(size: 44))
        .foregroundStyle(Color.KinoPub.subtitle)
      Text("This collection is empty".localized)
        .font(.system(size: 16, weight: .medium))
        .foregroundStyle(Color.KinoPub.subtitle)
        .multilineTextAlignment(.center)
      Spacer()
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

struct CollectionDetailView_Previews: PreviewProvider {
  static var previews: some View {
    let dependencies = AppDependencies.preview()
    return Group {
      if let collection = CuratedCollection(id: 1, title: "Best of 2026") {
        NavigationStack {
          CollectionDetailView(
            model: dependencies.featureFactories.browse.makeCollectionDetailModel(collection))
        }
      }
    }
    .appPreviewEnvironment(dependencies)
  }
}
