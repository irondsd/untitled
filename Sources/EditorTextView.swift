import AppKit
import CoreGraphics

/// Lays out Markdown table rows without wrapping, shifted by their table's horizontal scroll.
final class EditorTextContainer: NSTextContainer {
    /// The horizontal scroll of the table containing a character, or nil outside tables.
    var tableOffset: ((Int) -> CGFloat?)?
    static let tableLineWidth: CGFloat = 1_000_000

    override func lineFragmentRect(forProposedRect proposedRect: NSRect, at characterIndex: Int,
                                   writingDirection baseWritingDirection: NSWritingDirection,
                                   remaining remainingRect: UnsafeMutablePointer<NSRect>?) -> NSRect {
        if let offset = tableOffset?(characterIndex) {
            remainingRect?.pointee = .zero
            return NSRect(x: proposedRect.minX - offset, y: proposedRect.minY, width: Self.tableLineWidth, height: proposedRect.height)
        }
        return super.lineFragmentRect(forProposedRect: proposedRect, at: characterIndex,
                                      writingDirection: baseWritingDirection, remaining: remainingRect)
    }
}

final class EditorTextView: NSTextView {
    /// Handles a scroll event itself, such as a sideways swipe over a wide table.
    var onScrollWheel: ((NSEvent) -> Bool)?
    /// Areas where nothing may draw, such as the margins beside a scrolled table.
    var drawingExclusions: ((NSRect) -> [NSRect])?
    var onCancelFind: (() -> Bool)?
    var onCancelOccurrences: (() -> Bool)?
    /// Draws behind the text, such as code block backgrounds; the editor itself draws no background.
    var onDrawBackground: ((NSRect) -> Void)?
    var zeroWidthFindLocations: [Int] = [] { didSet { needsDisplay = true } }
    /// The link under a point in view coordinates. Hovering underlines it; Command-click opens it.
    var linkAt: ((NSPoint) -> (range: NSRange, url: URL)?)?
    private var hoveredLink: NSRange?
    private var showsLinkCursor = false
    private var linkTracking: NSTrackingArea?
    private var multipleSelections: [NSValue]? {
        didSet {
            if multipleSelections == nil { selectionHeads = nil }
            needsDisplay = true
        }
    }
    /// The moving end of each multiple selection, which Shift-arrows extend; nil means each range's end.
    private var selectionHeads: [Int]?
    private var nativeMultipleSelection: [NSValue] = []
    private(set) var isSettingEditingSelections = false
    var editingSelectedRanges: [NSValue] {
        validateMultipleSelections()
        return multipleSelections ?? selectedRanges
    }
    func setEditingSelectedRanges(_ ranges: [NSValue], heads: [Int]? = nil) {
        isSettingEditingSelections = true
        multipleSelections = nil
        if ranges.count > 1 {
            if ranges.allSatisfy({ $0.rangeValue.length == 0 }) { setSelectedRange(ranges[0].rangeValue) }
            else { selectedRanges = ranges }
            nativeMultipleSelection = selectedRanges
            multipleSelections = ranges
            selectionHeads = heads?.count == ranges.count ? heads : nil
        } else { selectedRanges = ranges }
        isSettingEditingSelections = false
        NotificationCenter.default.post(name: NSTextView.didChangeSelectionNotification, object: self)
    }

    override func keyDown(with event: NSEvent) {
        validateMultipleSelections()
        super.keyDown(with: event)
        validateMultipleSelections()
    }

    // MARK: Moving every caret

