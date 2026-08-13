//
//  Bundle+Data.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 10.08.2023.
//

import Foundation

extension Bundle {
  public var appBuild: String { getInfo("CFBundleVersion") }
  public var appVersionLong: String { getInfo("CFBundleShortVersionString") }
  public var gitRevision: String? {
    let revision = getInfo("KinoPubGitRevision")
    return revision.hasPrefix("$(") || revision == "⚠️" ? nil : revision
  }
  fileprivate func getInfo(_ str: String) -> String { infoDictionary?[str] as? String ?? "⚠️" }
}
