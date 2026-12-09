# Phase 1 test

Written for the code on `feat/ai-sessions-only`, 2026-12-09. No agent ran these steps.

## Purpose

Unit tests cannot reach the Accessibility code, because it needs real apps and the Accessibility permission. This test by hand shows whether Phase 1 is done. The user runs it and records each result in the table at the end. The sample prompt is `Hi there, could you please tell me why does SwiftUI re-render this view, thanks!`.

## Before the test

1. Run `./Scripts/run.sh` in the repository root.
2. Click the scissors icon in the menu bar. If it asks for access, grant the Accessibility permission.
3. Keep the menu bar popover in view during the test. Its diagnostic line shows what Prune reads.

## AI apps: Claude Desktop and ChatGPT

1. Type the sample prompt into the prompt field. Make sure that the pill shows near the caret.
2. Press `Tab`. Make sure that the field holds the shorter text and nothing else.
3. Type the sample prompt again and press `Esc`. Make sure that the pill closes and does not come back for the same text.
4. Type `Could you please run npm install --save-dev in ./app, thanks!` and press `Tab`. Make sure that `--save-dev` and `./app` are unchanged.

## Browsers: Safari and Chrome

1. Open claude.ai and type the sample prompt. Make sure that the pill shows.
2. Press `Tab`. Make sure that the field holds the shorter text.
3. Click the address bar on the same page and type the sample prompt. Make sure that no pill shows.
4. Open a page that is not an AI site and type the sample prompt into a text field. Make sure that no pill shows.
5. Read the diagnostic line on that page. It must say "Not an AI site".
6. Press `⌥⌘P` on that page. Make sure that nothing happens.

If step 1 fails and the diagnostic line says "Not an AI site" on claude.ai, the browser does not give Prune the page URL. Record that result. The fix is a change in `FocusedElementReader.pageHost`.

## Mixed apps: Cursor or VS Code

1. Type the sample prompt into the chat box. Make sure that no pill shows.
2. Press `⌥⌘P`. Make sure that the pill shows.
3. Press `Esc`, click into a code file and press `Tab`. Make sure that the editor indents.

## Terminals and Settings

1. Bring a terminal to the front. Make sure that the popover says "Terminals not supported yet".
2. Open Settings, tab AI Sessions. Add `com.superlogical.rex` in the field "Add an AI app". Make sure that Settings refuses it.
3. Add `example.com` in the field "Add an AI site". Make sure that it shows in the list, then remove it.

## Results

| Date | Commit | App | Result |
| --- | --- | --- | --- |
