import Foundation

/// One change between two versions of a note: the `old` characters became the `new` ones.
struct SyntaxEdit: Equatable {
    let old: NSRange
    let new: NSRange
}

/// Character-level differences between two versions of a note, so colors computed for the old
/// text can be carried onto the new text before it is analyzed again. Multi-caret typing, moving
/// lines and Replace All rewrite one large span whose contents barely change; a plain
/// replaced-range would lose every color inside it.
enum SyntaxDiff {
    /// Edits turning `old` into `new`, ordered and non-overlapping. Past `limit` changed
    /// characters (inserted plus removed), or past a fixed amount of work, it returns nil.
    static func edits(from old: String, to new: String, limit: Int) -> [SyntaxEdit]? {
        let a = old as NSString, b = new as NSString
        let (prefix, suffix) = affixes(a, b)
        let n = a.length - prefix - suffix, m = b.length - prefix - suffix
        if n == 0 && m == 0 { return [] }
        if n == 0 || m == 0 {
            guard n + m <= limit else { return nil }
            return [SyntaxEdit(old: NSRange(location: prefix, length: n), new: NSRange(location: prefix, length: m))]
        }
        guard n + m <= 4_000_000 else { return nil }
        return myers(characters(a, NSRange(location: prefix, length: n)), characters(b, NSRange(location: prefix, length: m)),
                     offset: prefix, limit: limit)
    }

    /// Always succeeds: when the precise diff is too large, one edit covers everything between
    /// the common prefix and suffix.
    static func edits(from old: String, to new: String) -> [SyntaxEdit] {
        if let precise = edits(from: old, to: new, limit: 1024) { return precise }
        let a = old as NSString, b = new as NSString
        let (prefix, suffix) = affixes(a, b)
        return [SyntaxEdit(old: NSRange(location: prefix, length: a.length - prefix - suffix),
                           new: NSRange(location: prefix, length: b.length - prefix - suffix))]
    }

    private static func characters(_ text: NSString, _ range: NSRange) -> [unichar] {
        var buffer = [unichar](repeating: 0, count: range.length)
        text.getCharacters(&buffer, range: range)
        return buffer
    }

    /// Common prefix and suffix lengths in UTF-16 units, compared a block at a time so a keystroke
    /// in a large note does not copy the whole text.
    private static func affixes(_ a: NSString, _ b: NSString) -> (prefix: Int, suffix: Int) {
        let shorter = min(a.length, b.length), block = 4096
        var left = [unichar](repeating: 0, count: block), right = left
        var prefix = 0
        while prefix < shorter {
            let count = min(block, shorter - prefix)
            a.getCharacters(&left, range: NSRange(location: prefix, length: count))
            b.getCharacters(&right, range: NSRange(location: prefix, length: count))
            var i = 0
            while i < count && left[i] == right[i] { i += 1 }
            prefix += i
            if i < count { break }
        }
        var suffix = 0
        while suffix < shorter - prefix {
            let count = min(block, shorter - prefix - suffix)
            a.getCharacters(&left, range: NSRange(location: a.length - suffix - count, length: count))
            b.getCharacters(&right, range: NSRange(location: b.length - suffix - count, length: count))
            var i = count - 1, matched = 0
            while i >= 0 && left[i] == right[i] { matched += 1; i -= 1 }
            suffix += matched
            if matched < count { break }
        }
        return (prefix, suffix)
    }

    /// Inserted characters across `edits`.
    static func inserted(_ edits: [SyntaxEdit]) -> Int { edits.reduce(0) { $0 + $1.new.length } }

