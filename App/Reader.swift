import UIKit
import Vision

/// Reads the words in a screenshot on the phone itself. Free, private and works with no key.
enum Reader {
    static func read(_ images: [Data]) async -> Listing {
        await Task.detached(priority: .userInitiated) {
            var best = Listing(title: "")
            for d in images {
                let l = Listing(lines: lines(d))
                if best.title.isEmpty { best.title = l.title }
                best.ask = best.ask ?? l.ask
                best.shipping = best.shipping ?? l.shipping
            }
            return best
        }.value
    }

    private static func lines(_ d: Data) -> [TextLine] {
        guard let image = UIImage(data: d)?.cgImage else { return [] }
        let r = VNRecognizeTextRequest()
        r.recognitionLevel = .accurate
        r.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: image).perform([r])
        return (r.results ?? []).compactMap { o in
            o.topCandidates(1).first.map { TextLine(text: $0.string, top: 1 - o.boundingBox.maxY, height: o.boundingBox.height) }
        }
    }
}
