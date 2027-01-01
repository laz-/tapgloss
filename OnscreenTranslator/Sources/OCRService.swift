import Foundation
import CoreGraphics
import Vision

struct OCRService: Sendable {
    func recognizeText(in cgImage: CGImage, languageHints: [String]) async throws -> [RecognizedTextBox] {
        let size = CGSize(width: cgImage.width, height: cgImage.height)
        // Pass 1: the user's full language hint list with auto-detect on.
        // Handles mixed-script UIs (Latin labels next to Thai body text, etc.).
        var combined = try await rawBoxes(
            in: cgImage,
            size: size,
            recognitionLanguages: languageHints,
            autoDetect: true
        )
        // Pass 2 (only when the hint list contains Thai or another script
        // that iOS Vision tends to miss): force a single-language request
        // with auto-detect off. On real-device iOS, Vision sometimes
        // returns a chunky multi-line observation for part of a Thai
        // paragraph and silently drops the lines between two chunks; a
        // dedicated Thai-only pass surfaces those missing lines so we can
        // merge them back in. The combined results are then deduplicated
        // by spatial + text overlap.
        let scriptFallbackHints = Set(["th-TH", "th"])
        let needsFallback = languageHints.contains { scriptFallbackHints.contains($0) }
        if needsFallback {
            let secondPass = try await rawBoxes(
                in: cgImage,
                size: size,
                recognitionLanguages: ["th-TH"],
                autoDetect: false
            )
            // Force-Thai OCR will hallucinate Thai-looking glyphs for any
            // non-Thai text it sees (a "查看翻译" Chinese UI label comes back
            // as "iTi##:" or similar garbage). Only union boxes whose text
            // actually contains Thai script — anything pure-Latin / pure-
            // Han from pass 2 is either a misread or already covered by
            // pass 1's auto-detect run.
            let thaiOnly = secondPass.filter { box in
                Self.containsThai(box.text)
                    // The dedicated Thai recognizer commonly hallucinates the
                    // signal/battery icons as Thai glyphs. The top 6% is the
                    // iPhone status-bar safe area, never page content.
                    && box.rect.minY >= size.height * 0.06
            }
            combined = Self.unionBoxes(combined, with: thaiOnly)

            // A full-height Vision request can silently omit lines from dense
            // Thai paragraphs. If either pass found a tall Thai block, rerun
            // just that vertical region as overlapping strips. The tighter
            // crops give Vision enough resolution/context to recover the
            // missing middle lines without adding several OCR passes to normal
            // product/chat screenshots.
            let tallThreshold = size.height * 0.12
            let tallThai = combined.filter {
                Self.containsThai($0.text) && $0.rect.height >= tallThreshold
            }
            if !tallThai.isEmpty {
                let regionTop = max(0, tallThai.map(\.rect.minY).min()! - 40)
                let regionBottom = min(size.height, tallThai.map(\.rect.maxY).max()! + 40)
                let tiledThai = try await tiledThaiBoxes(
                    in: cgImage,
                    imageSize: size,
                    region: regionTop..<regionBottom
                )
                if !tiledThai.isEmpty {
                    // Replace only tall Thai observations. Keeping them as
                    // well would render overlapping translations on top of the
                    // more complete tiled paragraph.
                    combined.removeAll {
                        Self.containsThai($0.text) && $0.rect.height >= tallThreshold
                    }
                    combined = Self.unionBoxes(combined, with: tiledThai)
                }
            }
        }

        // Auto-detect reads each line in one language. A Korean line that is
        // mostly Latin, "SDK(Software Development Kit)를 통", is taken for
        // English: its Hangul comes back as "= 5", or the line is missing.
        // Korean with auto-detect off reads both, and so does Japanese.
        for (language, isPresent, isLetter) in [
            ("ko-KR", Self.isHangul, Self.isHangul), ("ja-JP", Self.isKana, Self.isJapanese)
        ] where combined.contains(where: { $0.text.unicodeScalars.contains(where: isPresent) }) {
            let single = try await rawBoxes(
                in: cgImage,
                size: size,
                recognitionLanguages: [language, "en-US"],
                autoDetect: false
            )
            combined = Self.restoringLetters(where: isLetter, in: combined, from: single)
        }

        let deduped = Self.deduplicate(combined)
        let columnIds = Self.assignColumns(deduped, canvasWidth: size.width)
        let horizontallyMerged = Self.mergeAdjacent(deduped, columnIds: columnIds)
        guard let bitmap = ScreenBitmap(cgImage) else { return horizontallyMerged }
        return ParagraphMerger.merge(
            horizontallyMerged.map { bitmap.measure($0.text, in: $0.rect) },
            confidences: horizontallyMerged.map(\.confidence)
        )
    }

