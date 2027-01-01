import CoreGraphics
import CoreText
import Foundation

/// Draws translations over a screenshot in the style of the text they replace.
struct ScreenshotRenderer: Sendable {
    /// Text that came back unchanged or empty is left exactly as it is on the
    /// screenshot, and so are `skippedIndices`, which needed no translation.
    /// An untranslated line is more use than a blank patch.
    func render(
        source image: CGImage,
        boxes: [RecognizedTextBox],
        translations: [String],
        skippedIndices: Set<Int> = []
    ) throws -> CGImage {
        guard boxes.count == translations.count,
              let bitmap = ScreenBitmap(image),
              let context = CGContext(
                data: nil,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            throw TranslationError.renderingFailed
        }
        let canvas = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.draw(image, in: canvas)

        // Measurements use top-left coordinates and Core Graphics bottom-left.
        func flip(_ rect: CGRect) -> CGRect {
            CGRect(x: rect.minX, y: canvas.height - rect.maxY, width: rect.width, height: rect.height)
        }

        let pieces = Self.pieces(boxes, translations, skippedIndices: skippedIndices, bitmap: bitmap)

        var layout = TextLayout(bitmap: bitmap, pieces: pieces)
        let translated = pieces.enumerated().compactMap { index, piece in
            piece.translation.map { text in
                let color = Self.readable(piece.style.foreground, on: piece.style.background)
                let lines = layout.place(text, at: index, color: color)
                return (piece: piece, lines: lines, area: layout.placed[layout.placed.count - 1])
            }
        }

        // Cover the old text first, so no patch lands on a finished translation.
        for (piece, _, area) in translated {
            for line in piece.lines {
                if line.isFlat, let (patch, clean) = bitmap.erasing(line) {
                    context.draw(clean, in: flip(patch))
                    continue
                }
                let patch = line.rect.insetBy(dx: -3, dy: -2)
                context.setFillColor(line.background.cgColor)
                context.fill(flip(patch.intersection(canvas)))
            }
            // On a picture, a translated line can be longer than the old line
            // it replaces, and would end on the picture.
            if !piece.style.isFlat {
                context.setFillColor(piece.style.background.cgColor)
                let old = piece.lines.map(\.rect).reduce(CGRect.null) { $0.union($1) }
                context.fill(flip(area.intersection(old).insetBy(dx: -3, dy: -2).intersection(canvas)))
            }
        }

        for (_, lines, _) in translated {
            for line in lines {
                context.textPosition = CGPoint(x: line.origin.x, y: canvas.height - line.origin.y)
                CTLineDraw(line.line, context)
            }
        }

        guard let output = context.makeImage() else {
            throw TranslationError.renderingFailed
        }
        return output
    }

    static func pieces(
        _ boxes: [RecognizedTextBox], _ translations: [String], skippedIndices: Set<Int> = [], bitmap: ScreenBitmap
    ) -> [Piece] {
        zip(boxes, translations).enumerated().map { index, pair in
            let (box, translation) = pair
            let text = translation.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let changes = !skippedIndices.contains(index) && !text.isEmpty && translation != box.text
            let lines = box.lines.isEmpty ? [bitmap.measure(box.text, in: box.rect)] : box.lines
            return Piece(lines: lines, translation: changes ? text : nil)
        }
    }

    /// The original text color, unless it is too close to the background, which
    /// means it was measured wrong.
    private static func readable(_ foreground: RGB, on background: RGB) -> CGColor {
        guard abs(foreground.luminance - background.luminance) < 0.18 else { return foreground.cgColor }
        let black = RGB(r: 0, g: 0, b: 0), white = RGB(r: 255, g: 255, b: 255)
        return (background.luminance > 0.5 ? black : white).cgColor
    }
}

/// One label or paragraph on the screenshot.
struct Piece {
    let lines: [TextLine]
    /// Nil when the original stays.
    let translation: String?
    let ink: CGRect
    /// The longest line, which has the most reliable measurements.
    let style: TextLine
    let fontSize: CGFloat

    init(lines: [TextLine], translation: String?) {
        self.lines = lines
        self.translation = translation
        ink = lines.map(\.ink).reduce(CGRect.null) { $0.union($1) }
        style = lines.max { $0.ink.width < $1.ink.width }!
        fontSize = lines.map(\.fontSize).sorted()[lines.count / 2]
    }
}

/// Finds room for each translation: inside the same card, clear of pictures
/// and other text, on the same side as the original.
struct TextLayout {
    enum Alignment { case left, center, right }

    struct PlacedLine {
        let line: CTLine
        /// Where the line starts on its baseline, from the top left.
        let origin: CGPoint
    }

