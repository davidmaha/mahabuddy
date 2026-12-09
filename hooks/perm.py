#!/usr/bin/env python3
"""Hook PermissionRequest: encaminha o pedido ao robô e espera o clique do usuário.
Regra de segurança: devolve 'allow' se o usuário clicou em Aprovar ou se a aprovação automática (abaixo) permitir.
Sem robô, sem resposta ou timeout: não imprime nada e o Claude mostra o aviso de permissão normal."""
import json, os, re, signal, sys, time, uuid

if os.environ.get("BUDDY_SILENT"):
    sys.exit(0)
D = os.path.expanduser("~/.claude/buddy")
R = os.path.join(D, "requests")

def alive():
    try:
        return time.time() - os.path.getmtime(os.path.join(D, "alive")) < 5
    except Exception:
        return False

try:
    e = json.load(sys.stdin)
except Exception:
    sys.exit(0)
if not alive():
    sys.exit(0)          # robô fechado: aviso normal

ti = e.get("tool_input") or {}
summary = ti.get("command") or ti.get("file_path") or ti.get("url") or ti.get("pattern") or json.dumps(ti, ensure_ascii=False)
summary = str(summary)
if len(summary) > 700:
    summary = summary[:700] + " …(truncado)"

# Aprovação automática (escolhida no Buddy: engrenagem > Aprovações). Arquivo ~/.claude/buddy/autoapprove:
#   off  = sempre perguntar;  auto (padrão) = aprova sozinho quando a sessão do Claude está em modo Auto/Bypass;
#   all  = aprova sozinho em qualquer modo.
# Comandos perigosos (apagar em massa, sudo, push, reset --hard, segredos...) SEMPRE perguntam.
# Lista pessoal "sempre perguntar": ~/.claude/buddy/always-ask, uma expressão regular por linha (# comenta).
#   Vale para o nome da ferramenta e, no Bash, para o comando. Sem o arquivo, nada além dos comandos perigosos.
DANGER = re.compile(r"(\brm\s+-[a-z]*[rf]|\bsudo\b|\bgit\s+(push|reset\s+--hard|clean|checkout\s+--|branch\s+-D)|--force|\bdd\s+if=|\bmkfs|chmod\s+-R|chown\s+-R|"
                    r"\bdrop\s+(table|database)|\btruncate\b|\|\s*(ba|z)?sh\b|\bkill(all)?\s+-9|\blaunchctl\b|\bdefaults\s+delete|"
                    r"\.env\b|credentials|id_rsa|\.ssh/|\.aws/|keychain|security\s+(find|dump)|osascript|>\s*/dev/|\bdiskutil\b)", re.I)
try:
    mode = open(os.path.join(D, "autoapprove")).read().strip() or "auto"
except Exception:
    mode = "auto"
tool = str(e.get("tool_name") or "")
cmd = str(ti.get("command") or "") if tool == "Bash" else ""
try:
    mine = [re.compile(l.strip(), re.I) for l in open(os.path.join(D, "always-ask")).read().splitlines() if l.strip() and not l.lstrip().startswith("#")]
except Exception:
    mine = []
personal = any(r.search(tool) or (cmd and r.search(cmd)) for r in mine)
pm = str(e.get("permission_mode") or "")
raw = json.dumps(ti, ensure_ascii=False)
if mode == "all" or (mode == "auto" and pm in ("auto", "bypassPermissions")):
    if not personal and not DANGER.search(raw) and tool not in ("ExitPlanMode", "AskUserQuestion"):
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "PermissionRequest", "decision": {"behavior": "allow"}}}))
        sys.exit(0)

rid = uuid.uuid4().hex[:12]
os.makedirs(R, exist_ok=True)
req = os.path.join(R, rid + ".json")
dec = os.path.join(R, rid + ".decision")

def cleanup(*_):
    for p in (req, dec):
        try: os.remove(p)
        except Exception: pass

def bye(*_):
    cleanup(); sys.exit(0)
signal.signal(signal.SIGTERM, bye)
signal.signal(signal.SIGINT, bye)

with open(req + ".tmp", "w") as f:
    json.dump({"id": rid, "tool": e.get("tool_name", ""), "summary": summary,
               "cwd": e.get("cwd", ""), "session_id": e.get("session_id", ""), "ts": time.time()}, f, ensure_ascii=False)
os.replace(req + ".tmp", req)

deadline = time.time() + 110
answer = None
while time.time() < deadline:
    if os.path.exists(dec):
        try:
            answer = open(dec).read().strip()
        except Exception:
            answer = None
        break
    if not alive():
        break
    time.sleep(0.2)
cleanup()

if answer == "allow":
    out = {"decision": {"behavior": "allow"}}
elif answer == "deny":
    out = {"decision": {"behavior": "deny", "message": "Negado pelo usuário no Buddy."}}
else:
    sys.exit(0)
out["hookEventName"] = "PermissionRequest"
print(json.dumps({"hookSpecificOutput": out}))