    /// OCR a dense Thai vertical region as overlapping horizontal strips and
    /// convert each crop-local rectangle back to full-image coordinates.
    private func tiledThaiBoxes(
        in cgImage: CGImage,
        imageSize: CGSize,
        region: Range<CGFloat>
    ) async throws -> [RecognizedTextBox] {
        let tileHeight = min(max(imageSize.height * 0.24, 420), 720)
        let overlap = min(120, tileHeight * 0.2)
        let step = max(1, tileHeight - overlap)
        var y = region.lowerBound
        var boxes: [RecognizedTextBox] = []

        while y < region.upperBound {
            let bottom = min(region.upperBound, y + tileHeight)
            let cropRect = CGRect(
                x: 0,
                y: floor(y),
                width: imageSize.width,
                height: ceil(bottom - y)
            ).intersection(CGRect(origin: .zero, size: imageSize))
            guard cropRect.height > 0, let crop = cgImage.cropping(to: cropRect) else {
                break
            }
            let localSize = CGSize(width: crop.width, height: crop.height)
            let local = try await rawBoxes(
                in: crop,
                size: localSize,
                recognitionLanguages: ["th-TH"],
                autoDetect: false
            )
            for box in local where Self.containsThai(box.text) {
                let offset = CGPoint(x: cropRect.minX, y: cropRect.minY)
                boxes.append(RecognizedTextBox(
                    id: box.id,
                    text: box.text,
                    confidence: box.confidence,
                    rect: box.rect.offsetBy(dx: offset.x, dy: offset.y)
                ))
            }
            if bottom >= region.upperBound { break }
            y += step
        }
        return Self.deduplicate(boxes)
    }