    /// Myers' O(ND) shortest edit script over the differing middles, which start at `offset`.
    /// Each step's furthest-reaching points are kept for the backtrack.
    private static func myers(_ a: [unichar], _ b: [unichar], offset: Int, limit: Int) -> [SyntaxEdit]? {
        let n = a.count, m = b.count
        let maxD = min(limit, n + m)
        var budget = 4_000_000
        var v = [Int](repeating: 0, count: 2 * maxD + 3)
        let center = maxD + 1
        // trace[d] holds x for diagonals -d...d after step d, at index k + d.
        var trace: [[Int]] = []
        var finalD = -1
        search: for d in 0...maxD {
            for k in stride(from: -d, through: d, by: 2) {
                var x = k == -d || (k != d && v[center + k - 1] < v[center + k + 1])
                    ? v[center + k + 1] : v[center + k - 1] + 1
                var y = x - k
                while x < n && y < m && a[x] == b[y] { x += 1; y += 1; budget -= 1 }
                v[center + k] = x
                budget -= 1
                if x >= n && y >= m {
                    trace.append(Array(v[(center - d)...(center + d)]))
                    finalD = d
                    break search
                }
            }
            if budget < 0 { return nil }
            trace.append(Array(v[(center - d)...(center + d)]))
        }
        guard finalD >= 0 else { return nil }
        // Walk back from (n, m), collecting one inserted or removed character per step.
        var steps: [(x: Int, y: Int, insert: Bool)] = []
        var x = n, y = m
        for d in stride(from: finalD, to: 0, by: -1) {
            let k = x - y, previous = trace[d - 1]
            func at(_ diagonal: Int) -> Int { previous[diagonal + d - 1] }
            let down = k == -d || (k != d && at(k - 1) < at(k + 1))
            let priorK = down ? k + 1 : k - 1
            let priorX = at(priorK), priorY = priorX - priorK
            if down { steps.append((priorX, priorY, true)) } else { steps.append((priorX, priorY, false)) }
            x = priorX; y = priorY
        }
        var edits: [SyntaxEdit] = []
        var current: (oldStart: Int, newStart: Int, oldEnd: Int, newEnd: Int)?
        for step in steps.reversed() {
            if let open = current, open.oldEnd == step.x && open.newEnd == step.y {
                current = (open.oldStart, open.newStart, open.oldEnd + (step.insert ? 0 : 1), open.newEnd + (step.insert ? 1 : 0))
                continue
            }
            if let open = current {
                edits.append(SyntaxEdit(old: NSRange(location: offset + open.oldStart, length: open.oldEnd - open.oldStart),
                                        new: NSRange(location: offset + open.newStart, length: open.newEnd - open.newStart)))
            }
            current = (step.x, step.y, step.x + (step.insert ? 0 : 1), step.y + (step.insert ? 1 : 0))
        }
        if let open = current {
            edits.append(SyntaxEdit(old: NSRange(location: offset + open.oldStart, length: open.oldEnd - open.oldStart),
                                    new: NSRange(location: offset + open.newStart, length: open.newEnd - open.newStart)))
        }
        return edits
    }
}

extension SyntaxSpanIndex {
    /// Moves every span through `edits`, so the colors stay on the characters they belonged to.
    /// Removed characters lose their spans; characters typed inside a span take its color, and so
    /// do word characters typed directly against a word-character edge of one. The next analysis
    /// replaces this approximation.
    func mapped(through edits: [SyntaxEdit], old: NSString, new: NSString) -> SyntaxSpanIndex {
        guard !edits.isEmpty else { return self }
        var deltaAfter: [Int] = []
        deltaAfter.reserveCapacity(edits.count)
        var delta = 0
        for edit in edits { delta += edit.new.length - edit.old.length; deltaAfter.append(delta) }
        func isWord(_ unit: unichar) -> Bool {
            guard let scalar = Unicode.Scalar(unit) else { return true }
            return scalar == "_" || CharacterSet.alphanumerics.contains(scalar)
        }
        func isWord(_ range: NSRange, in text: NSString) -> Bool {
            guard range.length > 0 else { return false }
            for i in range.location..<NSMaxRange(range) where !isWord(text.character(at: i)) { return false }
            return true
        }
        func map(_ p: Int, start: Bool) -> Int {
            // First edit at or after p.
            var low = 0, high = edits.count
            while low < high {
                let mid = (low + high) / 2
                if edits[mid].old.location < p { low = mid + 1 } else { high = mid }
            }
            let before = low == 0 ? 0 : deltaAfter[low - 1]
            if low > 0 {
                let edit = edits[low - 1]
                if NSMaxRange(edit.old) > p { return start ? NSMaxRange(edit.new) : edit.new.location }
            }
            if low < edits.count, edits[low].old.location == p, edits[low].old.length == 0 {
                // An insertion exactly at a span boundary joins the span when it continues a word.
                let edit = edits[low]
                let joins = isWord(edit.new, in: new) && (start
                    ? p < old.length && isWord(old.character(at: p))
                    : p > 0 && isWord(old.character(at: p - 1)))
                return start == joins ? edit.new.location : NSMaxRange(edit.new)
            }
            return p + before
        }
        var spans: [SyntaxSpan] = [], order: [Int] = []
        spans.reserveCapacity(storedSpans.count)
        for (position, span) in storedSpans.enumerated() {
            let start = map(span.range.location, start: true), end = map(NSMaxRange(span.range), start: false)
            guard end > start else { continue }
            spans.append(SyntaxSpan(range: NSRange(location: start, length: end - start), kind: span.kind))
            if !storedOrder.isEmpty { order.append(storedOrder[position]) }
        }
        return SyntaxSpanIndex(sorted: spans, order: order)
    }
}

/// Format stickiness while typing; Foundation-only so the storage tests can check it.
enum SyntaxHighlighterRules {
    /// Edits inserting up to this many UTF-16 units in all, at any number of carets, count as typing
    /// when most of the old text survives them. Pastes and replacing the note switch format at once.
    static let typingEditLimit = 32
    static func isTypingEdit(from old: String, to new: String) -> Bool {
        guard let edits = SyntaxDiff.edits(from: old, to: new, limit: 1024) else { return false }
        let removed = edits.reduce(0) { $0 + $1.old.length }
        return SyntaxDiff.inserted(edits) <= typingEditLimit && removed <= (old as NSString).length - removed
    }
}