    private let bitmap: ScreenBitmap
    private let pieces: [Piece]
    private let alignments: [Alignment]
    /// Where the translations so far ended up.
    private(set) var placed: [CGRect] = []

    init(bitmap: ScreenBitmap, pieces: [Piece]) {
        self.bitmap = bitmap
        self.pieces = pieces
        alignments = pieces.indices.map { Self.alignment(of: $0, in: pieces, bitmap: bitmap) }
    }

    mutating func place(_ text: String, at index: Int, color: CGColor) -> [PlacedLine] {
        let piece = pieces[index], ink = piece.ink, alignment = alignments[index]
        let sourceSize = piece.fontSize, bold = piece.style.isBold
        let first = piece.lines[0]
        let (left, right) = span(of: index)
        let bottom = max(ink.maxY, lowestClear(below: ink, left: left, right: right, background: piece.style.background)
            - sourceSize * 0.35)

        // Letters start slightly right of where their line does, and how much
        // depends on the letter. Start where the original line did, so that
        // texts in a column still line up.
        let leftmost = piece.lines.min { $0.ink.minX < $1.ink.minX } ?? first
        let margin = min(
            max(0, SystemText.bounds(leftmost.text, size: leftmost.fontSize, bold: leftmost.isBold).minX),
            sourceSize * 0.12
        )

        let rowCount = piece.lines.map(\.rows).reduce(0, +)
        let sourcePitch: CGFloat? = rowCount > 1
            ? (piece.lines.count > 1 && piece.lines.allSatisfy { $0.rows == 1 }
                ? (piece.lines.last!.baseline - first.baseline) / CGFloat(rowCount - 1)
                : ink.height / CGFloat(rowCount))
            : nil
        let looseSpacing = min(max((sourcePitch ?? sourceSize * 1.3) / sourceSize, 1.15), 1.9)

        // Keep the original size if the text fits, and otherwise shrink it.
        let smallest = min(sourceSize, 8)
        var size = sourceSize
        while true {
            let (lines, splitsWord) = SystemText.breakLines(text, size: size, bold: bold, width: right - left, color: color)
            // A single line sits level with the original, and a paragraph
            // starts where the original started.
            let baseline = first.baseline - (sourceSize - size) * (lines.count == 1 && rowCount == 1 ? 0.35 : 0.72)
            let isLast = size <= smallest
            for spacing in [looseSpacing, 1.15] {
                let pitch = size * spacing
                let end = baseline + CGFloat(lines.count - 1) * pitch + size * 0.22
                let fits = !splitsWord && (end <= bottom || lines.count == 1
                    || (lines.count <= rowCount && pitch <= (sourcePitch ?? 0) + 0.5))
                guard fits || (isLast && spacing == 1.15) else { continue }
                let room = max(1, Int((bottom - baseline - size * 0.22) / pitch) + 1)
                let result = position(
                    fits ? lines : Array(lines.prefix(room)),
                    alignment: alignment, baseline: baseline, pitch: pitch, left: left, right: right, margin: margin, ink: ink
                )
                placed.append(CGRect(
                    x: result.map(\.extent.lowerBound).min() ?? left,
                    y: baseline - size * 0.75,
                    width: (result.map(\.extent.upperBound).max() ?? right) - (result.map(\.extent.lowerBound).min() ?? left),
                    height: CGFloat(result.count - 1) * pitch + size
                ))
                return result.map(\.line)
            }
            size = max(smallest, size * 0.96)
        }
    }

    private func position(
        _ lines: [CTLine], alignment: Alignment, baseline: CGFloat, pitch: CGFloat,
        left: CGFloat, right: CGFloat, margin: CGFloat, ink: CGRect
    ) -> [(line: PlacedLine, extent: ClosedRange<CGFloat>)] {
        let bounds = lines.map(SystemText.bounds(of:))
        return zip(lines, bounds).enumerated().map { row, item in
            let (line, box) = item
            let x: CGFloat
            switch alignment {
            case .left: x = left - margin
            case .right: x = right - box.maxX
            case .center: x = ink.midX - box.midX
            }
            let origin = CGPoint(x: x, y: baseline + CGFloat(row) * pitch)
            return (PlacedLine(line: line, origin: origin), (x + box.minX)...(x + max(box.minX, box.maxX)))
        }
    }

    // MARK: - Room

