import Foundation

/// The status bar's wording, kept free of AppKit so storage tests can cover it.
/// Counts are user-perceived characters; very long spans fall back to UTF-16 units to stay cheap.
enum StatusText {
    /// Beyond this many UTF-16 units, counting grapheme clusters would stall typing on huge notes.
    static let exactCountLimit = 200_000

    static func position(source: NSString, lines: LogicalLines, selections: [NSRange]) -> String {
        guard let primary = selections.first, NSMaxRange(primary) <= source.length else { return "" }
        let line = lines.line(at: primary.location)
        let lineStart = lines.starts[line]
        let column = characters(source, NSRange(location: lineStart, length: primary.location - lineStart)) + 1
        var text = "Ln \(format(line + 1)), Col \(format(column))"
        let selected = selections.filter { $0.length > 0 && NSMaxRange($0) <= source.length }
        guard !selected.isEmpty else { return text }
        let total = selected.reduce(0) { $0 + characters(source, $1) }
        let unit = total == 1 ? "char" : "chars"
        if selected.count > 1 {
            text += " · \(format(selected.count)) selections (\(format(total)) \(unit))"
        } else {
            // A selection that ends right after a line break does not reach into the next line.
            let lastLine = lines.line(at: max(primary.location, NSMaxRange(primary) - 1))
            let spanned = lastLine - line + 1
            text += " · \(format(total)) \(unit)" + (spanned > 1 ? ", \(format(spanned)) lines" : "") + " selected"
        }
        return text
    }

    /// Occurrence preview counts, matching the ranges ⇧⌘D would select.
    static func occurrences(total: Int, selected: Int) -> String {
        guard total > 1 else { return "" }
        return selected > 1 ? "\(format(selected)) of \(format(total)) occurrences" : "\(format(total)) occurrences"
    }

    static func characters(_ source: NSString, _ range: NSRange) -> Int {
        guard range.length > 0 else { return 0 }
        guard range.length <= exactCountLimit else { return range.length }
        return source.substring(with: range).count
    }

    private static let formatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter
    }()
    static func format(_ value: Int) -> String { formatter.string(from: NSNumber(value: value)) ?? String(value) }
}
