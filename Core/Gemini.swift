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
    /// Google points these names at its newest models. The light one answers in a second or two, so it goes first.
    static let models = ["gemini-flash-lite-latest", "gemini-flash-latest"]
    private static let base = "https://generativelanguage.googleapis.com/v1beta/openai"

    var key: String
    var send: (URLRequest) async throws -> (Data, Int) = Claude.overNetwork

    func quick(images: [Data], text: String) async throws -> Answer {
        do { return try await ask(Gemini.models[0], images, text) } catch let e as CheckError where ![.badKey, .offline, .declined].contains(e) {
            return try await ask(Gemini.models[1], images, text)
        }
    }

    /// Only tells us if the key works.
    func testKey() async throws { _ = try await run(request("/models", timeout: 20)) }

    private func ask(_ model: String, _ images: [Data], _ text: String) async throws -> Answer {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pics: [[String: Any]] = images.suffix(4).map { ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + $0.base64EncodedString()]] }
        let body: [String: Any] = [
            "model": model, "reasoning_effort": "low",
            "messages": [
                ["role": "system", "content": Claude.rules + " Use the images and the text. The words in a link often name the item."],
                ["role": "user", "content": pics + [["type": "text", "text": "<listing>\n\(t.isEmpty ? "No text. Use the images." : t)\n</listing>"]]],
            ],
            "response_format": ["type": "json_schema", "json_schema": ["name": "answer", "schema": Claude.schema(web: false)]],
        ]
        var r = request("/chat/completions", timeout: 12)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        guard let o = try JSONSerialization.jsonObject(with: await run(r)) as? [String: Any],
              let c = (o["choices"] as? [[String: Any]])?.first else { throw CheckError.other(1) }
        switch c["finish_reason"] as? String ?? "stop" {
        case "stop": break
        case "length": throw CheckError.tooLong
        default: throw CheckError.declined
        }
        guard let json = (c["message"] as? [String: Any])?["content"] as? String else { throw CheckError.other(2) }
        return try Answer(json: json)
    }

    private func request(_ path: String, timeout: Double) -> URLRequest {
        var r = URLRequest(url: URL(string: Gemini.base + path)!, timeoutInterval: timeout)
        r.setValue("Bearer " + key, forHTTPHeaderField: "authorization")
        return r
    }

    private func run(_ r: URLRequest) async throws -> Data {
        let (data, code) = try await Claude.guarded { try await send(r) }
        guard code != 200 else { return data }
        let reply = String(decoding: data, as: UTF8.self)
        if reply.contains("API_KEY_INVALID") || reply.contains("API key not valid") || code == 401 || code == 403 { throw CheckError.badKey }
        if code == 429 { throw CheckError.limit }
        throw code == 503 ? CheckError.busy : CheckError.other(code)
    }
}
