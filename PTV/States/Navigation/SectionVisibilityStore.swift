import Combine
import Foundation

@MainActor
final class SectionVisibilityStore: ObservableObject {
  private let hidden: Set<String>

  init(defaults: UserDefaults? = nil) {
    hidden = Set(defaults?.stringArray(forKey: "hiddenSectionIDs") ?? [])
  }

  func isVisible(_ item: SidebarItem) -> Bool { !hidden.contains(item.id) }
}
