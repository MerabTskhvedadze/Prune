# Accessibility

Checked against the code on `feat/ai-sessions-only`, 2026-12-09.

## Purpose

This area lets Prune work inside other apps. It uses the macOS Accessibility API (AX), which lets one app read and change the UI elements of another app. The module `PruneAccessibility` watches for typing, reads the focused text field, writes the shorter text back and registers the hot keys. No agent tested this area in real apps. See the verification state in [Context](CONTEXT.md).

## How it works

### Permission

`AXPermissions` asks macOS whether Prune is trusted for Accessibility. `AXTrustMonitor` repeats the question with a timer: each 1 s while Prune is not trusted, each 8 s while it is. It reports only a change, so the app reacts to a new grant without a restart.

### Watching

`LiveTextWatcher` decides when to read. These events start a read:

- The user activates an app. The watcher attaches to the app only if `AppPolicy` allows it, then reads after 220 ms.
- The app sends an AX notification for a focus change, a value change or a selection change. The read starts after the debounce time of 110 ms.
- The user releases a key. `Tab` and `Esc` are ignored. `Return` and `Enter` only invalidate the context.
- The user clicks the mouse outside the menu bar. The read starts after 220 ms.
- The typing check runs each 280 ms. It reads only if macOS reports a key press in the last 1.5 s.

The typing check exists because some Electron and Chromium apps do not send a value change notification. After each delivered snapshot, the watcher also observes the focused element itself (`observeFocusedElement`). A focus change removes that observation.

The watcher gives its owner four callbacks: `onSnapshot`, `onReadDiagnostic`, `onContextInvalidated` and `onActiveAppChanged`. The typing check does not deliver a snapshot when the text and the caret are the same as in the last one.

### Reading

`FocusedElementReader.inspect(for:)` returns an `AXReadResult`. The result is a snapshot or one of six reasons: no focused element, secure field blocked, not an AI site, not editable, empty text, unreadable text.

1. Get the focused element from the app, then from the system, then from the focused window.
2. Stop if the element is a secure field.
3. If the app is a browser, find the host of the page. Stop if the host is not an AI site.
4. Walk up at most 4 parents to find an editable text element.
5. If the element is a container (a window, a web area, a group), search its children for the focused editable element. The search is breadth first and visits at most 140 nodes.
6. Read the text. The sources, in order, are the `AXValue` attribute, the string for the full range, and the text of child `AXStaticText` nodes.
7. Read the selection, the caret rectangle and the element frame, and build the `TextFieldSnapshot`.

For step 3, the reader walks up from the focused element to the nearest `AXWebArea` element and reads its `AXURL` attribute. The gate comes before the text read, so Prune reads no text on other pages. A field outside the page, such as the address bar, has no `AXWebArea` parent and never passes. The reader keeps the host per focused element in `pageHostCache`. `LiveTextWatcher` passes the site list (built-in sites and added sites) in `PolicyConfig.aiSites`.

Step 5 exists for Electron apps, which report the window as focused. The reader keeps the found element in the `resolvedDescendant` cache and uses it again while that element stays focused. Before the search, the reader sets `AXManualAccessibility` and `AXEnhancedUserInterface` on the app, if the quirks of the app ask for it. These attributes tell a Chromium app to build its accessibility tree.

Text from child nodes is aggregated text. The snapshot marks it with `isTextAggregated`. The walk stops at 64 nodes or at depth 4. If the walk stops early, the reader returns "unreadable text", because a partial text is not safe to replace.

If a field holds more than 8000 UTF-16 units, the reader takes a window of that size around the caret. `windowUTF16Offset` in the snapshot gives the start of the window.

### Replacing

`TextReplacementEngine.replace(suggestion:in:)` runs after the user accepts. It returns a `ReplacementOutcome`.

1. Read the field again. If the original text is not there, return `.abortedTextChanged`.
2. Find the span of the original text in the current text.
3. Direct write: select the span and set `kAXSelectedText`. Skip this step if the quirks prefer paste or the text is aggregated.
4. Read the field again. If it contains the new text, return `.replacedViaAX`.
5. Paste fallback: save the pasteboard, select the span, put the new text on the pasteboard and post `⌘V`.
6. Wait for the settle time of the app, then restore the pasteboard if no other app changed it.
7. Read the field again and return the outcome from the table.

| Outcome | Meaning |
| --- | --- |
| `.replacedViaAX` | The direct write worked and the read confirmed it |
| `.replacedViaClipboardFallback` | The paste worked and the read confirmed it |
| `.pastedUnverified` | Prune posted `⌘V`, but the field was not readable after it |
| `.abortedTextChanged` | The user changed the text before the write |
| `.failed` | No snapshot, no safe selection, or the read showed the old text |

In step 5, the engine first selects with the AX range and reads the selection back. If that fails, it can use `⌘A` only when two conditions are true. The suggestion covers the full field, and the app is not a known terminal. Otherwise the engine returns `.failed` and pastes nothing. The pasted item carries the `TransientType` and `ConcealedType` markers, which ask clipboard managers not to record it.

### Hot keys

`SuggestionKeyInterceptor` uses the Carbon call `RegisterEventHotKey`. `⌥⌘P` is registered at start and stays active. `Tab` and `Esc` are registered when the pill shows and removed when it closes.

## Contracts and rules

- Every type in this module is `@MainActor`. `TextFieldSnapshot` and `AXReadResult` are `@unchecked Sendable` because they hold an `AXUIElement`.
- All positions and lengths are UTF-16 units, because AX ranges use UTF-16.
- Rectangles in a snapshot use the Core Graphics screen space (origin top left). `FocusedElementReader.toAppKitRect` converts to the AppKit space.
- Each AX call has a messaging timeout of 0.25 s, so a frozen app cannot block Prune for long.
- The engine never writes when it is not sure which text it replaces. Keep the read before the write.
- Keep the secure field test before each read.

## How to extend it

To support a new app, do these steps:

1. Open the app, run `swift Scripts/ax-probe.swift`, and click the text input of the app within 4 seconds.
2. Read the output. It shows the role of the focused element, whether it is editable, and whether the two Chromium attributes were accepted.
3. Add an entry for the bundle id to the table in `AppQuirks.swift`.
4. Add the app to `AppPolicy.defaultAllowlist` with its category: AI app (live pill), mixed app (manual mode) or browser (AI sites only).

`AppQuirks` has four fields: `needsManualAccessibility`, `needsEnhancedUI`, `preferPasteStrategy` and `pasteSettleMS`. The table has 17 apps. An app that is not in the table gets the careful defaults: both attributes on, paste preferred, settle time 160 ms.

## Known limits

- No test by hand confirmed that a browser exposes `AXURL` on its `AXWebArea`. If a browser does not, Prune shows no pill in it.
- If the prompt field of an AI site is inside a frame from another host, the reader sees the host of the frame. Then the page does not pass.
- A terminal is refused by its bundle id. Prune cannot recognize a terminal that is not in `AppPolicy.knownTerminalBundleIDs`.
- A long text in a rich editor (more than 64 child nodes, or deeper than 4 levels) is unreadable, so no pill shows there.
- An app that draws its own text (a GPU or canvas surface) exposes no AX text.
- `⌘A` in a block editor such as Notion can select one block or the full page. The engine does not handle this case.
- Prune must be the trusted process. After an ad hoc rebuild, the permission can go stale. See [Known fixes](KNOWN_FIXES.md).