    /// How far the text may reach sideways. It keeps the margin that the
    /// original had on the other side.
    private func span(of index: Int) -> (left: CGFloat, right: CGFloat) {
        let piece = pieces[index], ink = piece.ink, size = piece.fontSize
        guard piece.style.isFlat else { return (ink.minX, ink.maxX) }
        var (left, right) = Self.clearSpan(around: ink, background: piece.style.background, bitmap: bitmap)
        let band = ink.insetBy(dx: 0, dy: -size * 0.1)

        for rect in placed where rect.maxY > band.minY && rect.minY < band.maxY {
            if rect.minX >= ink.midX { right = min(right, rect.minX) }
            if rect.maxX <= ink.midX { left = max(left, rect.maxX) }
        }
        // Share the gap with a neighbor that will grow toward this text.
        for (other, neighbor) in pieces.enumerated() where other != index && neighbor.translation != nil {
            guard neighbor.ink.maxY > band.minY, neighbor.ink.minY < band.maxY else { continue }
            if neighbor.ink.minX >= ink.maxX, alignments[other] != .left {
                right = min(right, (ink.maxX + neighbor.ink.minX) / 2)
            }
            if neighbor.ink.maxX <= ink.minX, alignments[other] != .right {
                left = max(left, (ink.minX + neighbor.ink.maxX) / 2)
            }
        }

        switch alignments[index] {
        case .left:
            let margin = min(max(ink.minX - left, size * 0.5), size * 1.5)
            return (ink.minX, max(ink.maxX, right - margin))
        case .right:
            let margin = min(max(right - ink.maxX, size * 0.5), size * 1.5)
            return (min(ink.minX, left + margin), ink.maxX)
        case .center:
            let half = max(ink.width / 2, min(ink.midX - left, right - ink.midX) - size * 0.5)
            return (ink.midX - half, ink.midX + half)
        }
    }

    private static func clearSpan(
        around ink: CGRect, background: RGB, bitmap: ScreenBitmap
    ) -> (left: CGFloat, right: CGFloat) {
        let rows = Int(ink.minY)..<Int(ink.maxY)
        // Start just outside the letters' soft edges.
        var left = Int(ink.minX) - 2, right = Int(ink.maxX) + 2
        while left > 0, bitmap.isClear(x: (left - 1)..<left, y: rows, background: background) { left -= 1 }
        while right < bitmap.width, bitmap.isClear(x: right..<(right + 1), y: rows, background: background) { right += 1 }
        return (CGFloat(max(0, left)), CGFloat(min(bitmap.width, right)))
    }

    private func lowestClear(below ink: CGRect, left: CGFloat, right: CGFloat, background: RGB) -> CGFloat {
        let columns = Int(left)..<max(Int(left) + 1, Int(right))
        var bottom = Int(ink.maxY) + 2
        while bottom < bitmap.height, bitmap.isClear(x: columns, y: bottom..<(bottom + 1), background: background) {
            bottom += 1
        }
        let limit = placed
            .filter { $0.minY >= ink.maxY && $0.maxX > left && $0.minX < right }
            .map(\.minY).min() ?? .infinity
        return min(CGFloat(bottom), limit)
    }

    // MARK: - Alignment

    private static func alignment(of index: Int, in pieces: [Piece], bitmap: ScreenBitmap) -> Alignment {
        let piece = pieces[index], ink = piece.ink, size = piece.fontSize
        if piece.lines.count > 1 {
            func spread(_ edge: (CGRect) -> CGFloat) -> CGFloat {
                let values = piece.lines.map { edge($0.ink) }
                return values.max()! - values.min()!
            }
            if spread(\.minX) <= size * 0.6 { return .left }
            return spread(\.maxX) <= size * 0.4 ? .right : .center
        }
        guard piece.style.isFlat else { return .left }

        let others = pieces.indices.filter { $0 != index }.map { pieces[$0].ink }
        let (left, right) = clearSpan(around: ink, background: piece.style.background, bitmap: bitmap)
        let leading = ink.minX - left, trailing = right - ink.maxX
        // Exactly centered, like the title of an alert above its message, even
        // if it happens to start near the same place as another text.
        if leading >= size * 0.5, abs(leading - trailing) <= size * 0.15,
           others.contains(where: { abs($0.midX - ink.midX) <= size * 0.15 }) { return .center }
        if others.contains(where: { abs($0.minX - ink.minX) <= size * 0.25 }) { return .left }
        // A value at the end of a row: "Distance ......... 6 km".
        let hasLabel = others.contains { $0.maxX <= ink.minX && $0.midY > ink.minY && $0.midY < ink.maxY }
        if hasLabel, leading >= size * 3, trailing <= size * 2 { return .right }
        if leading >= size * 0.5, abs(leading - trailing) <= size * 0.6 { return .center }
        return .left
    }
}
