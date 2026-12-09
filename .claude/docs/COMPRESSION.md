# Compression

Checked against the code on `mvp-phase-1` (commit `f2a583c`), 2026-12-08.

## Purpose

This area turns a prompt into a shorter prompt, or returns nothing. Tier 1 is a fixed list of regex rules in `PruneCore`. Tier 2 is an on-device language model in `PruneEngine`. Both tiers share the same safety steps: they hide protected zones before the rewrite and test the result after it.

## How Tier 1 works

`Tier1Linter.analyze` (`Sources/PruneCore/Linter/Tier1Linter.swift`) runs these steps. Each failed step returns no suggestion.

1. Select the text. If the buffer is longer than 1500 UTF-16 units and a caret offset is known, use only the paragraph around the caret. A paragraph ends at an empty line.
2. Trim the text. The length must be from 12 to 4000 UTF-16 units.
3. Stop if `SensitiveTextGuard.containsSensitiveData` is true.
4. Replace each protected zone with a placeholder (`ProtectedZoneParser.mask`).
5. Apply the rules of `DefaultRules.all` in array order. Skip a rule if its category is off. Stop if no rule changed the text.
6. Clean the spacing, the punctuation and the capital letters (`TextNormalizer.normalize`).
7. Put the protected zones back (`unmask`). Stop if a placeholder is missing or occurs twice.
8. Stop if the result is empty or equal to the original.
9. Stop if `ProtectedZoneParser.verifyInvariants` fails.
10. Stop unless the token estimate goes down by 2 tokens or more, and by the minimum percent (default 12).
11. Build the word diff and return a `CompressionSuggestion` with the tier `.tier1Deterministic`.

The defaults are in `Tier1Configuration`. The minimum length 12 is a literal in the code, not a configuration value.

## Rules

A rule (`LintRule`) has an id, a category, a regex pattern, a replacement and the flag `stripsQuestionWrapper`. The regex ignores case by default. `DefaultRules.all` has 53 rules in 5 categories: politeness, verbose framing, hedging, filler and redundancy. Each rule works on the output of the rule before it, so the array order is the order of application.

The flag `stripsQuestionWrapper` marks a rule that removes a question frame such as "could you please". After such a rule, `TextNormalizer` removes the final `?` unless the text still starts with a question word.

`TokenEstimator` is a heuristic estimate, not a real tokenizer. It counts by word length, camelCase parts, digits and punctuation. All savings numbers in the app come from this estimate.

## Protected zones and hard constraints

A protected zone is a part of the prompt that no tier can change. `ProtectedZoneParser` finds zones with regex detectors in a fixed order:

1. Fenced code blocks, also when the fence is not closed
2. Inline code in backticks
3. Call identifiers, which are a name directly before `(`
4. Stack trace lines
5. URLs
6. File paths
7. Quoted strings
8. CLI flags
9. Numbers and versions

The order matters. A match that overlaps a zone from an earlier detector is skipped. The placeholder format is `⟦PZ<index>⟧`.

A hard constraint is a word that limits what the reader of the prompt can do. `HardConstraint` has 14 cases: must not, must, never, only, do not, cannot, strictly, always, required, exactly, without, except, forbidden, prohibited. Hard constraints are not zones. `mask` records which ones occur in the text outside the zones. The idiom "if you don't mind" is removed first, so its "don't" does not count.

`verifyInvariants` passes only when both conditions are true. Each zone text occurs in the candidate as many times as in the original, or more. Each hard constraint of the original still occurs in the candidate.

## How Tier 2 works

`CompressionCoordinator.analyzeTier2` (`Sources/PruneEngine/CompressionCoordinator.swift`) runs these steps. Each failed step and each thrown error returns no suggestion.

1. Select a provider from `Tier2BackendPreference`. `.off` gives none. `.auto` tries Apple Foundation Models first, then Ollama. A provider counts only when its `availability()` is `.available`.
2. The trimmed text must be from 24 to 4000 UTF-16 units and must pass `SensitiveTextGuard`.
3. Mask the protected zones. If Tier 1 finds a rewrite, the model starts from the Tier 1 output.
4. Call `compressMasked` on the provider. The model sees placeholders, never the zone content.
5. Unmask, then apply the same tests as Tier 1: not empty, not equal, `verifyInvariants`, token saving.
6. Return a suggestion with the category `.semanticRewrite` and the tier of the provider.

The prompts for the model are in `Tier2PromptTemplates` (`CompressionProvider.swift`).

| Provider | Facts |
| --- | --- |
| `FoundationModelsProvider` | Needs macOS 26 and the `FoundationModels` SDK. Uses `SystemLanguageModel` with temperature 0.1 and a `@Generable` result type. |
| `OllamaProvider` | Defaults: host `127.0.0.1`, port 11434, model `qwen2.5:3b`, timeout 4 s. Availability is `GET /api/tags` with a 1 s timeout. Generation is `POST /api/generate` without streaming. |

`OllamaProvider` sets `num_predict` to `max(256, 2 × token estimate of the input)`. It rejects a reply when `done_reason` is `"length"` or when `eval_count` reaches `num_predict`. A cut reply loses the end of the prompt, and no error shows it.

## Contracts and rules

- A tier returns `nil` on every doubt. It never returns a partial or unsafe rewrite.
- Both tiers must call `SensitiveTextGuard` before any other work on the text.
- Zone content never goes to a model. Only masked text does.
- `OllamaProvider` rejects each host that is not loopback. Do not add a host setting without a decision.
- `targetUTF16Span` in a suggestion is in UTF-16 units of the full field, not of the window that was read.

## How to extend it

- To add a rule, add a `rule(...)` entry to `DefaultRules.all`, in the section of its category. Put it before a more general rule that matches the same words. Add a test to `Tier1LinterTests.swift` that shows one text the rule must change and one it must keep.
- To protect a new kind of text, add a detector to `ProtectedZoneParser`. Put it after the detectors whose matches must win.
- To add a Tier 2 backend, implement `Tier2CompressionProvider` and add it to the provider selection in `CompressionCoordinator`. Add a case to `Tier2BackendPreference` and to `CompressionTier`.

## Known limits

- Some rules change text that is not filler. A run of the linter showed two examples. "an application for a visa" becomes "app for a visa". "Can you see the bug" becomes "See the bug".
- In raw code outside a fence, only call identifiers are protected. The prose rules can still change words in a code comment.
- The value `"length"` for `done_reason` comes from memory, not from the Ollama documentation. For this reason the code also tests `eval_count`.
- `TextNormalizer` and the thresholds of `Tier1Configuration` have no direct test.
