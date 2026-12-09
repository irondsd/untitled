# untitled

A small, native macOS scratchpad. Swift + AppKit, no dependencies, no browser engine, no accounts, no network code.

## Build and launch

Requires macOS 13+ and Apple's Command Line Tools (`xcode-select --install`). A full Xcode installation and an Apple developer account are not required.

```sh
./build.sh --run
```

The result is `build/untitled.app`. To also install it, run `./build.sh --install` (add `--run` to open the installed copy). This replaces `/Applications/untitled.app` after checking it is this app and is not running; set `INSTALL_DIR` to install elsewhere, such as `~/Applications`. The installed app runs independently of the source directory and uses the same notes as the local build, so run only one copy at a time. The build script signs it locally with an ad hoc signature. This is a personal/local build, not a notarized public release.

### Command line

Choose **untitled → Install “unt” Command…** to link the bundled launcher at `/usr/local/bin/unt`. macOS asks for administrator approval if the directory requires it. Open a new terminal and use `type -a unt` to check whether an older manual copy takes precedence. Keep the app at the same path so the link continues to work after app updates.

`unt notes.md config.yaml` opens each file in its own tab or focuses the tab if it is already open. With no arguments it brings untitled to the front. The bundled launcher opens the app it belongs to. The script in the source checkout looks in `/Applications`, `~/Applications`, then the checkout’s `build` directory. Set `UNTITLED_APP` to use another copy.

Use `unt -w file` (or `unt --wait file`) when a command needs to wait for the tab to close. With multiple files, it waits for all requested tabs. For Git commit messages, configure:

```sh
git config --global core.editor 'unt -w'
```

Write the message, press ⌘S to save to Git's file, then press ⌘W to close the tab. Closing a requested tab with unsaved changes keeps the draft in the archive and exits with an error so Git can abort. Quitting untitled cancels outstanding requests. If `unt` finds an older installed copy, update it with `./build.sh --install` or point `UNTITLED_APP` at the updated local build.

To regenerate the app and document icons, run `./make-icon.sh`, then `./build.sh`. The icon script renders the ten standard/Retina sizes from `MakeIcon.swift` and `MakeDocumentIcon.swift` and packages them with Apple's `iconutil`. Keep this packaging step: manually placing PNGs in the small ICNS representation slots can produce scrambled icons in Finder and Activity Monitor even when the Dock looks correct.

Supported text/source files share a folded-page document icon with the app's `u_` mark. To choose untitled as the default for a file type, select a file in Finder, open Get Info, choose untitled under Open with, and click Change All. Repeat for each desired file type. Installing the app does not change existing default-app preferences; Finder may take time to refresh cached icons.

The editor opens UTF-8 and UTF-16 text regardless of extension. Finder registration includes common text, config and source formats, including `.plist`, `.json`, `.yaml`, `.toml`, `.ini` and `.ts`. See [File formats](Docs/FileFormats.md) for the full extension list and how it differs from syntax highlighting. XML/text plists open as source; binary plists are rejected with a specific error.

## Behavior

