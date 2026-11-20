import AppKit

/// One quiet line under the editor: cursor position and selection on the left, the note's syntax on the right.
final class StatusBar: NSView {
    static let height: CGFloat = 22
    let position = NSTextField(labelWithString: "")
    let occurrences = NSTextField(labelWithString: "")
    let syntaxButton = NSButton(title: "", target: nil, action: nil)
    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.15).cgColor
        for label in [position, occurrences] {
            label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            label.textColor = Theme.secondary
            label.lineBreakMode = .byTruncatingTail
            label.cell?.usesSingleLineMode = true
            addSubview(label)
        }
        position.setAccessibilityLabel("Cursor position")
        occurrences.setAccessibilityLabel("Occurrences of the selected text")
        syntaxButton.isBordered = false
        syntaxButton.font = .systemFont(ofSize: 11)
        syntaxButton.contentTintColor = Theme.secondary
        syntaxButton.toolTip = "Change syntax"
        addSubview(syntaxButton)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(position text: String, occurrences count: String, syntax: String) {
        guard position.stringValue != text || occurrences.stringValue != count || syntaxButton.title != syntax else { return }
        position.stringValue = text
        occurrences.stringValue = count
        syntaxButton.title = syntax
        syntaxButton.setAccessibilityLabel("Syntax: \(syntax), change")
        needsLayout = true
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.divider.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }
    override func layout() {
        super.layout()
        let syntaxWidth = ceil(syntaxButton.intrinsicContentSize.width) + 8
        syntaxButton.frame = NSRect(x: bounds.width - syntaxWidth - 10, y: 1, width: syntaxWidth, height: bounds.height - 1)
        let labelHeight: CGFloat = 15, labelY = floor((bounds.height - labelHeight) / 2) + 1
        let available = max(0, syntaxButton.frame.minX - 12 - 12)
        let occurrenceWidth = occurrences.stringValue.isEmpty ? 0 : min(available / 2, ceil(occurrences.intrinsicContentSize.width) + 4)
        let gap: CGFloat = occurrenceWidth > 0 ? 16 : 0
        let positionWidth = min(ceil(position.intrinsicContentSize.width) + 4, max(0, available - occurrenceWidth - gap))
        position.frame = NSRect(x: 12, y: labelY, width: positionWidth, height: labelHeight)
        occurrences.frame = NSRect(x: position.frame.maxX + gap, y: labelY, width: occurrenceWidth, height: labelHeight)
    }
    override func resizeSubviews(withOldSize oldSize: NSSize) { needsLayout = true }
}
