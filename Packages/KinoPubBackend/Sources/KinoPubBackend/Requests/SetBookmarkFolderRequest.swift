import Foundation

/// Idempotently adds or removes an item from a bookmark folder.
public struct SetBookmarkFolderRequest: Endpoint {
  public let item: Int
  public let folder: Int
  public let isOn: Bool

  public init(item: Int, folder: Int, isOn: Bool) {
    self.item = item
    self.folder = folder
    self.isOn = isOn
  }

  public var path: String {
    isOn ? "/v1/bookmarks/add" : "/v1/bookmarks/remove-item"
  }

  public var method: HTTPMethod { .post }
  public var parameters: HTTPParameters? { ["item": item, "folder": folder] }
  public var headers: [String: String]? { nil }
  public var forceSendAsGetParams: Bool { false }
  public var allowsAuthenticationReplay: Bool { true }
}