- One tab: no tab strip; the note title is centered in the title bar.
- Multiple tabs: a compact tab strip alongside the native window buttons.
- The active tab shares the editor background; inactive tabs are slightly darker, including the window-button area when the first tab is inactive.
- Scratch notes are named `untitled`. Right-click a tab to rename it, click the single-note title, or use ⇧⌘R. A custom title changes the note label, not a file's name on disk.
- Closing a tab archives it unless it is an unnamed scratch note containing only whitespace, or a file opened from disk with no unsaved edits. Those local copies are discarded; the original file stays on disk. An opened file with unsaved edits is archived so the edits are not lost. Renamed empty notes and scratch notes saved to a file are retained. Closing the last tab creates a fresh blank note. If the only tab is already an unnamed blank scratch note (including whitespace only), ⌘W hides the window and keeps that tab ready; click the Dock icon to show it again.
- ⇧⌘T reopens closed tabs like a browser: the most recently closed tab comes back at its old position, and repeating it walks further back. Unchanged files opened from disk reopen from their path even though their local copy was discarded. Blank scratch notes are skipped. When closing the last tab left only a blank note, the reopened tab replaces it. The closed-tab history lasts until the app quits; after that, ⇧⌘T restores the most recently archived note.
- Archive rows have a small trash button that permanently deletes the local note immediately, without confirmation. Original files opened from disk are never deleted. Existing archived blank notes remain until explicitly deleted.
- Drag the top row, a tab label, or the centered note title to move the window. Buttons and right-click tab menus remain usable.
- Drop files from Finder onto the top row (tabs or centered title) to open them as tabs, or focus their existing tabs. Multiple files are supported; folders are ignored. Dropping into the editor still inserts file paths.
- The red window button hides the window without archiving its tabs. Click the Dock icon to show it again.
- Automatic saving follows edits after a 0.4-second pause, and runs before tab switches, closing, app deactivation, and quitting. A sudden crash can lose the last unsaved fraction of a second.
- Open tabs, their order, selected tab, titles, cursor position, and scroll position survive relaunch. Undo history is retained while a tab stays open, but not across app restarts or archiving.
- Holding ⌘V repeats pasting while the keys remain held. Queued repeat pastes are discarded after releasing V or Command; a single quick paste still works.
- Selecting text highlights exact repeats in the current note, with Find closed. ⌘D adds the next occurrence to the selection and wraps around; with a caret, the first ⌘D selects the word under it. ⇧⌘D selects all occurrences at once, using the word under the caret if nothing is selected. Matching is literal and case-sensitive, independent of Find settings. Typing, paste, and deletion affect every selected occurrence, with native undo. Esc reduces multiple selections to one; clicking elsewhere clears the preview. ⌘-click adds a cursor (⌘-click it again to remove it) and ⌘-drag adds a selection; a link under the pointer still opens instead. Arrow keys, including ⌘ and ⌥ arrows and their Shift versions, move or extend every cursor at once; cursors that meet merge, and Page Up/Down return to one cursor. Extra cursors are the system's own blinking caret. With several cursors, pasting text whose line count matches the cursor count puts one line at each cursor (one trailing line break is ignored); otherwise every cursor gets the whole text. Copying several selections joins them with line breaks and pastes them back one per cursor. Whitespace-only selections match like any other text; overlapping repeats, such as runs of spaces, match left to right without overlap.
- Line numbers count real logical lines; soft-wrapped rows share a line number. Word wrapping and a native bottom find/replace panel are included.
- YAML, JSON, Markdown, JavaScript/TypeScript (including JSX/TSX), HTML, XML, CSS, Bash, CSV and TSV are detected automatically from note content when you paste, type, open or restore a note. Highlighting updates after a brief pause and switches formats as the content changes. YAML colors keys, quoted strings, numbers, booleans/nulls, comments, anchors, aliases and block scalars; Markdown colors headings, emphasis, links, list/quote markers and code, with typography described below. Markdown front matter uses YAML colors. Source text stays visible and unchanged; code fences use a single code color. Detection is heuristic and samples the first 32,768 characters: ambiguous prose stays plain, while simple lowercase `key: value` entries are treated as YAML. JavaScript and TypeScript share one mode, coloring keywords, types, functions, strings/template expressions, regexes, numbers, comments and punctuation. Colors follow font brightness, and Find/selection highlights remain available.
- Markdown also gets light typography: headings are bold and larger (levels 1–3 step down in size; 4–6 stay body size), with space above and below; `**strong**` is bold and `*emphasis*` italic; fenced code blocks sit on a slightly lighter full-width background with a little padding, and inline code gets a small rounded background. Formatting characters (`#`, `**`, `*`, backticks, fences, setext underlines) are dimmed but always visible, so the note is still edited as plain source. Sizes follow the editor font and zoom, line numbers stay on each line's baseline, and the stored file, clipboard and undo history remain plain text. Typing keeps the current line's size immediately (a new line after a heading is body text at once); a newly typed `#` becomes a heading after the usual brief pause. Choosing another format in the Syntax menu removes the typography. Very large notes with more than 20,000 headings, emphasis runs and code blocks combined keep colors and code backgrounds but skip sizes and spacing, so they stay as fast as before.
- Markdown pipe tables look like tables: columns line up (honoring `:---:` and `---:` alignment) even when typed ragged, the header is bold, and pipes and the `|---|` row are replaced by a drawn grid. The `|` and `-` characters stay in the note and the cursor still moves through them, so you edit raw Markdown; columns realign as you type, and copying gives Markdown. Escaped `\|` stays inside its cell; tables in code blocks are left alone. A table wider than the editor keeps each row on one line and scrolls sideways on its own with a two-finger swipe or Shift-scroll over it, showing a thin scroll bar; moving the cursor past its edge scrolls it along, and the rest of the note keeps wrapping. Tables count about ten spans per row toward the typography limit, so tables beyond roughly 2,000 rows keep plain colors.
- Links in Markdown open with Command-click: `[text](url)`, `<url>` and bare `https://` addresses (trailing punctuation and an unmatched closing bracket are left out). Hovering a link underlines it, and holding Command shows the pointing hand. Only `http`, `https` and `mailto` targets open; relative paths, other schemes and anything in code are left alone. The underline is drawn, never stored. Links follow Styled Markdown.
- A one-line status bar under the editor shows the cursor's logical line and column (wrapped rows don't count; an emoji is one column), the number of selected characters and the lines they span, or the count of multiple selections. While selected text has repeats, it also shows how many occurrences there are and, after ⌘D/⇧⌘D, how many are selected. The detected or chosen syntax sits on the right; click it for the Syntax menu. Find opens above the bar. View ▸ Status Bar (⌘/) hides or shows it; the choice persists. Very long selections or lines (over 200,000 UTF-16 units) are counted in UTF-16 units to keep typing fast.
- View ▸ Styled Markdown (⇧⌘M, also in Settings) turns all of this typography off and on for every tab, for editing the raw syntax; colors stay. The line at the top of the editor stays in place when switching.
- JSON colors quoted keys separately from string values, plus numbers, booleans/null and punctuation. Objects and arrays are detected from their structure, including unfinished values while typing. A scalar-only JSON document can use the JSON menu override; ordinary notes such as `true` or `42` stay plain automatically. Highlighting is tolerant, not a JSON validator. JSONC/JSON5 and newline-delimited JSON files can be opened as text; their extensions do not imply separate syntax modes.
- JSX/TSX elements color tag names, components and attributes inside the JavaScript mode; `{…}` expressions are highlighted as code, text children stay plain, and TypeScript generics or `<Type>` assertions are not mistaken for elements. HTML colors tags, attributes, values, comments, doctypes and entities, and highlights `<script>` and `<style>` bodies as JavaScript and CSS. CSS (including nested SCSS-style rules and `//` comments) colors selectors, pseudo-classes, properties, numbers with units, hex colors, functions, at-rules and `!important`.
- XML uses the HTML colors plus the `<?xml …?>` declaration, CDATA sections, DOCTYPE internal subsets and namespaced names; `<script>` and `<style>` stay markup. Bash colors commands, reserved words, variables and `${…}` expansions, assignments, options, strings (with variables inside double quotes), `$(…)`/backtick substitutions, arithmetic, heredocs, redirections and comments. A shell shebang selects Bash; otherwise it needs shell-only syntax or several command lines, so prose that mentions a command stays plain.
- CSV and TSV cycle through six column colors, with separate separator colors. Double-quoted fields support embedded commas/tabs, newlines and doubled quotes; empty cells keep later columns aligned. Detection needs at least two consistent records; two-column CSV also needs a quoted or numeric cell, or a third record, to avoid treating short prose as a table. Single-row or irregular tables can use the CSV/TSV menu overrides. Detection follows content rather than the filename, and highlighting never reformats data.
- The Syntax menu overrides detection per note: choose Plain Text or a specific format, or Detect Automatically (the default, which shows the detected format). The choice is saved with the note.
- Save As suggests a file extension from the note's syntax (`.yaml`, `.json`, `.md`, `.html`, `.xml`, `.css`, `.sh`, `.csv`, `.tsv`, `.js`/`.jsx`/`.ts`/`.tsx` depending on JSX and type annotations, otherwise `.txt`) unless the note title already has one.
- Settings (⌘,) adjusts background opacity, background black level (50–100%), font brightness, editor font, default font size (10.0–36.0 pt in 0.1 pt steps), and line-number visibility. Its Hotkeys tab lists every keyboard shortcut, read from the menus so it always matches the real bindings. Changes apply immediately to open and new tabs and persist locally. Changing the default size also sets the current size; temporary zoom leaves the default unchanged, and ⌘0 returns to it.
- The Font menu lists installed monospaced families, each shown in its own face, after the default SF Mono. The editor and line numbers use the family's regular face; changing it keeps the current zoom. If a chosen family is later uninstalled, the editor falls back to SF Mono and Settings marks the choice as not installed.
- View → Background also offers transparency presets, kept in sync with Settings. The window uses native background blur; its appearance respects macOS transparency settings.

