import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Which AI a key belongs to. He only ever pastes one, so the app works it out.
enum Helper: Equatable {
    case none, google, claude

    init(key: String) { self = key.isEmpty ? .none : key.hasPrefix("sk-ant") ? .claude : .google }
}

/// Google's free AI. Names the item and gives a quick price guess.
struct Gemini {
    /// Google points these names at its newest models. The second has its own free limit, so it is the backup.
    static let models = ["gemini-flash-latest", "gemini-flash-lite-latest"]
    private static let base = "https://generativelanguage.googleapis.com/v1beta/models"

    var key: String
    var send: (URLRequest) async throws -> (Data, Int) = Claude.overNetwork

    func quick(images: [Data], text: String) async throws -> Answer {
        do { return try await ask(Gemini.models[0], images, text) } catch let e as CheckError where e == .limit || e == .busy || e == .other(404) {
            return try await ask(Gemini.models[1], images, text)
        }
    }

    /// Only tells us if the key works.
    func testKey() async throws { _ = try await run(request("?pageSize=1", timeout: 20)) }

    private func ask(_ model: String, _ images: [Data], _ text: String) async throws -> Answer {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pics: [[String: Any]] = images.suffix(4).map { ["inlineData": ["mimeType": "image/jpeg", "data": $0.base64EncodedString()]] }
        let body: [String: Any] = [
            "systemInstruction": ["parts": [["text": Claude.rules + " Use the images and the text. The words in a link often name the item."]]],
            "contents": [["role": "user", "parts": pics + [["text": "<listing>\n\(t.isEmpty ? "No text. Use the images." : t)\n</listing>"]]]],
            "generationConfig": [
                "thinkingConfig": ["thinkingLevel": "LOW"],
                "responseFormat": ["text": ["mimeType": "APPLICATION_JSON", "schema": Claude.schema(web: false)]],
            ],
        ]
        var r = request("/\(model):generateContent", timeout: 30)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        guard let o = try JSONSerialization.jsonObject(with: await run(r)) as? [String: Any] else { throw CheckError.other(1) }
        guard let c = (o["candidates"] as? [[String: Any]])?.first else { throw CheckError.declined }
        switch c["finishReason"] as? String ?? "STOP" {
        case "STOP": break
        case "MAX_TOKENS": throw CheckError.tooLong
        default: throw CheckError.declined
        }
        let parts = (c["content"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
        return try Answer(json: parts.filter { $0["thought"] as? Bool != true }.compactMap { $0["text"] as? String }.joined())
    }

    private func request(_ path: String, timeout: Double) -> URLRequest {
        var r = URLRequest(url: URL(string: Gemini.base + path)!, timeoutInterval: timeout)
        r.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        return r
    }

    private func run(_ r: URLRequest) async throws -> Data {
        let (data, code) = try await Claude.guarded { try await send(r) }
        guard code != 200 else { return data }
        let reply = String(decoding: data, as: UTF8.self)
        if reply.contains("API_KEY_INVALID") || code == 401 || code == 403 { throw CheckError.badKey }
        if code == 429 { throw CheckError.limit }
        throw code == 503 ? CheckError.busy : CheckError.other(code)
    }
}
