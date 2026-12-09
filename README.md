# Prune

Native macOS menu bar prompt-compression autocorrect (`LSUIElement`) for AI workflows.

Prune watches only AI sessions: the prompt fields of AI apps (Claude Desktop, ChatGPT, Perplexity) and of AI sites in a browser (claude.ai, chatgpt.com, gemini.google.com). It detects conversational filler and verbose framing in under 5 ms, and floats a borderless caret-anchored suggestion pill (`NSPanel`). Press **`Tab`** to replace in place or **`Esc`** to dismiss.

Cursor, VS Code, Windsurf, Zed, Xcode and Raycast have an AI chat and also other fields, where `Tab` has its own function. In these apps, Prune shows the pill only after you press `⌥⌘P`. In a browser, Prune works only on AI sites. On each other page it does nothing. To add an AI app or an AI site, open Settings, tab AI Sessions. Terminals are not supported yet.

## Core Principles

- **Subtractive only:** Targets 30–60% token reduction while preserving 100% of intent and technical constraints. Never expands prompts.
- **Tokenizer-aware:** Emits dense, telegraphic standard English and standard programming punctuation (`:`, `|`, `->`). Never drops vowels or invents BPE-hostile shorthand.
- **Protected zones (never modified):** Fenced/inline code, stack traces, file paths, URLs, quoted strings, CLI flags, numbers/versions, and hard constraints (`must`, `never`, `only`, `do not`, `cannot`, etc.).
- **Local-first & $0 API cost:** Zero cloud API calls in the typing loop. Tier 1 runs deterministically in Swift (< 5 ms); Tier 2 uses Apple on-device Foundation Models (`SystemLanguageModel` on macOS 26+) with loopback-only Ollama (`127.0.0.1:11434`) fallback.
- **Privacy by default:** Strict allowlist, permanent password-manager denylist, `AXSecureTextField` blocking, and API-key/secret detection (`SensitiveTextGuard`).

## Modular Swift Architecture

```text
Prune/
├── Package.swift
├── Resources/Info.plist               # LSUIElement=true, non-sandboxed com.prune.app
├── Scripts/
│   ├── ax-probe.swift                 # Diagnostic: prints the focused AX element of the front app
│   ├── build-app.sh                   # Builds & signs .build/Prune.app
│   └── run.sh                         # Builds & launches Prune.app (--release, --reset-tcc)
├── Sources/
│   ├── PruneCore/                     # Pure Swift (testable on macOS & Linux)
│   │   ├── Models/                    # CompressionSuggestion, UTF16Span, DiffSegment, AppPolicy
│   │   ├── ProtectedZones/            # ProtectedZoneParser (mask, restore, invariant verifier)
│   │   ├── Linter/                    # Tier1Linter (<5ms), DefaultRules, TextNormalizer
│   │   ├── Tokenizer/                 # BPE-aware TokenEstimator
│   │   ├── Diff/                      # LCS WordDiffBuilder
│   │   └── Security/                  # SensitiveTextGuard (API keys, JWTs, PEM, passwords)
│   ├── PruneEngine/                   # Two-Tier Compression Coordinator
│   │   ├── CompressionProvider.swift
│   │   ├── FoundationModelsProvider.swift  # macOS 26+ SystemLanguageModel + @Generable
│   │   ├── OllamaProvider.swift       # Loopback-only local Ollama HTTP fallback
│   │   └── CompressionCoordinator.swift
│   ├── PruneAccessibility/            # macOS Accessibility (AX) Layer
│   │   ├── AXPermissions.swift        # AXIsProcessTrustedWithOptions + live AXTrustMonitor
│   │   ├── AppQuirks.swift            # Electron/Chromium AXManualAccessibility quirk table
│   │   ├── FocusedElementReader.swift # Secure-field guard, UTF-16 reads, CG->AppKit caret rect
│   │   ├── LiveTextWatcher.swift      # NSWorkspace + AXObserver + 280 ms typing check after key presses
│   │   ├── TextReplacementEngine.swift# Primary AX direct write + clipboard-safe ⌘V fallback
│   │   └── SuggestionKeyInterceptor.swift  # Dynamic Carbon Tab/Esc capture only when pill visible
│   ├── PruneUI/                       # SwiftUI & AppKit Floating UI
│   │   ├── FloatingSuggestionPanel.swift   # Non-activating borderless NSPanel
│   │   ├── SuggestionPillView.swift   # Inline diff + token savings badge + Tab/Esc hints
│   │   ├── MenuBarView.swift          # Menu bar popover, onboarding, stats, quick allowlist
│   │   ├── SettingsView.swift         # Rules, AI apps and AI sites, Tier 2 backend settings
│   │   └── PromptPlaygroundView.swift # Local sandbox to test compression immediately
│   └── Prune/                         # Executable macOS Menu Bar Agent
│       ├── PruneApp.swift
│       ├── AppController.swift
│       └── PreferencesStore.swift
└── Tests/PruneCoreTests/              # Swift Testing unit test suite
```

## Quick Start on macOS (macOS 26+ Apple Silicon)

### Option 1: Command Line (works with Xcode 16, Xcode 26+, or Command Line Tools)

```bash
# Build, sign .build/Prune.app, and launch into the menu bar:
./Scripts/run.sh

# Run unit tests:
swift test
```

### Option 2: Open in Xcode

```bash
open Package.swift
```

Select the **Prune** executable scheme and press **Run (`⌘R`)**.

### Granting Accessibility Access

1. Click the **Prune** scissors icon in the macOS menu bar.
2. Click **Grant Access** (or **Open Settings**) and enable **Prune** under **System Settings → Privacy & Security → Accessibility**.
3. Prune detects the grant automatically (no restart required).
4. Open **Prompt Playground** from the menu bar to test rules and protected zones right away, or start typing in Claude Desktop, in ChatGPT, or on claude.ai in Safari or Chrome. In Cursor or VS Code, press `⌥⌘P` to show the pill.

> **Rebuild tip:** With ad-hoc signing (`PRUNE_SIGN_IDENTITY=-`), macOS TCC can occasionally treat a freshly rebuilt binary as a new signature. If Accessibility looks enabled but Prune stops reading text, run:
> ```bash
> ./Scripts/run.sh --reset-tcc
> ```
> Or set `PRUNE_SIGN_IDENTITY="Apple Development: ..."` to keep your Accessibility grant persistent across rebuilds.

## Enabling Tier 2 Local Semantic Compression (Optional)

Open **Settings → Tier 2 Local AI**:
- **Auto (Apple Intelligence → Ollama):** Uses Apple's on-device `SystemLanguageModel` (`FoundationModels` on macOS 26+ built with Xcode 26+) and automatically falls back to local Ollama (`127.0.0.1:11434`).
- Press **`⌥⌘P`** anytime to manually trigger compression on the focused prompt.