    /// Arrow-key commands (with or without ⌘, ⌥ and Shift) arrive here. With multiple
    /// selections, each one runs the native command on its own; Page Up/Down keep one caret.
    override func doCommand(by selector: Selector) {
        validateMultipleSelections()
        guard let selections = multipleSelections?.map(\.rangeValue) else { super.doCommand(by: selector); return }
        let name = NSStringFromSelector(selector)
        guard name.hasPrefix("move") else {
            if name.hasPrefix("page") { multipleSelections = nil }
            super.doCommand(by: selector)
            return
        }
        let suffix = "AndModifySelection:"
        let plain = name.hasSuffix(suffix) ? NSSelectorFromString(String(name.dropLast(suffix.count)) + ":") : nil
        if let plain, !responds(to: plain) { multipleSelections = nil; super.doCommand(by: selector); return }
        let heads = selectionHeads ?? selections.map(NSMaxRange)
        var moved: [(range: NSRange, head: Int)] = []
        isSettingEditingSelections = true
        for (range, head) in zip(selections, heads) {
            if let plain {
                // Extend from the fixed end by moving a caret at the moving end natively.
                let anchor = head == NSMaxRange(range) ? range.location : NSMaxRange(range)
                setSelectedRange(NSRange(location: head, length: 0))
                super.doCommand(by: plain)
                let next = selectedRange().location
                moved.append((NSRange(location: min(anchor, next), length: abs(next - anchor)), next))
            } else {
                setSelectedRange(range)
                super.doCommand(by: selector)
                moved.append((selectedRange(), NSMaxRange(selectedRange())))
            }
        }
        isSettingEditingSelections = false
        let merged = Self.normalizedSelections(moved.map(\.range))
        // A merged selection keeps its moving end at the start only if a part was moving backward.
        let mergedHeads = merged.map { range in
            moved.contains { $0.range.length > 0 && $0.head == $0.range.location && NSIntersectionRange($0.range, range) == $0.range }
                ? range.location : NSMaxRange(range)
        }
        setEditingSelectedRanges(merged.map { NSValue(range: $0) }, heads: mergedHeads)
        let backward = ["Left", "Up", "Backward", "Beginning"].contains { name.contains($0) }
        if let target = backward ? mergedHeads.first : mergedHeads.last { scrollRangeToVisible(NSRange(location: target, length: 0)) }
    }

    // MARK: Duplicate lines

    @objc func duplicateLineUp(_ sender: Any?) { duplicateLines(down: false) }
    @objc func duplicateLineDown(_ sender: Any?) { duplicateLines(down: true) }

    @objc func swapLineUp(_ sender: Any?) { swapLines(down: false) }
    @objc func swapLineDown(_ sender: Any?) { swapLines(down: true) }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if [#selector(duplicateLineUp(_:)), #selector(duplicateLineDown(_:)), #selector(swapLineUp(_:)), #selector(swapLineDown(_:))]
            .contains(item.action) { return isEditable }
        return super.validateUserInterfaceItem(item)
    }

