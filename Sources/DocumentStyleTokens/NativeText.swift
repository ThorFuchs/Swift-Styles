// SPDX-License-Identifier: Apache-2.0
// Native text output on Apple platforms with Core Text. Fonts are created from the verified files the
// host passes in, never looked up by family name. 16 CSS px are 16 layout points in a native text view.
#if canImport(CoreText) && canImport(ImageIO)
import CoreGraphics
import CoreText
import DocumentStyles
import Foundation
import ImageIO

/// One laid-out glyph run, as Core Text reports it after layout.
public struct NativeTextRun: Codable, Equatable, Sendable {
    /// `heading.1`, `paragraph` or `strong`.
    public var role: String
    public var text: String
    public var postScriptName: String
    /// The last path component of the file Core Text drew from.
    public var file: String
    public var pointSize: Double
    public var color: String
}

/// The laid-out lines of one block.
public struct NativeTextBlockReport: Codable, Equatable, Sendable {
    public var role: String
    /// Baseline of each line, from the top of the page, in points.
    public var baselines: [Double]
}

/// What Core Text did with the document: runs, line positions and the page.
public struct NativeTextReport: Codable, Equatable, Sendable {
    public var mode: String
    public var paper: String
    public var width: Double
    public var height: Double
    public var runs: [NativeTextRun]
    public var blocks: [NativeTextBlockReport]
    /// What this target does not draw yet.
    public var notDrawn: [String]
}

public enum NativeTextError: Error, Equatable {
    case fontFileMissing(String)
    case fontFileUnreadable(String)
    case unsupportedRole(String)
    case imageFailed
}

/// A Core Text layout of a few blocks in one mode.
public struct NativeTextLayout {
    public let report: NativeTextReport
    let frame: CTFrame
    let paper: CGColor

    /// The page as PNG at `scale` pixels per point.
    public func png(scale: Double = 2) throws -> Data {
        let width = Int((report.width * scale).rounded(.up)), height = Int((report.height * scale).rounded(.up))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw NativeTextError.imageFailed }
        context.scaleBy(x: scale, y: scale)
        context.setFillColor(paper)
        context.fill(CGRect(x: 0, y: 0, width: report.width, height: report.height))
        CTFrameDraw(frame, context)
        guard let image = context.makeImage() else { throw NativeTextError.imageFailed }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil)
        else { throw NativeTextError.imageFailed }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw NativeTextError.imageFailed }
        return data as Data
    }
}

extension CompiledStyleProject {
    /// Lays out `blocks` (role `heading.1` or `paragraph`, text with `**strong**` and `_emphasis_` spans) in `mode`.
    /// `fontFiles` maps a bound face ID to the verified file; a missing file is an error, not a fallback.
    public func nativeText(
        mode: ThemeMode, blocks: [(role: DocumentStyleRole, text: String)], fontFiles: [String: URL],
        width: Double = 480, margin: Double = 16
    ) throws -> NativeTextLayout {
        let chosen = resolved.mode(mode)
        let pxPerRem = sheet.targets.css.pxPerRem
        func points(_ length: ThemeLength?) -> Double? {
            guard let length else { return nil }
            switch length.unit {
            case .rem: return length.value * pxPerRem
            case .px, .ratio: return length.value
            }
        }
        var fontCache: [String: CTFont] = [:]
        func font(for role: DocumentStyleRole, size: Double) throws -> CTFont {
            guard let binding = faces.first(where: { $0.role == role })?.binding else {
                throw NativeTextError.unsupportedRole(role.rawValue)
            }
            let key = "\(binding.faceID)@\(size)"
            if let cached = fontCache[key] { return cached }
            guard let url = fontFiles[binding.faceID] else { throw NativeTextError.fontFileMissing(binding.faceID) }
            guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
                  descriptors.indices.contains(binding.faceIndex)
            else { throw NativeTextError.fontFileUnreadable(url.lastPathComponent) }
            let created = CTFontCreateWithFontDescriptor(descriptors[binding.faceIndex], CGFloat(size), nil)
            fontCache[key] = created
            return created
        }
        func color(_ value: ThemeColorValue) -> CGColor {
            CGColor(
                srgbRed: CGFloat((value.rgb >> 16) & 0xFF) / 255, green: CGFloat((value.rgb >> 8) & 0xFF) / 255,
                blue: CGFloat(value.rgb & 0xFF) / 255, alpha: 1)
        }
        func paragraphStyle(lineHeight: Double, after: Double) -> CTParagraphStyle {
            var height = CGFloat(lineHeight), spacing = CGFloat(after)
            return withUnsafeBytes(of: &height) { heightBytes in
                withUnsafeBytes(of: &spacing) { spacingBytes in
                    let size = MemoryLayout<CGFloat>.size
                    let settings = [
                        CTParagraphStyleSetting(spec: .minimumLineHeight, valueSize: size, value: heightBytes.baseAddress!),
                        CTParagraphStyleSetting(spec: .maximumLineHeight, valueSize: size, value: heightBytes.baseAddress!),
                        CTParagraphStyleSetting(spec: .paragraphSpacing, valueSize: size, value: spacingBytes.baseAddress!),
                    ]
                    return CTParagraphStyleCreate(settings, settings.count)
                }
            }
        }

        let text = NSMutableAttributedString()
        var blockRanges: [(role: DocumentStyleRole, range: NSRange)] = []
        let bodySize = points(chosen.style(for: .body).size) ?? 16
        for (index, block) in blocks.enumerated() {
            guard block.role == .h1 || block.role == .paragraph else { throw NativeTextError.unsupportedRole(block.role.rawValue) }
            let style = chosen.style(for: block.role)
            let size = points(style.size) ?? bodySize
            let leading = style.layout.leading ?? chosen.leading
            let after = points(style.layout.after) ?? (block.role == .paragraph ? points(chosen.paragraphSpacing) ?? 0 : 0)
            let ink = color(style.foreground ?? chosen.ink)
            let paragraph = paragraphStyle(lineHeight: size * leading, after: after)
            // `**…**` marks strong spans and `_…_` emphasis spans; the markers are not drawn.
            let parts = block.text.components(separatedBy: "**")
            let start = text.length
            var spans: [(role: DocumentStyleRole, text: String)] = []
            for (partIndex, part) in parts.enumerated() {
                if partIndex % 2 == 1 {
                    spans.append((.strong, part))
                } else {
                    for (inner, piece) in part.components(separatedBy: "_").enumerated() {
                        spans.append((inner % 2 == 1 ? .emphasis : block.role, piece))
                    }
                }
            }
            for span in spans where !span.text.isEmpty {
                let inline = span.role == .strong || span.role == .emphasis
                let spanColor = inline ? chosen.style(for: span.role).foreground.map(color) ?? ink : ink
                let attributes: [NSAttributedString.Key: Any] = [
                    NSAttributedString.Key(kCTFontAttributeName as String): try font(for: span.role, size: size),
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): spanColor,
                    NSAttributedString.Key(kCTParagraphStyleAttributeName as String): paragraph,
                    NSAttributedString.Key("swift-styles.role"): span.role.rawValue,
                ]
                text.append(NSAttributedString(string: span.text, attributes: attributes))
            }
            if index < blocks.count - 1 {
                let attributes = text.attributes(at: text.length - 1, effectiveRange: nil)
                text.append(NSAttributedString(string: "\n", attributes: attributes))
            }
            blockRanges.append((block.role, NSRange(location: start, length: text.length - start)))
        }

