# Project context

Checked against the code on `mvp-phase-1` (commit `f2a583c`), 2026-12-08.

## Product

Prune is a native macOS menu bar app. It reads the prompt that the user types in another app and finds filler words. Then it offers a shorter prompt in a small floating panel near the caret (the pill). The user presses `Tab` to replace the text, or `Esc` to dismiss the pill.

Prune is a tool for prompts, which are texts that the user writes for an AI model. The goal is fewer tokens with the same meaning. Text that the user writes for people is out of scope. Each rewrite is subtractive: it has fewer tokens and adds no new information.

Prune has one kind of user: the person at the Mac. It has no accounts, no server and no cloud API call.

## Stack and commands

The project is one Swift package (`Package.swift`, swift-tools 6.0, Swift 6 language mode). The minimum system is macOS 15, so the package compiles with Xcode 16 and Xcode 26. The package has no external dependencies. Use Apple frameworks and the Swift standard library. A new dependency needs a decision from the user.

The Apple model code compiles only when the SDK has `FoundationModels` (`#if canImport(FoundationModels)`). It runs only on macOS 26 or later (`#available(macOS 26.0, *)`).

| Command | Result |
| --- | --- |
| `swift build` | Builds all targets |
| `swift test` | Runs the unit tests (Swift Testing) |
| `./Scripts/run.sh` | Stops a running Prune, builds `.build/Prune.app`, signs it and opens it |
| `./Scripts/run.sh --release` | The same, with the release configuration |
| `./Scripts/run.sh --reset-tcc` | Also resets the Accessibility permission for `com.prune.app` |
| `./Scripts/build-app.sh [release]` | Builds and signs `.build/Prune.app`, and does not open it |
| `swift Scripts/ax-probe.swift` | Prints the focused Accessibility element of the front app |

`build-app.sh` reads the signing identity from the environment variable `PRUNE_SIGN_IDENTITY`. Without the variable, the script signs ad hoc with the identifier `com.prune.app`. The script copies only the binary and `Resources/Info.plist` into the bundle. It uses no entitlements file, so the app is not sandboxed.

## Architecture

| Module | Depends on | Job |
| --- | --- | --- |
| `PruneCore` | nothing | Pure Swift: Tier 1 linter, protected zones, app policy, token estimate, word diff, sensitive text guard |
| `PruneEngine` | `PruneCore` | `CompressionCoordinator` and the Tier 2 providers (Apple Foundation Models, Ollama) |
| `PruneAccessibility` | `PruneCore` | Reads, watches and replaces text in other apps. Registers the hot keys. |
| `PruneUI` | the three modules above | Pill panel, menu bar view, settings, playground |
| `Prune` | all | Executable: `PruneApp`, `AppController`, `PreferencesStore` |

Tests exist only for `PruneCore` and `PruneEngine` (`Tests/PruneCoreTests`). The three macOS modules compile only on macOS (`#if os(macOS)` in `Package.swift`).

The live flow has these steps:

1. `LiveTextWatcher` sees a key press or an Accessibility notification in an allowed app.
2. `FocusedElementReader` reads the focused text field into a `TextFieldSnapshot`.
3. `AppController.handleSnapshot` gives the text to `CompressionCoordinator`.
4. Tier 1 returns a suggestion or nothing. If Tier 2 is on, it runs after a pause in typing.
5. `FloatingSuggestionPanel` shows the pill, and `SuggestionKeyInterceptor` captures `Tab` and `Esc`.
6. On `Tab`, `TextReplacementEngine` writes the shorter text into the field.

State lives in three places. `AppController` holds the live state in memory (`@MainActor @Observable`). `PreferencesStore` holds the preferences in `UserDefaults`, with keys that start with `prune.`. The session statistics are in memory only, and a restart clears them.

`PruneUI` reads state through the protocol `PruneAppViewModel` (`Sources/PruneUI/PruneUIState.swift`). `AppController` implements it. This keeps `PruneUI` independent of the executable target.

## Settled rules