## Keyboard shortcuts

| Shortcut                 | Action                                                                                                         |
| ------------------------ | -------------------------------------------------------------------------------------------------------------- |
| ⌘,                       | Settings (the Hotkeys tab lists every shortcut)                                                                |
| ⌘T / ⌘N                  | New tab/note                                                                                                   |
| ⌘1…⌘9                    | Select tab by position                                                                                         |
| ⌃Tab / ⇧⌃Tab             | Next/previous tab                                                                                              |
| ⌘W                       | Close current tab; hide the window if only a blank scratch note remains (or close Settings/the archive window) |
| ⇧⌘T                      | Reopen most recently closed tab, at its old position (repeat to go further back)                               |
| ⇧⌘R                      | Rename note                                                                                                    |
| ⇧⌘A                      | Search the archive, preview and restore notes                                                                  |
| ⇧⌘F                      | Search all notes, including open notes                                                                         |
| ⌘O                       | Open text files                                                                                                |
| ⌘S / ⇧⌘S                 | Save to an external file / Save As                                                                             |
| ⌘F / ⌘G / ⇧⌘G            | Find / next / previous                                                                                         |
| ⌘D                       | Select word / add next occurrence to selection                                                                 |
| ⇧⌘D                      | Select all occurrences of selected text / word under caret                                                     |
| ⌘-click / ⌘-drag         | Add or remove a cursor / add a selection                                                                       |
| ⇧⌥↑ / ⇧⌥↓                | Duplicate the current line (or selected lines) above / below                                                   |
| ⌥↑ / ⌥↓                  | Move the current line (or selected lines, or each cursor's line) up / down                                     |
| ⌥⌘F                      | Focus replacement field                                                                                        |
| Return / ⇧Return in Find | Find next / previous (wraps)                                                                                   |
| Return in Replace        | Replace selected match, then find next; All replaces every match                                               |
| Esc                      | Close find panel, or reduce multiple editor selections to one                                                  |
| ⌘Z / ⇧⌘Z                 | Undo / redo                                                                                                    |
| ⌘+ / ⌘= / ⌘− / ⌘0        | Increase / increase / decrease / reset text size                                                               |
| ⌘/                       | Show/hide the status bar                                                                                       |
| ⌃⌘F                      | Fullscreen                                                                                                     |
| ⌘Q                       | Save local notes and quit                                                                                      |

## Find and replace

⌘F opens two rows at the bottom: Find and Replace. The three switches on the right are `.*` (regular expressions), `Aa` (case sensitive), and `All` (Find All / Replace All). Search ignores case by default. All operates only on the current note. Matches highlight live regardless of the All switch, with a match count and inline errors for invalid expressions. Find All selects every match; next/previous still navigate individual matches. Empty regex matches are marked with a thin yellow bar.

Regex uses Foundation's ICU expressions. Parentheses capture groups: finding `name=(\w+)` and replacing with `Hello, $1!` changes `name=Alice` to `Hello, Alice!`. `$0` inserts the whole match; `$1`, `$2`, etc. insert capture groups. Regex replacements also accept `\n`, `\r`, and `\t`; use `\$` for a literal dollar sign and `\\` for a literal backslash. In plain mode, replacement text is literal. `^` and `$` match line boundaries; use `\A` and `\z` for note boundaries, and `(?s)` when `.` should span newlines.

Opening the panel prefills Find from selected text. Tab moves from Find to Replace; Shift-Tab moves back. Return finds the next match, Shift-Return finds the previous, and both wrap. Replace changes an exactly selected match and moves to the next; if none is selected, it selects the next match first. Replace All is one undo step, with ⌘Z / ⇧⌘Z undoing/redoing the replacement even while an input still has focus. Editing an input returns undo to that field. Searches run in the background and follow the selected tab while preserving each tab's editor and undo history. Esc or the close button clears highlights and returns focus to the note.

## Storage

Everything lives in `~/Library/Application Support/untitled/`:

```text
session.json        open tab order and selected tab
notes/<UUID>.txt    plain UTF-8 text, one file per note
notes/<UUID>.json   title, dates, archive status, cursor, syntax choice and optional original file path
```

Files are saved with atomic replacement. The app reconstructs notes from the individual text files if session or metadata files are missing/corrupt. Archive bodies are loaded on demand rather than held in memory. Search runs on demand in the background; there is no background polling or always-running indexer. File → Show Notes Folder reveals the data.

Opening a file creates a local working copy associated with its path. Automatic saving updates that local copy only; ⌘S explicitly writes UTF-8 back to the external file. If you may not write that file (for example `/etc/hosts`), ⌘S asks for an administrator password through the standard macOS prompt and overwrites the file in place, keeping its owner and permissions; this one write is not atomic. Cancelling the prompt leaves the file and the note unchanged. Open such files normally (`open -a untitled /etc/hosts` or `unt /etc/hosts`); `sudo open` does not run the app as root. Reopening the same path focuses/restores the retained local copy. External changes are not automatically reloaded. There is no app-managed sync; ordinary system backups can still include Application Support.

## Tests

```sh
./test.sh
```

Native UI integration checks can be run against a disposable folder in an active desktop session:

```sh
./build.sh
test_dir="$(mktemp -d)"
build/untitled.app/Contents/MacOS/untitled --data-dir "$test_dir" --smoke-test
cat "$test_dir/smoke-results.json"
```

The UI smoke test exercises real NSTextView typing/undo, Command-T, tab switching, archiving, restoration, session persistence, and find/replace. The find update passes 58 storage/line-index/search checks and 129 native integration checks. Command-F, Return/Shift-Return, capture replacement, focused-input undo/redo, and Escape were also checked in a separately identified preview app using disposable notes. `--data-dir` is only a test/development override.

The selection-occurrence update passes 69 storage/line-index/search checks and 192 native integration checks. It covers exact selection previews, Command-D wraparound, Command-Shift-D selection of all occurrences, queued shortcuts, multiple selection typing, continued caret editing, Unicode deletion, multiline paste, undo/redo, tab retention, and interaction with Find. Selection highlighting and actual keyboard typing/deletion/undo were also verified in a separately identified preview app with disposable notes.

The initial release passed 23 storage checks and 26 native integration checks. Mouse selection, right-click renaming, archive content search/restore, native Find and the single-note title bar were also checked in the running app. On the development Mac (Apple Silicon, macOS 15.4.1), the app bundle measured 0.67 MiB and a performance sample after editing/searching reported a 42.3 MiB physical footprint. These are small-note measurements, not limits or guarantees for large documents.

Version 0.1.1 passed 45 storage/line-index checks and 42 native integration checks, including the single-character empty-line baseline regression. Its line-number index is updated incrementally; only visible labels are drawn. Window dragging, active/inactive tab colors and the archive delete confirmation were also checked in the running preview.

Version 0.1.2 passed 45 storage/line-index checks and 64 native integration checks. Settings persistence, live font/brightness changes, default-size reset, gutter toggling, and retained text/selection/undo are covered. The Settings layout and Command-comma/Command-W behavior were also checked in the active preview. Test data directories use separate preference domains.

Version 0.1.3 clips the line-number gutter below the title bar, separates background black level from opacity, and replaces the font-size dropdown with a decimal field and stepper.
The update passed 66 native integration checks; the clipped gutter, decimal entry/stepper, maximum font size, and independent background slider were also verified in the running preview.

Version 0.1.4 filters queued auto-repeat paste commands using the current key state, while preserving completed single presses and menu paste actions. It passed 74 native checks, including release of either key, continuing repeats while both keys are held, and preservation of other shortcuts. Autosave timing is unchanged.

Automatic YAML/Markdown highlighting passes 127 storage/line-index/search/syntax checks and 220 native integration checks. Coverage includes paste detection, format changes, stale background work, UTF-16 ranges, YAML scalars/comments/front matter, Markdown fences/inline syntax, copy, undo/redo, brightness, Find, tab retention, plain-text persistence and archive restoration. Both formats were visually checked in a separately identified preview using disposable notes. This is a tolerant source highlighter, not a full validator or renderer.

Syntax formats are separate modules behind a small registry, with shared UTF-16 ranges, cancellable background work and semantic token colors. See [Adding syntax formats](Docs/SyntaxHighlighting.md) for the extension contract and testing guidance.

The extensible-engine and JavaScript/TypeScript update passes 212 storage/line-index/search/syntax checks and 243 native integration checks. It adds a shared JS/TS lexer with comments, escaped strings, template interpolation, regex/division handling, numeric literals, TypeScript keywords/types and function calls. Tests also cover registration of an additional format, deterministic detection ties and conflicts with YAML/Markdown. JavaScript and TypeScript colors were visually checked in a separately identified preview with disposable notes.

Syntax colors are applied only to the visible text and one screen above and below, repainting as the note scrolls, and each token kind shares one color object. On an 8 MB JavaScript note, the physical footprint after highlighting fell from about 345 MB to 135 MB, and the main-thread time spent applying colors fell from about 0.5 s to about 1 ms. The idle footprint is unchanged at about 19 MB. The update passes 340 storage/line-index/search/syntax checks, including a new span index, and 272 native integration checks covering scroll repainting, shared colors, edits, brightness, tab switching and undo in a 4,000-line note.

Browser-style reopening passes 343 storage/line-index/search/syntax checks and 279 native integration checks. They cover the original tab position, walking back through several closed tabs, reopening an unchanged file from disk after its local copy was discarded, replacing the blank note left by closing the last tab, and ⇧⌘T reaching the menu from a keyboard-layout-translated key event.

Bash and XML highlighting pass 461 storage/line-index/search/syntax checks and 279 native integration checks. Fixtures cover shebangs, command position, quoting and expansion, case patterns, heredocs with and without expansion, unfinished edits, CRLF and Unicode offsets, XML declarations, CDATA, internal subsets and namespaces, and detection conflicts with YAML, JavaScript/JSX, Markdown, HTML and prose.

The editor font setting passes 532 storage/line-index/search/syntax checks and 312 native integration checks. They cover applying a family to open and new tabs, keeping temporary zoom, preserving text and undo, listing only monospaced families, and falling back from a missing family. The Settings layout was checked in a separately rendered window.

CSV/TSV highlighting passes 605 storage/line-index/search/syntax checks and 356 native integration checks. Coverage includes repeating column colors, quoted separators and multiline fields, doubled quotes, empty cells, Unicode/CRLF, partial edits and detection samples, format conflicts, cancellation, file opening, brightness, native undo, menu overrides and archive restoration. Native checks use disposable notes.

Markdown typography passes 617 storage/line-index/search/syntax checks and 377 native integration checks. They cover heading levels and setext titles, strong/emphasis, inline and fenced code styles over CRLF and Unicode, dimmed delimiters, heading sizes and paragraph spacing, line-number baselines beside headings and code blocks, exact persistence, plain-text copying, edit-time styling (Return after a heading, typing inside a heading or after bold text, deleting `#`), undo, font zoom and the plain-text override. Fonts and spacing are skipped for notes with more than 20,000 typographic spans, which then behave as before.

Markdown tables and the Styled Markdown toggle pass 626 storage/line-index/search/syntax checks and 401 native integration checks. They cover table detection (alignment, escaped pipes, rows without outer pipes, blank lines and headings ending a table, code blocks and indented code), column alignment after analysis and immediately while typing, undo, line numbers beside the squeezed delimiter row, exact persistence, losing alignment when the delimiter row is removed, wide rows staying on one line, sideways scrolling of only the table under the pointer, vertical gestures leaving tables alone, the cursor pulling a table along, scroll positions surviving analysis, and turning typography off and on without changing the note. With a 1,000-row table, a keystroke costs about 18 ms (10 ms for the same rows without table layout) and a sideways scroll step about 5 ms; widening a column re-lays every row (about 85 ms at 1,000 rows).

The status bar passes 647 storage/line-index/search/syntax checks and 452 native integration checks. They cover lines and columns across LF, CRLF and emoji, single, multi-line and multiple selections, occurrence counts after ⌘D, the bar's place under the editor, and View ▸ Status Bar hiding it, returning its space to the editor and persisting. The bar was also checked visually in a disposable instance.