    /// Run a single Vision OCR pass and return the post-filter raw boxes.
    /// Multi-pass callers union results before deduplication / merging.
    private func rawBoxes(
        in cgImage: CGImage,
        size: CGSize,
        recognitionLanguages: [String],
        autoDetect: Bool
    ) async throws -> [RecognizedTextBox] {
        try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let observations = (request.results as? [VNRecognizedTextObservation]) ?? []
                let candidates = observations.compactMap { $0.topCandidates(1).first }
                let medianConfidence = Self.median(candidates.map { $0.confidence })
                let confidenceFloor = max(Float(0.10), medianConfidence * 0.3)

                let boxes = observations.compactMap { observation -> RecognizedTextBox? in
                    guard let candidate = observation.topCandidates(1).first,
                          candidate.confidence >= confidenceFloor else {
                        return nil
                    }
                    let rect = Self.pixelRect(from: observation.boundingBox, imageSize: size)
                    guard rect.width > 8, rect.height > 6 else { return nil }
                    let trimmed = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
                    let letterDigitCount = trimmed.unicodeScalars.filter {
                        CharacterSet.letters.contains($0) || CharacterSet.decimalDigits.contains($0)
                    }.count
                    if trimmed.count <= 3, letterDigitCount * 2 < trimmed.count {
                        return nil
                    }
                    return RecognizedTextBox(
                        text: candidate.string,
                        confidence: candidate.confidence,
                        rect: rect.integral
                    )
                }
                continuation.resume(returning: boxes)
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = autoDetect
            if !recognitionLanguages.isEmpty {
                request.recognitionLanguages = recognitionLanguages
            }
            // Reading takes seconds and blocks its thread, which async code
            // must not do: with a few screens at once everything would hang.
            DispatchQueue.global(qos: .userInitiated).async {
                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Merge boxes from two OCR passes. Keep all boxes from `primary`; from
    /// `secondary`, only add boxes that don't already heavily overlap with a
    /// primary box. The forced-language pass hallucinates Thai glyphs over
    /// Japanese and keyboard text, so spatially covered observations must stay
    /// owned by the auto-detected primary pass. Dense Thai paragraphs use the
    /// tiled replacement path above instead of relying on overlapping boxes.
    private static func unionBoxes(
        _ primary: [RecognizedTextBox],
        with secondary: [RecognizedTextBox]
    ) -> [RecognizedTextBox] {
        var combined = primary
        for box in secondary {
            let alreadyCovered = primary.contains { existing in
                overlapRatio(existing.rect, box.rect) > 0.6
            }
            if !alreadyCovered {
                combined.append(box)
            }
        }
        return combined
    }

    /// Takes over lines from a single-language pass whose Hangul or Japanese the
    /// first pass lost. That pass also finds such letters in icons and other
    /// languages, so a line must be next to one of its size in that language,
    /// and must otherwise say the same as the first pass did or, where that saw
    /// nothing, be long.
    private static func restoringLetters(
        where isLetter: (Unicode.Scalar) -> Bool,
        in primary: [RecognizedTextBox],
        from single: [RecognizedTextBox]
    ) -> [RecognizedTextBox] {
        func hasLetters(_ text: String) -> Bool { text.unicodeScalars.contains(where: isLetter) }
        var result = primary
        for line in single where hasLetters(line.text) {
            let isInParagraph = primary.contains { other in
                let heights = [line.rect.height, other.rect.height]
                let gap = max(line.rect.minY, other.rect.minY) - min(line.rect.maxY, other.rect.maxY)
                return hasLetters(other.text)
                    && heights.min()! >= heights.max()! * 0.6
                    && gap <= heights.max()! * 1.2
                    && min(line.rect.maxX, other.rect.maxX) > max(line.rect.minX, other.rect.minX)
            }
            let covered = result.filter { overlapRatio($0.rect, line.rect) > 0.5 }
            guard isInParagraph, !covered.contains(where: { hasLetters($0.text) }) else { continue }
            let isSameLine = covered.isEmpty
                ? line.rect.width >= line.rect.height * 4
                : textSimilarity(covered.map(\.text).joined(separator: " "), line.text) > 0.5
            guard isSameLine else { continue }
            result.removeAll { box in covered.contains { $0.id == box.id } }
            result.append(line)
        }
        return result
    }

    private static func isHangul(_ scalar: Unicode.Scalar) -> Bool {
        (0xAC00...0xD7A3).contains(scalar.value)
    }

    private static func isKana(_ scalar: Unicode.Scalar) -> Bool {
        (0x3041...0x3096).contains(scalar.value) || (0x30A1...0x30FA).contains(scalar.value)
    }

    private static func isJapanese(_ scalar: Unicode.Scalar) -> Bool {
        isKana(scalar) || (0x4E00...0x9FFF).contains(scalar.value)
    }

    private static func containsThai(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x0E00...0x0E7F).contains($0.value) }
    }

    // MARK: - Deduplication

    /// Two boxes are duplicates if they cover almost the same area AND their
    /// texts overlap heavily — that's the signature of Vision returning
    /// multiple candidates for the same glyphs. A small badge inside a larger
    /// card title looks like a near-100% area-overlap *with different text*
    /// and must be kept.
    private static func deduplicate(_ boxes: [RecognizedTextBox]) -> [RecognizedTextBox] {
        let sorted = boxes.sorted { lhs, rhs in
            if lhs.text.count != rhs.text.count { return lhs.text.count > rhs.text.count }
            return lhs.confidence > rhs.confidence
        }
        var kept: [RecognizedTextBox] = []
        for box in sorted {
            let conflicts = kept.contains { other in
                let area = overlapRatio(box.rect, other.rect)
                guard area > 0.85 else { return false }
                return Self.textSimilarity(box.text, other.text) > 0.5
            }
            if !conflicts { kept.append(box) }
        }
        return kept
    }

    // MARK: - Column detection

