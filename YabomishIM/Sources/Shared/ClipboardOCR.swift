#if os(macOS)
import AppKit
import CoreGraphics
import Foundation
import Vision

/// macOS clipboard image reading + Apple Vision OCR for the `,,VA` image
/// fallback (issue #65 phase 1 PoC). No network, no extra permissions.
enum ClipboardOCR {
    /// Use Traditional and Simplified Chinese plus English so screenshots in
    /// either Chinese script are recognized; `,,VA` post-processing still
    /// converts Simplified output to Traditional/Taiwan terms afterward.
    static let defaultRecognitionLanguages = ["zh-Hant", "zh-Hans", "en-US"]
    static let maxImageDimension = 4096

    /// Run synchronous Vision OCR. Call from a background queue; the image
    /// must already be captured on the main thread.
    static func recognizeText(in image: CGImage,
                              languages: [String] = defaultRecognitionLanguages) -> Result<String, Error> {
        let prepared = downscaled(image, maxDimension: maxImageDimension)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = languages
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = false

        let handler = VNImageRequestHandler(cgImage: prepared, options: [:])
        do {
            try handler.perform([request])
            let fragments: [(text: String, boundingBox: CGRect)] = (request.results ?? []).compactMap { observation in
                guard let candidate = observation.topCandidates(1).first else { return nil }
                let text = candidate.string
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return nil }
                return (text, observation.boundingBox)
            }
            return .success(assembleText(fragments))
        } catch {
            return .failure(error)
        }
    }

    /// Pure reading-order assembly: Vision's normalized bounding boxes have a
    /// bottom-left origin, so top-to-bottom means descending `midY`. Fragments
    /// on the same visual line are ordered left-to-right and joined with one
    /// space; lines are joined with newlines.
    static func assembleText(_ fragments: [(text: String, boundingBox: CGRect)]) -> String {
        let cleaned: [(text: String, box: CGRect)] = fragments.compactMap { fragment in
            let text = fragment.text
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return (text, fragment.boundingBox)
        }
        guard !cleaned.isEmpty else { return "" }

        // Strict weak ordering first; the tolerant line grouping below merges
        // fragments whose midY differs only slightly.
        let sorted = cleaned.sorted { a, b in
            if a.box.midY != b.box.midY { return a.box.midY > b.box.midY }
            return a.box.minX < b.box.minX
        }

        var lines: [[(text: String, box: CGRect)]] = []
        for fragment in sorted {
            if let lastIndex = lines.indices.last,
               let reference = lines[lastIndex].first {
                let tolerance = max(0.01, 0.5 * min(reference.box.height, fragment.box.height))
                if abs(reference.box.midY - fragment.box.midY) <= tolerance {
                    lines[lastIndex].append(fragment)
                    continue
                }
            }
            lines.append([fragment])
        }

        return lines.map { line in
            line.sorted { $0.box.minX < $1.box.minX }
                .map(\.text)
                .joined(separator: " ")
        }.joined(separator: "\n")
    }

    /// Cap very large screenshots before Vision to bound memory/latency.
    static func downscaled(_ image: CGImage, maxDimension: Int) -> CGImage {
        let longest = max(image.width, image.height)
        guard maxDimension > 0, longest > maxDimension else { return image }
        let scale = CGFloat(maxDimension) / CGFloat(longest)
        let width = max(1, Int(CGFloat(image.width) * scale))
        let height = max(1, Int(CGFloat(image.height) * scale))
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }
}

extension ClipboardProcessor {
    /// Cheap pasteboard check used by `,,VA` before falling back from text to
    /// image OCR. File-URL-only pasteboards are intentionally not treated as
    /// clipboard images.
    static func hasImage() -> Bool {
        let pasteboard = NSPasteboard.general
        let types = pasteboard.types ?? []
        let imageTypes: Set<String> = [
            "public.png", "public.tiff", "public.jpeg", "public.heic", "com.apple.icns",
        ]
        if types.contains(where: { imageTypes.contains($0.rawValue) }) { return true }
        if types.contains(.fileURL) { return false }
        return NSImage(pasteboard: pasteboard) != nil
    }

    /// Read the first image from the pasteboard. Must be called on the main
    /// thread; the returned CGImage is an immutable snapshot safe to pass to
    /// a background OCR queue.
    static func clipboardImage() -> CGImage? {
        let pasteboard = NSPasteboard.general
        let preferredTypes = ["public.png", "public.tiff", "public.jpeg", "public.heic"]
        for item in pasteboard.pasteboardItems ?? [] {
            for typeName in preferredTypes {
                let type = NSPasteboard.PasteboardType(rawValue: typeName)
                if let data = item.data(forType: type), let image = decodeImageData(data) {
                    return image
                }
            }
        }
        if let image = NSImage(pasteboard: pasteboard) {
            return cgImage(from: image)
        }
        return nil
    }

    /// Decode common image representations without relying on point-size
    /// scaling (PNG/TIFF/JPEG/HEIC via NSBitmapImageRep, then NSImage).
    static func decodeImageData(_ data: Data) -> CGImage? {
        if let rep = NSBitmapImageRep(data: data), let image = rep.cgImage {
            return image
        }
        guard let image = NSImage(data: data) else { return nil }
        return cgImage(from: image)
    }

    private static func cgImage(from image: NSImage) -> CGImage? {
        var rect = CGRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }
}
#endif