- Subtractive only. Each tier returns a suggestion only when the token estimate goes down by 2 tokens or more, and by the minimum percent (default 12). A shorter substitute word is allowed.
- The minimum percent is the contract, and the user can change it in Settings. The "30–60%" in `README.md` is a goal for Tier 2, not a gate.
- Protected zones and hard constraints must survive each rewrite. If one is lost, the tier returns nothing. See [Compression](COMPRESSION.md).
- No text leaves the machine. The only network code is `OllamaProvider`, and it accepts only `127.0.0.1`, `localhost` and `::1`. `Info.plist` permits local networking only.
- No prompt text goes to disk or to a log. `Sources/` has no logging call. `UserDefaults` holds only preferences.
- Both tiers skip text that looks like a secret (`SensitiveTextGuard`).
- Prune never reads a secure field. `FocusedElementReader` tests the role, the subrole and the labels of the element and of two ancestors.
- Prune never watches a password manager, System Settings or `SecurityAgent`. `PreferencesStore` removes password manager ids from the allowlist when it loads and when it saves.
- Prune watches only allowlisted apps, unless the user turns on "allow all". Terminals are off by default.
- In IDEs, terminals and notes apps, the pill shows only after `⌥⌘P` (manual mode). See [decisions](../decisions.md).
- Prune captures `Tab` and `Esc` only while the pill shows.
- All Accessibility and UI code runs on the main actor.

## Decided, not built yet

The user decided these changes on 2026-12-09. The code does not have them yet, so the settled rules above still describe the current behavior.

- In a browser, Prune works only on a page of an AI site. On each other page it does nothing, also after `⌥⌘P`. If Prune cannot read the URL, it does nothing. Today the live pill shows on every page, and no code reads the URL.
- The built-in AI sites are claude.ai, chatgpt.com, gemini.google.com, perplexity.ai, copilot.microsoft.com, grok.com, chat.mistral.ai and chat.deepseek.com. Settings gets a field to add a site. A page matches when its host is equal to an entry or is a subdomain of it.
- Cursor, VS Code, Windsurf, Zed, Xcode and Raycast are mixed apps with manual mode. Today Raycast has the live pill.
- Slack, Notion, Linear, TextEdit and Notes leave the built-in list, and the `notes` category is deleted.
- The 7 terminals leave the built-in list until the terminal phase.
- The app list uses a new storage key, so Prune ignores a list that an older build stored.
- The switch "Allow all apps" is removed. The custom app field stays with the label "Add an AI app", and an added app gets the live pill.
- Two defects from the list of known inconsistencies get a fix in the same change: the invalid regex that is dropped without a message, and the missing `isEnabled` test on the `⌥⌘P` path.
- The new policy logic (site match, mixed apps, added apps) gets unit tests. The docs get a checklist for the test by hand in the four Phase 1 apps, and the user runs it.

## Phases

Phase 1 is done when the live pill and the replacement work by hand in Claude Desktop, ChatGPT, Safari and Chrome, with Tier 1 only. Tier 2 belongs to Phase 2. The Tier 2 code exists already, and it is off by default. No agent ran the Phase 1 test by hand.

AI sessions in a terminal (for example Claude Code in Rex) are the next phase after Phase 1. The feature is required: the app is not finished without it. A terminal is never an AI app, because Prune sees only the app and not the program inside it (Claude Code, nvim, the shell). The first step of that phase is a read test in Rex, before any design. A terminal has the highest risk: a wrong replacement pastes text into a shell, and the shell can run it.

## Not built yet

No decision is recorded for these items, except where a line says so.

- CI. The repository has no workflow file. The user decided on 2026-12-09 that Phase 1 has no CI.
- Tests for `PruneAccessibility`, `PruneUI` and `Prune`.
- Statistics that survive a restart.
- A notarization or installer step. `build-app.sh` is the only packaging script.
- An MLX provider. A comment in `CompressionProvider.swift` names MLX, but no code exists.

## Verification state

- 2026-12-08, Apple Swift 6.4.2, arm64 Mac: `swift build` passed. `swift test` passed with 32 tests in 4 suites.
- Not verified: no agent launched the app. The reading, the pill and the replacement in real apps have no recorded test.
- Not verified: `README.md` says that `PruneCore` is testable on Linux. No record confirms it.

## Known inconsistencies

The user did not decide on these. Do not fix one without a decision.

- No code throws `CompressionProviderError.timeout`.
- Three places build the Tier 2 call separately: `AppController.scheduleTier2Pass`, `AppController.triggerManualCompression` and `PromptPlaygroundView`.
- After the Tier 2 model returns, the manual path does not test `isEnabled` again. The scheduled path does.
- The Tier 2 pause slider starts at 350 ms (`SettingsView.swift`), but `PreferencesStore` accepts 300 ms or more.
- The decision `.deniedPasswordManager` also covers System Settings and `SecurityAgent`, which are not password managers.
- An invalid rule regex stops the app (`preconditionFailure` in `DefaultRules.swift`). An invalid regex in `ProtectedZoneParser` or `SensitiveTextGuard` is dropped without a message.
- `PruneUIState.swift` contains the protocol `PruneAppViewModel`. No type has the name `PruneUIState`.
- `RuleCategory.semanticRewrite` has no Tier 1 rule. Only Tier 2 uses it, and Settings hides it.
