import Foundation

/// Extracts the `csrf` token from a site page (`"csrf":"..."` in the JS config or
/// `<input name="csrf" value="...">`).
public enum CSRFPageParser {
  public static func csrfToken(from html: String) -> String? {
    let patterns = [
      // The site embeds csrf in the JS config: `"csrf":"VALUE"`.
      #"csrf"\s*:\s*"([^"]+)""#,
      // Form input with name before value: `name="csrf" ... value="VALUE"`.
      #"name="csrf"[^>]*value="([^"]+)""#,
      // Form input with value before name: `value="VALUE" ... name="csrf"`.
      #"value="([^"]+)"[^>]*name="csrf""#,
    ]
    for pattern in patterns {
      guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
      let ns = html as NSString
      if let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
         match.numberOfRanges > 1
      {
        let value = ns.substring(with: match.range(at: 1))
          .trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { return value }
      }
    }
    return nil
  }
}
