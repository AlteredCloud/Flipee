import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Finds out if a newer Flipee has been published. The PC does the actual update.
enum Update {
    static let feed = URL(string: "https://github.com/AlteredCloud/Flipee/releases/latest/download/version.json")!

    static func ready(_ json: Data, mine: Int) -> Bool {
        guard let o = try? JSONSerialization.jsonObject(with: json) as? [String: Any], let newest = o["build"] as? Int else { return false }
        return newest > mine
    }

    /// Stays quiet if anything goes wrong.
    static func check(mine: Int, send: (URLRequest) async throws -> (Data, Int) = Claude.overNetwork) async -> Bool {
        let r = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        guard let (data, code) = try? await send(r), code == 200 else { return false }
        return ready(data, mine: mine)
    }
}