    /// Moves the logical lines touched by each selection past the line above or below them,
    /// as one undoable edit; the selections move with their lines. Every block must be able to
    /// move, so nothing happens at the top or bottom of the note.
    private func swapLines(down: Bool) {
        guard isEditable, let storage = textStorage else { return }
        let text = storage.string as NSString
        let selections = editingSelectedRanges.map(\.rangeValue)
        // Lines touched by each selection; a selection ending right after a newline stops there.
        var blocks: [NSRange] = []
        for selection in selections.sorted(by: { $0.location < $1.location }) {
            var span = selection
            if span.length > 0, text.character(at: NSMaxRange(span) - 1) == 0x0A { span.length -= 1 }
            let lines = text.lineRange(for: span)
            if let last = blocks.last, NSMaxRange(last) >= lines.location { blocks[blocks.count - 1] = NSUnionRange(last, lines) }
            else { blocks.append(lines) }
        }
        guard let first = blocks.first, let last = blocks.last else { return }
        // The last line has no line break, so nothing lies below it, even when it is empty.
        func endsWithBreak(_ range: NSRange) -> Bool {
            guard range.length > 0 else { return false }
            var end = 0, contentsEnd = 0
            text.getLineStart(nil, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: NSMaxRange(range) - 1, length: 0))
            return contentsEnd < end
        }
        if down ? !endsWithBreak(last) : first.location == 0 { NSSound.beep(); return }
        // Pair each block with its neighbor in document order: (upper, lower, shift for the block).
        var pairs: [(upper: NSRange, lower: NSRange)] = []
        for block in blocks {
            let neighbor = text.lineRange(for: NSRange(location: down ? NSMaxRange(block) : block.location - 1, length: 0))
            pairs.append(down ? (block, neighbor) : (neighbor, block))
        }
        let span = NSRange(location: pairs[0].upper.location, length: NSMaxRange(pairs[pairs.count - 1].lower) - pairs[0].upper.location)
        let replacement = NSMutableString(string: text.substring(with: span))
        var shifts: [(block: NSRange, by: Int)] = []
        func split(_ range: NSRange) -> (contents: String, ending: String) {
            var contentsEnd = range.location
            if range.length > 0 { text.getLineStart(nil, end: nil, contentsEnd: &contentsEnd, for: NSRange(location: NSMaxRange(range) - 1, length: 0)) }
            return (text.substring(with: NSRange(location: range.location, length: contentsEnd - range.location)),
                    text.substring(with: NSRange(location: contentsEnd, length: NSMaxRange(range) - contentsEnd)))
        }
        // Each swap keeps its total length, so the pairs can be replaced in any order. The upper
        // line break stays between them, so a last line without one stays last.
        for (upper, lower) in pairs {
            let a = split(upper), b = split(lower)
            let swapped = b.contents + a.ending + a.contents + b.ending
            replacement.replaceCharacters(in: NSRange(location: upper.location - span.location, length: NSUnionRange(upper, lower).length), with: swapped)
            if down { shifts.append((upper, (b.contents as NSString).length + (a.ending as NSString).length)) }
            else { shifts.append((lower, -upper.length)) }
        }
        breakUndoCoalescing()
        guard shouldChangeText(in: span, replacementString: replacement as String) else { return }
        storage.replaceCharacters(in: span, with: replacement as String)
        didChangeText()
        undoManager?.setActionName(down ? "Move Line Down" : "Move Line Up")
        breakUndoCoalescing()
        let moved = selections.map { range -> NSRange in
            // Blocks never touch, so a selection belongs to the block whose span holds its start.
            let by = shifts.first { $0.block.location <= range.location && range.location <= NSMaxRange($0.block) }?.by ?? 0
            return NSRange(location: range.location + by, length: range.length)
        }
        setEditingSelectedRanges(moved.map { NSValue(range: $0) })
        if let target = down ? moved.last : moved.first { scrollRangeToVisible(target) }
    }

    /// Copies the logical lines touched by the selection above or below them. Going down, the
    /// selection follows the new copy; going up, it stays put, now on the upper copy.
    private func duplicateLines(down: Bool) {
        guard isEditable, let storage = textStorage else { return }
        let text = storage.string as NSString
        var selection = selectedRange()
        multipleSelections = nil
        // A selection ending right after a newline does not reach into the next line.
        var span = selection
        if span.length > 0, text.character(at: NSMaxRange(span) - 1) == 0x0A { span.length -= 1 }
        let lines = text.lineRange(for: span)
        var block = text.substring(with: lines)
        if !block.hasSuffix("\n") { block = down ? "\n" + block : block + "\n" }
        let location = down ? NSMaxRange(lines) : lines.location
        let insertion = NSRange(location: location, length: 0)
        // Keep surrounding typing as separate undo steps.
        breakUndoCoalescing()
        guard shouldChangeText(in: insertion, replacementString: block) else { return }
        storage.replaceCharacters(in: insertion, with: block)
        didChangeText()
        undoManager?.setActionName(down ? "Duplicate Line Down" : "Duplicate Line Up")
        if down { selection.location += (block as NSString).length }
        setSelectedRange(selection)
        scrollRangeToVisible(selection)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, event.clickCount == 1,
           let link = linkAt?(convert(event.locationInWindow, from: nil)) {
            NSWorkspace.shared.open(link.url)
            return
        }
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, event.clickCount == 1, isSelectable {
            let index = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
            commandClickCaret(at: index)
            return
        }
        commandDrag = nil
        multipleSelections = nil
        super.mouseDown(with: event)
    }

    // MARK: Command-click carets

    /// The selections before a Command-drag began, and where the new one is anchored.
    private var commandDrag: (base: [NSRange], anchor: Int)?

    /// Command-click adds a caret, or removes the caret or selection under the pointer
    /// while others remain. Dragging after the click extends the new caret into a selection.
    func commandClickCaret(at index: Int) {
        validateMultipleSelections()
        window?.makeFirstResponder(self)
        let current = editingSelectedRanges.map(\.rangeValue)
        let hit = current.filter { $0.length == 0 ? $0.location == index : $0.location <= index && index <= NSMaxRange($0) }
        if !hit.isEmpty, current.count > hit.count {
            commandDrag = nil
            setEditingSelectedRanges(current.filter { !hit.contains($0) }.map { NSValue(range: $0) })
            return
        }
        let base = current.filter { !hit.contains($0) }
        commandDrag = (base, index)
        setEditingSelectedRanges(Self.normalizedSelections(base + [NSRange(location: index, length: 0)]).map { NSValue(range: $0) })
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag = commandDrag else { super.mouseDragged(with: event); return }
        autoscroll(with: event)
        let index = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
        let added = NSRange(location: min(index, drag.anchor), length: abs(index - drag.anchor))
        setEditingSelectedRanges(Self.normalizedSelections(drag.base + [added]).map { NSValue(range: $0) })
    }

    override func mouseUp(with event: NSEvent) {
        guard commandDrag != nil else { super.mouseUp(with: event); return }
        commandDrag = nil
    }

    /// Sorts selections and merges ones that overlap or share a position, as typing would.
    static func normalizedSelections(_ ranges: [NSRange]) -> [NSRange] {
        var merged: [NSRange] = []
        for range in ranges.sorted(by: { ($0.location, $0.length) < ($1.location, $1.length) }) {
            if let last = merged.last,
               range.location < NSMaxRange(last) || (range.location == NSMaxRange(last) && (range.length == 0 || last.length == 0)) {
                merged[merged.count - 1] = NSUnionRange(last, range)
            } else { merged.append(range) }
        }
        return merged
    }

    // MARK: Links

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let linkTracking { removeTrackingArea(linkTracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        linkTracking = area
    }
    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        hover(at: convert(event.locationInWindow, from: nil), modifiers: event.modifierFlags)
    }
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        setHoveredLink(nil, command: false)
    }
    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        refreshHoveredLink()
    }

    /// Re-checks the pointer, such as after a modifier change or an analysis that moved links.
    func refreshHoveredLink() {
        guard let window else { return }
        hover(at: convert(window.mouseLocationOutsideOfEventStream, from: nil), modifiers: NSEvent.modifierFlags)
    }
    private func hover(at point: NSPoint, modifiers: NSEvent.ModifierFlags) {
        let link = visibleRect.contains(point) ? linkAt?(point) : nil
        setHoveredLink(link?.range, command: modifiers.intersection(.deviceIndependentFlagsMask) == .command)
    }

    /// The underline is a temporary attribute, so it never reaches the note, clipboard or undo stack.
    private func setHoveredLink(_ range: NSRange?, command: Bool) {
        if range != hoveredLink, let manager = layoutManager, let length = textStorage?.length {
            // Edits shift temporary ranges, so clear the whole note rather than the remembered range.
            manager.removeTemporaryAttribute(.underlineStyle, forCharacterRange: NSRange(location: 0, length: length))
            if let range { manager.addTemporaryAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, forCharacterRange: range) }
            hoveredLink = range
        }
        let pointer = range != nil && command
        // The I-beam comes back only when this view put up the hand, never over other views' cursors.
        if pointer { NSCursor.pointingHand.set() } else if showsLinkCursor { NSCursor.iBeam.set() }
        showsLinkCursor = pointer
    }

    private func validateMultipleSelections() {
        guard multipleSelections != nil else { return }
        guard undoManager?.isUndoing != true, undoManager?.isRedoing != true,
              selectedRanges == nativeMultipleSelection else { multipleSelections = nil; return }
        // AppKit merges adjacent ranges and retains only one empty caret. Keep
        // their logical boundaries separately until the native selection changes.
    }

    override func cancelOperation(_ sender: Any?) {
        validateMultipleSelections()
        if onCancelFind?() == true { return }
        if onCancelOccurrences?() == true { return }
        if let first = multipleSelections?.first { setEditingSelectedRanges([first]); return }
        super.cancelOperation(sender)
    }

    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        validateMultipleSelections()
        if editingSelectedRanges.count > 1, !hasMarkedText(), undoManager?.isUndoing != true, undoManager?.isRedoing != true,
           replacementRange.location == NSNotFound || replacementRange == selectedRange(),
           let text = (insertString as? String) ?? (insertString as? NSAttributedString)?.string {
            replaceSelections(with: text)
        } else { super.insertText(insertString, replacementRange: replacementRange) }
    }

    override func deleteBackward(_ sender: Any?) {
        validateMultipleSelections()
        guard editingSelectedRanges.count > 1 else { super.deleteBackward(sender); return }
        let source = string as NSString
        replaceSelections(with: "", ranges: editingSelectedRanges.map {
            let range = $0.rangeValue
            return range.length == 0 && range.location > 0
                ? source.rangeOfComposedCharacterSequence(at: range.location - 1) : range
        })
    }

    override func deleteForward(_ sender: Any?) {
        validateMultipleSelections()
        guard editingSelectedRanges.count > 1 else { super.deleteForward(sender); return }
        let source = string as NSString
        replaceSelections(with: "", ranges: editingSelectedRanges.map {
            let range = $0.rangeValue
            return range.length == 0 && range.location < source.length
                ? source.rangeOfComposedCharacterSequence(at: range.location) : range
        })
    }

    override func cut(_ sender: Any?) {
        validateMultipleSelections()
        guard editingSelectedRanges.count > 1 else { super.cut(sender); return }
        guard editingSelectedRanges.contains(where: { $0.rangeValue.length > 0 }) else { return }
        copy(sender)
        replaceSelections(with: "")
    }

    /// AppKit exposes multiple selection ranges, but typing normally replaces only
    /// the primary range. Keep all edits in its native validation/undo/save path.
    private func replaceSelections(with text: String, ranges proposed: [NSRange]? = nil) {
        let ranges = Self.editingRanges(proposed ?? editingSelectedRanges.map(\.rangeValue))
        replaceSelections(ranges, with: Array(repeating: text, count: ranges.count))
    }

    /// Sorted, non-overlapping edit targets. Identical or overlapping ranges become one.
    private static func editingRanges(_ proposed: [NSRange]) -> [NSRange] {
        var ranges: [NSRange] = []
        for range in proposed.sorted(by: { $0.location < $1.location }) {
            if let last = ranges.last, NSMaxRange(last) > range.location || last == range {
                ranges[ranges.count - 1] = NSUnionRange(last, range)
            } else { ranges.append(range) }
        }
        return ranges
    }

    /// Replaces each range with its own text, as one native edit.
    private func replaceSelections(_ ranges: [NSRange], with texts: [String]) {
        guard isEditable, ranges.count == texts.count, let first = ranges.first, let last = ranges.last else { return }
        let span = NSRange(location: first.location, length: NSMaxRange(last) - first.location)
        let replacement = NSMutableString(string: (string as NSString).substring(with: span))
        for (range, text) in zip(ranges, texts).reversed() {
            replacement.replaceCharacters(in: NSRange(location: range.location - span.location, length: range.length), with: text)
        }
        breakUndoCoalescing()
        // Submit one bounded replacement to NSTextView so native typing undo is
        // registered normally, including the untouched text between selections.
        super.insertText(replacement as String, replacementRange: span)
        var delta = 0
        var carets: [NSValue] = []
        for (range, text) in zip(ranges, texts) {
            let length = (text as NSString).length
            let caret = NSRange(location: range.location + delta + length, length: 0)
            if carets.last?.rangeValue != caret { carets.append(NSValue(range: caret)) }
            delta += length - range.length
        }
        setEditingSelectedRanges(carets)
        breakUndoCoalescing()
    }

    /// A scrolled table lays its rows out left of the container. AppKit would move the whole
    /// text to keep them in view, so pin the origin to the inset.
    override var textContainerOrigin: NSPoint { NSPoint(x: textContainerInset.width, y: textContainerInset.height) }

    override func scrollWheel(with event: NSEvent) {
        if onScrollWheel?(event) == true { return }
        super.scrollWheel(with: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        let exclusions = drawingExclusions?(dirtyRect) ?? []
        if !exclusions.isEmpty {
            NSGraphicsContext.saveGraphicsState()
            let clip = NSBezierPath(rect: bounds)
            for rect in exclusions { clip.appendRect(rect) }
            clip.windingRule = .evenOdd
            clip.addClip()
        }
        onDrawBackground?(dirtyRect)
        super.draw(dirtyRect)
        if !exclusions.isEmpty { NSGraphicsContext.restoreGraphicsState() }
        let drawn: [Int]
        if #available(macOS 14, *) { drawn = [] } else { drawn = extraCaretLocations() }
        guard !zeroWidthFindLocations.isEmpty || !drawn.isEmpty, let window else { return }
        let visible = visibleCharacterRange()
        // Empty matches have no characters to tint; mark their insertion positions instead.
        for (locations, color, width) in [(zeroWidthFindLocations, NSColor.systemYellow, CGFloat(2)), (drawn, insertionPointColor ?? Theme.text, CGFloat(1))] {
            color.setFill()
            for location in locations where location >= visible.location && location <= NSMaxRange(visible) {
                let screen = firstRect(forCharacterRange: NSRange(location: location, length: 0), actualRange: nil)
                let rect = convert(window.convertFromScreen(screen), from: nil)
                NSRect(x: rect.minX, y: rect.minY, width: width, height: rect.height).fill()
            }
        }
    }

    // MARK: Extra carets

    /// Native indicators for every caret except AppKit's own, so all carets look and blink alike.
    private var extraCaretViews: [NSView] = []

    private func visibleCharacterRange() -> NSRange {
        guard let manager = layoutManager, let container = textContainer else { return NSRange(location: 0, length: 0) }
        let glyphs = manager.glyphRange(forBoundingRect: visibleRect.offsetBy(dx: -textContainerOrigin.x, dy: -textContainerOrigin.y), in: container)
        return manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    }

    /// AppKit shows one caret only when its own selection is a single empty range; every
    /// other empty selection, including ones beside selected text, needs its own.
    func extraCaretLocations() -> [Int] {
        guard multipleSelections != nil, window?.firstResponder === self, window?.isKeyWindow == true else { return [] }
        let native = selectedRanges.count == 1 && selectedRange().length == 0 ? selectedRange().location : nil
        return editingSelectedRanges.map(\.rangeValue).filter { $0.length == 0 && $0.location != native }.map(\.location)
    }

    /// The frames of the extra caret indicators, for tests.
    var extraCaretFrames: [NSRect] { extraCaretViews.map(\.frame) }
    /// AppKit's own caret indicator, on macOS 14 and later.
    var nativeCaretView: NSView? {
        guard #available(macOS 14, *) else { return nil }
        return subviews.first { $0 is NSTextInsertionIndicator && !extraCaretViews.contains($0) }
    }

    /// A caret's line-high, zero-width rectangle in view coordinates.
    func caretFrame(at location: Int) -> NSRect? {
        guard let window else { return nil }
        let screen = firstRect(forCharacterRange: NSRange(location: location, length: 0), actualRange: nil)
        let rect = convert(window.convertFromScreen(screen), from: nil)
        return NSRect(x: rect.minX, y: rect.minY, width: 0, height: rect.height)
    }

    /// Places an indicator over each visible extra caret. A restart replaces them all so
    /// they begin blinking in step with AppKit's caret, which restarts at the same moment.
    private func updateExtraCarets(restart: Bool) {
        guard #available(macOS 14, *) else { return }
        let visible = visibleCharacterRange()
        let locations = extraCaretLocations().filter { $0 >= visible.location && $0 <= NSMaxRange(visible) }
        if restart || locations.count != extraCaretViews.count {
            extraCaretViews.forEach { $0.removeFromSuperview() }
            extraCaretViews = locations.map { _ in
                let view = NSTextInsertionIndicator(frame: .zero)
                view.displayMode = .automatic
                addSubview(view)
                return view
            }
        }
        guard !locations.isEmpty else { return }
        let native = nativeCaretView as? NSTextInsertionIndicator
        for (view, location) in zip(extraCaretViews, locations) {
            guard let view = view as? NSTextInsertionIndicator, var frame = caretFrame(at: location) else { continue }
            frame.size.width = native?.frame.width ?? 0
            if view.frame != frame { view.frame = frame }
            let color = native?.color ?? insertionPointColor ?? Theme.text
            if view.color != color { view.color = color }
            if let options = native?.automaticModeOptions, view.automaticModeOptions != options { view.automaticModeOptions = options }
        }
    }

    override func updateInsertionPointStateAndRestartTimer(_ restartFlag: Bool) {
        super.updateInsertionPointStateAndRestartTimer(restartFlag)
        updateExtraCarets(restart: restartFlag)
    }

    override func viewWillDraw() {
        super.viewWillDraw()
        updateExtraCarets(restart: false)
    }

    // The window records the new first responder only after these return; check when drawing.
    override func becomeFirstResponder() -> Bool {
        needsDisplay = true
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        needsDisplay = true
        return super.resignFirstResponder()
    }

    /// A queued repeat describes when it was generated, not which keys are still held.
    /// Check live state only for repeats: a quick, completed key press must still paste once.
    static func discardsPasteRepeat(_ event: NSEvent?,
                                    modifiers: NSEvent.ModifierFlags,
                                    keyIsDown: (CGKeyCode) -> Bool) -> Bool {
        guard let event, event.type == .keyDown, event.isARepeat,
              event.modifierFlags.contains(.command),
              event.charactersIgnoringModifiers?.lowercased() == "v" else { return false }
        return !modifiers.contains(.command) || !keyIsDown(event.keyCode)
    }

    private var pasteRepeatHasEnded: Bool {
        Self.discardsPasteRepeat(NSApp.currentEvent, modifiers: NSEvent.modifierFlags) {
            CGEventSource.keyState(.combinedSessionState, key: $0)
        }
    }
    override func paste(_ sender: Any?) {
        guard !pasteRepeatHasEnded else { return }
        validateMultipleSelections()
        if editingSelectedRanges.count > 1, pasteIntoSelections(from: .general) { return }
        super.paste(sender)
    }
    override func pasteAsPlainText(_ sender: Any?) {
        guard !pasteRepeatHasEnded else { return }
        validateMultipleSelections()
        if editingSelectedRanges.count > 1, pasteIntoSelections(from: .general) { return }
        super.pasteAsPlainText(sender)
    }

    // MARK: Multiple-selection clipboard

    /// Each selection's text from a multiple-selection copy, stored beside the plain string.
    static let selectionPiecesType = NSPasteboard.PasteboardType("local.untitled.selection-pieces")

    override func copy(_ sender: Any?) {
        validateMultipleSelections()
        let ranges = Self.editingRanges(editingSelectedRanges.map(\.rangeValue))
        guard ranges.count > 1, ranges.allSatisfy({ $0.length > 0 }) else { super.copy(sender); return }
        let source = string as NSString
        let pieces = ranges.map { source.substring(with: $0) }
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(pieces.joined(separator: "\n"), forType: .string)
        if let data = try? JSONEncoder().encode(pieces) { board.setData(data, forType: Self.selectionPiecesType) }
    }

    /// Pastes into every selection: one copied piece or line per selection when the counts
    /// match, otherwise the whole text everywhere.
    private func pasteIntoSelections(from board: NSPasteboard) -> Bool {
        guard let text = board.string(forType: .string) else { return false }
        let ranges = Self.editingRanges(editingSelectedRanges.map(\.rangeValue))
        let pieces = board.data(forType: Self.selectionPiecesType).flatMap { try? JSONDecoder().decode([String].self, from: $0) }
        let texts = Self.distributedPaste(text, pieces: pieces, count: ranges.count) ?? Array(repeating: text, count: ranges.count)
        replaceSelections(ranges, with: texts)
        return true
    }

    /// The text for each of `count` selections, or nil to paste the whole text into each.
    /// Pieces from a multiple-selection copy win; otherwise lines spread when their count
    /// matches, ignoring one trailing line break.
    static func distributedPaste(_ text: String, pieces: [String]?, count: Int) -> [String]? {
        guard count > 1 else { return nil }
        if let pieces, pieces.count == count, pieces.joined(separator: "\n") == text { return pieces }
        var body = text as NSString
        if body.hasSuffix("\n") { body = body.substring(to: body.length - 1) as NSString }
        if body.hasSuffix("\r") { body = body.substring(to: body.length - 1) as NSString }
        let lines = (body as String).replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        return lines.count == count ? lines : nil
    }
}
