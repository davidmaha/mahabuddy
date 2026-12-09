#!/bin/bash
# MahaBuddy installer.
#   ./install.sh            build the app (or copy the prebuilt one from a release zip) and copy the hooks to ~/.claude/buddy (does NOT touch settings.json)
#   ./install.sh --hooks    additionally register the hooks in ~/.claude/settings.json (a backup is made first)
#   ./install.sh --login    additionally start MahaBuddy at login (LaunchAgent)
set -euo pipefail
cd "$(dirname "$0")"
D="$HOME/.claude/buddy"
mkdir -p "$D"
cp hooks/hook.py hooks/perm.py "$D/"
chmod +x "$D/hook.py" "$D/perm.py"
if [ -d Sources ]; then
  ./build.sh
else
  # prebuilt release package: MahaBuddy.app sits next to this script
  DEST="${INSTALL_DIR:-/Applications}"
  mkdir -p "$DEST"
  rm -rf "$DEST/MahaBuddy.app"
  cp -R MahaBuddy.app "$DEST/MahaBuddy.app"
  xattr -dr com.apple.quarantine "$DEST/MahaBuddy.app" 2>/dev/null || true
  echo "OK: $DEST/MahaBuddy.app"
fi

for a in "$@"; do
  case "$a" in
  --hooks)
    S="$HOME/.claude/settings.json"
    [ -f "$S" ] && cp "$S" "$S.mahabuddy-backup"
    python3 - "$S" "$D" <<'PY'
import json, os, sys
path, d = sys.argv[1], sys.argv[2]
cfg = json.load(open(path)) if os.path.exists(path) else {}
hooks = cfg.setdefault("hooks", {})
def add(event, cmd, matcher=None, timeout=None):
    groups = hooks.setdefault(event, [])
    if any(h.get("command") == cmd for g in groups for h in g.get("hooks", [])):
        return
    h = {"type": "command", "command": cmd}
    if timeout: h["timeout"] = timeout
    g = {"hooks": [h]}
    if matcher: g["matcher"] = matcher
    groups.append(g)
hook = "python3 " + os.path.join(d, "hook.py")
for ev in ["UserPromptSubmit", "Notification", "Stop", "SessionEnd"]:
    add(ev, hook)
add("PreToolUse", hook, "*")
add("PermissionRequest", "python3 " + os.path.join(d, "perm.py"), "*", 125)
json.dump(cfg, open(path, "w"), indent=2, ensure_ascii=False)
print("hooks registered in", path)
PY
    ;;
  --login)
    P="$HOME/Library/LaunchAgents/app.mahabuddy.plist"
    cat > "$P" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>app.mahabuddy</string>
<key>ProgramArguments</key><array><string>/Applications/MahaBuddy.app/Contents/MacOS/MahaBuddy</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
</dict></plist>
PL
    launchctl bootout "gui/$(id -u)/app.mahabuddy" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "$P"
    echo "LaunchAgent installed: $P"
    ;;
  esac
done
echo "Done. Open it with: open /Applications/MahaBuddy.app   (toggle with ⌃⌥B, files with ⌃⌥E)"