    /// Detect column layout by clustering box left-edges. Returns a column id
    /// per box index. Single-column screenshots get all zeros; grids (2-, 3-,
    /// n-column product/menu layouts) get distinct ids so mergeAdjacent
    /// won't fuse adjacent-but-different cards' text.
    private static func assignColumns(_ boxes: [RecognizedTextBox], canvasWidth: CGFloat) -> [Int] {
        guard boxes.count >= 6 else { return Array(repeating: 0, count: boxes.count) }
        // Cluster `minX` values. Same-column entries share a left margin
        // within a few pixels; new columns start at minX gaps of ≥ 10% of
        // canvas width (UI grids usually leave at least a 100 px gutter on
        // a 1206-wide screen).
        let minClusterGap = max(canvasWidth * 0.1, 40)
        let sortedMinX = boxes.map(\.rect.minX).sorted()
        var clusterRepresentatives: [CGFloat] = [sortedMinX[0]]
        for x in sortedMinX.dropFirst() {
            if x - clusterRepresentatives.last! > minClusterGap {
                clusterRepresentatives.append(x)
            }
        }
        guard clusterRepresentatives.count >= 2 else {
            return Array(repeating: 0, count: boxes.count)
        }
        // First pass: assign every box to the nearest cluster representative.
        func nearest(_ minX: CGFloat, in reps: [CGFloat]) -> Int {
            var bestIndex = 0
            var bestDistance = abs(minX - reps[0])
            for i in 1..<reps.count {
                let d = abs(minX - reps[i])
                if d < bestDistance {
                    bestDistance = d
                    bestIndex = i
                }
            }
            return bestIndex
        }
        let initialIds = boxes.map { nearest($0.rect.minX, in: clusterRepresentatives) }
        var memberCount = Array(repeating: 0, count: clusterRepresentatives.count)
        for id in initialIds { memberCount[id] += 1 }
        // Drop singleton "columns" — they almost always come from one stray
        // header / chip element (the "Muk" username at x=346, the back
        // chevron, etc.), not a real content column. Re-snap those boxes to
        // the nearest column that DID survive the singleton filter so they
        // can still merge with neighbours in same-row passes.
        let validClusters = clusterRepresentatives.enumerated().compactMap { idx, rep in
            memberCount[idx] >= 2 ? rep : nil
        }
        guard validClusters.count >= 2 else {
            return Array(repeating: 0, count: boxes.count)
        }
        return boxes.map { nearest($0.rect.minX, in: validClusters) }
    }

    // MARK: - Same-row merge

    /// Merge boxes that look like fragments of the same line — overlap
    /// vertically, similar height, small horizontal gap, same column, same
    /// language. The thresholds are computed from the screenshot's own
    /// statistics (median inter-box horizontal gap) so dense menus and large
    /// headlines both work without re-tuning.
    private static func mergeAdjacent(_ boxes: [RecognizedTextBox], columnIds: [Int]) -> [RecognizedTextBox] {
        guard boxes.count > 1 else { return boxes }

        // Pair indices with their column ids, sort by row order.
        let indexed = boxes.indices.map { ($0, boxes[$0], columnIds[$0]) }
        let sorted = indexed.sorted { lhs, rhs in
            if abs(lhs.1.rect.midY - rhs.1.rect.midY) > min(lhs.1.rect.height, rhs.1.rect.height) * 0.6 {
                return lhs.1.rect.midY < rhs.1.rect.midY
            }
            return lhs.1.rect.minX < rhs.1.rect.minX
        }

        let medianGap = Self.medianHorizontalGap(boxes)
        let languages: [String?] = sorted.map { LanguageDetector.detect($0.1.text) }

        var merged: [RecognizedTextBox] = []
        var mergedLanguages: [String?] = []
        var mergedColumns: [Int] = []
        for (sortIndex, entry) in sorted.enumerated() {
            let (_, box, column) = entry
            let lang = languages[sortIndex]
            guard let last = merged.last else {
                merged.append(box)
                mergedLanguages.append(lang)
                mergedColumns.append(column)
                continue
            }
            let lastLang = mergedLanguages.last ?? nil
            let lastColumn = mergedColumns.last ?? column
            // Same-column requirement keeps grid layouts from fusing across
            // cards. Bypass it when the two boxes look like an OCR-split-
            // artifact pair (one is a ≤3-char fragment vertically contained
            // in the other) — that's a strong same-row-same-line signal that
            // overrides the coarser column geometry, which otherwise
            // misclassifies the larger fragment because its leftmost glyph
            // sits past the column's natural left margin.
            let trimmedLast = last.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedBox = box.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let lastInsideBox = last.rect.minY >= box.rect.minY && last.rect.maxY <= box.rect.maxY && last.rect.height < box.rect.height
            let boxInsideLast = box.rect.minY >= last.rect.minY && box.rect.maxY <= last.rect.maxY && box.rect.height < last.rect.height
            let artifactMerge = (lastInsideBox && trimmedLast.count <= 3) || (boxInsideLast && trimmedBox.count <= 3)
            let canConsiderMerge = column == lastColumn || artifactMerge
            if canConsiderMerge,
               Self.shouldMerge(last, box, medianGap: medianGap, lastLang: lastLang, candidateLang: lang) {
                let union = last.rect.union(box.rect)
                merged[merged.count - 1] = RecognizedTextBox(
                    id: last.id,
                    text: last.text + " " + box.text,
                    confidence: min(last.confidence, box.confidence),
                    rect: union.integral
                )
                if lastLang == nil {
                    mergedLanguages[mergedLanguages.count - 1] = lang
                }
            } else {
                merged.append(box)
                mergedLanguages.append(lang)
                mergedColumns.append(column)
            }
        }
        return merged
    }

