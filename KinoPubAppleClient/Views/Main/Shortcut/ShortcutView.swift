//
//  ShortcutView.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 28.07.2023.
//

import SwiftUI
import KinoPubUI

/// Compact toolbar sorting control. Apple TV keeps secondary choices in-place instead of opening
/// a form sheet that interrupts browsing, so selection happens directly in the menu.
struct CatalogSortMenu: View {
  @Binding var sort: SortOption

  var body: some View {
    Menu {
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
    } label: {
      HStack(spacing: 6) {
        Image(systemName: "arrow.up.arrow.down")
        Text(sort.titleKey.localized)
          .lineLimit(1)
        Image(systemName: "chevron.down")
          .font(.system(size: 9, weight: .bold))
      }
      .foregroundStyle(Color.KinoPub.text)
    }
    .menuIndicator(.hidden)
    .accessibilityLabel("Sort".localized)
    .accessibilityValue(sort.titleKey.localized)
  }
}

struct CatalogSortMenu_Previews: PreviewProvider {
  static var previews: some View {
    CatalogSortMenu(sort: .constant(.updated))
      .padding()
  }
}
