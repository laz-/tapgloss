import CoreGraphics
import Foundation

struct RGB: Codable, Equatable, Sendable {
    var r: Int, g: Int, b: Int

    /// Largest difference in any channel.
    func distance(to other: RGB) -> Int {
        max(abs(r - other.r), abs(g - other.g), abs(b - other.b))
    }

    var luminance: CGFloat {
        (0.2126 * CGFloat(r) + 0.7152 * CGFloat(g) + 0.0722 * CGFloat(b)) / 255
    }

    var cgColor: CGColor {
        CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    }
}

/// A screenshot's pixels as plain sRGB bytes, whatever format it came in.
/// Coordinates start at the top left.
final class ScreenBitmap {
    /// Two pixels this close count as the same background.
    static let tolerance = 14

    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init?(_ image: CGImage) {
        let width = image.width, height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn, width > 0, height > 0 else { return nil }
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    func pixel(_ x: Int, _ y: Int) -> RGB {
        let i = (y * width + x) * 4
        return RGB(r: Int(bytes[i]), g: Int(bytes[i + 1]), b: Int(bytes[i + 2]))
    }

    /// Whether (nearly) every pixel in the area is the background color.
    func isClear(x: Range<Int>, y: Range<Int>, background: RGB) -> Bool {
        let x = x.clamped(to: 0..<width), y = y.clamped(to: 0..<height)
        var misses = 0
        let allowed = x.count * y.count / 100
        for row in y {
            for column in x where pixel(column, row).distance(to: background) > Self.tolerance {
                misses += 1
                if misses > allowed { return false }
            }
        }
        return true
    }

    // MARK: - Erasing a line of text

    /// The area of `line` without its letters. Only pixels on and right around
    /// the letters change. They blend between the nearest background on either
    /// side, so a shadow or a gentle gradient behind the text carries on.
    func erasing(_ line: TextLine) -> (rect: CGRect, image: CGImage)? {
        let halo = max(3, Int(line.fontSize * 0.08))
        let area = line.ink.insetBy(dx: CGFloat(-2 * halo), dy: CGFloat(-halo)).integral
            .intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard area.width >= 1, area.height >= 1 else { return nil }
        let left = Int(area.minX), top = Int(area.minY), columns = Int(area.width), rows = Int(area.height)

        // Letters, grown by `halo` in both directions to take in their soft edges.
        func grown(_ marks: [Bool], count: Int) -> [Bool] {
            var result = [Bool](repeating: false, count: count)
            for (index, marked) in marks.enumerated() where marked {
                for near in max(0, index - halo)...min(count - 1, index + halo) { result[near] = true }
            }
            return result
        }
        // A shadow is a little off the background color too. Letters also stand
        // out from the background right next to them in the same row.
        let block = max(1, Int(line.fontSize))
        var covered = [[Bool]]()
        for y in 0..<rows {
            let row = (0..<columns).map { pixel(left + $0, top + y) }
            let contrast = row.map { $0.distance(to: line.foreground) }
            let isNear = row.map { $0.distance(to: line.background) <= Self.tolerance * 3 }
            let clearest = stride(from: 0, to: columns, by: block).map { start in
                (start..<min(columns, start + block)).filter { isNear[$0] }.map { contrast[$0] }.max() ?? 0
            }
            covered.append(grown((0..<columns).map { x in
                let blocks = max(0, x / block - 1)...min(clearest.count - 1, x / block + 1)
                return !isNear[x] || clearest[blocks].max()! - contrast[x] > Self.tolerance
            }, count: columns))
        }
        for x in 0..<columns {
            for (y, marked) in grown(covered.map { $0[x] }, count: rows).enumerated() { covered[y][x] = marked }
        }

        var output = [UInt8](repeating: 255, count: columns * rows * 4)
        for y in 0..<rows {
            var x = 0
            while x < columns {
                let start = x
                while x < columns, covered[y][x] { x += 1 }
                if x > start {
                    let before = start > 0 ? pixel(left + start - 1, top + y) : nil
                    let after = x < columns ? pixel(left + x, top + y) : nil
                    let from = before ?? after ?? line.background, to = after ?? before ?? line.background
                    for column in start..<x {
                        let share = Double(column - start + 1) / Double(x - start + 1)
                        func blend(_ a: Int, _ b: Int) -> UInt8 { UInt8((Double(a) + Double(b - a) * share).rounded()) }
                        let i = (y * columns + column) * 4
                        output[i] = blend(from.r, to.r)
                        output[i + 1] = blend(from.g, to.g)
                        output[i + 2] = blend(from.b, to.b)
                    }
                }
                if x < columns {
                    let clean = pixel(left + x, top + y), i = (y * columns + x) * 4
                    output[i] = UInt8(clean.r)
                    output[i + 1] = UInt8(clean.g)
                    output[i + 2] = UInt8(clean.b)
                    x += 1
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(output) as CFData), let image = CGImage(
            width: columns, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: columns * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ) else { return nil }
        return (area, image)
    }

    // MARK: - Measuring a line of text

    /// What the pixels in `rect`, where `text` was read, say about how it looks.
    func measure(_ text: String, in rect: CGRect) -> TextLine {
        let canvas = CGRect(x: 0, y: 0, width: width, height: height)
        let area = rect.integral.intersection(canvas)
        guard area.width >= 2, area.height >= 2 else {
            return TextLine(unmeasured: text, rect: rect)
        }
        let xs = Int(area.minX)..<Int(area.maxX), ys = Int(area.minY)..<Int(area.maxY)

        let (background, share) = dominantColor(xs, ys)
        guard share >= 0.4 else { return measureOnPicture(text, xs, ys, mostCommon: background) }
        // The color of the strokes themselves, without their soft edges: the
        // pixels furthest from the background.
        var histogram = [Int](repeating: 0, count: 256)
        for y in ys { for x in xs { histogram[pixel(x, y).distance(to: background)] += 1 } }
        let contrast = Self.percentile(0.9, of: histogram, from: 25)
        guard contrast > 0 else { return TextLine(unmeasured: text, rect: area, background: background) }
        let foreground = average(xs, ys) { $0.distance(to: background) >= contrast * 85 / 100 } ?? background

        guard let ink = inkBounds(xs, ys, background, max(24, contrast * 35 / 100)) else {
            return TextLine(unmeasured: text, rect: area, foreground: foreground, background: background)
        }

        let cleaned = hasBullet(ink, background, contrast) ? text : Self.withoutBullet(text)
        let stem = strokeWidth(ink, background, contrast)
        let regular = SystemText.estimate(cleaned, ink: ink, bold: false)
        // Bold strokes are about 0.14 of the text size and regular ones 0.08.
        let bold = stem / regular.size > 0.112
        let (size, rows) = bold ? SystemText.estimate(cleaned, ink: ink, bold: true) : regular
        let top = rows > 1 ? size * 0.75 : SystemText.bounds(cleaned, size: size, bold: bold).maxY
        return TextLine(
            text: cleaned,
            rect: area,
            ink: ink,
            baseline: ink.minY + top,
            fontSize: size,
            rows: rows,
            isBold: bold,
            foreground: foreground,
            background: background,
            isFlat: true
        )
    }

    /// On a photo or a busy picture shapes can't be measured. What surrounds the
    /// text is the background, and the most common color inside is the text if
    /// it stands out from that.
    private func measureOnPicture(_ text: String, _ xs: Range<Int>, _ ys: Range<Int>, mostCommon: RGB) -> TextLine {
        let margin = 4
        let above = max(0, ys.lowerBound - margin)..<ys.lowerBound
        let below = ys.upperBound..<min(height, ys.upperBound + margin)
        let around = [above, below].filter { !$0.isEmpty }.compactMap { average(xs, $0) { _ in true } }
        let background = around.isEmpty ? mostCommon : RGB(
            r: around.map(\.r).reduce(0, +) / around.count,
            g: around.map(\.g).reduce(0, +) / around.count,
            b: around.map(\.b).reduce(0, +) / around.count
        )
        let black = RGB(r: 0, g: 0, b: 0), white = RGB(r: 255, g: 255, b: 255)
        let foreground = abs(mostCommon.luminance - background.luminance) >= 0.35
            ? mostCommon : (background.luminance > 0.5 ? black : white)
        let rect = CGRect(x: xs.lowerBound, y: ys.lowerBound, width: xs.count, height: ys.count)
        return TextLine(unmeasured: text, rect: rect, foreground: foreground, background: background)
    }

    private func dominantColor(_ xs: Range<Int>, _ ys: Range<Int>) -> (color: RGB, share: Double) {
        func bucket(_ p: RGB) -> Int { (p.r >> 3) << 10 | (p.g >> 3) << 5 | (p.b >> 3) }
        var counts = [Int](repeating: 0, count: 1 << 15)
        for y in ys { for x in xs { counts[bucket(pixel(x, y))] += 1 } }
        let top = counts.indices.max { counts[$0] < counts[$1] } ?? 0
        let color = average(xs, ys) { bucket($0) == top } ?? RGB(r: 255, g: 255, b: 255)
        var near = 0
        for y in ys { for x in xs where pixel(x, y).distance(to: color) <= Self.tolerance { near += 1 } }
        return (color, Double(near) / Double(xs.count * ys.count))
    }

    private func average(_ xs: Range<Int>, _ ys: Range<Int>, where matches: (RGB) -> Bool) -> RGB? {
        var r = 0, g = 0, b = 0, count = 0
        for y in ys {
            for x in xs {
                let p = pixel(x, y)
                guard matches(p) else { continue }
                r += p.r; g += p.g; b += p.b; count += 1
            }
        }
        guard count > 0 else { return nil }
        return RGB(
            r: (r + count / 2) / count,
            g: (g + count / 2) / count,
            b: (b + count / 2) / count
        )
    }

    private static func percentile(_ fraction: Double, of histogram: [Int], from start: Int) -> Int {
        let total = histogram[start...].reduce(0, +)
        guard total > 0 else { return 0 }
        var seen = 0
        for value in start..<histogram.count {
            seen += histogram[value]
            if Double(seen) >= Double(total) * fraction { return value }
        }
        return histogram.count - 1
    }

    /// The tight box around the letters. Vision's own box can be loose, or cut
    /// into the letters, so this grows while an edge still touches them.
    private func inkBounds(_ xs: Range<Int>, _ ys: Range<Int>, _ background: RGB, _ threshold: Int) -> CGRect? {
        func isInk(_ x: Int, _ y: Int) -> Bool { pixel(x, y).distance(to: background) >= threshold }
        var minX = Int.max, maxX = Int.min, minY = Int.max, maxY = Int.min
        for y in ys {
            let columns = xs.filter { isInk($0, y) }
            // A full-width row is a divider or the edge of a card.
            guard let first = columns.first, let last = columns.last,
                  columns.count * 100 < xs.count * 97 else { continue }
            minX = min(minX, first); maxX = max(maxX, last)
            minY = min(minY, y); maxY = max(maxY, y)
        }
        guard minX <= maxX, minY <= maxY else { return nil }
        let room = ys.count / 4
        let top = max(0, minY - room), bottom = min(height - 1, maxY + room)
        let left = max(0, minX - room), right = min(width - 1, maxX + room)
        if minY == ys.lowerBound { while minY > top, (minX...maxX).contains(where: { isInk($0, minY - 1) }) { minY -= 1 } }
        if maxY == ys.upperBound - 1 { while maxY < bottom, (minX...maxX).contains(where: { isInk($0, maxY + 1) }) { maxY += 1 } }
        if minX == xs.lowerBound { while minX > left, (minY...maxY).contains(where: { isInk(minX - 1, $0) }) { minX -= 1 } }
        if maxX == xs.upperBound - 1 { while maxX < right, (minY...maxY).contains(where: { isInk(maxX + 1, $0) }) { maxX += 1 } }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    /// Typical width of a letter's strokes, from horizontal runs of ink. Soft
    /// edge pixels count in part.
    private func strokeWidth(_ ink: CGRect, _ background: RGB, _ contrast: Int) -> CGFloat {
        var runs: [CGFloat] = []
        for y in Int(ink.minY)..<Int(ink.maxY) {
            var run: CGFloat = 0, peak: CGFloat = 0
            for x in Int(ink.minX)...Int(ink.maxX) {
                let ends = x == Int(ink.maxX)
                let cover = ends ? 0 : min(1, CGFloat(pixel(x, y).distance(to: background)) / CGFloat(contrast))
                if cover > 0.15 {
                    run += cover
                    peak = max(peak, cover)
                } else if run > 0 {
                    if peak > 0.6 { runs.append(run) }
                    run = 0
                    peak = 0
                }
            }
        }
        guard !runs.isEmpty else { return 0 }
        runs.sort()
        return runs[runs.count * 2 / 5]
    }

    // MARK: - Bullets

    private static let bullets: Set<Character> = ["•", "·", "・", "●", "▪", "◦"]

    /// Vision sometimes reads a bullet that isn't on the screen.
    private static func withoutBullet(_ text: String) -> String {
        guard let first = text.first, bullets.contains(first) else { return text }
        let rest = text.dropFirst().trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? text : rest
    }

    /// A real bullet is a small mark with a gap after it.
    private func hasBullet(_ ink: CGRect, _ background: RGB, _ contrast: Int) -> Bool {
        let rows = Int(ink.minY)..<Int(ink.maxY)
        var top = Int.max, bottom = Int.min
        for x in Int(ink.minX)..<Int(ink.maxX) {
            let marked = rows.filter { pixel(x, $0).distance(to: background) >= max(24, contrast * 35 / 100) }
            guard let first = marked.first, let last = marked.last else { break }
            top = min(top, first)
            bottom = max(bottom, last)
        }
        return top <= bottom && CGFloat(bottom - top + 1) < ink.height * 0.55
    }
}
