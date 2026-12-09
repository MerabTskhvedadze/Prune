# Glossary

One line per term. Use exactly these words in code, docs and replies.

- **AX**: the macOS Accessibility API, which lets Prune read and change UI elements of other apps.
- **Prompt**: text that the user writes for an AI model. Not: message, note.
- **AI session**: a text field whose content goes to an AI model. The unit is the field, not the app.
- **AI app**: an app in which each text field that Prune reads is an AI session, such as Claude Desktop.
- **Mixed app**: an app that has an AI session and also fields that are not one, such as a code editor with a chat box.
- **AI site**: a website whose pages hold an AI session, such as claude.ai.
- **Subtractive**: a rewrite that has fewer tokens and adds no new information. A shorter substitute word is allowed.
- **Pill**: the small floating panel that shows one suggestion near the caret. Not: popup, tooltip, bubble.
- **Suggestion**: one offer to replace a text with a shorter text (`CompressionSuggestion`). Not: correction, fix.
- **Tier 1**: the deterministic pass that applies fixed regex rules (`Tier1Linter`).
- **Tier 2**: the optional pass that asks an on-device language model for a shorter text.
- **Rule**: one regex pattern with a replacement and a category (`LintRule`).
- **Protected zone**: a part of the prompt that no tier can change, such as code, a URL or a number.
- **Hard constraint**: a word that limits the reader of the prompt, such as "must" or "never". It must survive each rewrite.
- **Mask**: to replace each protected zone with a placeholder before a rewrite. Unmask is the reverse.
- **Snapshot**: one read of the focused text field (`TextFieldSnapshot`).
- **Aggregated text**: text that the reader joined from child `AXStaticText` nodes, because the field has no value of its own.
- **Live pill**: the pill that shows while the user types, without a shortcut.
- **Manual mode**: the behavior where the pill shows only after `⌥⌘P`. The shortcut is how the user says that a field is an AI session.
- **Allowlist**: the bundle ids of the apps that Prune watches: the built-in apps that are on, and the apps that the user added.
- **Denylist**: the bundle ids that Prune never watches, also when the user adds one: password managers, security dialogs and terminals.
- **Quirk**: the per-app Accessibility configuration in `AppQuirks`.
- **Typing check**: the 280 ms loop in `LiveTextWatcher` that reads the field after recent key presses.