        let setter = CTFramesetterCreateWithAttributedString(text as CFAttributedString)
        let columnWidth = width - 2 * margin
        let fitted = CTFramesetterSuggestFrameSizeWithConstraints(
            setter, CFRange(location: 0, length: 0), nil, CGSize(width: columnWidth, height: .greatestFiniteMagnitude), nil)
        let height = (fitted.height + 2 * margin).rounded(.up)
        let path = CGPath(rect: CGRect(x: margin, y: margin, width: columnWidth, height: height - 2 * margin), transform: nil)
        let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), path, nil)

        let lines = CTFrameGetLines(frame) as? [CTLine] ?? []
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
        var runs: [NativeTextRun] = []
        var baselines: [[Double]] = Array(repeating: [], count: blockRanges.count)
        let string = text.string as NSString
        for (line, origin) in zip(lines, origins) {
            let range = CTLineGetStringRange(line)
            if let block = blockRanges.firstIndex(where: { NSLocationInRange(range.location, $0.range) }) {
                // Core Text counts from the bottom; the report counts from the top of the page.
                baselines[block].append(Double(height - (margin + origin.y)))
            }
            for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
                let attributes = CTRunGetAttributes(run) as NSDictionary
                let runRange = CTRunGetStringRange(run)
                let runText = string.substring(with: NSRange(location: runRange.location, length: runRange.length))
                guard !runText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                let runFont = attributes[kCTFontAttributeName as String] as! CTFont
                let url = CTFontCopyAttribute(runFont, kCTFontURLAttribute) as? URL
                let fill = attributes[kCTForegroundColorAttributeName as String].map { $0 as! CGColor }
                runs.append(NativeTextRun(
                    role: attributes["swift-styles.role"] as? String ?? "",
                    text: runText,
                    postScriptName: CTFontCopyPostScriptName(runFont) as String,
                    file: url?.lastPathComponent ?? "",
                    pointSize: Double(CTFontGetSize(runFont)),
                    color: fill.map(Self.nativeHex) ?? ""))
            }
        }
        let report = NativeTextReport(
            mode: mode.rawValue, paper: chosen.paper.hex, width: width, height: Double(height), runs: runs,
            blocks: zip(blockRanges, baselines).map { NativeTextBlockReport(role: $0.0.role.rawValue, baselines: $0.1) },
            notDrawn: ["table", "tile surfaces"])
        return NativeTextLayout(report: report, frame: frame, paper: color(chosen.paper))
    }

    static func nativeHex(_ color: CGColor) -> String {
        let converted = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil) ?? color
        let components = converted.components ?? []
        guard components.count >= 3 else { return "" }
        return "#" + components.prefix(3).map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
    }
}
#endif
