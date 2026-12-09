# MahaBuddy

A tiny native macOS companion for [Claude Code](https://claude.com/claude-code): a floating pixel-art robot that shows what Claude is doing, lets you chat, approve permission requests and browse files — **without opening the Claude window**.

> 🇧🇷 Leia em português: [README.pt-BR.md](README.pt-BR.md)

<p align="center">
  <img src="docs/media/robot-idle.gif" width="110" alt="Idle">
  <img src="docs/media/robot-working.gif" width="110" alt="Working">
  <img src="docs/media/robot-attention.gif" width="110" alt="Needs you">
  <img src="docs/media/robot-done.gif" width="110" alt="Done">
  <img src="docs/media/robot-error.gif" width="110" alt="Error">
</p>
<p align="center"><sub>Idle · Working · Needs you · Done · Error</sub></p>

## Screenshots

<table>
<tr>
<td valign="top" align="center"><img src="docs/media/screens/en/chat.png" width="400" alt="Chat with Markdown and code blocks"><br><sub>Chat with Markdown and code blocks</sub></td>
<td valign="top" align="center"><img src="docs/media/screens/en/approve.png" width="400" alt="Approve or deny from outside the Claude window"><br><sub>Approve or deny from outside the Claude window</sub></td>
</tr>
<tr>
<td valign="top" align="center"><img src="docs/media/screens/en/chats.png" width="400" alt="Your chats, organized in sections"><br><sub>Your chats, organized in sections</sub></td>
<td valign="top" align="center"><img src="docs/media/screens/en/pets.png" width="400" alt="Pets: levels, colors and accessories"><br><sub>Pets: levels, colors and accessories</sub></td>
</tr>
<tr>
<td valign="top" align="center"><img src="docs/media/screens/en/music.png" width="400" alt="Music and focus timer"><br><sub>Music and focus timer</sub></td>
<td valign="top" align="center"><img src="docs/media/screens/en/notes.png" width="400" alt="Notes, snippets and clipboard"><br><sub>Notes, snippets and clipboard</sub></td>
</tr>
<tr>
<td valign="top" align="center"><img src="docs/media/screens/en/dev.png" width="400" alt="Git status and commits"><br><sub>Git status and commits</sub></td>
<td valign="top" align="center"><img src="docs/media/screens/en/accessories.png" width="400" alt="Accessories and colors, unlocked by level"><br><sub>Accessories and colors, unlocked by level</sub></td>
</tr>
</table>

<sub>All screenshots use made-up demo data.</sub>

## Features

- **Always-on buddy** — a floating robot (or a menu-bar icon) that reflects Claude's state: working, needs you, done.
- **Simultaneous sessions** — one bubble per active chat, each with the chat title and the current action ("Reading `main.swift`…").
- **Chat from the buddy** — recent chats (including ones started in VS Code or the terminal), full Markdown rendering (bold, inline code, code blocks with *Copy*, lists, tables), live progress while Claude works (tool calls and thinking shown in the chat, also for chats running in the Claude app), attachments (files, photos, folders — or just paste with `⌘V`: screenshots and copied files attach automatically), separate Commands / Skills menus, model and effort pickers, and a context-window ring (click it to /compact), in-chat search (`⌘F`) and a jump-to-bottom arrow.
- **Approve from outside** — permission requests appear in the buddy with *Approve / Deny*. If the buddy is closed or you don't answer, Claude falls back to its normal prompt. **Read [Permissions and auto-approve](#permissions-and-auto-approve) before using it.**
- **Plan limits** — 5-hour and weekly usage bars (refreshed after every reply and as soon as a window resets). The ring in the composer is the *context window*, a different thing.
- **Resizable, auto-collapsing** — drag the corner to resize (Chats and Files share the size); the card collapses when you click another app (can be turned off).
- **Finder-style file explorer** — sidebar (Favorites, Downloads, Trash, iCloud, volumes), breadcrumbs, *go to folder*, open / rename / copy / cut / paste / duplicate / new file / new folder / move to Trash with undo, drag & drop, and pretty previews for Markdown, HTML, CSV, images and syntax-highlighted code.
- **Own theme** — light, dark, or follow the system. Interface in **English** and **Portuguese**.
- **Global hotkeys** — `⌃⌥B` show/hide the buddy, `⌃⌥E` open the explorer, `⌃⌥Space` quick ask (type, Enter, and a new chat starts).
- **Quick ask & selection** — `⌃⌥Space` (all shortcuts are configurable in the gear menu ▸ *Shortcuts…*) opens a Spotlight-style prompt; `⌃⌥A` (or *Services ▸ Ask Claude (MahaBuddy)* in any app) sends the selected text as context. `⌃⌥A` needs Accessibility permission (it copies the selection for you and restores your clipboard).
- **Chat housekeeping** — drag files into a chat, stop a reply mid-way, organize chats into sections (Pinned, General, your own), rename and hide them (right-click), and macOS notifications when a chat finishes or needs approval while the card is collapsed.
- **Pets** — pick a character in the gear menu (or *None* for just the mini bar) and create your own with a tiny JSON file: see [docs/PETS.md](docs/PETS.md).
- **Music & focus** — album art, progress, saved playlists and optional synced lyrics for **Spotify**, style presets (also for **YouTube Music**), a Pomodoro timer that rewards your pet, and an optional "play while Claude works" mode. See [docs/MUSIC.md](docs/MUSIC.md).
- **Pets tab** — gallery, size, color, accessories, drag-and-drop import (MahaBuddy `.json`/`.mahapet` and the Codex pet format from [codex-pets.net](https://codex-pets.net)), and *Create pet* (asks Claude to design one). Care actions are animated (feed, sleep, pet).
- **Coins & levels** — you earn coins and XP from real Claude usage and from caring for the pet; care actions use charges that refill every 20 minutes. Levels unlock bundled pets and accessories; coins buy food and extra colors.
- **Tamagotchi side** — your pet has fullness (fed by what you really use of Claude, plus a *Feed* button), energy (it naps, and wakes when Claude starts working) and affection (*Pet* it). Open the care card with the ♥ button on the mini bar. Its level grows with your lifetime output tokens. You can also talk to it (offline, no tokens spent): ask about today's tokens, active time, level or how it feels.
- **Tokens & usage / Artifacts / Mini & Pets** — a token panel (input, output, cache, active time, daily chart, top chats, shareable PNG card), a list of the Artifacts Claude published, and a pet gallery with drag-to-install.
- **Explorer extras** — Quick Look with `Space`, *Ask Claude about this* in the context menu, and your own pinned folders in the sidebar.
- **Notes tab** — Markdown notes (with a daily note), saved prompts and an opt-in clipboard history.
- **Dev tab** — git status, diff and commit (never pushes), your local ports, reminders and timers, and a daily summary with streak and achievements.
- **Screenshot to Claude** — `⌃⌥S` captures a region and opens the quick ask with it; `⌃⌥N` starts a quick note.
- **Quota alerts** — notifications at 80% and 95% of the 5-hour and weekly windows.

Details in [docs/TOOLS.md](docs/TOOLS.md).

## Permissions and auto-approve

Choose it in the gear menu ▸ *Approvals*:

| Option | Behavior |
| --- | --- |
| Always ask | Only your click allows a request. |
| Automatic when Claude is in Auto mode (**default**) | If the Claude session is in *Auto* or *Bypass* mode, the buddy allows the request for you. In other modes it asks. |
| Auto-approve in any mode | The buddy allows requests in every mode. Use with care. |

Even with auto-approve on, it still asks for commands that look dangerous (recursive or forced delete, `sudo`, `git push`, `reset --hard`, secrets and credential files, among others), for plan approval and for questions from Claude. The list of dangerous patterns is a safety net, not a guarantee: read `hooks/perm.py`.

You can add your own "always ask" rules in `~/.claude/buddy/always-ask`: one regular expression per line (lines starting with `#` are comments), matched against the tool name and, for Bash, the command. Example: `^mcp__my_server` or `^kubectl\s`.

## Privacy

MahaBuddy has no server, telemetry or account of its own. It reads files Claude Code already writes on your Mac and keeps its own data locally. What goes over the network:

- Chats you send, and a tiny request that refreshes your plan limits, go through your own Claude Code login.
- Lyrics are **off by default**; when on, the track and artist names are sent to [lrclib.net](https://lrclib.net).
- Saving a Spotify playlist link looks up its name on Spotify.
- Music links open in Spotify or your browser, and dictation uses Apple's speech recognition.

## Requirements

- macOS 14 (Sonoma) or later
- [Claude Code](https://claude.com/claude-code) installed and signed in
- Xcode Command Line Tools (`xcode-select --install`) — provides `swiftc`
- Python 3 (ships with the Command Line Tools) for the hooks

## Install from source

```bash
git clone https://github.com/davidmaha/mahabuddy.git
cd mahabuddy
./install.sh --hooks --login
```

| Flag | What it does |
| --- | --- |
| *(none)* | Builds `/Applications/MahaBuddy.app` and copies the hooks to `~/.claude/buddy/`. Touches nothing else. |
| `--hooks` | Registers the hooks in `~/.claude/settings.json` (a `.mahabuddy-backup` copy is made first). Needed for the live status and approvals. |
| `--login` | Starts MahaBuddy at login (LaunchAgent). |

Then open it: `open /Applications/MahaBuddy.app`.

### How MahaBuddy connects to Claude Code

MahaBuddy does not replace Claude Code: it plugs into the one you already have. You need Claude Code installed and signed in first; MahaBuddy never asks for an API key and uses your own account and plan.

1. `./install.sh` builds the app and copies `hook.py` / `perm.py` to `~/.claude/buddy/`.
2. `--hooks` adds Claude Code hooks to `~/.claude/settings.json` (backup first). They tell the buddy when Claude starts, finishes, needs you or asks permission.
3. Chats you send from the buddy run `claude -p --resume ...` on your Mac, so they use the same Claude Code, login and chat history.
4. The chat list and costs come from files Claude Code already writes (`~/.claude/projects`).

Without `--hooks` the app still opens and chat works, but the robot will not react to what Claude is doing and there are no approvals from the buddy. To disconnect, see *Uninstall*.

### Keeping macOS permissions across rebuilds

An ad-hoc signature changes on every build, so macOS asks again for Downloads / Desktop / Documents access. To avoid it, sign with a fixed (self-signed) certificate:

```bash
SIGN_ID="My Code Signing Cert" ./build.sh
```

For the Trash (and some folders) grant **Full Disk Access** to MahaBuddy in *System Settings › Privacy & Security*.

### Configuration

| Setting | How |
| --- | --- |
| Default workspace folder (new chats, explorer favorite) | `defaults write app.mahabuddy.MahaBuddy workspace ~/Projects` |
| Theme / language | Gear icon in the buddy |
| Bundle id | `BUNDLE_ID=com.example.mybuddy ./build.sh` |

## How it works

```
Claude Code hooks ──► ~/.claude/buddy/sessions/<id>.json ──► MahaBuddy (SwiftUI/AppKit)
PermissionRequest ──► ~/.claude/buddy/requests/<id>.json ──► Approve/Deny click ──► <id>.decision
chat messages     ──► `claude -p --resume <id> --output-format stream-json`
chat list         ──► ~/.claude/projects/*.jsonl + Claude desktop session records
plan usage        ──► `rate_limit_event` from the CLI stream
```

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for details and known limits.

## Limitations

- Messages sent from the buddy run through `claude -p`, so built-in slash commands such as `/model` or `/compact` are not available there (skills are).
- It relies on Claude Code behavior that is not a public contract (transcript format, `rate_limit_event`). It may break when Claude Code changes.
- The app is not notarized. Build it yourself, as above.

## Uninstall

```bash
launchctl bootout gui/$(id -u)/app.mahabuddy 2>/dev/null
rm -rf /Applications/MahaBuddy.app ~/Library/LaunchAgents/app.mahabuddy.plist ~/.claude/buddy
```

Then remove the `hook.py` / `perm.py` entries from `~/.claude/settings.json` (or restore the `.mahabuddy-backup`).

## Status

Early, personal project. Not affiliated with Anthropic. "Claude" is a trademark of Anthropic.

License: [MIT](LICENSE).
