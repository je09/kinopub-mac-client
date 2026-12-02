import SwiftUI

public struct ContentItemsListView<
  Item: ContentItemPresentable,
  StatusOverlay: View,
  Header: View
>: View {
  private let width: CGFloat
  @Binding private var items: [Item]
  private let onLoadMoreContent: (Item) -> Void
  private let onRefresh: @Sendable () async -> Void
  private let navigationLinkProvider: (Item) -> any Hashable
  private let statusOverlay: (Item) -> StatusOverlay
  private let contextMenu: ((Item) -> AnyView)?
  private let header: Header

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  public init(
    width: CGFloat,
    items: Binding<[Item]>,
    onLoadMoreContent: @escaping (Item) -> Void,
    onRefresh: @escaping @Sendable () async -> Void,
    navigationLinkProvider: @escaping (Item) -> any Hashable,
    @ViewBuilder statusOverlay: @escaping (Item) -> StatusOverlay,
    contextMenu: ((Item) -> AnyView)? = nil,
    @ViewBuilder header: () -> Header
  ) {
    self._items = items
    self.width = width
    self.onRefresh = onRefresh
    self.onLoadMoreContent = onLoadMoreContent
    self.navigationLinkProvider = navigationLinkProvider
    self.statusOverlay = statusOverlay
    self.contextMenu = contextMenu
    self.header = header()
  }

  public init(
    width: CGFloat,
    items: Binding<[Item]>,
    onLoadMoreContent: @escaping (Item) -> Void,
    onRefresh: @escaping @Sendable () async -> Void,
    navigationLinkProvider: @escaping (Item) -> any Hashable,
    @ViewBuilder statusOverlay: @escaping (Item) -> StatusOverlay,
    contextMenu: ((Item) -> AnyView)? = nil
  ) where Header == EmptyView {
    self.init(
      width: width,
      items: items,
      onLoadMoreContent: onLoadMoreContent,
      onRefresh: onRefresh,
      navigationLinkProvider: navigationLinkProvider,
      statusOverlay: statusOverlay,
      contextMenu: contextMenu,
      header: { EmptyView() })
  }

  public var body: some View {
    ScrollView {
      header
      LazyVGrid(
        columns: PosterGridLayout.columns(
          width: width,
          minColumns: dynamicTypeSize.isAccessibilitySize ? 1 : 2),
        spacing: 24
      ) {
        ForEach(items) { item in
          itemCell(item)
        }
      }
      .padding(.horizontal, 20)
      .padding(.top, 8)
    }
    .refreshable { await onRefresh() }
  }

  @ViewBuilder
  private func itemCell(_ item: Item) -> some View {
    let cell = NavigationLink(value: navigationLinkProvider(item)) {
      ContentItemView(item: item)
        .overlay(alignment: .topTrailing) { statusOverlay(item) }
        .onAppear { onLoadMoreContent(item) }
    }
    .buttonStyle(.plain)

    if let contextMenu {
      cell.contextMenu { contextMenu(item) }
    } else {
      cell
    }
  }
}
