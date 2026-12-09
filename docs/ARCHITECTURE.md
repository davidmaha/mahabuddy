# Architecture

MahaBuddy is a single SwiftUI/AppKit app (`Sources/`) plus two small Python hooks (`hooks/`). Runtime data lives in `~/.claude/buddy/`.

## Files

| Path | Role |
| --- | --- |
| `Sources/main.swift` | App, model, floating panel / menu-bar mode, buddy sprite, chat UI, Markdown renderer, hotkeys |
| `Sources/Model.swift` | File explorer model (tree, selection, clipboard, undo, Trash, search) |
| `Sources/Views.swift` | Explorer views, sidebar, theme (`T`), i18n helpers (`tr`, `trf`) |
| `Sources/Render.swift` | Preview rendering: Markdown → HTML, CSV, syntax highlighting |
| `hooks/hook.py` | Claude Code hook (`UserPromptSubmit`, `PreToolUse`, `Notification`, `Stop`, `SessionEnd`). Writes `~/.claude/buddy/sessions/<session_id>.json` and `state.json` |
| `hooks/perm.py` | `PermissionRequest` hook. Writes `requests/<id>.json`, waits up to 110 s for `<id>.decision` |
| `i18n/en.strings` | English translations. Keys are the Portuguese source strings |

## Permission approvals

1. Claude Code runs `perm.py` before showing a permission prompt.
2. If MahaBuddy is alive (`~/.claude/buddy/alive` touched in the last 5 s), the hook writes a request file and waits.
3. MahaBuddy shows *Approve / Deny*. Only a click writes `<id>.decision`.
4. The hook prints `allow` / `deny` **only** when a decision file exists. Otherwise it exits silently and Claude shows its normal prompt.

## Chats

- The list merges Claude desktop session records (`~/Library/Application Support/Claude/claude-code-sessions`) with transcripts in `~/.claude/projects/*/*.jsonl` (titles from `custom-title`, `agent-name`, `ai-title`).
- Sending runs `claude -p <prompt> --resume <id> --output-format stream-json --verbose`; assistant text and tool-use events are streamed into the chat as they arrive.
- Context usage is the last assistant `usage` entry in the transcript.
- Plan limits come from the `rate_limit_event` in a minimal CLI call (`BUDDY_SILENT=1` keeps hooks quiet during it).

## Adding UI text

Write the Portuguese string in code, then add `"<pt>" = "<en>";` to `i18n/en.strings`. Use `tr()` / `trf()` for strings that are not SwiftUI literals.

## Known limits

- No screenshots / UI tests in CI; the UI has been verified by hand only.
- The transcript format and `rate_limit_event` are not a stable public API.
