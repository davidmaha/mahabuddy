# Notes, Dev tools and progress

Everything here is local. Nothing is sent anywhere unless stated.

## Notes tab
- **Notes**: plain `.md` files in `~/Documents/MahaBuddy Notes` (shown in the Files tab too). "Today" creates a daily note. Preview renders markdown. "Send to Claude" opens a new chat with the note. "Copy to Notes" creates a note in Apple Notes (asks the Automation permission the first time).
- **Snippets**: saved prompts in `~/.claude/buddy/snippets.json`. `{clipboard}` is replaced by what you copied.
- **Clipboard**: opt-in history, memory only, max 30 items; password-manager and transient copies are ignored.
- Global shortcuts: quick note `⌃⌥N`, screenshot to Claude `⌃⌥S` (both configurable under Shortcuts).

## Dev tab
- **Git**: branch, changed files, per-file diff, last commits, and an explicit local "Commit all". It never pushes.
- **Ports**: your listening TCP ports with process and folder; Open in the browser or Stop (SIGTERM, with confirmation).
- **Time**: reminders and timers (notification when due) next to the Pomodoro from the Music tab.
- **Day**: streak, today's summary, usage bars, achievements (+5 coins each), toggles for the daily summary notification (default 18:00) and quota alerts (80% and 95% of the 5h and weekly windows, once per window).

## Screenshot to Claude
`⌃⌥S` runs the system region capture (Esc cancels), saves it to `~/.claude/buddy/shots` (kept 7 days) and opens the quick ask with the path so Claude can read the image. macOS may ask for Screen Recording permission the first time.