    private static func shouldMerge(
        _ a: RecognizedTextBox,
        _ b: RecognizedTextBox,
        medianGap: CGFloat,
        lastLang: String?,
        candidateLang: String?
    ) -> Bool {
        let avgHeight = (a.rect.height + b.rect.height) / 2
        guard avgHeight > 0 else { return false }
        // Vertical projection overlap: same row if ranges share ≥ 50% of the
        // shorter box's height. Robust to descenders, subscripts, tone marks.
        let vOverlap = min(a.rect.maxY, b.rect.maxY) - max(a.rect.minY, b.rect.minY)
        let shorter = min(a.rect.height, b.rect.height)
        guard shorter > 0, vOverlap >= shorter * 0.5 else { return false }
        // Detect the "OCR-split-artifact" pattern up front: Vision sometimes
        // chops a single visual line at an inline emoji into a short ≤3-char
        // fragment that sits fully inside the vertical range of the rest of
        // the line ("ดาว 😊 เราดีใจ..."). The fragment is much shorter than
        // its sibling, so the standard height-ratio / line-gap heuristics
        // both block the merge — neither matches its natural same-row
        // semantics. Bypass both for this case.
        let trimmedA = a.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedB = b.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let aInsideB = a.rect.minY >= b.rect.minY && a.rect.maxY <= b.rect.maxY && a.rect.height < b.rect.height
        let bInsideA = b.rect.minY >= a.rect.minY && b.rect.maxY <= a.rect.maxY && b.rect.height < a.rect.height
        let aIsSplitFragment = aInsideB && trimmedA.count <= 3
        let bIsSplitFragment = bInsideA && trimmedB.count <= 3
        let isOcrSplitArtifact = aIsSplitFragment || bIsSplitFragment

        // Similar font size: heights within 50% of each other.
        let heightRatio = min(a.rect.height, b.rect.height) / max(a.rect.height, b.rect.height)
        if !isOcrSplitArtifact {
            guard heightRatio >= 0.5 else { return false }
        }
        // Horizontal gap: tolerate up to 2× the screenshot's median inter-box
        // gap, with a small per-pair floor so single-row screenshots still
        // merge sensibly. Cap at ~1.2× line height for normal text — tab-bar
        // dividers and column gaps usually exceed that. The OCR-split case
        // gets a much wider allowance to swallow the emoji gap.
        let gap = b.rect.minX - a.rect.maxX
        // For OCR-split-artifact merges (emoji breaking one line into pieces),
        // the gap is the rendered width of the emoji — usually ≤ 1.5 line
        // heights. Anything wider is almost certainly a different element
        // entirely (the artifact rule is dangerous because it also bypasses
        // the column gate, so a "PEPSIMEGA" sticker in one card could
        // otherwise merge with "งสุด" 237 px away in a different card on
        // the same row).
        let upperBound = isOcrSplitArtifact
            ? avgHeight * 2.0
            : min(max(medianGap * 2, avgHeight * 0.6), avgHeight * 1.2)
        guard gap >= -avgHeight * 0.3, gap <= upperBound else { return false }
        // NB: we intentionally do NOT require same language here. Mixed-script
        // lines are the common case for chat / app UI ("ร้าน Saver" or
        // "KFC - Wachirathamsatit"); enforcing same-language splits a single
        // visual line into fragments that the translator then handles in
        // isolation — exactly the symptom we're trying to remove. Language
        // matching is still enforced for vertical paragraph merging.
        _ = lastLang
        _ = candidateLang
        return true
    }

