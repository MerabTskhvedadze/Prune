# App flow

Checked against the code on `feat/ai-sessions-only`, 2026-12-09.

## Purpose

`AppController` (`Sources/Prune/AppController.swift`) joins the other parts. It owns the watcher, the coordinator, the key interceptor and the preferences, and it decides when the pill shows and when it closes. This guide describes that logic, the preferences and the windows.

## How it works

### Start

`PruneApp` is the entry point. Its only scene is a `MenuBarExtra` with the window style. `PruneAppDelegate` sets the activation policy to `.accessory` (no Dock icon), creates `AppController` and calls `start()`. The settings window and the playground window are plain `NSWindow` objects that `AppController` creates.

### Live flow

`handleSnapshot` runs for each snapshot from the watcher.

1. If Prune is off or not trusted, close the pill and stop.
2. If the app is a mixed app (`AppPolicy.isManualTriggerOnly`), do not analyze. Close a shown pill only if the text changed. Then stop.
3. Cancel a Tier 2 task that still runs.
4. Run Tier 1 on the text.
5. If the user dismissed a suggestion for this same text, stop. See "Esc suppression".
6. Show the Tier 1 suggestion, or close the pill if there is none.
7. If Tier 2 is on, schedule the Tier 2 pass.

The Tier 2 pass waits for the pause delay (default 600 ms), then calls `analyzeTier2`. Its result replaces the pill only when it saves more tokens than the shown suggestion for the same text. A new snapshot cancels the pass, so the model runs only after the user stops typing.

### Manual mode

`⌥⌘P` calls `triggerManualCompression`. The shortcut works only when the front app is allowed. It reads a snapshot at once, clears the Esc suppression and shows the Tier 1 suggestion. If Tier 2 is on, it starts Tier 2 with no delay. In a mixed app, this is the only way to get a pill. In a browser on a page that is not an AI site, the shortcut does nothing, because the watcher returns no snapshot. The pill stays until the text changes.

### Esc suppression

When the user presses `Esc` or the dismiss button, the controller stores the original text of the suggestion in `suppressedOriginalText`. While the field holds that same text, no pill shows again. The first edit clears the value. A Tier 2 result for the suppressed text is dropped too.

### Accept

`acceptActiveSuggestion` first closes the pill and releases `Tab` and `Esc`. Then it tells the watcher to ignore events for 360 ms, so the write of Prune itself does not start a new read. Then it calls `TextReplacementEngine.replace` and reports the outcome in `lastStatusMessage`. Only the two confirmed outcomes add to the session statistics. `.pastedUnverified` shows a message and counts nothing.

### The pill

`FloatingSuggestionPanel` is one shared, borderless `NSPanel` that does not activate. It returns false for `canBecomeKey` and `canBecomeMain`, so the text field in the other app keeps the focus. The panel is from 300 to 500 points wide and from 74 to 220 points high. It places itself below the caret rectangle and moves above it if the screen edge is too near. Without a caret rectangle it uses the element frame, then the mouse position.

## Contracts and rules

- `AppController` is `@MainActor`. A Tier 2 task returns to the main actor before it changes state.
- Each path that closes the pill goes through `dismissActiveSuggestion`. This method cancels the Tier 2 task, releases `Tab` and `Esc` and clears the current suggestion.
- Close the pill and release `Tab` and `Esc` before the write to the field. `acceptActiveSuggestion` keeps this order.
- The mixed app test comes before Tier 1, so mixed apps cost no analysis while the user types.
- The AI site gate is in `FocusedElementReader`, not in `AppController`. A page that does not pass never produces a snapshot.

## Preferences

`PreferencesStore` reads and writes `UserDefaults.standard`.

| Key | Type | Default |
| --- | --- | --- |
| `prune.isEnabled` | Bool | true |
| `prune.aiAppBundleIDs` | [String] | `AppPolicy.defaultAllowlistedBundleIDs` (all built-in apps) |
| `prune.addedAISites` | [String] | empty |
| `prune.minReductionPercent` | Int | 12 |
| `prune.enabledCategories` | [String] | all rule categories |
| `prune.tier2Preference` | String | off |
| `prune.tier2PauseDelayMS` | Int | 600 (a stored value below 300 is ignored) |
| `prune.ollamaModel` | String | `qwen2.5:3b` |
| `prune.ollamaPort` | Int | 11434 |

Settings has three tabs. Compression has the on and off switch, the minimum reduction and the rule categories. AI Sessions has one switch per built-in app, the added apps, the AI sites, a field "Add an AI app" and a field "Add an AI site". The app field refuses a known terminal and a password manager. Tier 2 has the backend, the pause delay, and the Ollama model and port. The Ollama host is fixed to `127.0.0.1` in `AppController` and has no setting.

## How to extend it

- To add a preference, add the key and its accessor to `PreferencesStore`, a property to `AppController`, and the same property to the protocol `PruneAppViewModel`. Then add the control to `SettingsView`.
- To change when the pill shows, change `handleSnapshot`. Keep the order of the first two steps.
- To add a new way to close the pill, call `dismissActiveSuggestion`. Do not close the panel directly.

## Known limits

- An app that the user adds gets the live pill in each of its fields. To add an app is to state that it is an AI app.
- The user cannot add a mixed app. Mixed apps are built in.
- In a mixed app, the chat box needs `⌥⌘P` too, because the category belongs to the app, not to the field.
- The session statistics are lost when the app stops.
