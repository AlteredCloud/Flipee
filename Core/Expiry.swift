import Foundation

/// When this install stops opening, read from the signing profile inside the app.
func installEnds(profile: Data) -> Date? {
    guard let a = profile.range(of: Data("<?xml".utf8)),
          let b = profile.range(of: Data("</plist>".utf8), in: a.lowerBound..<profile.endIndex),
          let p = try? PropertyListSerialization.propertyList(from: Data(profile[a.lowerBound..<b.upperBound]), format: nil) as? [String: Any]
    else { return nil }
    return p["ExpirationDate"] as? Date
}

/// Nil until the last two days.
func refreshWarning(ends: Date?, now: Date = Date()) -> String? {
    guard let ends, ends.timeIntervalSince(now) < 2 * 86400 else { return nil }
    let hours = max(0, Int(ends.timeIntervalSince(now) / 3600))
    let left = hours >= 24 ? "in about a day" : hours >= 2 ? "in about \(hours) hours" : "very soon"
    return "Flipee stops opening \(left). Plug into your PC and open Refresh Flipee on the desktop."
}