    // MARK: - Statistics helpers

    private static func median<T: Comparable & BinaryFloatingPoint>(_ values: [T]) -> T {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }

    private static func medianHorizontalGap(_ boxes: [RecognizedTextBox]) -> CGFloat {
        guard boxes.count >= 2 else { return 0 }
        // Collect gaps between boxes that share a row (vertical overlap ≥ 50%).
        var gaps: [CGFloat] = []
        let byMidY = boxes.sorted { $0.rect.midY < $1.rect.midY }
        for i in 0..<byMidY.count {
            for j in (i + 1)..<byMidY.count {
                let a = byMidY[i], b = byMidY[j]
                if b.rect.midY - a.rect.midY > max(a.rect.height, b.rect.height) {
                    break
                }
                let vOverlap = min(a.rect.maxY, b.rect.maxY) - max(a.rect.minY, b.rect.minY)
                let shorter = min(a.rect.height, b.rect.height)
                guard shorter > 0, vOverlap >= shorter * 0.5 else { continue }
                let gap = abs(b.rect.minX - a.rect.maxX)
                if gap < shorter * 6 {
                    gaps.append(gap)
                }
            }
        }
        guard !gaps.isEmpty else { return 0 }
        return median(gaps)
    }

    private static func textSimilarity(_ a: String, _ b: String) -> Double {
        func normalizedScalars(_ text: String) -> [UInt32] {
            text.lowercased().unicodeScalars.compactMap {
                CharacterSet.alphanumerics.contains($0) ? $0.value : nil
            }
        }
        func trigrams(_ values: [UInt32]) -> Set<String> {
            guard values.count >= 3 else {
                return Set(values.map(String.init))
            }
            return Set((0...(values.count - 3)).map {
                "\(values[$0]):\(values[$0 + 1]):\(values[$0 + 2])"
            })
        }

        let setA = trigrams(normalizedScalars(a))
        let setB = trigrams(normalizedScalars(b))
        let smaller = min(setA.count, setB.count)
        guard smaller > 0 else { return 0 }
        // Use overlap relative to the shorter text: an OCR line contained in
        // a paragraph is a duplicate even though the paragraph has many more
        // trigrams, while two unrelated Thai lines no longer look similar
        // merely because they use the same alphabet.
        return Double(setA.intersection(setB).count) / Double(smaller)
    }

    // MARK: - Geometry helpers

    private static func overlapRatio(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let intersection = a.intersection(b)
        guard !intersection.isNull, intersection.width > 0, intersection.height > 0 else {
            return 0
        }
        let intersectionArea = intersection.width * intersection.height
        let smallerArea = min(a.width * a.height, b.width * b.height)
        guard smallerArea > 0 else { return 0 }
        return intersectionArea / smallerArea
    }

    private static func pixelRect(from normalizedRect: CGRect, imageSize: CGSize) -> CGRect {
        CGRect(
            x: normalizedRect.minX * imageSize.width,
            y: (1 - normalizedRect.maxY) * imageSize.height,
            width: normalizedRect.width * imageSize.width,
            height: normalizedRect.height * imageSize.height
        )
    }
}
