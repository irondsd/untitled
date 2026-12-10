import AppKit

extension AppDelegate {
    /// Runs only against the explicitly supplied disposable data folder.
    func runSmokeTests() {
        Task { @MainActor [self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            var checks: [String] = []
            func check(_ condition: @autoclosure () throws -> Bool, _ name: String) throws {
                guard try condition() else { throw NSError(domain: "SmokeTest", code: 1, userInfo: [NSLocalizedDescriptionKey: name]) }
                checks.append(name)
            }
            do {
                try check(CommandLine.arguments.contains("--data-dir"), "isolated test storage")
                let first = currentID!
                let pane = editors[first]!
                try check(pane.textView is EditorTextView, "editor uses repeat-aware paste handling")
                let pastePress = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                    timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    characters: "v", charactersIgnoringModifiers: "v", isARepeat: false, keyCode: 9)!
                let pasteRepeat = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                    timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    characters: "v", charactersIgnoringModifiers: "v", isARepeat: true, keyCode: 9)!
                try check(!EditorTextView.discardsPasteRepeat(pastePress, modifiers: [], keyIsDown: { _ in false }),
                    "a quick paste still works after both keys have been released")
                try check(!EditorTextView.discardsPasteRepeat(pasteRepeat, modifiers: .command, keyIsDown: { $0 == 9 }),
                    "holding Command and V continues repeated pasting")
                try check(EditorTextView.discardsPasteRepeat(pasteRepeat, modifiers: [], keyIsDown: { _ in true }),
                    "queued paste repeats stop when Command is released")
                try check(EditorTextView.discardsPasteRepeat(pasteRepeat, modifiers: .command, keyIsDown: { _ in false }),
                    "queued paste repeats stop when V is released")
                try check(EditorTextView.discardsPasteRepeat(pasteRepeat, modifiers: [], keyIsDown: { _ in false }),
                    "a backlog of paste repeats is ignored after both keys are released")
                try check(!EditorTextView.discardsPasteRepeat(nil, modifiers: [], keyIsDown: { _ in false }),
                    "menu and programmatic pastes do not depend on held keys")
                let otherRepeat = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                    timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    characters: "z", charactersIgnoringModifiers: "z", isARepeat: true, keyCode: 6)!
                try check(!EditorTextView.discardsPasteRepeat(otherRepeat, modifiers: [], keyIsDown: { _ in false }),
                    "paste filtering leaves other repeated shortcuts alone")
                pane.textView.insertText("First note — preserved 📝\nsecond line", replacementRange: pane.textView.selectedRange())
                try flush()
                try check(try store.text(first) == pane.textView.string, "native typing persisted")
                try check(pane.lineNumbers.lines.starts.count == 2, "native edits update logical line numbers")
                pane.layoutEditor()
                let textEdge = pane.scroll.convert(NSPoint(x: 0, y: 0), from: pane.textView).x
                try check(textEdge >= pane.lineNumbers.frame.maxX,
                    "line-number gutter reserves space beside editable text")
                let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                    timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    characters: "t", charactersIgnoringModifiers: "t", isARepeat: false, keyCode: 17)!
                try check(NSApp.mainMenu!.performKeyEquivalent(with: event), "Command-T handled by menu")
                let second = currentID!
                try check(first != second && store.session.openIDs.count == 2, "new tab selected")
                if let frame = root.superview {
                    root.layoutSubtreeIfNeeded()
                    let point = root.convert(NSPoint(x: 200, y: 19), to: frame)
                    let hit = frame.hitTest(point)
                    try check(hit is TabSelectButton, "title-bar tabs receive mouse input")
                    for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                        if let button = window.standardWindowButton(kind) {
                            let rect = root.convert(button.bounds, from: button)
                            try check(rect.minY >= 0 && rect.maxY <= 38, "window control fits title-bar row")
                        }
                    }
                }
                let secondPane = editors[second]!
                secondPane.textView.insertText("Second note", replacementRange: NSRange(location: 0, length: 0))
                try flush()
                try switchTab(first)
                try check(editors[first] === pane, "switching tabs retains native text system")
                try check(pane.textView.undoManager?.canUndo == true, "undo history survives tab switch")
                pane.textView.undoManager?.undo()
                try check(pane.textView.string.isEmpty, "undo affects only the selected tab")
                try check(pane.lineNumbers.lines.starts == [0], "line numbers update after undo")
                try check(secondPane.textView.string == "Second note", "other tab remains intact")
                pane.textView.undoManager?.redo()
                try flush()
                try close(first)
                try check(store.archived.contains { $0.id == first }, "close moves note to archive")
                try check(try store.text(first) == "First note — preserved 📝\nsecond line", "archived contents preserved")
                try restore(first)
                try check(currentID == first && store.session.openIDs.count == 2, "restore reopens the same note")
                try store.rename(first, title: "Keep me")
                try check(store.records[first]?.displayTitle == "Keep me", "custom title saved")
                try flush()
                let reloaded = try NotesStore(root: store.root)
                try check(reloaded.session.openIDs == store.session.openIDs, "tab order survives restart")
                try check(reloaded.session.selectedID == first, "active tab survives restart")
                try check(reloaded.records[first]?.displayTitle == "Keep me", "custom title survives restart")
                try close(first)
                try close(second)
                try check(store.session.openIDs.count == 1 && store.archived.count == 2, "closing last tab creates fresh note without loss")
                try check(root.subviews.contains { $0 is NSScrollView }, "native editor attached to window")
                try check(window.standardWindowButton(.closeButton)?.isHidden == false, "native window controls visible")
                let fileURL = store.root.appendingPathComponent("external-example.txt")
                try "Original file".write(to: fileURL, atomically: true, encoding: .utf8)
                try openFile(fileURL)
                let fileID = currentID!
                try check(store.records[fileID]?.displayTitle == "external-example.txt", "opened file uses its filename")
                let filePane = editors[fileID]!
                filePane.textView.insertText("Changed ", replacementRange: NSRange(location: 0, length: 0))
                try flush()
                try check(try String(contentsOf: fileURL, encoding: .utf8) == "Original file", "autosave only updates local copy")
                let saveEvent = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                    timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    characters: "s", charactersIgnoringModifiers: "s", isARepeat: false, keyCode: 1)!
                try check(NSApp.mainMenu!.performKeyEquivalent(with: saveEvent), "Command-S handled by menu")
                try check(try String(contentsOf: fileURL, encoding: .utf8) == "Changed Original file", "explicit save writes external file")
                let wrappedText = String(repeating: "a long wrapped line ", count: 60) + "\nshort\n"
                let wrappingPane = EditorPane(text: wrappedText, fontSize: 14, record: store.records[fileID]!)
                wrappingPane.scroll.frame = NSRect(x: 0, y: 0, width: 280, height: 300)
                wrappingPane.layoutEditor()
                let manager = wrappingPane.textView.layoutManager!
                manager.ensureLayout(for: wrappingPane.textView.textContainer!)
                let firstFragment = manager.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
                let nextGlyph = manager.glyphIndexForCharacter(at: wrappingPane.lineNumbers.lines.starts[1])
                let nextFragment = manager.lineFragmentRect(forGlyphAt: nextGlyph, effectiveRange: nil)
                try check(nextFragment.minY > firstFragment.height * 2, "long logical line wraps into multiple visual rows")
                try check(wrappingPane.lineNumbers.lines.starts.count == 3, "wrapped rows do not add logical line numbers")
                wrappingPane.applyFont(size: 18)
                try check(wrappingPane.lineNumbers.lines.starts.count == 3, "font changes preserve logical numbering")
                let archivedCount = store.archived.count
                newTab(nil)
                let emptyID = currentID!
                try close(emptyID)
                try check(store.records[emptyID] == nil && store.archived.count == archivedCount, "closing a blank native tab skips the archive")
                newTab(nil)
                let namedEmpty = currentID!
                try store.rename(namedEmpty, title: "Named empty note")
                try close(namedEmpty)
                try check(store.archived.contains { $0.id == namedEmpty }, "closing a renamed empty tab archives it")
                try store.deleteArchived(namedEmpty)
                try check(store.records[namedEmpty] == nil && !FileManager.default.fileExists(atPath: store.textURL(namedEmpty).path), "explicit archive deletion removes local note files")
                let originalOrigin = window.frame.origin
                let drag = ChromeWindowDrag()
                let down = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 100, y: 100),
                    modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    eventNumber: 1, clickCount: 1, pressure: 1)!
                drag.begin(down, in: window)
                let slight = NSEvent.mouseEvent(with: .leftMouseDragged, location: NSPoint(x: 101, y: 100),
                    modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    eventNumber: 2, clickCount: 1, pressure: 1)!
                drag.update(slight, in: window)
                try check(!drag.didMove && window.frame.origin == originalOrigin, "small pointer motion remains a click")
                let moved = NSEvent.mouseEvent(with: .leftMouseDragged, location: NSPoint(x: 140, y: 80),
                    modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    eventNumber: 3, clickCount: 1, pressure: 1)!
                drag.update(moved, in: window)
                try check(drag.didMove && window.frame.origin == NSPoint(x: originalOrigin.x + 40, y: originalOrigin.y - 20),
                    "title-row dragging moves the native window")
                drag.end()
                try check(!drag.didMove, "drag state resets on release")
                window.setFrameOrigin(originalOrigin)
                let baselinePane = EditorPane(text: "First\n\nThird\n", fontSize: 14, record: store.records[fileID]!)
                baselinePane.scroll.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
                baselinePane.layoutEditor()
                let baselineManager = baselinePane.textView.layoutManager!
                let baselineContainer = baselinePane.textView.textContainer!
                baselineManager.ensureLayout(for: baselineContainer)
                let emptyBaseline = baselinePane.lineNumbers.baseline(for: 1)!
                let followingBaseline = baselinePane.lineNumbers.baseline(for: 2)!
                baselinePane.textView.insertText("f", replacementRange: NSRange(location: 6, length: 0))
                baselineManager.ensureLayout(for: baselineContainer)
                try check(abs(baselinePane.lineNumbers.baseline(for: 1)! - emptyBaseline) < 0.01,
                    "typing one character on an empty line does not move its number")
                try check(abs(baselinePane.lineNumbers.baseline(for: 2)! - followingBaseline) < 0.01,
                    "typing on an empty line does not move subsequent line numbers")
                baselinePane.textView.insertText("", replacementRange: NSRange(location: 6, length: 1))
                baselineManager.ensureLayout(for: baselineContainer)
                try check(abs(baselinePane.lineNumbers.baseline(for: 1)! - emptyBaseline) < 0.01,
                    "deleting the final character preserves the line-number baseline")
                let finalLineBaseline = baselinePane.lineNumbers.baseline(for: 3)!
                let end = (baselinePane.textView.string as NSString).length
                baselinePane.textView.insertText("x", replacementRange: NSRange(location: end, length: 0))
                baselineManager.ensureLayout(for: baselineContainer)
                try check(abs(baselinePane.lineNumbers.baseline(for: 3)! - finalLineBaseline) < 0.01,
                    "typing on the final empty line preserves its number baseline")
                // Live preferences must preserve native editing state and note contents.
                let settingsPane = editors[currentID!]!
                settingsPane.textView.insertText("Settings fixture\nsecond line", replacementRange: settingsPane.textView.selectedRange())
                try flush()
                let settingsText = settingsPane.textView.string
                let settingsSelection = settingsPane.textView.selectedRange()
                let oldPreferences = preferences
                var updated = preferences
                updated.opacity = 0.72
                updated.backgroundBlackLevel = 0.6
                updated.brightness = 0.68
                updated.defaultFontSize = 18.3
                updated.fontFamily = "Menlo"
                updated.showsLineNumbers = false
                applyPreferences(updated)
                try check(EditorPreferences(defaults: preferencesDefaults) == updated, "all appearance settings persist")
                let background = preferences.backgroundColor.usingColorSpace(.genericGray)!
                try check(abs(background.whiteComponent - 0.4) < 0.001 && abs(background.alphaComponent - 0.72) < 0.001,
                    "background black level and opacity vary independently")
                try check(EditorPreferences.fontSize(9.9) == 10 && EditorPreferences.fontSize(36.1) == 36
                    && EditorPreferences.fontSize(14.26) == 14.3, "font size clamps to limits and rounds to one decimal")
                try check(fontSize == 18.3 && editors.values.allSatisfy { $0.textView.font?.pointSize == 18.3 },
                    "default font size applies to all open editors")
                try check(editors.values.allSatisfy { $0.textView.font?.familyName == "Menlo" },
                    "font family applies to all open editors")
                try check(Theme.monospacedFamilies().contains("Menlo") && !Theme.monospacedFamilies().contains("Helvetica"),
                    "font choices list installed monospaced families only")
                try check(Theme.font(14, family: "No Such Font Family").fontName == Theme.font(14).fontName
                    && Theme.font(14, family: "").fontName == Theme.font(14).fontName,
                    "missing or empty font family falls back to the default font")
                try check(!settingsPane.scroll.rulersVisible && settingsPane.scroll.contentView.contentInsets.left == 0,
                    "hiding line numbers removes the gutter")
                try check(settingsPane.scroll.convert(.zero, from: settingsPane.textView).x == 0,
                    "text fills the hidden gutter without a horizontal offset")
                try check(settingsPane.textView.string == settingsText && settingsPane.textView.selectedRange() == settingsSelection,
                    "live appearance changes preserve text and selection")
                try check(!settingsPane.dirty && settingsPane.textView.undoManager?.canUndo == true,
                    "settings leave autosave and undo state intact")
                settingsPane.textView.undoManager?.undo()
                try check(!settingsPane.textView.string.contains("Settings fixture"), "appearance changes do not replace the text undo action")
                settingsPane.textView.undoManager?.redo()
                try check(settingsPane.textView.string == settingsText, "text redo survives appearance changes")
                let foreground = settingsPane.textView.textColor!.usingColorSpace(.genericGray)!.whiteComponent
                try check(abs(foreground - 0.68) < 0.001, "brightness applies to existing text")
                @MainActor func command(_ key: String, code: UInt16) -> Bool {
                    let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                        timestamp: 0, windowNumber: window.windowNumber, context: nil,
                        characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)!
                    return NSApp.mainMenu!.performKeyEquivalent(with: event)
                }
                try check(command("=", code: 24) && fontSize == 19.3, "Command-plus temporarily zooms above the chosen default")
                try check(preferences.defaultFontSize == 18.3, "zoom does not change the default font size")
                try check(command("0", code: 29) && fontSize == 18.3, "Command-zero resets to the chosen default")
                _ = command("=", code: 24)
                updated.fontFamily = "Courier"
                applyPreferences(updated)
                try check(fontSize == 19.3 && settingsPane.textView.font?.familyName == "Courier"
                    && settingsPane.textView.font?.pointSize == 19.3, "changing the font family keeps temporary zoom")
                try check(settingsPane.textView.string == settingsText && settingsPane.textView.undoManager?.canUndo == true,
                    "changing the font family preserves text and undo")
                _ = command("0", code: 29)
                updated.fontFamily = "Menlo"
                applyPreferences(updated)
                let typingColor = settingsPane.textView.typingAttributes[.foregroundColor] as! NSColor
                try check(abs(typingColor.usingColorSpace(.genericGray)!.whiteComponent - 0.68) < 0.001,
                    "zoom preserves brightness for newly typed text")
                updated.showsLineNumbers = true
                applyPreferences(updated)
                try check(settingsPane.scroll.rulersVisible && settingsPane.scroll.contentView.contentInsets.left > 0,
                    "showing line numbers restores the gutter")
                try check(settingsPane.scroll.convert(.zero, from: settingsPane.textView).x >= settingsPane.lineNumbers.frame.maxX,
                    "restored gutter stays beside editable text")
                try check(settingsPane.lineNumbers.lines.starts.count == settingsText.components(separatedBy: "\n").count,
                    "line numbering remains correct after toggling")
                newTab(nil)
                let inheritedPane = editors[currentID!]!
                try check(inheritedPane.textView.font?.pointSize == 18.3 && inheritedPane.scroll.rulersVisible,
                    "new tabs inherit font size and line number visibility")
                try check(inheritedPane.textView.font?.familyName == "Menlo"
                    && (inheritedPane.textView.typingAttributes[.font] as? NSFont)?.familyName == "Menlo",
                    "new tabs inherit the font family")
                try check(abs(inheritedPane.textView.textColor!.usingColorSpace(.genericGray)!.whiteComponent - 0.68) < 0.001,
                    "new tabs inherit brightness")
                try check(command(",", code: 43) && settingsController?.window?.isVisible == true,
                    "Command-comma opens Settings")
                let firstController = settingsController
                try check(command(",", code: 43) && settingsController === firstController,
                    "Settings reuses a single window")
                try check(settingsController?.tabs.tabViewItems.map(\.label) == ["Settings", "Hotkeys"]
                    && settingsController?.tabs.tabStyle == .toolbar, "Settings has native Settings and Hotkeys tabs")
                let hotkeys = Hotkey.list(from: NSApp.mainMenu)
                for expected in [Hotkey(title: "Settings", keys: "⌘,"), Hotkey(title: "Reopen Closed Tab", keys: "⇧⌘T"),
                                 Hotkey(title: "Duplicate Line Down", keys: "⌥⇧↓"), Hotkey(title: "Move Line Up", keys: "⌥↑"), Hotkey(title: "Next Tab", keys: "⌃⇥"),
                                 Hotkey(title: "Select Tab by Position", keys: "⌘1…9"), Hotkey(title: "Decrease Text Size", keys: "⌘−")] {
                    try check(hotkeys.contains(expected), "Hotkeys lists \(expected.title) as \(expected.keys)")
                }
                try check(hotkeys.filter { $0.title == "Increase Text Size" }.count == 1, "Hotkeys skips hidden alternates")
                settingsController?.tabs.selectedTabViewItemIndex = 1
                try check(settingsController?.hotkeys.rows == hotkeys, "the Hotkeys tab shows the menu's shortcuts")
                settingsController?.tabs.selectedTabViewItemIndex = 0
                // Key-window routing is checked in the active preview; this test app is inactive.
                let openIDsBeforeClose = store.session.openIDs
                settingsController?.window?.performClose(nil)
                try check(settingsController?.window?.isVisible == false, "Settings closes normally")
                try check(store.session.openIDs == openIDsBeforeClose, "closing Settings leaves notes open")
                applyPreferences(oldPreferences)
                // Find uses the real text system and disposable notes, including native undo.
                newTab(nil)
                let findID = currentID!
                let findPane = editors[findID]!
                let findView = findPane.textView
                let fixture = "📝 Cat cat CAT\nname=Alice\nname=Bob\n"
                findView.insertText(fixture, replacementRange: findView.selectedRange())
                findView.setSelectedRange(NSRange(location: 0, length: 0))
                // AppKit can intercept synthetic Find key equivalents in an inactive app.
                // Check the binding and dispatch its menu action; physical Command-F is also
                // verified in the isolated active preview.
                let findMenu = NSApp.mainMenu!.items.first { $0.title == "Edit" }!.submenu!
                let findItem = findMenu.items.first { $0.keyEquivalent == "f" && $0.keyEquivalentModifierMask == .command }!
                let findHandled = NSApp.sendAction(findItem.action!, to: findItem.target, from: findItem)
                try check(findHandled && findController.isVisible, "Command-F menu binding opens custom bottom find panel")
                @MainActor func waitForFind() async throws {
                    let deadline = Date().addingTimeInterval(5)
                    while findController.isSearching && Date() < deadline {
                        try await Task.sleep(nanoseconds: 10_000_000)
                    }
                    try check(!findController.isSearching, "live search finishes")
                }
                @MainActor func search(_ text: String, regex: Bool = false, sensitive: Bool = false, all: Bool = false) async throws {
                    findController.panel.findField.stringValue = text
                    findController.panel.regexButton.state = regex ? .on : .off
                    findController.panel.caseButton.state = sensitive ? .on : .off
                    findController.panel.allButton.state = all ? .on : .off
                    findController.optionsChanged()
                    try await waitForFind()
                }
                try await search("cat")
                try check(findController.control(findController.panel.findField, textView: findView, doCommandBy: #selector(NSResponder.insertTab(_:)))
                    && findController.panel.replaceField.currentEditor() != nil, "Tab from Find focuses replacement field")
                try check(findController.control(findController.panel.replaceField, textView: findView, doCommandBy: #selector(NSResponder.insertBacktab(_:)))
                    && findController.panel.findField.currentEditor() != nil, "Shift-Tab from Replace focuses find field")
                try check(findController.results?.matches.count == 3, "live find previews every case-insensitive match")
                try check(findView.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: 3, effectiveRange: nil) != nil,
                    "live preview uses temporary highlighting")
                try check(!findPane.dirty || findView.string == fixture, "preview does not alter note text")
                try flush()
                try await search("cat", sensitive: true)
                try check(findController.results?.matches.count == 1 && !findPane.dirty, "case toggle refreshes matches without dirtying note")
                findController.find()
                try check(findView.selectedRange() == NSRange(location: 7, length: 3), "Find selects the next matching range")
                try await search("cat")
                findController.navigate()
                try check(findView.selectedRange().location == 11, "Find Next advances from selected match")
                findController.navigate()
                try check(findView.selectedRange().location == 3, "Find Next wraps at end of note")
                findController.navigate(backwards: true)
                try check(findView.selectedRange().location == 11, "Find Previous wraps at start of note")
                try await search("cat", all: true)
                findController.find()
                try check(findView.selectedRanges.count == 3 && findController.panel.findButton.title == "Find All", "All selects all matches and changes action labels")
                try await search("name=(\\w+)", regex: true, all: true)
                findController.panel.replaceField.stringValue = "$1: $0\\n"
                findView.breakUndoCoalescing()
                findController.replace()
                try await waitForFind()
                let replacedFixture = "📝 Cat cat CAT\nAlice: name=Alice\n\nBob: name=Bob\n\n"
                try check(findView.string == replacedFixture && findPane.dirty, "Replace All expands regex captures and escapes through native editing")
                try check(findPane.lineNumbers.lines.starts == LogicalLines(replacedFixture).starts, "bulk replacement keeps incremental line numbers correct")
                findView.undoManager?.undo()
                try await waitForFind()
                try check(findView.string == fixture, "one undo restores the complete Replace All operation")
                findView.undoManager?.redo()
                try await waitForFind()
                try check(findView.string == replacedFixture, "redo reapplies the complete Replace All operation")
                findView.undoManager?.undo()
                try await waitForFind()
                try await search("cat")
                findController.panel.replaceField.stringValue = "dog"
                findView.setSelectedRange(NSRange(location: 0, length: 0))
                findController.replace()
                try check(findView.string == fixture && findView.selectedRange().location == 3, "Replace first finds a match when selection does not match")
                findController.replace()
                try await waitForFind()
                try check(findView.string == "📝 dog cat CAT\nname=Alice\nname=Bob\n" && findView.selectedRange().location == 7,
                    "Replace changes one match and selects the next")
                findView.undoManager?.undo()
                try await waitForFind()
                try check(findView.string == fixture, "single replacement is undoable independently")
                try await search("(", regex: true)
                try check(findController.results == nil && !findController.panel.replaceButton.isEnabled && findController.panel.status.stringValue.contains("Invalid regex"),
                    "invalid regex appears inline and disables replacement")
                findController.replace()
                try check(findView.string == fixture, "invalid regex cannot change the note")
                try await search("name=(\\w+)", regex: true)
                findController.panel.replaceField.stringValue = "$9"
                findController.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: findController.panel.replaceField))
                try check(!findController.panel.replaceButton.isEnabled && findController.panel.status.stringValue.contains("No capture group"),
                    "invalid replacement references appear inline")
                try await search("$", regex: true, all: true)
                findController.find()
                try check(!findView.selectedRanges.isEmpty && !(findView as! EditorTextView).zeroWidthFindLocations.isEmpty,
                    "Find All handles empty regex matches with visible markers")
                findController.panel.replaceField.stringValue = "!"
                findController.replace()
                try await waitForFind()
                try check(findView.string.contains("CAT!\n") && findView.string.hasSuffix("!"), "Replace All handles zero-width line and end-of-note matches")
                findView.undoManager?.undo()
                try await waitForFind()
                try check(findView.string == fixture, "zero-width Replace All undoes in one step")
                try await search("cat")
                let priorEditor = findView
                newTab(nil)
                try await waitForFind()
                try check(findController.isVisible && findController.results?.matches.isEmpty == true, "open find panel follows newly selected note")
                try switchTab(findID)
                try await waitForFind()
                try check(editors[findID]?.textView === priorEditor && findController.results?.matches.count == 3, "switching back retains editor and refreshes find preview")
                findController.panel.findField.stringValue = "never matches"
                findController.refresh()
                findController.panel.findField.stringValue = "cat"
                findController.refresh()
                try await waitForFind()
                try check(findController.results?.query.text == "cat" && findController.results?.matches.count == 3, "obsolete asynchronous searches cannot overwrite newer results")
                let panel = findController.panel
                for width: CGFloat in [420, 960] {
                    panel.setFrameSize(NSSize(width: width, height: FindPanel.height))
                    panel.layoutSubtreeIfNeeded()
                    try check(panel.findField.frame.maxX < panel.findButton.frame.minX && panel.findButton.frame.maxX < panel.regexButton.frame.minX && panel.allButton.frame.maxX <= width,
                        "find controls fit window width \(Int(width))")
                }
                try check(findController.control(panel.findField, textView: findView, doCommandBy: #selector(NSResponder.cancelOperation(_:))) && !findController.isVisible,
                    "Escape in find field closes the panel")
                try check(findView.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: 3, effectiveRange: nil) == nil,
                    "closing find clears preview highlighting")
                showFind()
                try await waitForFind()
                findView.cancelOperation(nil)
                try check(!findController.isVisible, "Escape in editor also closes the find panel")
                newTab(nil)
                let duplicateView = editors[currentID!]!.textView
                let duplicateFixture = "First 📝\nsecond line"
                duplicateView.insertText(duplicateFixture, replacementRange: duplicateView.selectedRange())
                duplicateView.breakUndoCoalescing()
                try flush()
                duplicateView.undoManager?.removeAllActions()
                window.makeFirstResponder(duplicateView)
                let editMenu = NSApp.mainMenu!.items.first { $0.title == "Edit" }!.submenu!
                @MainActor func duplicateLine(_ title: String, _ arrow: Int) async throws {
                    let item = editMenu.items.first { $0.title == title }!
                    try check(item.keyEquivalent == String(Character(UnicodeScalar(arrow)!))
                        && item.keyEquivalentModifierMask == [.shift, .option] && item.target == nil
                        && duplicateView.validateUserInterfaceItem(item), "\(title) is bound to Shift-Option-arrow")
                    try check(NSApp.sendAction(item.action!, to: duplicateView, from: item), "\(title) dispatches to the editor")
                    try await Task.sleep(nanoseconds: 10_000_000) // Let the native undo group close.
                }
                try await duplicateLine("Duplicate Line Down", NSDownArrowFunctionKey)
                try check(duplicateView.string == duplicateFixture + "\nsecond line"
                    && duplicateView.selectedRange() == NSRange(location: (duplicateView.string as NSString).length, length: 0),
                    "Shift-Option-Down copies the last line below and moves the caret onto the copy")
                duplicateView.setSelectedRange(NSRange(location: 2, length: 3))
                try await duplicateLine("Duplicate Line Up", NSUpArrowFunctionKey)
                try check(duplicateView.string == "First 📝\nFirst 📝\nsecond line\nsecond line"
                    && duplicateView.selectedRange() == NSRange(location: 2, length: 3),
                    "Shift-Option-Up copies the line above and keeps the selection on the upper copy")
                duplicateView.setSelectedRange(NSRange(location: 0, length: (duplicateView.string as NSString).length))
                try await duplicateLine("Duplicate Line Down", NSDownArrowFunctionKey)
                let fourLines = "First 📝\nFirst 📝\nsecond line\nsecond line"
                try check(duplicateView.string == fourLines + "\n" + fourLines,
                    "Shift-Option-Down copies every selected line")
                try check(duplicateView.undoManager?.undoActionName == "Duplicate Line Down", "line duplication is named for undo")
                for _ in 0..<3 where duplicateView.string != duplicateFixture { duplicateView.undoManager?.undo() }
                try check(duplicateView.string == duplicateFixture, "undo restores the original lines")
                while duplicateView.undoManager?.canRedo == true { duplicateView.undoManager?.redo() }
                try check(duplicateView.string == fourLines + "\n" + fourLines, "redo reapplies line duplication")
                // Option-arrows move lines past their neighbor, with the selection.
                @MainActor func moveLine(_ title: String, _ arrow: Int) async throws {
                    let item = editMenu.items.first { $0.title == title }!
                    try check(item.keyEquivalent == String(Character(UnicodeScalar(arrow)!)) && item.keyEquivalentModifierMask == [.option]
                        && item.target == nil && duplicateView.validateUserInterfaceItem(item), "\(title) is bound to Option-arrow")
                    try check(NSApp.sendAction(item.action!, to: duplicateView, from: item), "\(title) dispatches to the editor")
                    try await Task.sleep(nanoseconds: 10_000_000)
                }
                let moveEditor = duplicateView as! EditorTextView
                @MainActor func replaceAll(_ text: String) {
                    duplicateView.setSelectedRange(NSRange(location: 0, length: (duplicateView.string as NSString).length))
                    duplicateView.insertText(text, replacementRange: duplicateView.selectedRange())
                }
                replaceAll("a\nb\nc")
                duplicateView.setSelectedRange(NSRange(location: 2, length: 0))
                try await moveLine("Move Line Up", NSUpArrowFunctionKey)
                try check(duplicateView.string == "b\na\nc" && duplicateView.selectedRange() == NSRange(location: 0, length: 0),
                    "Option-Up swaps a line with the one above and keeps the caret on it")
                try await moveLine("Move Line Up", NSUpArrowFunctionKey)
                try check(duplicateView.string == "b\na\nc", "Option-Up on the first line changes nothing")
                duplicateView.setSelectedRange(NSRange(location: 4, length: 1))
                try await moveLine("Move Line Up", NSUpArrowFunctionKey)
                try check(duplicateView.string == "b\nc\na" && duplicateView.selectedRange() == NSRange(location: 2, length: 1),
                    "the last line moves up without gaining or losing a line break")
                try await moveLine("Move Line Down", NSDownArrowFunctionKey)
                try check(duplicateView.string == "b\na\nc" && duplicateView.selectedRange() == NSRange(location: 4, length: 1),
                    "Option-Down moves a line below the last line")
                try await moveLine("Move Line Down", NSDownArrowFunctionKey)
                try check(duplicateView.string == "b\na\nc", "Option-Down on the last line changes nothing")
                replaceAll("1\n2\n3\n4\n")
                duplicateView.undoManager?.removeAllActions()
                moveEditor.setEditingSelectedRanges([NSValue(range: NSRange(location: 0, length: 0)), NSValue(range: NSRange(location: 4, length: 1))])
                try await moveLine("Move Line Down", NSDownArrowFunctionKey)
                try check(duplicateView.string == "2\n1\n4\n3\n"
                    && moveEditor.editingSelectedRanges.map(\.rangeValue) == [NSRange(location: 2, length: 0), NSRange(location: 6, length: 1)],
                    "each cursor moves its own line")
                try check(duplicateView.undoManager?.undoActionName == "Move Line Down", "moving lines is named for undo")
                duplicateView.undoManager?.undo()
                try check(duplicateView.string == "1\n2\n3\n4\n", "one undo restores every moved line")
                duplicateView.setSelectedRange(NSRange(location: 0, length: 3))
                try await moveLine("Move Line Down", NSDownArrowFunctionKey)
                try check(duplicateView.string == "3\n1\n2\n4\n" && duplicateView.selectedRange() == NSRange(location: 2, length: 3),
                    "a multi-line selection moves as a block")
                replaceAll("a\n")
                duplicateView.setSelectedRange(NSRange(location: 2, length: 0))
                try await moveLine("Move Line Up", NSUpArrowFunctionKey)
                try check(duplicateView.string == "\na" && duplicateView.selectedRange() == NSRange(location: 0, length: 0),
                    "an empty last line moves up")
                replaceAll("")
                try await moveLine("Move Line Down", NSDownArrowFunctionKey)
                try check(duplicateView.string.isEmpty, "moving a line in an empty note changes nothing")
                newTab(nil)
                let occurrenceID = currentID!
                let occurrencePane = editors[occurrenceID]!
                let occurrenceView = occurrencePane.textView
                let occurrenceFixture = "📝 KSHA ksha KSHA KSHA-long\na.b aXb a.b\n"
                occurrenceView.insertText(occurrenceFixture, replacementRange: occurrenceView.selectedRange())
                occurrencePane.layoutEditor()
                try check(occurrenceView.frame.origin == .zero, "short notes stay anchored at the top of the editor")
                occurrenceView.breakUndoCoalescing()
                try flush()
                occurrenceView.undoManager?.removeAllActions() // Fixture creation is not part of the editing action under test.
                @MainActor func waitForOccurrences() async throws {
                    // Native undo groups close at the next event-loop turn, even when
                    // no selection remains to trigger a background matching job.
                    try await Task.sleep(nanoseconds: 10_000_000)
                    let deadline = Date().addingTimeInterval(5)
                    while occurrenceController.isSearching && Date() < deadline {
                        try await Task.sleep(nanoseconds: 10_000_000)
                    }
                    try check(!occurrenceController.isSearching, "selection matching finishes")
                }
                occurrenceView.setSelectedRange(NSRange(location: 13, length: 4))
                try await waitForOccurrences()
                try check(occurrenceController.matches?.ranges.map(\.location) == [3, 13, 18] && !findController.isVisible,
                    "selected text highlights matching case-sensitive occurrences without Find")
                try check(occurrenceView.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: 3, effectiveRange: nil) != nil
                    && occurrenceView.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: 8, effectiveRange: nil) == nil,
                    "selection preview highlights exact repeats but not different case")
                try check(!occurrencePane.dirty && occurrenceView.string == occurrenceFixture,
                    "occurrence highlighting does not dirty or change the note")
                let occurrenceItem = findMenu.items.first { $0.keyEquivalent == "d" && $0.keyEquivalentModifierMask == .command }!
                window.makeFirstResponder(occurrenceView)
                try check(NSApp.sendAction(occurrenceItem.action!, to: occurrenceItem.target, from: occurrenceItem), "Command-D menu binding dispatches select next occurrence")
                try await waitForOccurrences()
                try check(occurrenceView.selectedRanges.map(\.rangeValue.location) == [13, 18], "Command-D adds the next occurrence and keeps the first")
                selectNextOccurrence()
                try check(occurrenceView.selectedRanges.map(\.rangeValue.location) == [3, 13, 18], "Command-D wraps and retains all earlier selections")
                selectNextOccurrence()
                try check(occurrenceView.selectedRanges.count == 3 && !findController.isVisible, "Command-D stops adding when all occurrences are selected")
                occurrenceView.setSelectedRange(NSRange(location: 13, length: 4))
                let allOccurrencesItem = findMenu.items.first { $0.keyEquivalent == "d" && $0.keyEquivalentModifierMask == [.command, .shift] }!
                try check(NSApp.sendAction(allOccurrencesItem.action!, to: allOccurrencesItem.target, from: allOccurrencesItem), "Command-Shift-D menu binding dispatches select all occurrences")
                try await waitForOccurrences()
                try check((occurrenceView as! EditorTextView).editingSelectedRanges.map(\.rangeValue.location) == [3, 13, 18] && !findController.isVisible,
                    "Command-Shift-D selects every exact occurrence without opening Find")
                selectAllOccurrences()
                try check((occurrenceView as! EditorTextView).editingSelectedRanges.count == 3 && !occurrencePane.dirty,
                    "select all occurrences is repeatable and does not alter note contents")
                occurrenceView.setSelectedRange(NSRange(location: 4, length: 0))
                selectAllOccurrences()
                try await waitForOccurrences()
                try check((occurrenceView as! EditorTextView).editingSelectedRanges.map(\.rangeValue.location) == [3, 13, 18],
                    "Command-Shift-D from a caret selects its word and every occurrence while matching is pending")
                occurrenceView.insertText("item", replacementRange: NSRange(location: NSNotFound, length: 0))
                try await waitForOccurrences()
                try check(occurrenceView.string == "📝 item ksha item item-long\na.b aXb a.b\n", "native typing replaces every selected occurrence")
                occurrenceView.undoManager?.undo()
                try await waitForOccurrences()
                try check(occurrenceView.string == occurrenceFixture, "one undo restores multi-selection typing")
                occurrenceView.undoManager?.redo()
                try await waitForOccurrences()
                try check(occurrenceView.string == "📝 item ksha item item-long\na.b aXb a.b\n", "redo reapplies multi-selection typing")
                occurrenceView.undoManager?.undo()
                try await waitForOccurrences()
                occurrenceView.setSelectedRange(NSRange(location: 4, length: 0))
                try await waitForOccurrences()
                selectNextOccurrence()
                try await waitForOccurrences()
                try check(occurrenceView.selectedRange() == NSRange(location: 3, length: 4), "Command-D at a caret first selects the native word")
                selectNextOccurrence()
                try await waitForOccurrences()
                try check(occurrenceView.selectedRanges.count == 2, "a second Command-D adds a matching word")
                occurrenceView.cancelOperation(nil)
                try check(occurrenceView.selectedRanges.count == 1, "Escape exits multiple selections without opening Find")
                occurrenceView.setSelectedRange(NSRange(location: 0, length: 0))
                try await waitForOccurrences()
                try check(occurrenceController.matches == nil
                    && occurrenceView.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: 3, effectiveRange: nil) == nil,
                    "clicking away clears occurrence highlights")
                occurrenceView.setSelectedRange(NSRange(location: 3, length: 4))
                selectNextOccurrence()
                selectNextOccurrence()
                try await waitForOccurrences()
                try check(occurrenceView.selectedRanges.count == 3, "rapid Command-D presses queue while matching runs")
                updateStatusBar()
                try check(statusBar.occurrences.stringValue == "3 of 3 occurrences"
                    && statusBar.position.stringValue == "Ln 1, Col 3 · 3 selections (12 chars)",
                    "status bar reports multiple selections and selected occurrences")
                let savedSelections = (occurrenceView as! EditorTextView).editingSelectedRanges
                occurrenceView.setSelectedRange(NSRange(location: 31, length: 0))
                try await waitForOccurrences()
                updateStatusBar()
                try check(statusBar.position.stringValue == "Ln 2, Col 4" && statusBar.occurrences.stringValue.isEmpty,
                    "status bar shows the caret's logical line and column")
                let statusFrame = statusBar.frame, editorHeight = occurrencePane.scroll.frame.height
                try check(!statusBar.isHidden && statusFrame.maxY == root.bounds.height
                    && occurrencePane.scroll.frame.maxY == statusFrame.minY, "status bar sits below the editor")
                let statusItem = NSApp.mainMenu!.items.compactMap(\.submenu).flatMap(\.items).first { $0.title == "Status Bar" }!
                try check(NSApp.sendAction(statusItem.action!, to: statusItem.target, from: statusItem)
                    && statusBar.isHidden && occurrencePane.scroll.frame.height == editorHeight + StatusBar.height
                    && !EditorPreferences(defaults: preferencesDefaults).showsStatusBar,
                    "View ▸ Status Bar hides the bar, gives the editor its space, and persists")
                _ = NSApp.sendAction(statusItem.action!, to: statusItem.target, from: statusItem)
                try check(!statusBar.isHidden && occurrencePane.scroll.frame.height == editorHeight, "View ▸ Status Bar shows it again")
                (occurrenceView as! EditorTextView).setEditingSelectedRanges(savedSelections) // Later checks continue from these.
                try await waitForOccurrences()
                newTab(nil)
                let spaceView = editors[currentID!]!.textView
                spaceView.insertText("        a\n      b\n", replacementRange: spaceView.selectedRange())
                window.makeFirstResponder(spaceView)
                spaceView.setSelectedRange(NSRange(location: 0, length: 4))
                try await waitForOccurrences()
                try check(occurrenceController.matches != nil
                    && spaceView.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: 4, effectiveRange: nil) != nil
                    && spaceView.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: 14, effectiveRange: nil) == nil,
                    "whitespace selections highlight non-overlapping repeats")
                selectNextOccurrence()
                selectNextOccurrence()
                try check((spaceView as! EditorTextView).editingSelectedRanges.map(\.rangeValue.location) == [0, 4, 10],
                    "Command-D on whitespace walks left to right without overlapping")
                spaceView.setSelectedRange(NSRange(location: 0, length: 1))
                selectAllOccurrences()
                try await waitForOccurrences()
                try check((spaceView as! EditorTextView).editingSelectedRanges.count == 14, "Command-Shift-D selects every single space")
                try switchTab(occurrenceID)
                try await waitForOccurrences()
                showFind()
                try await waitForFind()
                try check(findController.results?.matches.count == 4 && occurrenceController.matches == nil,
                    "Find takes over highlighting and retains its independent case-insensitive behavior")
                findController.close()
                try await waitForOccurrences()
                try check(occurrenceController.matches?.ranges.count == 3, "closing Find restores exact selection matching")
                newTab(nil)
                try await waitForOccurrences()
                try check(occurrenceController.matches == nil, "switching to an empty note clears occurrence state")
                try switchTab(occurrenceID)
                try await waitForOccurrences()
                try check(editors[occurrenceID]?.textView === occurrenceView && occurrenceView.selectedRanges.count == 3,
                    "tab switches retain the editor and its multiple selections")
                try check(occurrenceController.matches?.ranges.count == 3, "returning to a note restores occurrence preview")
                newTab(nil)
                let multiPane = editors[currentID!]!
                let multiView = multiPane.textView
                multiView.insertText("🐱 a 🐱", replacementRange: multiView.selectedRange())
                multiView.selectedRanges = [NSValue(range: NSRange(location: 0, length: 2)), NSValue(range: NSRange(location: 5, length: 2))]
                multiView.insertText("xy", replacementRange: NSRange(location: NSNotFound, length: 0))
                try await waitForOccurrences()
                try check(multiView.string == "xy a xy" && (multiView as! EditorTextView).editingSelectedRanges.count == 2, "multi-selection replacement retains both insertion points")
                multiView.insertText("!", replacementRange: NSRange(location: NSNotFound, length: 0))
                try await waitForOccurrences()
                try check(multiView.string == "xy! a xy!", "continued typing inserts at every caret")
                multiView.undoManager?.removeAllActions()
                multiView.deleteBackward(nil)
                try await waitForOccurrences()
                try check(multiView.string == "xy a xy", "Backspace deletes at every caret")
                multiView.undoManager?.undo()
                try await waitForOccurrences()
                try check(multiView.string == "xy! a xy!", "multi-caret deletion is undoable in one step")
                multiView.undoManager?.redo()
                try await waitForOccurrences()
                try check(multiView.string == "xy a xy", "multi-caret deletion can be redone")
                multiView.setSelectedRange(NSRange(location: 0, length: (multiView.string as NSString).length))
                multiView.insertText("🐱 a 🐱", replacementRange: multiView.selectedRange())
                multiView.undoManager?.removeAllActions()
                (multiView as! EditorTextView).setEditingSelectedRanges([NSValue(range: NSRange(location: 2, length: 0)), NSValue(range: NSRange(location: 7, length: 0))])
                multiView.deleteBackward(nil)
                try await waitForOccurrences()
                try check(multiView.string == " a ", "multi-caret Backspace removes whole Unicode characters")
                multiView.undoManager?.undo()
                try await waitForOccurrences()
                (multiView as! EditorTextView).setEditingSelectedRanges([NSValue(range: NSRange(location: 0, length: 0)), NSValue(range: NSRange(location: 5, length: 0))])
                multiView.deleteForward(nil)
                try await waitForOccurrences()
                try check(multiView.string == " a ", "multi-caret forward delete removes whole Unicode characters")
                multiView.setSelectedRange(NSRange(location: 0, length: (multiView.string as NSString).length))
                multiView.insertText("aaaa", replacementRange: multiView.selectedRange())
                (multiView as! EditorTextView).setEditingSelectedRanges([NSValue(range: NSRange(location: 0, length: 2)), NSValue(range: NSRange(location: 2, length: 2))])
                multiView.insertText("b", replacementRange: NSRange(location: NSNotFound, length: 0))
                try await waitForOccurrences()
                try check(multiView.string == "bb", "adjacent selections each receive their own replacement")
                // Save and restore every pasteboard type so tests leave the user's clipboard intact.
                let clipboard = NSPasteboard.general
                let clipboardItems = clipboard.pasteboardItems?.map { item -> NSPasteboardItem in
                    let copy = NSPasteboardItem()
                    for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
                    return copy
                } ?? []
                do {
                    defer { clipboard.clearContents(); if !clipboardItems.isEmpty { clipboard.writeObjects(clipboardItems) } }
                    clipboard.clearContents()
                    clipboard.setString("p\nq", forType: .string)
                    (multiView as! EditorTextView).setEditingSelectedRanges([NSValue(range: NSRange(location: 0, length: 1)), NSValue(range: NSRange(location: 1, length: 1))])
                    multiView.paste(nil)
                    try await waitForOccurrences()
                    try check(multiView.string == "pq", "paste spreads one line per selection when the counts match")
                    let editor = multiView as! EditorTextView
                    try check(editor.editingSelectedRanges.map(\.rangeValue.location) == [1, 2], "spread paste leaves a caret after each line")
                    clipboard.clearContents()
                    clipboard.setString("x\ny\nz", forType: .string)
                    editor.setEditingSelectedRanges([NSValue(range: NSRange(location: 0, length: 1)), NSValue(range: NSRange(location: 1, length: 1))])
                    multiView.paste(nil)
                    try await waitForOccurrences()
                    try check(multiView.string == "x\ny\nzx\ny\nz", "paste inserts all text into every selection when line counts differ")
                    try check(EditorTextView.distributedPaste("a\nb\n", pieces: nil, count: 2) == ["a", "b"]
                              && EditorTextView.distributedPaste("a\r\nb\r\n", pieces: nil, count: 2) == ["a", "b"]
                              && EditorTextView.distributedPaste("a\nb", pieces: nil, count: 1) == nil
                              && EditorTextView.distributedPaste("a b", pieces: nil, count: 2) == nil,
                        "line spreading ignores one trailing line break and needs a matching count")
                    // Command-click adds carets; typing reaches each one.
                    multiView.setSelectedRange(NSRange(location: 0, length: (multiView.string as NSString).length))
                    multiView.insertText("one\ntwo\nthree", replacementRange: multiView.selectedRange())
                    multiView.setSelectedRange(NSRange(location: 3, length: 0))
                    editor.commandClickCaret(at: 7)
                    editor.commandClickCaret(at: 13)
                    try check(editor.editingSelectedRanges.map(\.rangeValue.location) == [3, 7, 13], "Command-click adds a caret at each click")
                    editor.commandClickCaret(at: 7)
                    try check(editor.editingSelectedRanges.map(\.rangeValue.location) == [3, 13], "Command-click on a caret removes it")
                    editor.commandClickCaret(at: 7)
                    multiView.insertText(";", replacementRange: NSRange(location: NSNotFound, length: 0))
                    try await waitForOccurrences()
                    try check(multiView.string == "one;\ntwo;\nthree;", "typing inserts at every Command-clicked caret")
                    editor.commandClickCaret(at: 4)
                    try check(editor.editingSelectedRanges.count == 2, "Command-click removes a caret only while others remain")
                    try check(EditorTextView.normalizedSelections([NSRange(location: 5, length: 0), NSRange(location: 2, length: 3), NSRange(location: 5, length: 0)])
                              == [NSRange(location: 2, length: 3)], "a caret at the edge of a selection merges into it")
                    // A multiple-selection copy keeps each selection's text for a later paste.
                    editor.setEditingSelectedRanges([NSValue(range: NSRange(location: 0, length: 3)), NSValue(range: NSRange(location: 5, length: 3))])
                    multiView.copy(nil)
                    try check(clipboard.string(forType: .string) == "one\ntwo", "multiple-selection copy joins selections with line breaks")
                    editor.setEditingSelectedRanges([NSValue(range: NSRange(location: 4, length: 0)), NSValue(range: NSRange(location: 9, length: 0))])
                    multiView.paste(nil)
                    try await waitForOccurrences()
                    try check(multiView.string == "one;one\ntwo;two\nthree;", "copied selections paste one per caret")
                    clipboard.clearContents()
                    clipboard.setString("one\ntwo", forType: .string)
                    try check(EditorTextView.distributedPaste("a\nb", pieces: ["x", "y"], count: 2) == ["a", "b"],
                        "stale selection pieces never override different clipboard text")
                }
                // Arrow-key commands move every caret; Shift variants extend each selection.
                do {
                    let editor = multiView as! EditorTextView
                    @MainActor func carets() -> [NSRange] { editor.editingSelectedRanges.map(\.rangeValue) }
                    func at(_ locations: [Int]) -> [NSRange] { locations.map { NSRange(location: $0, length: 0) } }
                    multiView.setSelectedRange(NSRange(location: 0, length: (multiView.string as NSString).length))
                    multiView.insertText("abc\nde\nfghi", replacementRange: multiView.selectedRange())
                    editor.setEditingSelectedRanges(at([1, 5, 8]).map { NSValue(range: $0) })
                    editor.doCommand(by: #selector(NSResponder.moveToRightEndOfLine(_:)))
                    try check(carets() == at([3, 6, 11]), "Command-Right moves every caret to the end of its line")
                    editor.doCommand(by: #selector(NSResponder.moveToLeftEndOfLine(_:)))
                    try check(carets() == at([0, 4, 7]), "Command-Left moves every caret to the start of its line")
                    editor.doCommand(by: #selector(NSResponder.moveRight(_:)))
                    try check(carets() == at([1, 5, 8]), "Right moves every caret")
                    editor.doCommand(by: #selector(NSResponder.moveWordRightAndModifySelection(_:)))
                    try check(carets() == [NSRange(location: 1, length: 2), NSRange(location: 5, length: 1), NSRange(location: 8, length: 3)],
                        "Shift-Option-Right extends every selection to the word end")
                    editor.doCommand(by: #selector(NSResponder.moveLeftAndModifySelection(_:)))
                    try check(carets() == [NSRange(location: 1, length: 1), NSRange(location: 5, length: 0), NSRange(location: 8, length: 2)],
                        "Shift-Left shrinks each selection from its moving end")
                    editor.doCommand(by: #selector(NSResponder.moveLeftAndModifySelection(_:)))
                    editor.doCommand(by: #selector(NSResponder.moveLeftAndModifySelection(_:)))
                    try check(carets() == [NSRange(location: 0, length: 1), NSRange(location: 3, length: 2), NSRange(location: 8, length: 0)],
                        "Shift-Left keeps extending past the anchor")
                    multiView.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0))
                    try await waitForOccurrences()
                    try check(multiView.string == "XbcXe\nfXghi", "typing after moving carets reaches each of them")
                    editor.setEditingSelectedRanges(at([1, 5, 8]).map { NSValue(range: $0) })
                    editor.doCommand(by: #selector(NSResponder.moveDown(_:)))
                    try check(carets().count == 2, "carets that move onto the same position merge")
                    editor.setEditingSelectedRanges(at([1, 5]).map { NSValue(range: $0) })
                    editor.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
                    try check(carets() == at([0]), "moving to the start of the note leaves one caret")
                    editor.setEditingSelectedRanges(at([1, 5]).map { NSValue(range: $0) })
                    editor.doCommand(by: #selector(NSResponder.pageDown(_:)))
                    try check(carets().count == 1, "Page Down keeps one caret")
                    // Extra carets are native indicators, matching AppKit's caret. AppKit shows carets only in
                    // the key window, so these run when the test window is key (activating breaks later checks).
                    window.makeKeyAndOrderFront(nil)
                    window.makeFirstResponder(multiView)
                    try await Task.sleep(nanoseconds: 300_000_000)
                    editor.setEditingSelectedRanges(at([1, 5, 8]).map { NSValue(range: $0) })
                    multiView.displayIfNeeded()
                    if window.isKeyWindow, let native = editor.nativeCaretView {
                        let frames = editor.extraCaretFrames
                        try check(frames.count == 2 && frames.allSatisfy { $0.width == native.frame.width },
                            "extra carets are native indicators as wide as AppKit's caret")
                        try check(editor.caretFrame(at: 1) == native.frame, "caret placement matches AppKit's own caret")
                        try check(frames == [5, 8].compactMap { editor.caretFrame(at: $0) }, "extra carets sit on their lines at full line height")
                    }
                    editor.setEditingSelectedRanges([NSValue(range: NSRange(location: 1, length: 0))])
                    multiView.displayIfNeeded()
                    try check(editor.extraCaretFrames.isEmpty, "extra carets disappear with a single selection")
                }
                try check(multiPane.lineNumbers.lines.starts == LogicalLines(multiView.string).starts,
                    "multi-selection edits preserve the incremental line index")
                try flush()
                try check(try store.text(currentID!) == multiView.string, "multi-selection edits persist through normal autosave storage")
                try flush()
                // Syntax is a visual overlay over the same native plain-text and undo system.
                newTab(nil)
                let syntaxID = currentID!, syntaxPane = editors[currentID!]!, syntaxView = editors[currentID!]!.textView
                @MainActor func waitForSyntax(_ target: EditorPane) async throws {
                    let deadline = Date().addingTimeInterval(5)
                    while target.syntax.isHighlighting && Date() < deadline {
                        try await Task.sleep(nanoseconds: 10_000_000)
                    }
                    try check(!target.syntax.isHighlighting, "automatic syntax detection finishes")
                }
                let yamlPaste = "# Deployment\nservice: api\nenabled: true\nreplicas: 3\n"
                do {
                    let savedItems = clipboard.pasteboardItems?.map { item -> NSPasteboardItem in
                        let copy = NSPasteboardItem()
                        for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
                        return copy
                    } ?? []
                    defer { clipboard.clearContents(); if !savedItems.isEmpty { clipboard.writeObjects(savedItems) } }
                    clipboard.clearContents()
                    clipboard.setString(yamlPaste, forType: .string)
                    syntaxView.paste(nil)
                    try await waitForSyntax(syntaxPane)
                    try check(syntaxPane.syntax.language == .yaml && syntaxView.string == yamlPaste, "native paste automatically detects YAML without changing source")
                    syntaxView.selectAll(nil)
                    syntaxView.copy(nil)
                    try check(clipboard.string(forType: .string) == yamlPaste, "copying highlighted text preserves plain source")
                }
                let keyOffset = (yamlPaste as NSString).range(of: "service").location
                @MainActor func syntaxColor(_ offset: Int) -> NSColor? {
                    syntaxView.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: offset, effectiveRange: nil) as? NSColor
                }
                try check(syntaxColor(keyOffset) != nil && syntaxColor(keyOffset) != syntaxView.textColor, "YAML keys receive temporary foreground colors")
                try check(syntaxView.textStorage?.attribute(.foregroundColor, at: keyOffset, effectiveRange: nil) as? NSColor == syntaxView.textColor,
                    "syntax colors never enter stored text attributes")
                try flush()
                syntaxView.setSelectedRange(NSRange(location: keyOffset, length: 7))
                let syntaxSelection = syntaxView.selectedRange()
                let previousColor = syntaxColor(keyOffset)
                syntaxPane.applyAppearance(brightness: 0.9, showsLineNumbers: true)
                syntaxPane.applyFont(size: 16)
                try check(syntaxColor(keyOffset) != nil && syntaxColor(keyOffset) != previousColor,
                    "syntax palette follows brightness and survives font changes")
                try check(!syntaxPane.dirty && syntaxView.selectedRange() == syntaxSelection && syntaxView.string == yamlPaste,
                    "syntax appearance preserves selection and does not dirty notes")
                try check(syntaxView.typingAttributes[.foregroundColor] as? NSColor == syntaxView.textColor,
                    "typing attributes retain the plain foreground color")
                showFind()
                try await search("service")
                try check(syntaxColor(keyOffset) != nil && syntaxView.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: keyOffset, effectiveRange: nil) != nil,
                    "find highlights coexist with syntax colors")
                syntaxView.cancelOperation(nil)
                try check(syntaxColor(keyOffset) != nil && syntaxView.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: keyOffset, effectiveRange: nil) == nil,
                    "closing Find preserves syntax colors")
                syntaxView.setSelectedRange(NSRange(location: 0, length: 0))
                try switchTab(occurrenceID)
                try switchTab(syntaxID)
                try check(editors[syntaxID] === syntaxPane && syntaxColor(keyOffset) != nil,
                    "tab switching retains syntax, editor and native undo manager")
                syntaxView.undoManager?.undo()
                try await waitForSyntax(syntaxPane)
                try check(syntaxView.string.isEmpty && syntaxPane.syntax.language == .plain,
                    "highlighting does not add undo actions after paste")
                syntaxView.undoManager?.redo()
                try await waitForSyntax(syntaxPane)
                try check(syntaxView.string == yamlPaste && syntaxPane.syntax.language == .yaml,
                    "redo re-detects and highlights pasted YAML")
                // Programmatic test edits can share an AppKit event undo group. Paste undo/redo
                // is already checked; isolate this next native typing action from that fixture.
                syntaxView.undoManager?.removeAllActions()
                syntaxView.setSelectedRange(NSRange(location: (syntaxView.string as NSString).length, length: 0))
                syntaxView.breakUndoCoalescing()
                syntaxView.insertText("\n# trailing comment", replacementRange: NSRange(location: (syntaxView.string as NSString).length, length: 0))
                try check(syntaxPane.syntax.isHighlighting && syntaxColor(keyOffset) != nil,
                    "existing syntax stays visible while an edit is being analyzed")
                try await waitForSyntax(syntaxPane)
                syntaxView.undoManager?.undo()
                try await waitForSyntax(syntaxPane)
                try check(syntaxView.string == yamlPaste, "syntax refresh leaves native typing undo intact")
                let markdownPaste = "# Plan 📝\n\n- Ship **today**\n\nUse `code` and [docs](https://example.test).\n"
                syntaxView.breakUndoCoalescing()
                syntaxView.insertText(markdownPaste, replacementRange: NSRange(location: 0, length: (syntaxView.string as NSString).length))
                try await waitForSyntax(syntaxPane)
                try check(syntaxPane.syntax.language == .markdown && syntaxColor(0) != nil,
                    "replacing YAML with Markdown automatically switches syntax")
                syntaxView.insertText("enabled: true", replacementRange: NSRange(location: 0, length: (syntaxView.string as NSString).length))
                syntaxView.insertText("A plain note", replacementRange: NSRange(location: 0, length: (syntaxView.string as NSString).length))
                try await waitForSyntax(syntaxPane)
                try check(syntaxPane.syntax.language == .plain && syntaxColor(0) == nil,
                    "rapid format changes discard stale syntax jobs and clear colors")
                syntaxView.insertText(markdownPaste, replacementRange: NSRange(location: 0, length: (syntaxView.string as NSString).length))
                try await waitForSyntax(syntaxPane)
                try flush()
                try check(try store.text(syntaxID) == markdownPaste, "highlighted notes persist as exact UTF-8 source")
                try close(syntaxID)
                try restore(syntaxID)
                let restoredSyntaxPane = editors[syntaxID]!
                try await waitForSyntax(restoredSyntaxPane)
                try check(restoredSyntaxPane.syntax.language == .markdown && restoredSyntaxPane.textView.string == markdownPaste,
                    "restored notes detect syntax from their plain-text content")
                // Links: hovering underlines a link's own glyphs, and Command-click finds it the same way.
                do {
                    newTab(nil)
                    let linkID = currentID!, linkPane = editors[linkID]!, linkView = linkPane.textView
                    let linkSource = "# Links\n\nRead [the docs](https://example.com/docs) or https://example.org.\n"
                    linkView.insertText(linkSource, replacementRange: NSRange(location: 0, length: 0))
                    try await waitForSyntax(linkPane)
                    let linkStyler = linkPane.syntax.styler
                    @MainActor func point(_ needle: String) -> NSPoint {
                        let manager = linkView.layoutManager!, location = (linkView.string as NSString).range(of: needle).location
                        let glyphs = manager.glyphRange(forCharacterRange: NSRange(location: location, length: 1), actualCharacterRange: nil)
                        let rect = manager.boundingRect(forGlyphRange: glyphs, in: linkView.textContainer!)
                        return NSPoint(x: rect.midX + linkView.textContainerOrigin.x, y: rect.midY + linkView.textContainerOrigin.y)
                    }
                    @MainActor func target(_ needle: String) -> String? { linkStyler.link(at: point(needle))?.url.absoluteString }
                    let pastLine = NSPoint(x: linkView.bounds.maxX - 2, y: point("example.org").y)
                    try check(target("the docs") == "https://example.com/docs" && target("example.com/docs") == "https://example.com/docs"
                        && target("example.org") == "https://example.org" && target("Read") == nil && target("org.") == "https://example.org"
                        && linkStyler.link(at: pastLine) == nil, "links are hit only over their own text, without trailing punctuation")
                    @MainActor func underlined(_ needle: String) -> Bool {
                        let location = (linkView.string as NSString).range(of: needle).location
                        return linkView.layoutManager!.temporaryAttribute(.underlineStyle, atCharacterIndex: location, effectiveRange: nil) != nil
                    }
                    @MainActor func move(to needle: String?) {
                        let local = needle.map(point) ?? NSPoint(x: linkView.bounds.maxX - 2, y: point("Read").y)
                        let event = NSEvent.mouseEvent(with: .mouseMoved, location: linkView.convert(local, to: nil), modifierFlags: [],
                            timestamp: 0, windowNumber: linkView.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
                        linkView.mouseMoved(with: event)
                    }
                    move(to: "the docs")
                    try check(underlined("[the docs]") && underlined("https://example.com") && !underlined("https://example.org"),
                        "hovering a link underlines all of it")
                    move(to: "example.org")
                    try check(!underlined("[the docs]") && underlined("https://example.org") && !underlined("."), "the underline follows the pointer")
                    move(to: nil)
                    try check(!underlined("https://example.org"), "moving off a link removes its underline")
                    // Typing before a link moves it at once, before the next analysis.
                    linkView.setSelectedRange(NSRange(location: (linkView.string as NSString).range(of: "Read").location, length: 0))
                    linkView.insertText("Now ", replacementRange: linkView.selectedRange())
                    try check(target("the docs") == "https://example.com/docs", "typing before a link keeps it under its text")
                    try await waitForSyntax(linkPane)
                    linkPane.setStylesMarkdown(false)
                    try check(linkStyler.links.isEmpty && target("the docs") == nil, "Styled Markdown off makes links plain text")
                    linkPane.setStylesMarkdown(true)
                    try check(linkStyler.links.count == 2, "Styled Markdown on restores links")
                    try flush()
                    try check(try store.text(linkID) == linkSource.replacingOccurrences(of: "Read", with: "Now Read"),
                        "links never change the note")
                    try close(linkID)
                }
                // Markdown typography uses real layout attributes, which must never reach the file, clipboard or undo.
                newTab(nil)
                let typeID = currentID!, typePane = editors[typeID]!, typeView = typePane.textView
                let typeSource = "# Title\n\nBody with **bold** and `code`.\n\n```\nlet x = 1\n```\n## Next\n"
                typeView.insertText(typeSource, replacementRange: NSRange(location: 0, length: 0))
                try await waitForSyntax(typePane)
                let bodySize = typePane.syntax.styler.baseFont.pointSize
                @MainActor func storedFont(_ offset: Int) -> NSFont? {
                    typeView.textStorage?.attribute(.font, at: offset, effectiveRange: nil) as? NSFont
                }
                @MainActor func offset(_ needle: String) -> Int { (typeView.string as NSString).range(of: needle).location }
                @MainActor func spacing(_ offset: Int) -> (before: CGFloat, after: CGFloat) {
                    let style = typeView.textStorage?.attribute(.paragraphStyle, at: offset, effectiveRange: nil) as? NSParagraphStyle
                    return (style?.paragraphSpacingBefore ?? -1, style?.paragraphSpacing ?? -1)
                }
                @MainActor func isBold(_ offset: Int) -> Bool {
                    storedFont(offset).map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } ?? false
                }
                let headingSize = storedFont(offset("Title"))?.pointSize ?? 0
                try check(typePane.syntax.language == .markdown && headingSize > bodySize && isBold(offset("Title"))
                    && storedFont(offset("Body"))?.pointSize == bodySize && !isBold(offset("Body")), "Markdown headings are set larger and bold")
                try check(spacing(0).after > 0 && spacing(offset("## Next")).before > 0 && spacing(offset("Body")) == (0, 0),
                    "Markdown headings get paragraph spacing; body text does not")
                try check(isBold(offset("bold")) && storedFont(offset("bold"))?.pointSize == bodySize, "Markdown strong text is bold at body size")
                try check(typePane.syntax.styler.backgrounds.map(\.style) == [.inlineCode, .codeBlock]
                    && spacing(offset("```")).before > 0, "Markdown code gets drawn backgrounds and block spacing")
                @MainActor func labelMatchesText(_ line: Int, _ character: Int) -> Bool {
                    guard let manager = typeView.layoutManager, let label = typePane.lineNumbers.baseline(for: line) else { return false }
                    let glyph = manager.glyphIndexForCharacter(at: character)
                    let text = typeView.textContainerOrigin.y + manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
                        + manager.location(forGlyphAt: glyph).y
                    return abs(label - text) < 0.5
                }
                try check(labelMatchesText(0, offset("Title")) && labelMatchesText(2, offset("Body")) && labelMatchesText(4, offset("```"))
                    && labelMatchesText(7, offset("Next")), "line numbers follow heading baselines and paragraph spacing")
                try flush()
                try check(try store.text(typeID) == typeSource, "styled Markdown persists as exact source")
                do {
                    let savedItems = clipboard.pasteboardItems?.map { item -> NSPasteboardItem in
                        let copy = NSPasteboardItem()
                        for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
                        return copy
                    } ?? []
                    defer { clipboard.clearContents(); if !savedItems.isEmpty { clipboard.writeObjects(savedItems) } }
                    typeView.selectAll(nil)
                    typeView.copy(nil)
                    try check(clipboard.string(forType: .string) == typeSource && clipboard.data(forType: .rtf) == nil,
                        "copying styled Markdown yields plain text only")
                }
                typeView.undoManager?.removeAllActions()
                // Return at the end of a heading starts a body-sized line at once, before analysis runs.
                typeView.setSelectedRange(NSRange(location: offset("Title") + 5, length: 0))
                typeView.insertText("\n", replacementRange: typeView.selectedRange())
                typeView.insertText("x", replacementRange: typeView.selectedRange())
                let typedLine = offset("Title") + 6
                try check(storedFont(typedLine)?.pointSize == bodySize && spacing(typedLine).before == 0 && spacing(typedLine).after == 0
                    && storedFont(offset("Title"))?.pointSize == headingSize, "a new line after a heading is body text immediately")
                // Typing inside a heading keeps its size; typing after bold text is not bold.
                typeView.setSelectedRange(NSRange(location: offset("Title") + 2, length: 0))
                typeView.insertText("Q", replacementRange: typeView.selectedRange())
                typeView.setSelectedRange(NSRange(location: offset("**bold**") + 8, length: 0))
                typeView.insertText("z", replacementRange: typeView.selectedRange())
                try check(storedFont(offset("TiQtle") + 2)?.pointSize == headingSize && !isBold(offset("**bold**") + 8),
                    "typed text continues the heading it is in and not the bold run it follows")
                try await waitForSyntax(typePane)
                try check(storedFont(typedLine)?.pointSize == bodySize && storedFont(offset("TiQtle"))?.pointSize == headingSize,
                    "analysis agrees with edit-time styling")
                // Removing the heading marker drops its size and spacing at once; undo brings them back.
                let markerEnd = offset("TiQtle")
                typeView.breakUndoCoalescing()
                typeView.setSelectedRange(NSRange(location: 0, length: markerEnd))
                typeView.insertText("", replacementRange: typeView.selectedRange())
                try check(storedFont(0)?.pointSize == bodySize && spacing(0) == (0, 0), "deleting # resets the heading immediately")
                try await waitForSyntax(typePane)
                typeView.undoManager?.undo()
                try await waitForSyntax(typePane)
                // Test edits can share one undo group, so check the heading rather than exact text.
                try check(typeView.string.hasPrefix("# Ti") && storedFont(2)?.pointSize == headingSize && spacing(0).after > 0,
                    "undo restores a heading's typography")
                // Zoom rebuilds every role from the new base font.
                typePane.applyFont(size: bodySize + 4)
                try check(storedFont(offset("Body"))?.pointSize == bodySize + 4 && (storedFont(2)?.pointSize ?? 0) > bodySize + 4
                    && isBold(offset("bold")) && typePane.lineNumbers.textFont.pointSize == bodySize + 4 && labelMatchesText(0, 2),
                    "font changes rescale headings and keep line numbers aligned")
                typePane.applyFont(size: bodySize)
                // Choosing another format removes all typography.
                typePane.syntax.override = .plain
                try await waitForSyntax(typePane)
                var hasRoles = false
                typeView.textStorage?.enumerateAttributes(in: NSRange(location: 0, length: typeView.textStorage!.length)) { attributes, _, _ in
                    if attributes[EditorStyler.fontRole] != nil || attributes[EditorStyler.paragraphRole] != nil { hasRoles = true }
                }
                try check(!hasRoles && storedFont(2)?.pointSize == bodySize && spacing(0) == (0, 0)
                    && typePane.syntax.styler.backgrounds.isEmpty, "plain text override removes Markdown typography")
                typePane.syntax.override = nil
                try await waitForSyntax(typePane)
                try check(storedFont(2)?.pointSize == headingSize, "automatic detection restores Markdown typography")
                try flush()
                try close(typeID)
                // Tables align their columns with kerning and keep the note's text exact.
                newTab(nil)
                let tableID = currentID!, tablePane = editors[tableID]!, tableView = tablePane.textView
                let tableSource = "Intro\n\n| Name | Score |\n|:-----|------:|\n| Ada | 9 |\n| Grace Hopper | 10 |\n\nAfter\n"
                tableView.insertText(tableSource, replacementRange: NSRange(location: 0, length: 0))
                try await waitForSyntax(tablePane)
                @MainActor func pipeColumns() -> [[CGFloat]] {
                    guard let manager = tableView.layoutManager, let table = tablePane.syntax.styler.tables.first else { return [] }
                    return table.table.rows.indices.filter { !table.table.rows[$0].isDelimiter }.map { row in
                        let line = table.line(row), text = tableView.string as NSString
                        return (line.location..<NSMaxRange(line)).filter { text.character(at: $0) == 0x7C }.map { pipe in
                            let glyph = manager.glyphIndexForCharacter(at: pipe)
                            return manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minX + manager.location(forGlyphAt: glyph).x
                        }
                    }
                }
                @MainActor func columnsAligned() -> Bool {
                    let rows = pipeColumns()
                    guard let first = rows.first, first.count == 3, rows.count >= 3 else { return false }
                    return rows.allSatisfy { $0.count == first.count && zip($0, first).allSatisfy { abs($0 - $1) < 0.5 } }
                }
                @MainActor func tableOffset(_ needle: String) -> Int { (tableView.string as NSString).range(of: needle).location }
                @MainActor func tableBold(_ offset: Int) -> Bool {
                    (tableView.textStorage?.attribute(.font, at: offset, effectiveRange: nil) as? NSFont)
                        .map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } ?? false
                }
                try check(tablePane.syntax.styler.tables.count == 1 && columnsAligned() && tableBold(tableOffset("Name"))
                    && !tableBold(tableOffset("Ada")), "Markdown tables align their columns under a bold header")
                try flush()
                try check(try store.text(tableID) == tableSource, "an aligned table persists as exact source")
                // Typing a longer cell realigns every row at once, before analysis runs.
                tableView.undoManager?.removeAllActions()
                tableView.breakUndoCoalescing()
                tableView.setSelectedRange(NSRange(location: tableOffset("Ada") + 3, length: 0))
                tableView.insertText(" Lovelace, Countess", replacementRange: tableView.selectedRange())
                try check(columnsAligned(), "typing in a cell realigns the table immediately")
                try await waitForSyntax(tablePane)
                try check(columnsAligned(), "analysis keeps the edited table aligned")
                tableView.undoManager?.undo()
                try await waitForSyntax(tablePane)
                try check(!tableView.string.contains("Countess") && columnsAligned(), "undo restores the table's alignment")
                try check(tablePane.lineNumbers.baseline(for: 4).map { label in
                    guard let manager = tableView.layoutManager else { return false }
                    let glyph = manager.glyphIndexForCharacter(at: tableOffset("Ada"))
                    let text = tableView.textContainerOrigin.y + manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
                        + manager.location(forGlyphAt: glyph).y
                    return abs(label - text) < 0.5
                } ?? false, "line numbers follow table rows")
                // Breaking the delimiter row turns the table back into plain lines without alignment.
                let delimiter = (tableView.string as NSString).range(of: "|:-----|------:|\n")
                tableView.setSelectedRange(delimiter)
                tableView.insertText("", replacementRange: delimiter)
                try await waitForSyntax(tablePane)
                var kerned = false
                tableView.textStorage?.enumerateAttribute(.kern, in: NSRange(location: 0, length: tableView.textStorage!.length)) { value, _, _ in
                    if value != nil { kerned = true }
                }
                try check(tablePane.syntax.styler.tables.isEmpty && !kerned && !tableBold(tableOffset("Name")),
                    "a line that is no longer a table loses its alignment")
                // A table wider than the editor keeps its rows on one line and scrolls sideways on its own.
                tableView.selectAll(nil)
                let wideCell = String(repeating: "wide ", count: 80)
                let wideSource = "Before the table\n\n| Key | Value |\n|---|---|\n| a | \(wideCell)|\n| b | short |\n\nAfter the table\n"
                tableView.insertText(wideSource, replacementRange: tableView.selectedRange())
                try await waitForSyntax(tablePane)
                @MainActor func glyphX(_ offset: Int) -> CGFloat {
                    guard let manager = tableView.layoutManager else { return .nan }
                    let glyph = manager.glyphIndexForCharacter(at: offset)
                    return manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minX + manager.location(forGlyphAt: glyph).x
                }
                @MainActor func fragments(_ offset: Int) -> Int {
                    guard let manager = tableView.layoutManager else { return 0 }
                    let line = (tableView.string as NSString).lineRange(for: NSRange(location: offset, length: 0))
                    var count = 0
                    manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(forCharacterRange: line, actualCharacterRange: nil)) { _, _, _, _, _ in count += 1 }
                    return count
                }
                let styler = tablePane.syntax.styler
                let bodyX = glyphX(tableOffset("After")), cellX = glyphX(tableOffset("| a |") + 2)
                try check(styler.tables.count == 1 && fragments(tableOffset("| a |")) == 1 && fragments(tableOffset("Before")) == 1,
                    "a wide table row stays on one line")
                let wideManager = tableView.layoutManager!
                let rowY = tableView.textContainerOrigin.y
                    + wideManager.lineFragmentRect(forGlyphAt: wideManager.glyphIndexForCharacter(at: tableOffset("| a |")), effectiveRange: nil).midY
                styler.scrollGestureDecided = false
                try check(!styler.scrollTable(at: NSPoint(x: 100, y: rowY), deltaX: 2, deltaY: -30) && styler.tables[0].offset == 0,
                    "a vertical scroll over a table scrolls the note, not the table")
                styler.scrollGestureDecided = false
                let scrolled = styler.scrollTable(at: NSPoint(x: 100, y: rowY), deltaX: -120, deltaY: 0)
                try check(scrolled && styler.tables[0].offset == 120 && abs(glyphX(tableOffset("| a |") + 2) - (cellX - 120)) < 0.5
                    && abs(glyphX(tableOffset("After")) - bodyX) < 0.5 && tableView.textContainerOrigin.x == tableView.textContainerInset.width,
                    "a sideways swipe scrolls only the table under it")
                styler.scrollGestureDecided = false
                _ = styler.scrollTable(at: NSPoint(x: 100, y: rowY), deltaX: 100_000, deltaY: 0)
                try check(styler.tables[0].offset == 0, "a table cannot scroll past its start")
                // The insertion point pulls the table along, so typing at the end of a wide row stays visible.
                tableView.setSelectedRange(NSRange(location: tableOffset(wideCell) + (wideCell as NSString).length, length: 0))
                let caretX = glyphX(tableView.selectedRange().location)
                try check(styler.tables[0].offset > 0 && caretX > 0 && caretX < (tableView.textContainer?.size.width ?? 0),
                    "moving into a wide cell scrolls the table to the insertion point")
                tableView.insertText("x", replacementRange: tableView.selectedRange())
                try check(columnsAligned(), "typing in a scrolled table keeps it aligned")
                try await waitForSyntax(tablePane)
                try check(styler.tables.first?.offset ?? 0 > 0, "analysis keeps a table's scroll position")
                try flush()
                try check(try store.text(tableID) == wideSource.replacingOccurrences(of: "\(wideCell)|", with: "\(wideCell)x|"),
                    "a scrolled table persists as exact source")
                // View ▸ Styled Markdown turns all of it off for editing the raw syntax, and back on.
                @MainActor func hasLayoutAttributes() -> Bool {
                    var found = false
                    let storage = tableView.textStorage!
                    storage.enumerateAttributes(in: NSRange(location: 0, length: storage.length)) { attributes, _, stop in
                        if attributes[.kern] != nil || attributes[EditorStyler.fontRole] != nil || attributes[EditorStyler.paragraphRole] != nil {
                            found = true; stop.pointee = true
                        }
                    }
                    return found
                }
                tablePane.setStylesMarkdown(false)
                try check(!hasLayoutAttributes() && styler.tables.isEmpty && fragments(tableOffset("| a |")) > 1
                    && tablePane.syntax.language == .markdown, "turning Styled Markdown off leaves colored plain text")
                tablePane.setStylesMarkdown(true)
                try check(hasLayoutAttributes() && styler.tables.count == 1 && fragments(tableOffset("| a |")) == 1 && columnsAligned(),
                    "turning Styled Markdown on restores headings and tables")
                try flush()
                try check(try store.text(tableID) == wideSource.replacingOccurrences(of: "\(wideCell)|", with: "\(wideCell)x|"),
                    "toggling Styled Markdown never changes the note")
                try flush()
                try close(tableID)
                newTab(nil)
                let scriptID = currentID!, scriptPane = editors[currentID!]!, scriptView = editors[currentID!]!.textView
                let typeScriptPaste = "interface User { name: string; }\nconst greet = (user: User): string => `Hello ${user.name}`;\n"
                do {
                    let savedItems = clipboard.pasteboardItems?.map { item -> NSPasteboardItem in
                        let copy = NSPasteboardItem()
                        for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
                        return copy
                    } ?? []
                    defer { clipboard.clearContents(); if !savedItems.isEmpty { clipboard.writeObjects(savedItems) } }
                    clipboard.clearContents()
                    clipboard.setString(typeScriptPaste, forType: .string)
                    scriptView.paste(nil)
                    try await waitForSyntax(scriptPane)
                    try check(scriptPane.syntax.language == .javascript && scriptView.string == typeScriptPaste,
                        "pasting TypeScript automatically selects the shared JS/TS format")
                    scriptView.selectAll(nil)
                    scriptView.copy(nil)
                    try check(clipboard.string(forType: .string) == typeScriptPaste, "copying TypeScript retains source including template interpolation")
                }
                @MainActor func scriptColor(_ needle: String) -> NSColor? {
                    let offset = (scriptView.string as NSString).range(of: needle).location
                    return scriptView.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: offset, effectiveRange: nil) as? NSColor
                }
                let keywordColor = scriptColor("interface"), typeColor = scriptColor("User"), stringColor = scriptColor("Hello")
                try check(keywordColor != nil && typeColor != nil && stringColor != nil
                    && keywordColor != typeColor && stringColor != typeColor, "TypeScript keywords, types and template strings have distinct colors")
                let expressionOffset = (typeScriptPaste as NSString).range(of: "user.name").location
                try check(scriptView.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: expressionOffset, effectiveRange: nil) == nil,
                    "template expressions retain code colors instead of inheriting the surrounding string")
                try flush()
                scriptView.setSelectedRange(NSRange(location: 0, length: 9))
                let scriptSelection = scriptView.selectedRange()
                scriptPane.applyAppearance(brightness: 0.82, showsLineNumbers: true)
                scriptPane.applyFont(size: 15)
                try check(scriptColor("interface") != nil && scriptColor("interface") != keywordColor
                    && scriptView.selectedRange() == scriptSelection && !scriptPane.dirty,
                    "JS/TS appearance changes preserve selection and autosave state")
                showFind()
                try await search("User")
                let typeOffset = (typeScriptPaste as NSString).range(of: "User").location
                try check(scriptColor("User") != nil && scriptView.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: typeOffset, effectiveRange: nil) != nil,
                    "Find and TypeScript token colors coexist")
                scriptView.cancelOperation(nil)
                try switchTab(syntaxID)
                try switchTab(scriptID)
                try check(editors[scriptID] === scriptPane && scriptColor("interface") != nil,
                    "JS/TS tab switching retains its native editor and colors")
                scriptView.undoManager?.undo()
                try await waitForSyntax(scriptPane)
                try check(scriptView.string.isEmpty && scriptPane.syntax.language == .plain,
                    "one native undo removes TypeScript paste without formatting undo actions")
                scriptView.undoManager?.redo()
                try await waitForSyntax(scriptPane)
                try check(scriptView.string == typeScriptPaste && scriptPane.syntax.language == .javascript,
                    "native redo restores TypeScript source and syntax")
                let javaScriptPaste = "const enabled = true;\nconsole.log(`ready: ${enabled}`, /ready/gi);\n"
                scriptView.setSelectedRange(NSRange(location: 0, length: (scriptView.string as NSString).length))
                scriptView.insertText(javaScriptPaste, replacementRange: scriptView.selectedRange())
                try await waitForSyntax(scriptPane)
                try check(scriptPane.syntax.language == .javascript && scriptColor("const") != nil
                    && scriptColor("log") != nil, "JavaScript uses the same format and colors declarations and function calls")
                scriptView.insertText("name: api\nenabled: true", replacementRange: NSRange(location: 0, length: (scriptView.string as NSString).length))
                try await waitForSyntax(scriptPane)
                try check(scriptPane.syntax.language == .yaml, "replacing JavaScript with YAML automatically changes format")
                scriptView.insertText(javaScriptPaste, replacementRange: NSRange(location: 0, length: (scriptView.string as NSString).length))
                scriptView.insertText("An ordinary note", replacementRange: NSRange(location: 0, length: (scriptView.string as NSString).length))
                try await waitForSyntax(scriptPane)
                try check(scriptPane.syntax.language == .plain && scriptView.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) == nil,
                    "obsolete JS/TS detection cannot recolor a newer plain note")
                scriptView.insertText(javaScriptPaste, replacementRange: NSRange(location: 0, length: (scriptView.string as NSString).length))
                try await waitForSyntax(scriptPane)
                try flush()
                try check(try store.text(scriptID) == javaScriptPaste, "JavaScript highlighting persists only exact plain UTF-8 source")
                try close(scriptID)
                try restore(scriptID)
                try await waitForSyntax(editors[scriptID]!)
                try check(editors[scriptID]!.syntax.language == .javascript, "restored JavaScript notes automatically regain syntax colors")
                let syntaxMenu = NSApp.mainMenu!.item(withTitle: "Syntax")!.submenu!
                @MainActor func chooseSyntax(_ title: String) {
                    let item = syntaxMenu.items.first { $0.title.hasPrefix(title) }!
                    syntaxMenu.update()
                    NSApp.sendAction(item.action!, to: item.target, from: item)
                }
                chooseSyntax("YAML")
                try await waitForSyntax(editors[scriptID]!)
                try check(editors[scriptID]!.syntax.language == .yaml && store.records[scriptID]?.syntaxOverride == .yaml,
                    "Syntax menu forces a format over detection")
                syntaxMenu.update()
                try check(syntaxMenu.items.first { $0.title == "YAML" }?.state == .on, "Syntax menu checks the chosen format")
                try close(scriptID)
                try restore(scriptID)
                try await waitForSyntax(editors[scriptID]!)
                try check(editors[scriptID]!.syntax.language == .yaml, "chosen format survives archiving and restoring")
                try check(["Plain Text", "Bash", "CSS", "CSV", "HTML", "JavaScript / TypeScript", "JSON", "Markdown", "TSV", "XML", "YAML"].allSatisfy { title in
                    syntaxMenu.items.contains { $0.title == title } }, "Syntax menu lists every format")
                chooseSyntax("HTML")
                try await waitForSyntax(editors[scriptID]!)
                try check(editors[scriptID]!.syntax.language == .html, "Syntax menu can force HTML")
                chooseSyntax("CSS")
                try await waitForSyntax(editors[scriptID]!)
                try check(editors[scriptID]!.syntax.language == .css, "Syntax menu can force CSS")
                chooseSyntax("JSON")
                try await waitForSyntax(editors[scriptID]!)
                try check(editors[scriptID]!.syntax.language == .json && store.records[scriptID]?.syntaxOverride == .json,
                    "Syntax menu can force JSON")
                chooseSyntax("Plain Text")
                try await waitForSyntax(editors[scriptID]!)
                try check(editors[scriptID]!.syntax.language == .plain && editors[scriptID]!.textView.layoutManager?
                    .temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) == nil, "choosing Plain Text removes colors")
                chooseSyntax("Detect Automatically")
                try await waitForSyntax(editors[scriptID]!)
                syntaxMenu.update()
                try check(editors[scriptID]!.syntax.language == .javascript && store.records[scriptID]?.syntax == nil
                    && syntaxMenu.items.first!.title.contains("JavaScript"), "Detect Automatically returns to the detected format")
                // Open real file fixtures only inside the disposable test folder.
                for (language, separator) in [(NoteLanguage.csv, ","), (.tsv, "\t")] {
                    let tableURL = store.root.appendingPathComponent("example.\(language.fileExtension)")
                    let tableText = "name\(separator)city\(separator)count\r\n\"Ada 🧩\"\(separator)\"Paris\(separator)France\"\(separator)12\r\nGrace\(separator)London\(separator)7"
                    try tableText.write(to: tableURL, atomically: true, encoding: .utf8)
                    try openFile(tableURL)
                    let tableID = currentID!, tablePane = editors[currentID!]!, tableView = editors[currentID!]!.textView
                    try await waitForSyntax(tablePane)
                    @MainActor func tableColor(_ needle: String) -> NSColor? {
                        tableView.layoutManager?.temporaryAttribute(.foregroundColor,
                            atCharacterIndex: (tableView.string as NSString).range(of: needle).location, effectiveRange: nil) as? NSColor
                    }
                    try check(tablePane.syntax.language == language && tableView.string == tableText,
                        "opened \(language) detects its format without changing source")
                    let firstColumn = tableColor("Ada"), secondColumn = tableColor("Paris")
                    try check(firstColumn != nil && secondColumn != nil && firstColumn != secondColumn
                        && firstColumn == tableColor("Grace") && secondColumn == tableColor("France"),
                        "\(language) uses stable column colors and protects quoted separators")
                    tablePane.applyAppearance(brightness: 0.7, showsLineNumbers: true)
                    try check(tableColor("Ada") != nil && tableColor("Ada") != firstColumn,
                        "\(language) column colors follow font brightness")
                    tableView.insertText("13", replacementRange: (tableText as NSString).range(of: "12"))
                    try await waitForSyntax(tablePane)
                    try flush()
                    try check(try String(contentsOf: tableURL, encoding: .utf8) == tableText,
                        "\(language) highlighting and autosave leave the external file intact")
                    tableView.undoManager?.undo()
                    try await waitForSyntax(tablePane)
                    try check(tableView.string == tableText && tablePane.syntax.language == language,
                        "\(language) highlighting preserves native typing undo")
                    chooseSyntax("Plain Text")
                    try await waitForSyntax(tablePane)
                    try check(tableColor("Ada") == nil, "Plain Text clears \(language) column colors")
                    chooseSyntax(language.displayName)
                    try await waitForSyntax(tablePane)
                    try check(tablePane.syntax.language == language && tableColor("Ada") != nil,
                        "Syntax menu enables \(language) column colors")
                    // Keep an unsaved edit so closing archives this external working copy.
                    tableView.insertText("13", replacementRange: (tableView.string as NSString).range(of: "12"))
                    try close(tableID)
                    try restore(tableID)
                    try await waitForSyntax(editors[tableID]!)
                    try check(editors[tableID]!.syntax.language == language && store.records[tableID]?.syntaxOverride == language,
                        "\(language) manual choice survives archive restoration")
                }
                let jsonURL = store.root.appendingPathComponent("example.json")
                let jsonText = "{\"name\":\"🧩\",\"enabled\":true,\"count\":42}"
                try jsonText.write(to: jsonURL, atomically: true, encoding: .utf8)
                try openFile(jsonURL)
                let jsonID = currentID!, jsonPane = editors[currentID!]!
                try await waitForSyntax(jsonPane)
                let jsonManager = jsonPane.textView.layoutManager!
                let keyColor = jsonManager.temporaryAttribute(.foregroundColor, atCharacterIndex: 2, effectiveRange: nil) as? NSColor
                let valueOffset = (jsonText as NSString).range(of: "🧩").location
                let valueColor = jsonManager.temporaryAttribute(.foregroundColor, atCharacterIndex: valueOffset, effectiveRange: nil) as? NSColor
                try check(jsonPane.syntax.language == .json && keyColor != nil && valueColor != nil && keyColor != valueColor,
                    "opened JSON colors keys and string values differently")
                // Half-typed JSON stops parsing; it keeps its format until typing pauses.
                jsonPane.textView.insertText(" \"x\"", replacementRange: NSRange(location: (jsonText as NSString).length - 1, length: 0))
                try await Task.sleep(nanoseconds: 450_000_000)
                try check(jsonPane.syntax.language == .json && jsonPane.syntax.isHighlighting
                    && jsonManager.temporaryAttribute(.foregroundColor, atCharacterIndex: 2, effectiveRange: nil) as? NSColor == keyColor,
                    "a typing edit that breaks detection keeps the current format and colors")
                try await waitForSyntax(jsonPane)
                try check(jsonPane.syntax.language != .json, "detection applies its new format once typing pauses")
                jsonPane.textView.undoManager?.undo()
                try await waitForSyntax(jsonPane)
                try check(jsonPane.textView.string == jsonText && jsonPane.syntax.language == .json, "undoing the edit returns to JSON")
                jsonPane.textView.insertText("43", replacementRange: (jsonText as NSString).range(of: "42"))
                try await waitForSyntax(jsonPane)
                try flush()
                try check(try String(contentsOf: jsonURL, encoding: .utf8) == jsonText, "JSON autosave preserves the external source")
                jsonPane.textView.undoManager?.undo()
                try await waitForSyntax(jsonPane)
                try check(jsonPane.textView.string == jsonText, "JSON highlighting preserves native edit undo")
                jsonPane.textView.undoManager?.redo()
                try await waitForSyntax(jsonPane)
                try store.setSyntax(jsonID, language: .json)
                try close(jsonID)
                try restore(jsonID)
                try await waitForSyntax(editors[jsonID]!)
                try check(editors[jsonID]!.syntax.language == .json && store.records[jsonID]?.syntaxOverride == .json,
                    "JSON and its manual choice survive archive restoration")
                let plistURL = store.root.appendingPathComponent("example.plist")
                let plistText = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict><key>Name</key><string>Untitled</string></dict></plist>"
                try plistText.write(to: plistURL, atomically: true, encoding: .utf8)
                try openFile(plistURL)
                let plistID = currentID!
                try await waitForSyntax(editors[plistID]!)
                try check(editors[plistID]!.syntax.language == .xml && editors[plistID]!.textView.string == plistText,
                    "XML plist files open as unchanged XML source")
                let binaryURL = store.root.appendingPathComponent("binary.plist")
                let binaryData = try PropertyListSerialization.data(fromPropertyList: ["name": "Untitled"], format: .binary, options: 0)
                try binaryData.write(to: binaryURL)
                let beforeBinary = store.session.openIDs
                var binaryError = ""
                do { try openFile(binaryURL) } catch { binaryError = error.localizedDescription }
                try check(binaryError.contains("binary property list") && store.session.openIDs == beforeBinary && currentID == plistID,
                    "binary plists report a specific error without opening a text tab")
                try check(try Data(contentsOf: binaryURL) == binaryData, "rejecting a binary plist leaves its file intact")
                // Long notes color only the visible text and a margin, and repaint as they scroll.
                // Edits that rewrite a span of text (many carets, moving lines, undo) keep the colors of
                // every character they leave alone, immediately and in every format.
                let deployYAML = (["ongrid", "landing", "contract-services"].map {
                    "- role: deploy-k8s-spec\n  kubernetes_namespace: \"{{ k8s_namespace }}\"\n  tags: [apps, \($0)]\n  vars:\n    deployment_name: \($0)\n"
                }).joined(separator: "\n")
                let spanFixtures: [(NoteLanguage, String)] = [
                    (.yaml, deployYAML),
                    (.javascript, "const name = 'api';\nfunction run(count: number) {\n  return `n ${count}`;\n}\n// done\n"),
                    (.markdown, "# Title\n\nSome **bold** and `code` text.\n\n- item one\n- item two\n"),
                    (.json, "{\n  \"name\": \"api\",\n  \"count\": 42,\n  \"enabled\": true\n}\n"),
                    (.css, ".box {\n  color: red;\n  margin: 0 4px;\n}\n/* note */\n"),
                    (.bash, "#!/bin/bash\nset -e\nif [[ -f \"$file\" ]]; then\n  echo \"ok\" 2>&1\nfi\n"),
                    (.html, "<!DOCTYPE html>\n<div class=\"box\">\n  <p>Hello</p>\n</div>\n"),
                    (.csv, "name,city,count\nAda,Paris,12\nGrace,London,7\n"),
                ]
                for (language, source) in spanFixtures {
                    newTab(nil)
                    let spanID = currentID!, spanPane = editors[currentID!]!, spanView = editors[currentID!]!.textView as! EditorTextView
                    spanView.insertText(source, replacementRange: NSRange(location: 0, length: 0))
                    try await waitForSyntax(spanPane)
                    @MainActor func colors() -> [NSColor?] {
                        (0..<(spanView.string as NSString).length).map {
                            spanView.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: $0, effectiveRange: nil) as? NSColor
                        }
                    }
                    let original = colors()
                    try check(spanPane.syntax.language == language && original.contains { $0 != nil }, "\(language) fixture is detected and colored")
                    // Type at the end of every line, as with Command-clicked carets.
                    let text = NSString(string: spanView.string)
                    var ends: [Int] = []
                    text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: [.byLines, .substringNotRequired]) { _, line, _, _ in
                        if line.length > 0 { ends.append(NSMaxRange(line)) }
                    }
                    spanView.undoManager?.removeAllActions()
                    spanView.breakUndoCoalescing()
                    spanView.setSelectedRange(NSRange(location: ends[0], length: 0))
                    for end in ends.dropFirst() { spanView.commandClickCaret(at: end) }
                    spanView.insertText(" ", replacementRange: NSRange(location: NSNotFound, length: 0))
                    let typed = colors()
                    var oldToNew: [Int] = [], shift = 0
                    let expected = NSMutableString(string: text)
                    for end in ends.reversed() { expected.insert(" ", at: end) }
                    for position in 0..<text.length {
                        while shift < ends.count && ends[shift] <= position { shift += 1 }
                        oldToNew.append(position + shift)
                    }
                    try check(spanView.string == expected as String, "\(language) types at every caret")
                    try check(spanPane.syntax.isHighlighting && (0..<text.length).allSatisfy { typed[oldToNew[$0]] === original[$0] },
                        "\(language) keeps every untouched color while many carets type, before analysis")
                    // Let the run loop close the typing's undo group, as a real keystroke would.
                    try await Task.sleep(nanoseconds: 20_000_000)
                    let beforeUndo = colors()
                    spanView.undoManager?.undo()
                    try check(spanView.string == source, "\(language) undoes a many-caret edit in one step")
                    let undone = colors()
                    let lost = (0..<undone.count).filter { undone[$0] !== beforeUndo[oldToNew[$0]] }
                    try check(lost.isEmpty, "\(language) keeps its colors through undoing a many-caret edit")
                    try await waitForSyntax(spanPane)
                    try check(spanPane.syntax.language == language, "\(language) keeps its format through many-caret typing")
                    // Moving a line rewrites both lines as one edit; lines below keep their colors.
                    let beforeMove = colors()
                    let lastLine = text.lineRange(for: NSRange(location: text.length - 1, length: 0))
                    spanView.setSelectedRange(NSRange(location: 0, length: 0))
                    spanView.swapLineDown(nil)
                    let moved = colors()
                    try check(spanView.string != source && moved.count == beforeMove.count && (lastLine.location..<NSMaxRange(lastLine)).allSatisfy { moved[$0] === beforeMove[$0] }
                        && moved.contains { $0 != nil }, "\(language) keeps colors outside moved lines, before analysis")
                    try await waitForSyntax(spanPane)
                    spanView.undoManager?.undo()
                    try await waitForSyntax(spanPane)
                    try check(spanView.string == source && spanPane.syntax.language == language && colors().elementsEqual(original) { $0 == $1 },
                        "\(language) analysis after moving and undoing restores the original colors")
                    try close(spanID)
                }
                newTab(nil)
                let longID = currentID!, longPane = editors[currentID!]!, longView = editors[currentID!]!.textView
                let longNote = (0..<4000).map { "key\($0): value \($0)\n" }.joined()
                longView.insertText(longNote, replacementRange: NSRange(location: 0, length: 0))
                try await waitForSyntax(longPane)
                @MainActor func longColor(_ line: Int) -> NSColor? {
                    let offset = (longView.string as NSString).range(of: "key\(line):").location
                    return longView.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: offset, effectiveRange: nil) as? NSColor
                }
                @MainActor func scrollLong(to line: Int) async throws {
                    longView.scrollRangeToVisible((longView.string as NSString).range(of: "key\(line):"))
                    try await Task.sleep(nanoseconds: 50_000_000)
                }
                try check(longPane.syntax.language == .yaml, "long YAML notes are detected")
                try await scrollLong(to: 0)
                try check(longColor(0) != nil && longColor(3999) == nil, "only text near the visible range carries syntax colors")
                try check(longColor(0) === longColor(1), "spans of one token kind share a single color object")
                try await scrollLong(to: 3999)
                try check(longColor(3999) != nil && longColor(0) == nil, "scrolling paints newly visible text and releases the rest")
                try await scrollLong(to: 2000)
                try check(longColor(2000) != nil && longColor(3999) == nil, "jumping to the middle paints it")
                longView.setSelectedRange((longView.string as NSString).range(of: "key2000:"))
                longView.undoManager?.removeAllActions()
                longView.breakUndoCoalescing()
                longView.insertText("renamed2000:", replacementRange: longView.selectedRange())
                try check(longPane.syntax.isHighlighting && longColor(2001) != nil, "visible colors stay while an edit is analyzed")
                try await waitForSyntax(longPane)
                let renamedOffset = (longView.string as NSString).range(of: "renamed2000:").location
                try check(longView.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: renamedOffset, effectiveRange: nil) != nil
                    && longColor(2001) != nil, "edits in a long note are recolored where they happen")
                let beforeBrightness = longColor(2001)
                longPane.applyAppearance(brightness: 0.85, showsLineNumbers: true)
                try check(longColor(2001) != nil && longColor(2001) != beforeBrightness, "brightness repaints the visible range")
                try switchTab(syntaxID)
                try switchTab(longID)
                try check(editors[longID] === longPane && longColor(2001) != nil, "switching back to a long note keeps its visible colors")
                longView.undoManager?.undo()
                try await waitForSyntax(longPane)
                try check(longView.string == longNote, "visible-range painting leaves native undo intact")
                try flush()
                try check(try store.text(longID) == longNote && !longPane.dirty, "painting never dirties or alters the saved note")
                try close(longID)
                let savedFileURL = store.root.appendingPathComponent("opened-readme.md")
                try "# Opened".write(to: savedFileURL, atomically: true, encoding: .utf8)
                try openFile(savedFileURL)
                let openedID = currentID!
                try close(openedID)
                try check(store.records[openedID] == nil && !store.archived.contains { $0.id == openedID },
                    "closing an unchanged opened file skips the archive")
                closedTabs.removeAll()
                let keptID = try store.create(text: "Reopen me")
                let middleID = try store.create(text: "middle")
                try displaySelected()
                let orderBeforeClose = store.session.openIDs
                try close(keptID)
                try check(try reopenLastClosed() && currentID == keptID, "reopen restores the last closed note")
                try check(store.session.openIDs == orderBeforeClose, "reopened note returns to its old position")
                try openFile(savedFileURL)
                let reopenedFile = currentID!
                try close(reopenedFile)
                try close(middleID)
                try check(try reopenLastClosed() && currentID == middleID, "reopen walks back through closed tabs")
                try check(try reopenLastClosed() && store.records[currentID!]?.filePath == savedFileURL.standardizedFileURL.path
                    && store.session.openIDs.count == orderBeforeClose.count + 1, "reopen brings back an unchanged opened file from disk")
                // A keyboard-layout-translated event, so Shift reaches the menu as it does from real keys.
                let reopenKey = CGEvent(keyboardEventSource: nil, virtualKey: 17, keyDown: true)!
                reopenKey.flags = [.maskCommand, .maskShift]
                let reopenEvent = NSEvent(cgEvent: reopenKey)!
                for id in store.session.openIDs { try close(id) }
                let leftBlank = currentID!
                try check(store.session.openIDs == [leftBlank], "closing every tab leaves one blank note")
                try check(NSApp.mainMenu!.performKeyEquivalent(with: reopenEvent), "Command-Shift-T handled by menu")
                try check(store.session.openIDs.count == 1 && store.records[leftBlank] == nil && currentID != leftBlank,
                    "reopening replaces the blank note left by closing the last tab")
                for id in store.session.openIDs { try close(id) }
                let lastBlank = currentID!
                let lastBlankPane = editors[lastBlank]!
                let closeEvent = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                    timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    characters: "w", charactersIgnoringModifiers: "w", isARepeat: false, keyCode: 13)!
                window.orderFront(nil)
                try check(window.isVisible, "editor is visible before closing its only blank tab")
                try check(NSApp.mainMenu!.performKeyEquivalent(with: closeEvent), "Command-W handled by menu")
                try check(!window.isVisible, "Command-W hides the window for its only blank scratch note")
                try check(store.session.openIDs == [lastBlank] && editors[lastBlank] === lastBlankPane,
                    "hiding the last blank tab retains its note and native editor")
                try check(applicationShouldHandleReopen(NSApp, hasVisibleWindows: false) && window.isVisible,
                    "Dock reopen shows the hidden editor window")
                try check(currentID == lastBlank && window.firstResponder === lastBlankPane.textView,
                    "Dock reopen focuses the retained editor")
                lastBlankPane.textView.insertText("draft", replacementRange: NSRange(location: 0, length: 0))
                try flush()
                lastBlankPane.textView.insertText(" \n\t", replacementRange: NSRange(location: 0, length: 5))
                try check(NSApp.mainMenu!.performKeyEquivalent(with: closeEvent) && !window.isVisible,
                    "Command-W uses pending edits when the last note becomes whitespace only")
                try check(try store.text(lastBlank) == " \n\t" && !lastBlankPane.dirty,
                    "hiding flushes pending whitespace edits")
                _ = applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
                lastBlankPane.textView.insertText("keep", replacementRange: NSRange(location: 0, length: 3))
                try check(NSApp.mainMenu!.performKeyEquivalent(with: closeEvent) && window.isVisible,
                    "Command-W on a nonblank last note keeps the window visible")
                try check(try store.archived.contains { $0.id == lastBlank } && store.text(lastBlank) == "keep",
                    "Command-W archives pending content in the last note")
                let namedBlank = currentID!
                try store.rename(namedBlank, title: "Keep this empty note")
                try check(NSApp.mainMenu!.performKeyEquivalent(with: closeEvent) && window.isVisible
                    && store.archived.contains { $0.id == namedBlank },
                    "Command-W archives a named empty last note")
                newTab(nil)
                let extraBlank = currentID!
                try check(NSApp.mainMenu!.performKeyEquivalent(with: closeEvent) && window.isVisible
                    && store.session.openIDs.count == 1 && store.records[extraBlank] == nil,
                    "Command-W discards a blank tab normally when another tab remains")
                let dropHeader = root.subviews.compactMap { $0 as? HeaderView }.first!
                @MainActor func dropDestination(at point: NSPoint) -> NSView? {
                    guard let host = root.superview else { return nil }
                    var view = host.hitTest(root.convert(point, to: host))
                    while let candidate = view {
                        if candidate.registeredDraggedTypes.contains(.fileURL) { return candidate }
                        view = candidate.superview
                    }
                    return nil
                }
                root.layoutSubtreeIfNeeded()
                try check(dropDestination(at: NSPoint(x: 200, y: 19)) === dropHeader,
                    "single-note title routes file drops to the header")
                let beforeDropID = currentID!
                let beforeDropPane = editors[beforeDropID]!
                beforeDropPane.textView.insertText("Pending before drop", replacementRange: beforeDropPane.textView.selectedRange())
                let droppedURL = store.root.appendingPathComponent("dropped.txt")
                let otherDroppedURL = store.root.appendingPathComponent("other-dropped.txt")
                try "Dropped contents".write(to: droppedURL, atomically: true, encoding: .utf8)
                try "Other contents".write(to: otherDroppedURL, atomically: true, encoding: .utf8)
                let fileDrag = SmokeFileDrag(urls: [droppedURL], window: window)
                defer { fileDrag.draggingPasteboard.releaseGlobally() }
                try check(dropHeader.draggingEntered(fileDrag) == .copy
                    && dropHeader.draggingUpdated(fileDrag) == .copy && dropHeader.prepareForDragOperation(fileDrag),
                    "header accepts a file with the copy cursor")
                try check(currentID == beforeDropID, "hovering a file does not switch tabs")
                try check(dropHeader.performDragOperation(fileDrag), "dropping a file on the header opens it")
                let droppedID = currentID!
                try check(store.records[droppedID]?.filePath == droppedURL.standardizedFileURL.path
                    && editors[droppedID]?.textView.string == "Dropped contents",
                    "dropped file opens its contents in an associated tab")
                try check(try store.text(beforeDropID) == "Pending before drop" && !beforeDropPane.dirty,
                    "opening a dropped file flushes pending edits")
                try check(editors[beforeDropID] === beforeDropPane && beforeDropPane.undo.canUndo,
                    "file drops retain the previous editor and undo history")
                root.layoutSubtreeIfNeeded()
                try check(dropDestination(at: NSPoint(x: 200, y: 19)) === dropHeader
                    && dropDestination(at: NSPoint(x: root.bounds.width - 17, y: 19)) === dropHeader,
                    "tab labels and the new-tab button route file drops to the header")
                try check(dropDestination(at: NSPoint(x: 200, y: 100)) !== dropHeader,
                    "editor file drops remain outside the header destination")
                try switchTab(beforeDropID)
                let countBeforeDuplicate = store.session.openIDs.count
                try check(dropHeader.performDragOperation(fileDrag) && currentID == droppedID
                    && store.session.openIDs.count == countBeforeDuplicate,
                    "dropping an open file focuses its existing tab")
                fileDrag.draggingPasteboard.clearContents()
                fileDrag.draggingPasteboard.writeObjects([droppedURL, store.root, otherDroppedURL] as [NSURL])
                try check(dropHeader.draggingEntered(fileDrag) == .copy && fileDrag.numberOfValidItemsForDrop == 2,
                    "mixed file and folder drops count only regular files")
                try check(dropHeader.performDragOperation(fileDrag)
                    && store.session.openIDs.count == countBeforeDuplicate + 1
                    && store.records[currentID!]?.filePath == otherDroppedURL.standardizedFileURL.path,
                    "multiple dropped files open in order and skip folders")
                try check(try String(contentsOf: droppedURL, encoding: .utf8) == "Dropped contents",
                    "opening dropped files leaves the originals unchanged")
                fileDrag.draggingSourceOperationMask = .move
                try check(dropHeader.draggingEntered(fileDrag).isEmpty && !dropHeader.performDragOperation(fileDrag),
                    "header never accepts a file move operation")
                fileDrag.draggingSourceOperationMask = .copy
                fileDrag.draggingPasteboard.clearContents()
                fileDrag.draggingPasteboard.writeObjects([store.root as NSURL])
                try check(dropHeader.draggingEntered(fileDrag).isEmpty && !dropHeader.prepareForDragOperation(fileDrag)
                    && !dropHeader.performDragOperation(fileDrag), "folder-only drops are rejected")
                fileDrag.draggingPasteboard.clearContents()
                fileDrag.draggingPasteboard.setString("https://example.com/file.txt", forType: .string)
                try check(dropHeader.draggingEntered(fileDrag).isEmpty && !dropHeader.performDragOperation(fileDrag),
                    "header rejects text and web addresses")

                @MainActor func makeWaitRequest(_ files: [URL]) throws -> (request: URL, result: URL) {
                    let directory = store.root.appendingPathComponent("unt-wait." + UUID().uuidString)
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                        attributes: [.posixPermissions: 0o700])
                    let request = directory.appendingPathComponent("request.unt-wait")
                    try Data(files.flatMap { Array($0.path.utf8) + [0] }).write(to: request)
                    return (request, directory.appendingPathComponent("result"))
                }
                let commitFile = store.root.appendingPathComponent("COMMIT_EDITMSG")
                try "# Git template\n".write(to: commitFile, atomically: true, encoding: .utf8)
                let wait = try makeWaitRequest([droppedURL, commitFile])
                application(NSApp, open: [wait.request])
                let commitID = currentID!
                try check(editors[commitID]?.textView.string == "# Git template\n"
                    && FileManager.default.fileExists(atPath: wait.request.deletingLastPathComponent()
                        .appendingPathComponent("accepted").path), "wait request opens the file and signals readiness")
                try close(droppedID)
                try check(!FileManager.default.fileExists(atPath: wait.result.path), "wait continues while a requested tab is open")
                editors[commitID]!.textView.insertText("Write a message\n\n", replacementRange: NSRange(location: 0, length: 0))
                try check(NSApp.mainMenu!.performKeyEquivalent(with: saveEvent), "waited file supports the normal Save command")
                try check(!FileManager.default.fileExists(atPath: wait.result.path), "saving does not end the wait")
                try close(commitID)
                try check(try Data(contentsOf: wait.result).isEmpty
                    && String(contentsOf: commitFile, encoding: .utf8) == "Write a message\n\n# Git template\n",
                    "closing the saved tab completes the request with the edited file on disk")

                let cancelWait = try makeWaitRequest([commitFile])
                application(NSApp, open: [cancelWait.request])
                let draftID = currentID!
                editors[draftID]!.textView.insertText("Unsaved ", replacementRange: NSRange(location: 0, length: 0))
                try close(draftID)
                try check(try !Data(contentsOf: cancelWait.result).isEmpty && store.archived.contains { $0.id == draftID },
                    "closing without saving fails the CLI request and preserves the draft")
                try "# A new Git template\n".write(to: commitFile, atomically: true, encoding: .utf8)
                let nextWait = try makeWaitRequest([commitFile])
                application(NSApp, open: [nextWait.request])
                try check(currentID != draftID && editors[currentID!]?.textView.string == "# A new Git template\n",
                    "a repeated wait request opens the latest file instead of the archived draft")
                try close(currentID!)

                let report: [String: Any] = ["passed": true, "checks": checks]
                let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
                try data.write(to: store.root.appendingPathComponent("smoke-results.json"))
                print(String(data: data, encoding: .utf8)!)
                NSApp.terminate(nil)
            } catch {
                let report: [String: Any] = ["passed": false, "checks": checks, "error": error.localizedDescription]
                if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
                    try? data.write(to: store.root.appendingPathComponent("smoke-results.json"))
                    print(String(data: data, encoding: .utf8)!)
                }
                exit(1)
            }
        }
    }
}

/// A private pasteboard exercises the native destination callbacks without touching the user's clipboard.
@MainActor
private final class SmokeFileDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard = NSPasteboard.withUniqueName()
    let draggingDestinationWindow: NSWindow?
    var draggingSourceOperationMask: NSDragOperation = .copy
    var draggingLocation: NSPoint { .zero }
    var draggedImageLocation: NSPoint { .zero }
    nonisolated var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .none
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 0
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    init(urls: [URL], window: NSWindow) {
        draggingDestinationWindow = window
        super.init()
        draggingPasteboard.writeObjects(urls as [NSURL])
    }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions, for view: NSView?,
        classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any],
        using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}
