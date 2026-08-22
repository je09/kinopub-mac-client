//
//  String+Localization.swift
//  KinoPubAppleClient
//

import Foundation

extension String {
  var localized: String {
    NSLocalizedString(self, comment: "")
  }
}
