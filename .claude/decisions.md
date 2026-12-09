# Decisions

Newest last. Never delete a replaced or rejected decision. Mark it.

## 2026-12-08

- In IDEs, terminals and notes apps (Slack, Notion, Linear, TextEdit, Notes), the pill shows only after `⌥⌘P`. AI apps and browsers keep the live pill. Why: `Tab` has its own function in these apps, and a shown pill captured it. Known cost: the chat boxes of Cursor and VS Code also need the shortcut. Decided by: user.
- Rejected: remove IDEs, terminals, Slack, Notion and Linear from the default allowlist and keep `Tab` as it was. Why: a user who allows one of these apps again gets the `Tab` problem back.
- Rejected: keep the `Tab` capture in every watched app. Why: `Tab` in a code editor can apply a rewrite and not indent.
- Terminals are off in the default allowlist. The user can turn one on in Settings. Why: the text of a terminal contains the shell prompt and the scrollback. Decided by: agent default (can be overruled).
- An app that is not in the built-in list keeps the live pill. Why: it has no category, so the code cannot know that `Tab` has another function there. Decided by: agent default (can be overruled).

## 2026-12-09

- `.claude/docs/` and `.claude/decisions.md` are committed to the repository. Why: a new agent or developer must be able to continue without the user. Decided by: user.
- Prune watches only AI sessions. Text that the user writes for people is out of scope. Why, in the words of the user: "it is a tool to use with ai the goal is to minimize token usage but write same sentences". Decided by: user.
- A rewrite is subtractive when it has fewer tokens and adds no new information. A shorter substitute word is allowed. Decided by: user.
- The minimum reduction (default 12 percent, a setting) is the contract for a suggestion. The "30–60%" in `README.md` is a goal for Tier 2, not a gate. Decided by: user.
- Phase 1 is done when the live pill and the replacement work by hand in Claude Desktop, ChatGPT, Safari and Chrome, with Tier 1 only. Tier 2 belongs to Phase 2. Decided by: user.
- Rejected: manual mode as the default for an app without a category. Why: Prune will not watch apps that are not AI sessions, so such apps are not a case to design for.
- An AI session is a text field whose content goes to an AI model. The unit is the field, not the app. The goal "same sentences" means the same meaning, and the wording can change. Decided by: user.
- In a browser, Prune works only on a page of an AI site. On each other page it does nothing. If Prune cannot read the URL, it does nothing. Why: text on other pages (for example an email) is not a prompt. Decided by: user.
- Cursor, VS Code, Windsurf, Zed, Xcode and Raycast are mixed apps with manual mode. `⌥⌘P` is how the user says that a field is an AI session. Why: Prune cannot tell the chat box from the other fields by the app. Decided by: user.
- Slack, Notion, Linear, TextEdit and Notes leave the built-in list, and the `notes` category is deleted. Why: their text goes to people or to a file, not to a model. Decided by: user.
- The switch "Allow all apps" is removed. The custom app field stays with the label "Add an AI app". An app that the user adds gets the live pill. Why: to add an app is to state that it is an AI app. Decided by: user. This confirms the agent default of 2026-12-08 for apps outside the built-in list.
- *Replaced on 2026-12-09:* "In IDEs, terminals and notes apps the pill shows only after `⌥⌘P`" (2026-12-08). Why: manual mode now belongs to mixed apps, and notes apps leave the list. The terminal part is open.
- The built-in AI sites are claude.ai, chatgpt.com, gemini.google.com, perplexity.ai, copilot.microsoft.com, grok.com, chat.mistral.ai and chat.deepseek.com. Settings gets a field to add a site. A page matches when its host is equal to an entry or is a subdomain of it. Why: to add a site is to state that it is an AI site. Decided by: user.
- Two defects get a fix in the same change as the AI session work: an invalid regex in `ProtectedZoneParser` or `SensitiveTextGuard` is dropped without a message, and the `⌥⌘P` path does not test `isEnabled` again after the Tier 2 model returns. The other known inconsistencies stay. Decided by: user.
- Phase 1 has unit tests for the new policy logic, a checklist in the docs for the test by hand that the user runs, and no CI. Why: the Accessibility code needs real apps and a permission that a CI machine does not have. Decided by: user.
- The docs go directly on `mvp-phase-1`. The code for the AI session work goes on the branch `feat/ai-sessions-only`, and the user tests it before a merge. The agent does not push. Decided by: user.
- AI sessions in a terminal (for example Claude Code or Codex CLI) are the next phase after Phase 1. Until then, no terminal is in the built-in list. The first step of that phase is a read test in Rex, before any design. Why: a terminal exposes the full screen as one text, and a wrong replacement pastes text into a shell. Decided by: user.
- The new app list uses a new storage key. Why: an old stored list can contain Slack or Notion, and under the new rule each stored app gets the live pill. Decided by: agent default (can be overruled).
- On a page that is not an AI site, the menu bar popover shows "Not an AI site". Decided by: agent default (can be overruled).
- A mixed app is always a built-in one. The user cannot add a mixed app in Settings. Why: no request for it exists. Decided by: agent default (can be overruled).
- The app is not finished until AI sessions in a terminal work. The feature is required, not optional. Why, in the words of the user: "if it is unfixable the app will not be considered as finished". Decided by: user.
- A terminal is never an AI app. Prune refuses to add a known terminal (the 7 from the old built-in list, and Rex) with "Add an AI app". Why: Prune sees only the app, not the program inside it. With the live pill, Prune treats text in nvim or in the shell as a prompt and captures `Tab` there. Decided by: user.
