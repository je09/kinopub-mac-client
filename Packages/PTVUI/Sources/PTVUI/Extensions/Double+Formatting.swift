//
//  Double+Formatting.swift
//
//

import Foundation

extension Double {
  var scoreFormatted: String {
    formatted(.number.precision(.fractionLength(1)))
  }
}
