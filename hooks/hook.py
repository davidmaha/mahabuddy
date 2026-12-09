#!/usr/bin/env python3
"""Hook do Claude Code: grava o estado atual em ~/.claude/buddy/state.json para o robô flutuante."""
import json, os, sys, time, tempfile

if os.environ.get("BUDDY_SILENT"):
    sys.exit(0)

D = os.path.expanduser("~/.claude/buddy")
try:
    e = json.load(sys.stdin)
except Exception:
    sys.exit(0)

ev = e.get("hook_event_name", "")
try:
    EN = open(os.path.join(D, "lang")).read().strip() == "en"
except Exception:
    EN = False
def T(pt, en):
    return en if EN else pt
VERBS = {"Bash": T("Rodando", "Running"), "Read": T("Lendo", "Reading"), "Edit": T("Editando", "Editing"),
         "Write": T("Escrevendo", "Writing"), "Grep": T("Buscando", "Searching"), "Glob": T("Procurando", "Looking for"),
         "Agent": T("Subagente", "Subagent"), "Task": T("Subagente", "Subagent"),
         "WebSearch": T("Pesquisando", "Searching the web"), "WebFetch": T("Lendo a web", "Reading the web")}

def short(s, n):
    s = " ".join(str(s).split())
    return s if len(s) <= n else s[: n - 1] + "…"

def last_reply(path):
    try:
        text = ""
        with open(path, "r", encoding="utf-8") as f:
            for line in f:
                try:
                    o = json.loads(line)
                except Exception:
                    continue
                if o.get("type") != "assistant":
                    continue
                parts = (o.get("message") or {}).get("content") or []
                t = "".join(p.get("text", "") for p in parts if isinstance(p, dict) and p.get("type") == "text")
                if t.strip():
                    text = t
        return text.strip()
    except Exception:
        return ""

mood = text = detail = None
if ev == "UserPromptSubmit":
    mood, text, detail = "working", T("Pensando…", "Thinking…"), short(e.get("prompt", ""), 200)
elif ev == "PreToolUse":
    ti = e.get("tool_input") or {}
    arg = ti.get("command") or ti.get("file_path") or ti.get("pattern") or ti.get("url") or ti.get("description") or ""
    if "/" in str(arg) and e.get("tool_name") != "Bash":
        arg = "/".join(str(arg).split("/")[-2:])
    mood = "working"
    text = (VERBS.get(e.get("tool_name", ""), e.get("tool_name", "")) + " " + short(arg, 40)).strip()
elif ev == "Notification":
    mood, text, detail = "attention", T("Precisa de você", "Needs you"), short(e.get("message", ""), 240)
elif ev == "Stop":
    mood, text = "done", T("Pronto!", "Done!")
    detail = short(last_reply(e.get("transcript_path", "")), 600)
elif ev == "SessionEnd":
    mood, text, detail = "idle", "", ""
else:
    sys.exit(0)

state = {"mood": mood, "text": text, "ts": time.time(),
         "session_id": e.get("session_id", ""), "cwd": e.get("cwd", "")}
if detail is not None:
    state["detail"] = detail
else:
    try:
        state["detail"] = json.load(open(os.path.join(D, "state.json"))).get("detail", "")
    except Exception:
        state["detail"] = ""
sid = state["session_id"]
if sid:
    try:
        SD = os.path.join(D, "sessions")
        os.makedirs(SD, exist_ok=True)
        sp = os.path.join(SD, sid + ".json")
        if ev == "SessionEnd":
            try:
                os.remove(sp)
            except OSError:
                pass
        else:
            if detail is None:
                try:
                    state["detail"] = json.load(open(sp)).get("detail", "")
                except Exception:
                    pass
            fd, tmp = tempfile.mkstemp(dir=SD)
            with os.fdopen(fd, "w") as f:
                json.dump(state, f, ensure_ascii=False)
            os.replace(tmp, sp)
    except Exception:
        pass
try:
    os.makedirs(D, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=D)
    with os.fdopen(fd, "w") as f:
        json.dump(state, f, ensure_ascii=False)
    os.replace(tmp, os.path.join(D, "state.json"))
except Exception:
    pass
sys.exit(0)
