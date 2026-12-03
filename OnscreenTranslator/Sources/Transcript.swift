import CoreGraphics

/// Plain-text version of a screen, for copy and paste.
enum Transcript {
    /// Joins `texts` (aligned with `rects`, top-left origin) in reading order:
    /// pieces sharing a visual row become one line, ordered left to right.
    static func make(rects: [CGRect], texts: [String]) -> String {
        let items = zip(rects, texts).sorted { $0.0.midY < $1.0.midY }
        var rows: [[(CGRect, String)]] = []
        for item in items {
            if let anchor = rows.last?.first?.0,
               item.0.midY - anchor.midY < min(anchor.height, item.0.height) * 0.5 {
                rows[rows.count - 1].append(item)
            } else {
                rows.append([item])
            }
        }
        return rows
            .map { row in
                row.sorted { $0.0.minX < $1.0.minX }.map(\.1).joined(separator: " ")
            }
            .joined(separator: "\n")
    }
}
