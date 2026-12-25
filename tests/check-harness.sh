#!/usr/bin/env bash
# Tests for .orca/check.sh: drives it with stand-in commands, so nothing real is checked or changed.
# usage: tests/check-harness.sh <guide-directory> [part]
#        (tests/run.sh runs this and the key tests)
#
# The tests are in parts that share nothing, each with its own scratch directory. Without
# a part named, all of them run at the same time and their results are added up.
set -u
PARTS="basics key orca fix unknown safety guide"
if [ -z "${2:-}" ]; then
  R="$(mktemp -d)"
  for p in $PARTS; do bash "$0" "$1" "$p" > "$R/$p" 2>&1 & done
  wait
  passed=0
  failed=0
  for p in $PARTS; do
    grep -v '^passed=' "$R/$p"
    counts="$(grep '^passed=' "$R/$p" | tail -1)"
    if [ -z "$counts" ]; then
      echo "FAIL the part \"$p\" stopped before its end"
      failed=$((failed + 1))
      continue
    fi
    n="${counts#passed=}"
    passed=$((passed + ${n%% *}))
    failed=$((failed + ${counts##*failed=}))
  done
  rm -rf "$R"
  echo "passed=$passed failed=$failed"
  [ "$failed" -eq 0 ]
  exit
fi
PART="$2"
part() { [ "$PART" = "$1" ]; }

W="$(mktemp -d)"
W="$(cd "$W" && pwd -P)"
mkdir -p "$W/bin" "$W/linuxbin" "$W/stub" "$W/guide"
S="$W/stub"
BASE=/usr/bin:/bin
# Hooks or signing set up in the developer's own git settings are not run by the tests.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
# jq is not always in the system's own folders. The tests need it, wherever it is.
if ! PATH="$BASE" command -v jq > /dev/null 2>&1; then
  command -v jq > /dev/null 2>&1 || { echo "FAIL these tests need jq; install it, then run them again"; exit 1; }
  mkdir "$W/jqbin"; ln -s "$(command -v jq)" "$W/jqbin/jq"; BASE="$BASE:$W/jqbin"
fi
# The tests use a copy of the guide in a repository of its own, so they give the same
# result when the guide's repository is itself a git worktree.
cp -R "$1/.orca" "$1/CLAUDE.md" "$1/AGENTS.md" "$W/guide/"
git -C "$W/guide" init -q
TPL="$W/guide"
CHK="$TPL/.orca/check.sh"

cat > "$W/orca" <<'EOF'
#!/bin/bash
echo "$*" >> "$STUB/calls"
# A leaked key is recorded by whichever stand-in received it.
case "$(export -p)" in *selftest_0123456789*) echo "orca $*" >> "$STUB/leaks" ;; esac
# Each line of "fails" is a pattern for commands that do not answer.
if [ -f "$STUB/fails" ]; then
  while IFS= read -r p; do
    case "$*" in $p) echo "Error: the runtime did not answer" >&2; exit 1 ;; esac
  done < "$STUB/fails"
fi
# "then_fails" does the same from the first fix on.
case "$*" in "skills install "* | "agent hooks on" | "repo add "*) [ -f "$STUB/then_fails" ] && cat "$STUB/then_fails" >> "$STUB/fails" ;; esac
case "$1" in
  --version) echo "9.9.9"; exit 0 ;;
  status) if [ -f "$STUB/running" ]; then echo "runtimeReachable: true"; else echo "runtimeReachable: false"; fi; exit "$(cat "$STUB/status_rc" 2>/dev/null || echo 0)" ;;
esac
case "$1 ${2:-}" in
  "orchestration worker-start")
    if [ "$(cat "$STUB/old_orca" 2>/dev/null)" = model_only ]; then echo "Usage: orca orchestration worker-start --agent <id> [--model <id>] --spec <text>"
    elif [ -f "$STUB/old_orca" ]; then echo "Usage: orca orchestration worker-start --agent <id> --spec <text>"
    else echo "Usage: orca orchestration worker-start --agent <id> [--model <id>] [--effort <level>] --spec <text>"; fi ;;
  "skills get") exit 0 ;;
  "skills installed") if [ -s "$STUB/skills" ]; then cat "$STUB/skills"; else echo "No installed skills found."; fi ;;
  "skills install")
    if [ -f "$STUB/fix_fails" ]; then echo "Error: could not write the skills folder" >&2; exit 1; fi
    shift 2
    while [ $# -gt 0 ]; do [ "$1" = "--skill" ] && { printf '%s (0abc)\n  text\n  Agent skills home\n' "$2" >> "$STUB/skills"; shift; }; shift; done ;;
  "agent installed") cat "$STUB/agents" 2>/dev/null ;;
  "agent models") cat "$STUB/models_$4" 2>/dev/null ;;
  "agent hooks")
    if [ "${3:-}" = on ]; then
      if [ -f "$STUB/fix_fails" ]; then echo "Error: hooks are managed by your organisation" >&2; exit 1; fi
      rm -f "$STUB/hooks_off"; echo "enabled"
    elif [ -f "$STUB/hooks_answer" ]; then cat "$STUB/hooks_answer"
    elif [ -f "$STUB/hooks_off" ]; then echo "agentStatusHooksEnabled: false"; else echo "agentStatusHooksEnabled: true"; fi ;;
  "repo show")
    if [ -f "$STUB/repo_error" ]; then cat "$STUB/repo_error" >&2; exit "$(cat "$STUB/repo_rc")"; fi
    if [ -f "$STUB/repo_missing" ] || { [ -f "$STUB/project_path" ] && [ "$4" != "path:$(cat "$STUB/project_path")" ]; }; then
      printf 'No project matches --repo "%s".\nNext step: Run `orca repo list` to see each project id and name.\n' "$4" >&2; exit 1
    fi
    if [ -f "$STUB/repo_answer" ]; then cat "$STUB/repo_answer"; else printf 'id: 1\npath: %s\ndisplayName: x\n' "${4#path:}"; fi
    exit 0 ;;
  "repo add")
    if [ -f "$STUB/fix_fails" ]; then echo "Error: not a git repository" >&2; exit 1; fi
    rm -f "$STUB/repo_missing"; echo "$4" > "$STUB/project_path"; echo "added" ;;
  "account list")
    if [ -f "$STUB/account_$4" ]; then cat "$STUB/account_$4"
    else printf 'No managed accounts.\n  system  System default (active)\n'; fi ;;
  "mcp list") cat "$STUB/mcp_json" 2>/dev/null ;;
esac
exit 0
EOF
cat > "$W/claude_stub" <<'EOF'
#!/bin/bash
case "$(export -p)" in *selftest_0123456789*) echo "claude $*" >> "$STUB/leaks" ;; esac
if [ "$1 ${2:-}" = "auth status" ]; then
  case "$(cat "$STUB/claude_auth" 2>/dev/null)" in
    out) printf '{\n  "loggedIn": false\n}\n'; exit 1 ;;
    broken) echo "Error: could not read the settings" >&2; exit 1 ;;
    out_rc0) printf '{"loggedIn":false}\n'; exit 0 ;;
    *) printf '{\n  "loggedIn": true,\n  "email": "secret@example.invalid",\n  "orgName": "Secret Org"\n}\n'; exit 0 ;;
  esac
fi
exit 0
EOF
cat > "$W/codex_stub" <<'EOF'
#!/bin/bash
case "$(export -p)" in *selftest_0123456789*) echo "codex $*" >> "$STUB/leaks" ;; esac
if [ "$1 ${2:-}" = "login status" ]; then
  if [ "$(cat "$STUB/codex_auth" 2>/dev/null)" = broken ]; then echo "Error loading config.toml" >&2; exit 1; fi
  if [ "$(cat "$STUB/codex_auth" 2>/dev/null)" = out ]; then echo "Not logged in" >&2; exit 1; fi
  echo "Logged in using ChatGPT (secret@example.invalid)" >&2; exit 0
fi
exit 0
EOF
printf '#!/bin/bash\necho Linux\n' > "$W/linuxbin/uname"
printf '#!/bin/bash\nexit 0\n' > "$W/noop"
chmod +x "$W/orca" "$W/linuxbin/uname" "$W/claude_stub" "$W/codex_stub" "$W/noop"

# The key script runs for real, against a file store in the sandbox and a stand-in for OpenAI.
mkdir -p "$W/http"
cat > "$W/server.py" <<'EOF'
import http.server, os, sys
d = sys.argv[1]
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        with open(os.path.join(d, "requests"), "a") as f: f.write(self.path + "\n")
        code = int(open(os.path.join(d, "code")).read().strip())
        body = open(os.path.join(d, "body")).read().encode()
        self.send_response(code); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
    def log_message(self, *a): pass
s = http.server.HTTPServer(("127.0.0.1", 0), H)
open(os.path.join(d, "port"), "w").write(str(s.server_address[1]))
s.serve_forever()
EOF
openai_says() { echo "$1" > "$W/http/code"; echo "${2:-{\}}" > "$W/http/body"; }
openai_says 200
python3 "$W/server.py" "$W/http" & SERVER=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$W/http/port" ] && break; sleep 0.3; done
port="$(cat "$W/http/port" 2> /dev/null)"
case "$port" in
  "" | *[!0-9]*)
    echo "FAIL the stand-in for OpenAI did not start, so nothing was tested; check that python3 works here"
    kill "$SERVER" 2> /dev/null; rm -rf "$W"; exit 1 ;;
esac
# The stand-in curl sends what is meant for OpenAI to that server and leaves the rest to the real
# curl. It refuses any other address. With the
# file "unreachable" there it ends as curl does when nothing answers.
mkdir "$W/net"; BASE="$W/net:$BASE"
cat > "$W/net/curl" <<EOF
#!/bin/bash
[ "\$*" = "-q --version" ] && exec /usr/bin/curl -q --version
if [ -f "$W/http/unreachable" ]; then echo "curl: (7) Failed to connect to server" >&2; exit 7; fi
args=()
for a in "\$@"; do
  case "\$a" in
    https://api.openai.com/*) a="http://127.0.0.1:$port\${a#https://api.openai.com}" ;;
    =https) a="=http" ;;
    *://*) exit 99 ;;
  esac
  args[\${#args[@]}]="\$a"
done
exec /usr/bin/curl "\${args[@]}"
EOF
chmod +x "$W/net/curl"
DUMMYKEY="sk-proj-selftest_0123456789-ABCDEFGHIJ"
KEYFILE="$W/config/orca-delegation-guide/openai-api-key"
KENV=(XDG_CONFIG_HOME="$W/config" ORCA_GUIDE_KEY_STORE=file)
key_on() { mkdir -p "$(dirname "$KEYFILE")"; printf '%s\n' "$DUMMYKEY" > "$KEYFILE"; chmod 600 "$KEYFILE"; }
key_off() { rm -f "$KEYFILE"; }
key_on

all_claude="claude-mythos-5-2 claude-fable-5-2 claude-opus-5-6 claude-sonnet-5-6 claude-haiku-5-5 claude-opus-5-5"
all_codex="gpt-6.3-astra gpt-6.2-sol gpt-6.1-terra gpt-6-luna"

# servers "name"...: Orca holds these MCP servers, switched on everywhere
servers() {
  local name sep=""
  {
    printf '{"ok":true,"result":{"servers":['
    for name in "$@"; do
      printf '%s{"id":"1","name":"%s","agentsOff":[],"enabledForNewWorkspaces":true,"disabledWorkspaceCount":0}' "$sep" "$name"
      sep=,
    done
    printf ']}}\n'
  } > "$S/mcp_json"
}
# setstub running|stopped "agents" "claude models" "codex models" "pi models" "mcp server or empty"
# Everything else about Orca starts healthy: new build, both skills, hooks on, project added.
setstub() {
  find "$S" -type f -delete
  [ "$1" = running ] && touch "$S/running"
  : > "$S/agents"
  for a in $2; do printf '%-20s %s\n' "$a" "Name" >> "$S/agents"; done
  : > "$S/models_claude"; for m in $3; do printf '%s\tlabel\n' "$m" >> "$S/models_claude"; done
  : > "$S/models_codex"; for m in $4; do printf '%s\tlabel\n' "$m" >> "$S/models_codex"; done
  : > "$S/models_pi"; for m in $5; do printf '%s\tlabel\n' "$m" >> "$S/models_pi"; done
  if [ -n "$6" ]; then servers "$6"; else servers; fi
  printf 'orchestration (87b5680ebd2d0832)\n  Run work in separate Orca worker agents.\n  Agent skills home\norca-cli (f73f11f3101ccbb4)\n  Operate Orca through the orca-cli.\n  Agent skills home\nother-skill (0000)\n  Mentions orchestration and orca-cli in its text.\n' > "$S/skills"
  return 0
}
# run "PATH" "target" [orca-command]
run() {
  if [ -n "${3:-}" ]; then
    env -i HOME="$HOME" STUB="$S" "${KENV[@]}" ORCA_CLI_COMMAND="$3" PATH="$1" bash "$CHK" "$2" > "$W/out" 2>&1
  else
    env -i HOME="$HOME" STUB="$S" "${KENV[@]}" PATH="$1" bash "$CHK" "$2" > "$W/out" 2>&1
  fi
  echo $? > "$W/rc"
}
# runx "PATH" "orca-command" check-arguments...
runx() {
  local path="$1" orca="$2"
  shift 2
  env -i HOME="$HOME" STUB="$S" "${KENV[@]}" ORCA_CLI_COMMAND="$orca" PATH="$path" bash "$CHK" "$@" > "$W/out" 2>&1
  echo $? > "$W/rc"
}
# called "label" "text": the stand-in Orca was run with arguments containing the text
called() {
  if grep -qF -- "$2" "$S/calls" 2> /dev/null; then pass=$((pass + 1)); echo "PASS $1"
  else fail=$((fail + 1)); echo "FAIL $1  (Orca was never called with: $2)"; fi
}
notcalled() {
  if grep -qF -- "$2" "$S/calls" 2> /dev/null; then fail=$((fail + 1)); echo "FAIL $1  (Orca must not be called with: $2)"
  else pass=$((pass + 1)); echo "PASS $1"; fi
}
pass=0
fail=0
want() {
  if grep -qF -- "$2" "$W/out"; then pass=$((pass + 1)); echo "PASS $1"
  else fail=$((fail + 1)); echo "FAIL $1  (wanted: $2)"; fi
}
wantnot() {
  if grep -qF -- "$2" "$W/out"; then fail=$((fail + 1)); echo "FAIL $1  (must not appear: $2)"
  else pass=$((pass + 1)); echo "PASS $1"; fi
}
wantrc() {
  if [ "$(cat "$W/rc")" = "$2" ]; then pass=$((pass + 1)); echo "PASS $1"
  else fail=$((fail + 1)); echo "FAIL $1 (exit $(cat "$W/rc"), wanted $2)"; fi
}

# good "label" command...: the command succeeds
good() {
  local label="$1"
  shift
  if "$@"; then pass=$((pass + 1)); echo "PASS $label"; else fail=$((fail + 1)); echo "FAIL $label"; fi
}
REPO="$W/repo"
commit_repo() {
  git -C "$REPO" add -A
  git -C "$REPO" -c user.email=t@example.invalid -c user.name=t commit -qm guide > /dev/null
}
# A repository with the guide installed and committed, for the parts that need one.
make_repo() {
  git init -q "$REPO"
  git -C "$REPO" symbolic-ref HEAD refs/heads/main
  "$TPL/.orca/install.sh" "$REPO" > /dev/null
  commit_repo
}
mkdir "$W/empty" "$W/plain"

# The parts are not indented, because of the here-documents in them.
if part basics; then
# S2 nothing installed (pretend Linux so the app-bundle fallback is skipped)
run "$W/linuxbin:$BASE" "$TPL"
want "S2 Orca missing" "MISSING   Orca is not installed"
want "S2 Orca fix" "brew install --cask stablyai/orca/orca"
want "S2 Claude missing" "MISSING   Claude Code is not installed"
want "S2 Claude fix" "curl -fsSL https://claude.ai/install.sh | bash"
want "S2 Codex missing" "MISSING   Codex is not installed"
want "S2 Codex fix" "npm install -g @openai/codex"
wantnot "S2 no third agent" "Pi is"
want "S2 no brew wording" "install with your package manager"
want "S2 MCP skipped" "skipped: Orca is not running"
wantnot "S2 no sign-in lines without the agents" "is not signed in"
want "S2 summary" "3 to fix before the guide works"
wantrc "S2 exit 1" 1

# S3 partial: no mythos, no opus-5-5, no fal
setstub running "claude codex" "claude-fable-5-2 claude-opus-5-6 claude-sonnet-5-6 claude-haiku-5-5" "$all_codex" "" ""
run "$BASE" "$TPL" "$W/orca"
want "S3 version shown" "(version 9.9.9)"
want "S3 capability ok" "ok        this Orca can start workers on a chosen model and effort"
want "S3 skills ok" "ok        Orca's skills are installed for the agents"
want "S3 hooks ok" "ok        Orca's agent status hooks are on"
want "S3 project ok" "ok        this folder is added to Orca as a project"
want "S3 mythos" "not offered to this account: claude-mythos-5-2"
want "S3 mythos consequence" "use their fallback instead"
want "S3 other claude" "not offered by Claude Code here: claude-opus-5-5"
want "S3 fal" "LIMITED   listed in mcp-servers.json but not configured in Orca: fal"
want "S3 fal fix" "Settings → MCP servers → Add a server → Custom server, paste, and choose Add"
want "S3 fal fix names the file" "$TPL/.orca/mcp-servers.json"
wantnot "S3 no sign-in note when nothing is configured" "Sign-in is held by Orca"
wantnot "S3 nothing skipped" "models were not checked"
want "S3 found count" "8 models are offered"
want "S3 summary" "0 to fix before the guide works"
want "S3 no model is set in the guide's own folder" "LIMITED   no model is set for Claude sessions in this repository"
want "S3 limited count" "4 that limit it"
wantrc "S3 exit 0" 0

# S4 target without the guide
setstub running "claude codex" "$all_claude" "$all_codex" "" fal
run "$BASE" "$W/empty" "$W/orca"
want "S4 guide missing" "MISSING   the guide is not installed here"
want "S4 CLAUDE.md" "MISSING   CLAUDE.md does not hold the pointer block"
want "S4 AGENTS.md" "MISSING   AGENTS.md does not hold the pointer block"
want "S4 fix names installer and target" "install.sh $W/empty"
want "S4 all 10 models found" "10 models are offered"
want "S4 fal from the guide's list" "ok        fal is configured in Orca"
want "S4 sign-in pointer" "worker test in setup.md (step 7)"
wantrc "S4 exit 1" 1

# S5 stale copy in a git repo, not committed
mkdir "$W/repo"
git -C "$W/repo" init -q
"$TPL/.orca/install.sh" "$W/repo" > /dev/null
[ -f "$W/repo/.orca/mcp-servers.json" ] && { pass=$((pass + 1)); echo "PASS S5 installer copies mcp-servers.json"; } || { fail=$((fail + 1)); echo "FAIL S5 installer copies mcp-servers.json"; }
[ -x "$W/repo/.orca/openai-key.sh" ] && { pass=$((pass + 1)); echo "PASS S5 installer copies openai-key.sh, executable"; } || { fail=$((fail + 1)); echo "FAIL S5 installer copies openai-key.sh, executable"; }
echo "local edit" >> "$W/repo/.orca/routing.md"
run "$BASE" "$W/repo" "$W/orca"
want "S5 the CLAUDE.md the installer creates is fine" "ok        CLAUDE.md imports AGENTS.md, which holds the pointer block"
want "S5 stale" "this copy differs from the one the check was run from (differs: routing.md)"
want "S5 no commit yet" "UNKNOWN   could not find out whether the guide is committed"
want "S5 says what was looked at" "neither HEAD nor origin/HEAD can be read"
wantrc "S5 exit 0" 0
"$TPL/.orca/install.sh" "$W/repo" > /dev/null
run "$BASE" "$W/repo" "$W/orca"
want "S5b matches" "this copy matches the one the check was run from"
want "S5b no limits" "0 that limit it"
# a changed server list counts as a stale copy
printf '{"mcpServers":{"fal":{"type":"http","url":"https://mcp.fal.ai/mcp-relay"}}}' > "$W/repo/.orca/mcp-servers.json"
run "$BASE" "$W/repo" "$W/orca"
want "S5e stale server list" "this copy differs from the one the check was run from (differs: mcp-servers.json)"
want "S5e compact file still parsed" "ok        fal is configured in Orca"
"$TPL/.orca/install.sh" "$W/repo" > /dev/null
# run from the repository's own copy
env -i HOME="$HOME" STUB="$S" "${KENV[@]}" ORCA_CLI_COMMAND="$W/orca" PATH="$BASE" bash "$W/repo/.orca/check.sh" "$W/repo" > "$W/out" 2>&1
echo $? > "$W/rc"
want "S5c own copy ok" "ok        the guide files are in .orca/"
wantrc "S5c exit 0" 0
# committed copy
commit_repo
run "$BASE" "$W/repo" "$W/orca"
want "S5d committed" "ok        the guide is committed in HEAD, so a new git worktree that starts there gets it too"

# S6 Orca not running; claude on PATH, codex not
setstub stopped "" "" "" "" ""
cp "$W/noop" "$W/bin/claude"
run "$W/bin:$BASE" "$TPL" "$W/orca"
want "S6 not running" "MISSING   Orca is installed but not running"
want "S6 claude on PATH" "Claude Code is installed (Orca is not running"
want "S6 codex missing" "MISSING   Codex is not installed"
want "S6 models skipped" "skipped: Orca is not running"
wantnot "S6 no Orca detail checks while stopped" "agent status hooks"
wantrc "S6 exit 1" 1
rm "$W/bin/claude"
fi

if part key; then
make_repo
# S7 the OpenAI API key
setstub running "claude codex" "$all_claude" "$all_codex" "" fal
run "$BASE" "$W/repo" "$W/orca"
want "S7 key present" "ok        An OpenAI API key is available in $KEYFILE"
want "S7 key accepted" "ok        OpenAI accepts the key."
wantnot "S7 the key is never printed" "$DUMMYKEY"
want "S7 nothing limited" "0 that limit it"
wantnot "S7 no Pi section" "Providers connected"
# none stored
key_off
run "$BASE" "$W/repo" "$W/orca"
want "S7b no key" "LIMITED   no OpenAI API key is stored"
want "S7b why" "the same image models can be reached through fal"
want "S7b fix names the script" "openai-key.sh set"
want "S7b fix says where it would go" "it would be kept in $KEYFILE"
want "S7b count" "1 that limit it"
wantrc "S7b exit 0" 0
# --fix does not ask for or store a key
runx "$BASE" "$W/orca" --fix "$W/repo"
want "S7c --fix leaves the key alone" "LIMITED   no OpenAI API key is stored"
want "S7c count" "0 fixed by --fix"
[ ! -e "$KEYFILE" ] && { pass=$((pass + 1)); echo "PASS S7c no key file appeared"; } || { fail=$((fail + 1)); echo "FAIL S7c no key file appeared"; }
key_on
# OpenAI rejects it
openai_says 401 '{"error":{"message":"Incorrect API key provided: sk-proj-***HIJ.","code":"invalid_api_key"}}'
run "$BASE" "$W/repo" "$W/orca"
want "S7d rejected" "LIMITED   OpenAI rejected the key (HTTP 401)."
want "S7d fix" "openai-key.sh set"
want "S7d count" "1 that limit it"
wantnot "S7d the key is never printed" "$DUMMYKEY"
wantnot "S7d OpenAI's error text is not repeated" "Incorrect API key"
wantrc "S7d exit 0" 0
# a restricted key counts as accepted
openai_says 401 '{"error":{"message":"You have insufficient permissions for this operation. Missing scopes: api.model.read"}}'
run "$BASE" "$W/repo" "$W/orca"
want "S7e restricted key" "ok        OpenAI accepts the key. It is a restricted key"
want "S7e nothing limited" "0 that limit it"
# a rate limit proves nothing either way: said, not counted
openai_says 429 '{"error":{"code":"rate_limit_exceeded"}}'
run "$BASE" "$W/repo" "$W/orca"
want "S7i rate limit is a note" "rate limit, so the key was not tested"
want "S7i not counted" "0 that limit it"
# a rejected key that comes from the environment: the fix is to the variable, not to the store
openai_says 401 '{"error":{"code":"invalid_api_key"}}'
env -i HOME="$HOME" STUB="$S" "${KENV[@]}" OPENAI_API_KEY="$DUMMYKEY" ORCA_CLI_COMMAND="$W/orca" PATH="$BASE" bash "$CHK" "$W/repo" > "$W/out" 2>&1; echo $? > "$W/rc"
want "S7j rejected key from the environment" "LIMITED   OpenAI rejected the key (HTTP 401)."
want "S7j fix is to the variable" "correct OPENAI_API_KEY, or unset it to use the stored key"
wantnot "S7j does not suggest storing another" "openai-key.sh set"
# what is stored is not a key
openai_says 200
echo 'something else entirely !!' > "$KEYFILE"
run "$BASE" "$W/repo" "$W/orca"
want "S7k damaged value" "LIMITED   What is kept in $KEYFILE"
want "S7k says it is not used" "is not an API key, so it is not used."
want "S7k fix" "openai-key.sh set"
wantnot "S7k not called missing" "no OpenAI API key is stored"
key_on
# OpenAI cannot be reached: said, not counted
openai_says 200
touch "$W/http/unreachable"; run "$BASE" "$W/repo" "$W/orca"; rm "$W/http/unreachable"
want "S7f unreachable is a note" "OpenAI could not be reached, so the key was not tested."
want "S7f not counted" "0 that limit it"
# readable by other accounts
chmod 644 "$KEYFILE"
run "$BASE" "$W/repo" "$W/orca"
want "S7g loose permissions are passed on" "other accounts on this machine can read that file"
chmod 600 "$KEYFILE"
# from the environment instead
key_off
env -i HOME="$HOME" STUB="$S" "${KENV[@]}" OPENAI_API_KEY="$DUMMYKEY" ORCA_CLI_COMMAND="$W/orca" PATH="$BASE" bash "$CHK" "$W/repo" > "$W/out" 2>&1; echo $? > "$W/rc"
want "S7h key from the environment" "ok        An OpenAI API key is available in the OPENAI_API_KEY environment variable."
wantnot "S7h the key is never printed" "$DUMMYKEY"
key_on
fi

if part basics; then
# S8 installed but not listed by Orca
setstub running "claude" "$all_claude" "" "" fal
cp "$W/noop" "$W/bin/codex"
run "$W/bin:$BASE" "$TPL" "$W/orca"
want "S8 not listed" "MISSING   Codex is installed, but Orca does not list it"
want "S8 fix" "Settings → Agents and switch Codex on"
rm "$W/bin/codex"

# S9 usage
bash "$CHK" --help > "$W/out" 2>&1
echo $? > "$W/rc"
want "S9 help text" "Checks this machine and a repository"
want "S9 help describes --fix" "--fix applies the three fixes that are plain Orca commands"
want "S9 help warns about the machine-wide ones" "(changes the whole machine)"
want "S9 help shows the whole LIMITED line" "or less help from Orca"
want "S9 help ends with exit status" "Exit status: 0 when nothing is MISSING"
wantnot "S9 help stops before the code" "set -u"
wantrc "S9 help exit 0" 0
bash "$CHK" "$W/nope" > "$W/out" 2>&1
echo $? > "$W/rc"
wantrc "S9 bad dir exit 2" 2
bash "$CHK" --nope > "$W/out" 2>&1; echo $? > "$W/rc"
want "S9 unknown option" "unknown option: --nope"
wantrc "S9 unknown option exit 2" 2
bash "$CHK" "$W" "$W" > "$W/out" 2>&1; echo $? > "$W/rc"
want "S9 two directories" "give one repository directory"
wantrc "S9 two directories exit 2" 2
fi

if part orca; then
make_repo
# S10 an Orca build that cannot take a model and effort
setstub running "claude codex" "$all_claude" "$all_codex" "" fal
touch "$S/old_orca"
run "$BASE" "$W/repo" "$W/orca"
want "S10 old build" "MISSING   this Orca cannot start a worker on a chosen model and effort"
want "S10 fix" "brew upgrade --cask stablyai/orca/orca"
wantrc "S10 exit 1" 1
echo model_only > "$S/old_orca"
run "$BASE" "$W/repo" "$W/orca"
want "S10b model but no effort" "MISSING   this Orca cannot start a worker on a chosen model and effort"

# S11 skills
setstub running "claude codex" "$all_claude" "$all_codex" "" fal
printf 'orchestration (87b5)\n  text\n  Agent skills home\nsome-skill (1)\n  about orca-cli\n  Agent skills home\n' > "$S/skills"
run "$BASE" "$W/repo" "$W/orca"
want "S11 one skill missing" "LIMITED   Orca's skills are not installed for the agents (missing: orca-cli)"
want "S11 fix names only that skill" "skills install --skill orca-cli"
wantnot "S11 fix leaves out the present skill" "--skill orchestration"
want "S11 machine-wide warning" "for every project on this machine"
wantrc "S11 exit 0" 0
: > "$S/skills"
run "$BASE" "$W/repo" "$W/orca"
want "S11b both missing" "(missing: orchestration orca-cli)"
want "S11b fix" "skills install --skill orchestration --skill orca-cli"

# S12 hooks off
setstub running "claude codex" "$all_claude" "$all_codex" "" fal
touch "$S/hooks_off"
run "$BASE" "$W/repo" "$W/orca"
want "S12 hooks off" "LIMITED   Orca's agent status hooks are off"
want "S12 fix" "agent hooks on"
wantrc "S12 exit 0" 0

# S13 folder not added to Orca: git repository, then plain folder
setstub running "claude codex" "$all_claude" "$all_codex" "" fal
touch "$S/repo_missing"
run "$BASE" "$W/repo" "$W/orca"
want "S13 not a project" "LIMITED   this folder is not added to Orca as a project"
want "S13 fix" "repo add --path $REPO"
wantnot "S13 git repo gets no --kind" "--kind folder"
"$TPL/.orca/install.sh" "$W/plain" > /dev/null 2>&1
run "$BASE" "$W/plain" "$W/orca"
want "S13b plain folder" "repo add --path $W/plain --kind folder"

# S14 agent sign-in
setstub running "claude codex" "$all_claude" "$all_codex" "" fal
cp "$W/claude_stub" "$W/bin/claude"
cp "$W/codex_stub" "$W/bin/codex"
run "$W/bin:$BASE" "$W/repo" "$W/orca"
want "S14 claude signed in" "ok        Claude Code is signed in"
want "S14 codex signed in" "ok        Codex is signed in"
wantnot "S14 no email printed" "secret@example.invalid"
wantnot "S14 no organisation printed" "Secret Org"
want "S14 nothing missing" "0 to fix before the guide works"
echo out > "$S/claude_auth"
echo out > "$S/codex_auth"
run "$W/bin:$BASE" "$W/repo" "$W/orca"
want "S14b claude signed out" "MISSING   Claude Code is not signed in"
want "S14b claude fix" "claude auth login"
want "S14b codex signed out" "MISSING   Codex is not signed in"
want "S14b codex fix" "codex login     (choose"
want "S14b Orca account alternative" "account add --agent codex"
want "S14b count" "2 to fix before the guide works"
wantrc "S14b exit 1" 1
echo out_rc0 > "$S/claude_auth"
rm "$S/codex_auth"
run "$W/bin:$BASE" "$W/repo" "$W/orca"
want "S14c loggedIn false with exit 0" "MISSING   Claude Code is not signed in"
want "S14c codex fine" "ok        Codex is signed in"

# S15 an account managed by Orca stands in for the agent's own sign-in
echo out > "$S/claude_auth"
printf 'Managed Claude accounts:\n  system  System default\n  a1b2c3  Work account (active)\n' > "$S/account_claude"
run "$W/bin:$BASE" "$W/repo" "$W/orca"
want "S15 managed account" "ok        Claude Code uses an account managed by Orca"
wantnot "S15 no false alarm" "Claude Code is not signed in"
rm "$W/bin/claude" "$W/bin/codex"

# S16 a repository's own server list with two servers, one with a space in its name
setstub running "claude codex" "$all_claude" "$all_codex" "" fal
mkdir "$W/two"
"$TPL/.orca/install.sh" "$W/two" > /dev/null 2>&1
cat > "$W/two/.orca/mcp-servers.json" <<'EOF'
{
  "mcpServers": {
    "fal": { "type": "http", "url": "https://mcp.fal.ai/mcp-relay" },
    "beta server": { "command": "npx", "args": ["-y", "pkg:x", "{b}"], "env": { "K": "v}a{l", "mcpServers": "x" } },
    "gamma": {"type":"http","url":"https://example.invalid/mcp","headers":{"X":"a \"q\" : b"}}
  },
  "other": { "notAServer": { "x": 1 } }
}
EOF
run "$BASE" "$W/two" "$W/orca"
want "S16 fal present" "ok        fal is configured in Orca"
want "S16 two absent" "not configured in Orca: beta server, gamma"
wantnot "S16 nested keys are not servers" "notAServer"
wantnot "S16 env keys are not servers" "configured in Orca: K"
want "S16 uses the repository's file" "$(cd "$W/two" && pwd -P)/.orca/mcp-servers.json"
want "S16 sign-in note for the present one" "Sign-in is held by Orca"
servers Fal "Beta Server" gamma
run "$BASE" "$W/two" "$W/orca"
want "S16b names match whatever the case" "ok        beta server is configured in Orca"
wantnot "S16b nothing absent" "not configured in Orca"

# S17 switches: off for some agents, off for new workspaces, off in some workspaces
setstub running "claude codex" "$all_claude" "$all_codex" "" fal
cat > "$S/mcp_json" <<'EOF'
{
  "id": "x",
  "ok": true,
  "result": {
    "servers": [
      {
        "id": "0f1deb12",
        "name": "fal",
        "transport": "http",
        "agentsOff": [
          "pi",
          "codex"
        ],
        "enabledForNewWorkspaces": false,
        "enabledWorkspaceCount": 1,
        "disabledWorkspaceCount": 2,
        "pluginKey": null
      },
      {
        "id": "1",
        "name": "other",
        "transport": "http",
        "agentsOff": [],
        "enabledForNewWorkspaces": true,
        "enabledWorkspaceCount": 0,
        "disabledWorkspaceCount": 0,
        "pluginKey": null
      }
    ]
  }
}
EOF
run "$BASE" "$W/repo" "$W/orca"
want "S17 off for agents" "LIMITED   fal is switched off for: pi, codex"
want "S17 off for new workspaces" "LIMITED   fal is switched off for new workspaces"
want "S17 workspace count" "fal is switched off in 2 existing workspace(s)"
want "S17 count" "2 that limit it"
# the same facts on one line, and the other server's switches must not leak across
printf '%s' '{"ok":true,"result":{"servers":[{"id":"1","name":"other","transport":"http","agentsOff":["claude"],"enabledForNewWorkspaces":false,"disabledWorkspaceCount":5},{"id":"2","name":"fal","transport":"http","agentsOff":[],"enabledForNewWorkspaces":true,"enabledWorkspaceCount":0,"disabledWorkspaceCount":0,"pluginKey":null}]}}' > "$S/mcp_json"
run "$BASE" "$W/repo" "$W/orca"
wantnot "S17b no leak from the other server (agents)" "switched off for"
wantnot "S17b no leak from the other server (workspaces)" "existing workspace"
want "S17b clean" "0 that limit it"
printf '%s' '{"ok":true,"result":{"servers":[{"id":"2","name":"fal","agentsOff":["pi"],"enabledForNewWorkspaces":true,"disabledWorkspaceCount":0}]}}' > "$S/mcp_json"
run "$BASE" "$W/repo" "$W/orca"
want "S17c one agent, one line" "LIMITED   fal is switched off for: pi"
# the order of the keys does not matter, nor does a "name" inside something else
printf '%s' '{"result":{"servers":[{"agentsOff":["codex"],"enabledForNewWorkspaces":false,"disabledWorkspaceCount":3,"owner":{"name":"gamma","agentsOff":[]},"name":"fal"},{"disabledWorkspaceCount":0,"enabledForNewWorkspaces":true,"agentsOff":["claude"],"name":"other"}]},"ok":true}' > "$S/mcp_json"
run "$BASE" "$W/repo" "$W/orca"
want "S17e off for agents, name last" "LIMITED   fal is switched off for: codex"
want "S17e off for new workspaces, name last" "LIMITED   fal is switched off for new workspaces"
want "S17e workspace count, name last" "fal is switched off in 3 existing workspace(s)"
wantnot "S17e the next server's switches are its own" "switched off for: claude"
# a switch that is not there, or has another type, is not taken as "on"
printf '%s' '{"ok":true,"result":{"servers":[{"name":"fal","agentsOff":[],"disabledWorkspaceCount":0}]}}' > "$S/mcp_json"
run "$BASE" "$W/repo" "$W/orca"
want "S17f a missing switch is unknown" "UNKNOWN   could not find out which MCP servers Orca has"
# two servers of the same name: which one counts is not known
servers fal Fal
run "$BASE" "$W/repo" "$W/orca"
want "S17g a name that appears twice is unknown" "UNKNOWN   could not find out which MCP servers Orca has"
wantnot "S17g and not called present" "fal is configured in Orca"
printf '%s' '{"ok":true,"result":{"servers":[{"name":"fal","agentsOff":[7],"enabledForNewWorkspaces":true,"disabledWorkspaceCount":0}]}}' > "$S/mcp_json"
run "$BASE" "$W/repo" "$W/orca"
want "S17h an agent that is not a name is unknown" "UNKNOWN   could not find out which MCP servers Orca has"
# no JSON at all (an older Orca): nothing is invented
rm "$S/mcp_json"
run "$BASE" "$W/repo" "$W/orca"
want "S17d no JSON is unknown" "UNKNOWN   could not find out which MCP servers Orca has"
wantnot "S17d nor called missing" "not configured in Orca"
wantnot "S17d nothing invented" "switched off"

# S18 server list problems
setstub running "claude codex" "$all_claude" "$all_codex" "" fal
printf '{"mcpServers":{}}' > "$W/two/.orca/mcp-servers.json"
run "$BASE" "$W/two" "$W/orca"
want "S18 empty list" "mcp-servers.json declares no servers"
wantrc "S18 exit 0" 0
printf '{"mcpServers":{"fal":' > "$W/two/.orca/mcp-servers.json"
run "$BASE" "$W/two" "$W/orca"
want "S18b a damaged list" "UNKNOWN   could not find out which servers mcp-servers.json lists"
printf '{"other":{"mcpServers":{"wrong":{}}},"mcpServers":{"fal":{}}}' > "$W/two/.orca/mcp-servers.json"
run "$BASE" "$W/two" "$W/orca"
want "S18c the list at the top level is the one that counts" "ok        fal is configured in Orca"
wantnot "S18c not one inside something else" "wrong"
for list in '[]' '["fal"]' '"fal"' '{"fal":"https://mcp.fal.ai"}' '{"fal":{},"other":null}'; do
  printf '{"mcpServers":%s}' "$list" > "$W/two/.orca/mcp-servers.json"
  run "$BASE" "$W/two" "$W/orca"
  want "S18e a list of the wrong form: $list" "UNKNOWN   could not find out which servers mcp-servers.json lists"
done
# without jq
mkdir "$W/nojq"
for t in awk bash cat chmod cmp curl cut dirname env git grep head id ls mkdir mktemp rm sed sort tail tr uname; do
  printf '#!/bin/bash\nexec "%s" "$@"\n' "$(PATH="$BASE"; type -P "$t")" > "$W/nojq/$t"
done
chmod +x "$W/nojq/"*
setstub running "claude codex" "$all_claude" "$all_codex" "" fal
touch "$S/hooks_off" "$S/repo_missing"; : > "$S/skills"
env -i HOME="$HOME" STUB="$S" "${KENV[@]}" ORCA_CLI_COMMAND="$W/orca" PATH="$W/nojq" /bin/bash "$CHK" --fix "$W/repo" > "$W/out" 2>&1; echo $? > "$W/rc"
want "S18d without jq the servers are unknown" "UNKNOWN   could not find out which servers mcp-servers.json lists"
want "S18d says what to install" "install jq"
wantnot "S18d and not called missing" "not configured in Orca"
want "S18d the rest does not need jq" "3 fixed by --fix"
fi

if part fix; then
make_repo
"$TPL/.orca/install.sh" "$W/plain" > /dev/null 2>&1
# S19 --fix
breakall() {
  setstub running "claude codex" "$all_claude" "$all_codex" "" fal
  : > "$S/skills"; touch "$S/hooks_off" "$S/repo_missing"
}
# without --fix: nothing is run, and the summary offers it
breakall
run "$BASE" "$W/repo" "$W/orca"
want "S19 three limits without --fix" "3 that limit it"
want "S19 offers --fix" "3 of these can be applied for you: run this check again with --fix"
wantnot "S19 no fixing lines without --fix" "  fixing  "
notcalled "S19 no skills install without --fix" "skills install --skill"
notcalled "S19 no hooks on without --fix" "agent hooks on"
notcalled "S19 no repo add without --fix" "repo add"
# with --fix: all three are applied, re-checked and counted
breakall
runx "$BASE" "$W/orca" --fix "$W/repo"
called "S19b skills installed, both" "skills install --skill orchestration --skill orca-cli"
called "S19b hooks switched on" "agent hooks on"
called "S19b project added" "repo add --path $REPO"
notcalled "S19b git repository gets no --kind" "--kind folder"
want "S19b says what it is doing (skills)" "fixing    installing Orca's skills for the agents, for every project on this machine"
want "S19b says what it is doing (hooks)" "fixing    switching on Orca's agent status hooks, for the whole machine"
want "S19b says what it is doing (project)" "fixing    adding $REPO to Orca as a project"
want "S19b skills fixed" "fixed     Orca's skills are installed for the agents"
want "S19b hooks fixed" "fixed     Orca's agent status hooks are on"
want "S19b project fixed" "fixed     this folder is added to Orca as a project"
want "S19b nothing left" "0 that limit it"
want "S19b count" "3 fixed by --fix"
wantnot "S19b no offer once used" "run this check again with --fix"
wantrc "S19b exit 0" 0
# the flag may follow the directory
breakall
runx "$BASE" "$W/orca" "$W/repo" --fix
want "S19c flag after the directory" "3 fixed by --fix"
# the commands fail: still reported, with the command's output, and not counted
breakall
touch "$S/fix_fails"
runx "$BASE" "$W/orca" --fix "$W/repo"
want "S19d skills still limited" "LIMITED   Orca's skills are not installed for the agents (missing: orchestration orca-cli)"
want "S19d hooks still limited" "LIMITED   Orca's agent status hooks are off"
want "S19d project still limited" "LIMITED   this folder is not added to Orca as a project"
want "S19d says the fix did not take" "--fix ran that command and the check still fails"
want "S19d shows the command's output (skills)" "Error: could not write the skills folder"
want "S19d shows the command's output (hooks)" "Error: hooks are managed by your organisation"
want "S19d count" "0 fixed by --fix"
want "S19d limits remain" "3 that limit it"
want "S19d says how many are not confirmed" "3 tried by --fix and not confirmed"
wantrc "S19d a fix that did not take is a failure" 1
# a healthy machine: --fix runs nothing
setstub running "claude codex" "$all_claude" "$all_codex" "" fal
runx "$BASE" "$W/orca" --fix "$W/repo"
wantnot "S19e nothing to fix" "  fixing  "
want "S19e count" "0 fixed by --fix"
notcalled "S19e no skills install" "skills install --skill"
notcalled "S19e no hooks on" "agent hooks on"
notcalled "S19e no repo add" "repo add"
# only the missing skill is installed
setstub running "claude codex" "$all_claude" "$all_codex" "" fal
printf 'orchestration (87b5)\n  text\n  Agent skills home\n' > "$S/skills"
runx "$BASE" "$W/orca" --fix "$W/repo"
called "S19f installs the missing skill" "skills install --skill orca-cli"
notcalled "S19f leaves the present skill" "skills install --skill orchestration"
want "S19f count" "1 fixed by --fix"
# a plain folder is added as a folder
setstub running "claude codex" "$all_claude" "$all_codex" "" fal
touch "$S/repo_missing"
runx "$BASE" "$W/orca" --fix "$W/plain"
called "S19g plain folder" "repo add --path $(cd "$W/plain" && pwd -P) --kind folder"
want "S19g fixed" "fixed     this folder is added to Orca as a project"
# --fix never touches anything else: agents, sign-in, servers and the guide are only printed
setstub running "claude" "$all_claude" "" "" ""
runx "$BASE" "$W/orca" --fix "$W/empty"
want "S19h Codex still reported" "MISSING   Codex is not installed"
want "S19h server still reported" "not configured in Orca: fal"
want "S19h guide still reported" "MISSING   the guide is not installed here"
want "S19h count" "0 fixed by --fix"
[ ! -e "$W/empty/.orca" ] && { pass=$((pass + 1)); echo "PASS S19h --fix did not install the guide"; } || { fail=$((fail + 1)); echo "FAIL S19h --fix did not install the guide"; }
wantrc "S19h exit 1" 1
# Orca not running: --fix has nothing it can do
setstub stopped "" "" "" "" ""
runx "$BASE" "$W/orca" --fix "$W/repo"
wantnot "S19i nothing fixed while Orca is stopped" "  fixing  "
notcalled "S19i no repo add while stopped" "repo add"

# S20 a linked git worktree belongs to the project of its main checkout
git -C "$W/repo" worktree add -q "$W/wt" -b side 2> /dev/null
WT="$(cd "$W/wt" && pwd -P)"
setstub running "claude codex" "$all_claude" "$all_codex" "" fal
echo "$REPO" > "$S/project_path"
run "$BASE" "$W/wt" "$W/orca"
want "S20 worktree of an added project" "ok        this folder is a git worktree of a project added to Orca ($REPO)"
want "S20 a linked worktree has the committed model with the rest of the guide" "ok        the model set for Claude sessions in this repository is claude-opus-5-6 (.claude/settings.json)"
want "S20 no limits" "0 that limit it"
run "$BASE" "$W/repo" "$W/orca"
want "S20 main checkout unaffected" "ok        this folder is added to Orca as a project"
touch "$S/repo_missing"
run "$BASE" "$W/wt" "$W/orca"
want "S20b worktree of a project that is not added" "LIMITED   this folder is a git worktree of $REPO, which is not added to Orca as a project"
want "S20b fix names the main checkout" "repo add --path $REPO"
runx "$BASE" "$W/orca" --fix "$W/wt"
called "S20c --fix adds the main checkout" "repo add --path $REPO"
notcalled "S20c --fix does not add the worktree" "repo add --path $WT"
want "S20c fixed" "fixed     this folder is a git worktree of a project added to Orca"
# one full failing-machine report, kept as a sample
setstub running "claude codex" "claude-fable-5-2 claude-opus-5-6 claude-sonnet-5-6 claude-haiku-5-5" "$all_codex" "" ""
touch "$S/hooks_off" "$S/repo_missing"
: > "$S/skills"
run "$BASE" "$W/empty" "$W/orca"
cp "$W/out" "${TMPDIR:-/tmp}/orca-check-sample.txt"
fi

if part unknown; then
make_repo
healthy() {
  setstub running "claude codex" "$all_claude" "$all_codex" "" fal
}
cp "$W/claude_stub" "$W/bin/claude"
cp "$W/codex_stub" "$W/bin/codex"

# S21 a query that fails is not a gap: it is said, with the command, and no fix is made on it
healthy
run "$W/bin:$BASE" "$W/repo" "$W/orca"
want "S21 a healthy machine has no unknowns" "0 that could not be found out"
wantrc "S21 healthy exit 0" 0
printf '%s\n' "skills installed" "agent hooks status" "repo show*" > "$S/fails"
run "$W/bin:$BASE" "$W/repo" "$W/orca"
want "S21b skills unknown" "UNKNOWN   could not find out whether Orca's skills are installed for the agents"
want "S21b names the command (skills)" "this command failed, or its answer could not be read: $W/orca skills installed"
want "S21b hooks unknown" "UNKNOWN   could not find out whether Orca's agent status hooks are on"
want "S21b names the command (hooks)" "$W/orca agent hooks status"
want "S21b project unknown" "UNKNOWN   could not find out whether this folder is added to Orca as a project"
want "S21b names the command (project)" "$W/orca repo show --repo path:$REPO"
wantnot "S21b not called gaps" "LIMITED   "
want "S21b count" "3 that could not be found out"
wantnot "S21b no offer to fix what is not known" "run this check again with --fix"
wantrc "S21b the guide still works, so exit 0" 0
runx "$W/bin:$BASE" "$W/orca" --fix "$W/repo"
notcalled "S21c --fix installs no skills on a failed query" "skills install --skill"
notcalled "S21c --fix leaves the hooks alone on a failed query" "agent hooks on"
notcalled "S21c --fix adds no project on a failed query" "repo add"
wantrc "S21c nothing was tried, so exit 0" 0
# an answer that says neither on nor off is not "off"
healthy
printf '#!/bin/bash\nif [ "$1 $2 $3" = "agent hooks status" ]; then echo "starting up"; exit 0; fi\nexec "%s" "$@"\n' "$W/orca" > "$W/orca_vague"
chmod +x "$W/orca_vague"
runx "$W/bin:$BASE" "$W/orca_vague" --fix "$W/repo"
want "S21d an unreadable answer is unknown" "UNKNOWN   could not find out whether Orca's agent status hooks are on"
notcalled "S21d and is not acted on" "agent hooks on"
# the fix ran, and then the question went unanswered
healthy
touch "$S/hooks_off"; echo "agent hooks status" > "$S/then_fails"
runx "$W/bin:$BASE" "$W/orca" --fix "$W/repo"
called "S21e the fix was tried" "agent hooks on"
want "S21e the result is unknown" "UNKNOWN   could not find out whether Orca's agent status hooks are on"
want "S21e says so" "--fix ran that command, and whether it worked could not be confirmed"
want "S21e counted" "1 tried by --fix and not confirmed"
wantrc "S21e exit 1" 1

# S21f to S21m: only an answer in exactly the expected form allows a fix
# noact "label" "text that must be called unknown" "command that must not run"
noact() {
  rm -f "$S/calls"
  runx "$W/bin:$BASE" "$W/orca" --fix "$W/repo"
  want "$1: unknown" "UNKNOWN   could not find out whether $2"
  notcalled "$1: nothing is changed" "$3"
}
healthy
echo "A new version of Orca is available." > "$S/skills"
noact "S21f skills, a message only" "Orca's skills are installed" "skills install --skill"
printf 'some-skill (1)\n  text\n  Agent skills home\nWarning: 3 skills could not be read\n' > "$S/skills"
noact "S21g skills, a list and a warning" "Orca's skills are installed" "skills install --skill"
printf 'some-skill (1)\n  text\n  Agent skills home\norchestration\n' > "$S/skills"
noact "S21h skills, a list cut short" "Orca's skills are installed" "skills install --skill"
: > "$S/skills"
rm -f "$S/calls"
runx "$W/bin:$BASE" "$W/orca" --fix "$W/repo"
called "S21i Orca's own words for no skills at all are an answer" "skills install --skill orchestration --skill orca-cli"
healthy
echo "agentStatusHooksEnabled: false (could not read the settings)" > "$S/hooks_answer"
noact "S21j hooks, off with something added" "Orca's agent status hooks are on" "agent hooks on"
printf 'agentStatusHooksEnabled: false\nagentStatusHooksEnabled: true\n' > "$S/hooks_answer"
noact "S21k hooks, both off and on" "Orca's agent status hooks are on" "agent hooks on"
printf 'agentStatusHooksEnabled: true\nssh box:\n  agentStatusHooksEnabled: false\n' > "$S/hooks_answer"
run "$W/bin:$BASE" "$W/repo" "$W/orca"
want "S21k another machine's hooks do not count" "ok        Orca's agent status hooks are on"
healthy
echo "starting up" > "$S/repo_answer"
noact "S21l project, a message only" "this folder is added to Orca as a project" "repo add"
printf 'id: 1\npath: %s\n' "$W/empty" > "$S/repo_answer"
noact "S21m project, another folder" "this folder is added to Orca as a project" "repo add"

# S21p Orca's status has to succeed as well as say that Orca is running
healthy
touch "$S/hooks_off" "$S/repo_missing"; : > "$S/skills"; echo 1 > "$S/status_rc"
rm -f "$S/calls"
runx "$W/bin:$BASE" "$W/orca" --fix "$W/repo"
want "S21p a failed status is unknown" "UNKNOWN   could not find out whether Orca is running"
wantnot "S21p nothing is fixed" "  fixing  "
notcalled "S21p no skills install" "skills install --skill"
notcalled "S21p no hooks on" "agent hooks on"
notcalled "S21p no repo add" "repo add"
wantrc "S21p exit 1" 1

# S21q a project is only missing when Orca gives that one answer and nothing else
absent_answer="No project matches --repo \"path:$REPO\".
Next step: Run \`orca repo list\` to see each project id and name."
# repo_says EXIT-STATUS "error output"
repo_says() { healthy; echo "$1" > "$S/repo_rc"; printf '%s\n' "$2" > "$S/repo_error"; }
repo_says 7 "$absent_answer"
noact "S21q another exit status" "this folder is added to Orca as a project" "repo add"
repo_says 1 "$absent_answer
Error: the project list could not be read in full"
noact "S21q a second error" "this folder is added to Orca as a project" "repo add"
repo_says 1 "Warning: the runtime is restarting
$absent_answer"
noact "S21q a warning before it" "this folder is added to Orca as a project" "repo add"
repo_says 1 "$absent_answer"
rm -f "$S/calls"
runx "$W/bin:$BASE" "$W/orca" --fix "$W/repo"
called "S21q the answer alone is enough" "repo add --path $REPO"

# S21n a warning on standard error does not change an answer
healthy
mkdir "$W/noisy"
printf '#!/bin/bash\necho "git: warning: confstr() failed with code 5: couldn'"'"'t get path of DARWIN_USER_TEMP_DIR; using /tmp instead" >&2\nexec "%s" "$@"\n' "$(PATH="$BASE"; type -P git)" > "$W/noisy/git"
printf '#!/bin/bash\n"%s" "$@" || exit\necho "Warning: not a git repository (or any other thing)" >&2\n' "$W/orca" > "$W/noisy/orca"
chmod +x "$W/noisy/"*
touch "$S/repo_missing"
runx "$W/noisy:$W/bin:$BASE" "$W/noisy/orca" --fix "$W/repo"
want "S21n the project is fixed" "fixed     this folder is added to Orca as a project"
want "S21n nothing is unknown" "0 that could not be found out"
git -C "$W/repo" worktree add -q "$W/noisywt" -b noisy 2> /dev/null
runx "$W/noisy:$W/bin:$BASE" "$W/noisy/orca" "$W/noisywt"
want "S21n a worktree is still recognised" "ok        this folder is a git worktree of a project added to Orca ($REPO)"
runx "$W/noisy:$W/bin:$BASE" "$W/noisy/orca" "$W/plain"
wantnot "S21n a plain folder is still one" "could not find out which project"
# git answers "worktree list" with an error: its output is not used
healthy
touch "$S/repo_missing"
printf '#!/bin/bash\ncase "$*" in *"worktree list"*) "%s" "$@"; exit 1 ;; esac\nexec "%s" "$@"\n' "$(PATH="$BASE"; type -P git)" "$(PATH="$BASE"; type -P git)" > "$W/noisy/git"
runx "$W/noisy:$W/bin:$BASE" "$W/orca" "$W/noisywt"
want "S21o a failed worktree list is not used" "UNKNOWN   could not find out which project this folder belongs to"

# S22 the other questions
healthy
echo "agent installed" > "$S/fails"
run "$W/bin:$BASE" "$W/repo" "$W/orca"
want "S22 agent list unknown" "UNKNOWN   could not find out which agents Orca lists"
want "S22 an agent on PATH is still seen" "ok        Codex is installed (Orca's list of agents could not be read, so its listing was not checked)"
want "S22 the models are skipped" "skipped: Orca's list of agents could not be read"
wantnot "S22 agents are not called unlisted" "but Orca does not list it"
wantrc "S22 the guide needs the agents, so exit 1" 1
healthy
echo "agent models --agent codex" > "$S/fails"
run "$W/bin:$BASE" "$W/repo" "$W/orca"
want "S22b model list unknown" "UNKNOWN   could not find out which models Codex offers"
want "S22b names the command" "$W/orca agent models --agent codex"
wantnot "S22b models are not called missing" "not offered"
want "S22b the other agent is still checked" "6 models are offered"
healthy
echo "mcp list*" > "$S/fails"
run "$W/bin:$BASE" "$W/repo" "$W/orca"
want "S22c servers unknown" "UNKNOWN   could not find out which MCP servers Orca has"
want "S22c names the command" "$W/orca mcp list --json"
wantnot "S22c servers are not called missing" "not configured in Orca"
healthy
echo broken > "$S/claude_auth"; echo broken > "$S/codex_auth"
run "$W/bin:$BASE" "$W/repo" "$W/orca"
want "S22e Claude sign-in unknown" "UNKNOWN   could not find out whether Claude Code is signed in"
want "S22e Codex sign-in unknown" "UNKNOWN   could not find out whether Codex is signed in"
wantnot "S22e not called signed out" "is not signed in"
wantrc "S22e exit 1" 1
healthy
echo out > "$S/claude_auth"; echo "account list*" > "$S/fails"
run "$W/bin:$BASE" "$W/repo" "$W/orca"
want "S22f signed out, but Orca may hold an account" "UNKNOWN   could not find out whether Orca holds an account for Claude Code"
wantnot "S22f not called signed out" "Claude Code is not signed in"
want "S22f the other agent's own sign-in is enough" "ok        Codex is signed in"
healthy
printf '%s\n' "orchestration worker-start --help" "skills get orchestration" > "$S/fails"
run "$W/bin:$BASE" "$W/repo" "$W/orca"
want "S22g worker options unknown" "UNKNOWN   could not find out whether this Orca can start workers on a chosen model and effort"
want "S22g worker guide unknown" "UNKNOWN   could not find out whether this Orca has its worker guide"
wantnot "S22g not called gaps" "MISSING   "
wantrc "S22g exit 1" 1
healthy
echo "status" > "$S/fails"
run "$W/bin:$BASE" "$W/repo" "$W/orca"
want "S22h Orca's state unknown" "UNKNOWN   could not find out whether Orca is running"
wantnot "S22h not called stopped" "Orca is not running"
wantrc "S22h exit 1" 1
healthy
echo 'exit 7' > "$TPL/.orca/openai-key.sh"
run "$W/bin:$BASE" "$W/repo" "$W/orca"
want "S22i key unknown" "UNKNOWN   could not find out whether an OpenAI API key is stored"
wantnot "S22i not called missing" "no OpenAI API key is stored"
cp "$REPO/.orca/openai-key.sh" "$TPL/.orca/openai-key.sh"
# git cannot read the repository: it is not a plain folder, and nothing is added
healthy
touch "$S/repo_missing"
mkdir "$W/broken"; echo "gitdir: $W/nowhere" > "$W/broken/.git"
runx "$W/bin:$BASE" "$W/orca" --fix "$W/broken"
want "S22j unreadable repository" "UNKNOWN   could not find out which project this folder belongs to"
notcalled "S22j nothing is added" "repo add"

# S23 a linked worktree whose main checkout cannot be told from git
SEP="$W/sep"; mkdir -p "$SEP/store"
g() { git -c user.email=t@example.invalid -c user.name=t "$@"; }
git init -q --separate-git-dir="$SEP/store/main.git" "$SEP/main"
g -C "$SEP/main" commit -q --allow-empty -m x
git -C "$SEP/main" worktree add -q "$SEP/wt" -b s 2> /dev/null
healthy
touch "$S/repo_missing"
runx "$W/bin:$BASE" "$W/orca" --fix "$SEP/wt"
want "S23 separate git directory: unresolved" "UNKNOWN   could not find out which project this folder belongs to"
want "S23 says what to do" "add its main checkout to Orca as a project"
notcalled "S23 the storage directory is not added" "repo add"
notcalled "S23 nor asked about" "path:$SEP/store"
healthy
echo "$SEP/wt" > "$S/project_path"
run "$W/bin:$BASE" "$SEP/wt" "$W/orca"
want "S23b the worktree itself is a project" "ok        this folder is added to Orca as a project"
healthy
echo "$SEP/main" > "$S/project_path"
run "$W/bin:$BASE" "$SEP/main" "$W/orca"
want "S23c its main checkout is an ordinary project" "ok        this folder is added to Orca as a project"
git clone -q --bare "$SEP/main" "$SEP/bare/.git" 2> /dev/null
git -C "$SEP/bare/.git" worktree add -q "$SEP/bwt" -b b 2> /dev/null
healthy
touch "$S/repo_missing"
runx "$W/bin:$BASE" "$W/orca" --fix "$SEP/bwt"
want "S23d worktree of a bare repository" "UNKNOWN   could not find out which project this folder belongs to"
notcalled "S23d nothing is added" "repo add"
runx "$W/bin:$BASE" "$W/orca" --fix "$SEP/bare/.git"
want "S23e the bare repository itself" "UNKNOWN   could not find out which project this folder belongs to"
notcalled "S23e nothing is added" "repo add"
fi

if part safety; then
make_repo
cp "$W/claude_stub" "$W/bin/claude"
cp "$W/codex_stub" "$W/bin/codex"
# S24 an exported key reaches the key script and no other program
mkdir "$W/spy"
for t in awk cat cmp cut dirname env git grep head jq sed sort tail tr uname; do
  printf '#!/bin/bash\ncase "$(export -p)" in *selftest_0123456789*) echo "%s" >> "$STUB/leaks" ;; esac\nexec "%s" "$@"\n' "$t" "$(PATH="$BASE"; type -P "$t")" > "$W/spy/$t"
  chmod +x "$W/spy/$t"
done
setstub running "claude codex" "$all_claude" "$all_codex" "" fal
touch "$S/hooks_off" "$S/repo_missing"; : > "$S/skills"
key_off
withkey() { env -i HOME="$HOME" STUB="$S" "${KENV[@]}" "$@" OPENAI_API_KEY="$DUMMYKEY" ORCA_CLI_COMMAND="$W/orca" PATH="$W/spy:$W/bin:$BASE" bash "$CHK" --fix "$W/repo" > "$W/out" 2>&1; echo $? > "$W/rc"; }
withkey KEEP=1
[ -f "$S/leaks" ] && sort -u "$S/leaks" | head -5 | sed 's/^/     leaked to: /'
good "S24 no other program receives the key" test ! -e "$S/leaks"
want "S24 the key script still does" "ok        An OpenAI API key is available in the OPENAI_API_KEY environment variable."
want "S24 and tests it" "ok        OpenAI accepts the key."
want "S24 the fixes ran too" "3 fixed by --fix"
withkey SHELLOPTS=allexport env_key=x
good "S24b nor when the shell exports everything it sets" test ! -e "$S/leaks"
withkey SHELLOPTS=xtrace
wantnot "S24c nor does a traced run print it" "$DUMMYKEY"
key_on

# S25 a printed command can be pasted, whatever the path holds
ODD="$W/odd \$(touch pwned) \`touch pwned\` \"q\" it's"
mkdir "$ODD"; mkdir "$ODD/repo"; git init -q "$ODD/repo"
cp "$W/orca" "$ODD/orca"
cp -R "$TPL/.orca" "$ODD/tpl"
printf '#!/bin/bash\nexit 0\n' > "$W/bin/pbcopy"; chmod +x "$W/bin/pbcopy"
# pasted "label" "text in the line" expected-word...: the shell reads the printed line as these words
pasted() {
  local label="$1" text="$2" line got
  shift 2
  line="$(grep -F -- "$text" "$W/out" | head -1 | sed -e 's/^ *//' -e 's/^fix: //')"
  got="$(cd "$W/empty" && eval "set -- $line" 2>&1 && printf '<%s>' "$@")"
  if [ -n "$line" ] && [ "$got" = "$(printf '<%s>' "$@")" ]; then pass=$((pass + 1)); echo "PASS $label"
  else fail=$((fail + 1)); echo "FAIL $label  (the line was: $line)"; fi
}
key_off
setstub running "claude codex" "$all_claude" "$all_codex" "" ""
touch "$S/hooks_off" "$S/repo_missing"; : > "$S/skills"; echo out > "$S/codex_auth"
oddrun() { env -i HOME="$HOME" STUB="$S" "${KENV[@]}" ORCA_CLI_COMMAND="$ODD/orca" PATH="$W/bin:$BASE" bash "$ODD/tpl/check.sh" "$ODD/repo" > "$W/out" 2>&1; echo $? > "$W/rc"; }
oddrun
pasted "S25 skills" " skills install" "$ODD/orca" skills install --skill orchestration --skill orca-cli
pasted "S25 hooks" " agent hooks on" "$ODD/orca" agent hooks on
pasted "S25 project" " repo add " "$ODD/orca" repo add --path "$ODD/repo"
pasted "S25 account" " account add " "$ODD/orca" account add --agent codex
pasted "S25 key" "openai-key.sh set" "$ODD/tpl/openai-key.sh" set
pasted "S25 server list" "pbcopy < " pbcopy
pasted "S25 installer" "/install.sh " "$ODD/tpl/install.sh" "$ODD/repo"
setstub stopped "" "" "" "" ""
oddrun
pasted "S25 opening Orca" "orca open" "$ODD/orca" open
mkdir "$ODD/repo/.orca"; cp "$ODD/tpl/"* "$ODD/repo/.orca/"
env -i HOME="$HOME" STUB="$S" "${KENV[@]}" ORCA_CLI_COMMAND="$ODD/orca" PATH="$BASE" bash "$ODD/repo/.orca/check.sh" "$ODD/repo" > "$W/out" 2>&1
pasted "S25 installer in a clone" "orca-delegation-guide/.orca/install.sh " orca-delegation-guide/.orca/install.sh "$ODD/repo"
pasted "S25 the clone" "gh repo clone" gh repo clone trewq34/orca-delegation-guide
good "S25 nothing in a path was run" test -z "$(find "$W" -name pwned)"
key_on

# S26 an exported CDPATH does not change which folder is checked
setstub running "claude codex" "$all_claude" "$all_codex" "" fal
CDENV=(env -i HOME="$HOME" STUB="$S" "${KENV[@]}" ORCA_CLI_COMMAND="$W/orca" PATH="$W/bin:$BASE")
(cd "$W" && "${CDENV[@]}" CDPATH=. bash guide/.orca/check.sh repo) > "$W/out" 2>&1; echo $? > "$W/rc"
want "S26 one path in the heading" "The guide in $REPO"
want "S26 the guide is found" "ok        the guide files are in .orca/"
want "S26 the guide is found" "this copy matches the one the check was run from"
wantrc "S26 exit 0" 0
mkdir -p "$W/elsewhere/repo"
(cd "$W" && "${CDENV[@]}" CDPATH="$W/elsewhere" bash guide/.orca/check.sh repo) > "$W/out" 2>&1
want "S26b a folder of the same name elsewhere is not used" "The guide in $REPO"
mkdir "$W/closed"; chmod 000 "$W/closed"
if (cd "$W/closed") 2> /dev/null; then echo "SKIP S26c this account can open any folder"
else
  run "$BASE" "$W/closed" "$W/orca"
  want "S26c a folder that cannot be opened" "cannot open the directory: $W/closed"
  wantrc "S26c exit 2" 2
fi
chmod 700 "$W/closed"

# S27 finding Orca by the name on PATH
mkdir "$W/namebin" "$W/exebin" "$W/winbin"
cp "$W/orca" "$W/namebin/orca"; cp "$W/orca" "$W/exebin/orca.exe"
printf '#!/bin/bash\necho MINGW64_NT-10.0-26100\n' > "$W/winbin/uname"; chmod +x "$W/winbin/uname"
run "$W/winbin:$W/namebin:$BASE" "$W/repo"
want "S27 Git Bash, orca" "ok        Orca command found: $W/namebin/orca"
run "$W/winbin:$W/exebin:$BASE" "$W/repo"
want "S27 Git Bash, orca.exe" "ok        Orca command found: $W/exebin/orca.exe"
rm -f "$S/calls"
run "$W/linuxbin:$W/namebin:$BASE" "$W/repo"
want "S27b on Linux a bare orca is the screen reader" "MISSING   Orca is not installed"
good "S27b and is never started" test ! -e "$S/calls"

# S28 --offline
setstub running "claude codex" "$all_claude" "$all_codex" "" fal
: > "$W/http/requests"
run "$W/bin:$BASE" "$W/repo" "$W/orca"
good "S28 a plain run makes one request" test "$(grep -c . "$W/http/requests")" = 1
want "S28 and says so" "this makes one request to OpenAI with the key, which is free; --offline leaves it out"
: > "$W/http/requests"
runx "$W/bin:$BASE" "$W/orca" --offline "$W/repo"
good "S28b --offline makes none" test ! -s "$W/http/requests"
want "S28b the key is still looked for" "ok        An OpenAI API key is available in $KEYFILE"
want "S28b says it was not tested" "not tested, because of --offline"
want "S28b models skipped" "skipped, because of --offline"
want "S28b counts nothing as missing" "0 that limit it"
wantrc "S28b exit 0" 0
rm "$S/calls"
runx "$W/bin:$BASE" "$W/orca" --offline "$W/repo"
notcalled "S28b Orca is not asked for the providers' lists" "agent models"
key_off
run "$W/bin:$BASE" "$W/repo" "$W/orca"
good "S28c without a key there is no request" test ! -s "$W/http/requests"
wantnot "S28c and none is announced" "one request to OpenAI"
bash "$CHK" --help > "$W/out" 2>&1
want "S28d help names the option" "[--offline]"
want "S28d help says a plain run asks OpenAI" "makes one request to OpenAI"
key_on
fi

if part guide; then
make_repo
setstub running "claude codex" "$all_claude" "$all_codex" "" fal
own() { env -i HOME="$HOME" STUB="$S" "${KENV[@]}" ORCA_CLI_COMMAND="$W/orca" PATH="$BASE" bash "$W/repo/.orca/check.sh" "$W/repo" > "$W/out" 2>&1; echo $? > "$W/rc"; }
# S29 every file the installer copies is looked for, also from the installed copy
own
want "S29 whole guide" "ok        the guide files are in .orca/"
files="$(cd "$W/repo/.orca" && printf '%s\n' *)"
for f in $files; do [ "$f" = check.sh ] || rm "$W/repo/.orca/$f"; done
own
wantrc "S29 exit 1" 1
line="$(grep -F "the guide is incomplete here" "$W/out")"
for f in $files; do
  [ "$f" = check.sh ] && continue
  good "S29 notices that $f is missing" grep -qwF -- "$f" <<< "$line"
done
make_repo

# S30 the pointer block has to be whole
start='<!-- orca-delegation:start -->'
end='<!-- orca-delegation:end -->'
# block "label" yes|no "content"
block() {
  printf '%s\n' "$3" > "$W/repo/CLAUDE.md"
  run "$BASE" "$W/repo" "$W/orca"
  if [ "$2" = yes ]; then want "S30 $1" "ok        CLAUDE.md holds the pointer block"
  else want "S30 $1" "MISSING   CLAUDE.md holds a damaged pointer block"; wantrc "S30 $1: exit 1" 1; fi
}
whole="$(cat "$TPL/.orca/pointer.md")"
block "opening marker only" no "$start"
block "no closing marker" no "$start
See .orca/README.md"
block "nothing between the markers" no "$start
$end"
block "markers in the wrong order" no "$end
See .orca/README.md
$start"
block "two blocks" no "$whole
$whole"
want "S30 says what to do with a damaged one" "in CLAUDE.md delete the orca-delegation:start and orca-delegation:end lines and the text between them"
block "whole block among other text" yes "# Mine

$whole

More of mine, which mentions $start in a sentence."
block "spaces and tabs after the markers" yes "$(printf '%s\n' "$whole" | sed -e "s/ -->\$/ --> $(printf '\t') /")"
block "spaces and a Windows line end" yes "$(printf '%s\n' "$whole" | awk '{ printf "%s \r\n", $0 }')"
block "a marker with more text on its line" no "$whole
$start
$end x"
printf '%s\n' "$start x" "See .orca/README.md" "$end x" > "$W/repo/CLAUDE.md"
run "$BASE" "$W/repo" "$W/orca"
want "S30 lines that only begin with a marker are not markers" "MISSING   CLAUDE.md does not hold the pointer block"
printf '%s\n' "$start" "Someone else wrote about .orca/README.md here." "$end" > "$W/repo/CLAUDE.md"
run "$BASE" "$W/repo" "$W/orca"
want "S30 other text between the markers" "LIMITED   CLAUDE.md holds a pointer block that differs from pointer.md"
wantrc "S30 other text between the markers: exit 0" 0
printf 'caf\351\n%s\n' "$whole" > "$W/repo/CLAUDE.md"
run "$BASE" "$W/repo" "$W/orca"
want "S30 a file that is not UTF-8" "ok        CLAUDE.md holds the pointer block"
block "Windows line ends" yes "$(printf '%s\n' "$whole" | awk '{ printf "%s\r\n", $0 }')"
echo "nothing here" > "$W/repo/CLAUDE.md"
run "$BASE" "$W/repo" "$W/orca"
want "S30 no block at all" "MISSING   CLAUDE.md does not hold the pointer block"
git -C "$W/repo" checkout -q -- CLAUDE.md

# S30b a CLAUDE.md that is nothing but imports, AGENTS.md among them, gets the block through the import
cp "$TPL/.orca/pointer.md" "$W/claude.keep" # a CLAUDE.md with a block of its own
cp "$W/repo/AGENTS.md" "$W/agents.keep"
printf '@AGENTS.md\n@.claude/working-agreements.md\n' > "$W/repo/CLAUDE.md"
run "$BASE" "$W/repo" "$W/orca"
want "S30b import: counts as having the block" "ok        CLAUDE.md imports AGENTS.md, which holds the pointer block"
wantnot "S30b import: not called missing" "CLAUDE.md does not hold the pointer block"
wantnot "S30b import: not called a second copy" "holds the pointer block and also imports"
want "S30b import: the committed check still sees the block in the commit" "ok        the guide is committed in HEAD"
{ printf '@AGENTS.md\n\n'; cat "$TPL/.orca/pointer.md"; } > "$W/repo/CLAUDE.md"
run "$BASE" "$W/repo" "$W/orca"
want "S30b block in both files" "LIMITED   CLAUDE.md holds the pointer block and also imports AGENTS.md, which holds it too"
want "S30b block in both files: why it matters" "why: Claude sessions may load the pointer block twice"
# what the installer makes of that file is what the check accepts
"$TPL/.orca/install.sh" "$W/repo" > /dev/null 2>&1
run "$BASE" "$W/repo" "$W/orca"
want "S30b after the installer: one copy, through the import" "ok        CLAUDE.md imports AGENTS.md, which holds the pointer block"
# notimport "label" "content, as printf %b takes it"
notimport() {
  printf '%b' "$2" > "$W/repo/CLAUDE.md"
  run "$BASE" "$W/repo" "$W/orca"
  want "S30b $1: not taken for the import" "MISSING   CLAUDE.md does not hold the pointer block"
}
notimport "inside a code block" '```\n@AGENTS.md\n```\n'
notimport "in a sentence" 'See @AGENTS.md for the rules.\n'
notimport "a heading as well" '# Rules\n@AGENTS.md\n'
notimport "inside an HTML comment" '<!--\n@AGENTS.md\n-->\n'
notimport "inside front matter" '---\nkey: "start\n@AGENTS.md\nend"\n---\n'
notimport "after a longer fence that a shorter one does not close" '````\n```\n@AGENTS.md\n'
notimport "old Mac line ends" '@docs/x.md\r@AGENTS.md\r'
printf '@AGENTS.md\n' > "$W/repo/CLAUDE.md"
echo "mine" > "$W/repo/AGENTS.md"
run "$BASE" "$W/repo" "$W/orca"
want "S30b import of an AGENTS.md without the block" "MISSING   CLAUDE.md does not hold the pointer block"
# a link is never taken for the import layout, as in the installer
rm "$W/repo/AGENTS.md"
cp "$W/agents.keep" "$W/agents-elsewhere.md"
ln -s "$W/agents-elsewhere.md" "$W/repo/AGENTS.md"
run "$BASE" "$W/repo" "$W/orca"
want "S30b AGENTS.md is a link elsewhere: CLAUDE.md is not said to get the block through it" "MISSING   CLAUDE.md does not hold the pointer block"
rm "$W/repo/AGENTS.md"
cp "$W/agents.keep" "$W/repo/AGENTS.md"
# committed that way, a new worktree gets it too; the commit is what counts, not the checkout
printf '@AGENTS.md\n' > "$W/repo/CLAUDE.md"
commit_repo
cp "$W/claude.keep" "$W/repo/CLAUDE.md"
run "$BASE" "$W/repo" "$W/orca"
want "S30b import, committed: a new worktree gets it" "ok        the guide is committed in HEAD, so a new git worktree that starts there gets it too"
printf '```\n@AGENTS.md\n```\n' > "$W/repo/CLAUDE.md"
commit_repo
cp "$W/claude.keep" "$W/repo/CLAUDE.md"
run "$BASE" "$W/repo" "$W/orca"
want "S30b import inside a code block, committed: not counted" "HEAD does not hold all of the guide"
want "S30b ... while the checkout itself is fine" "ok        CLAUDE.md holds the pointer block"
commit_repo

# S30c the model set for Claude sessions here: the local settings file first, then the shared one
SET="$W/repo/.claude/settings.json"
LSET="$W/repo/.claude/settings.local.json"
cp "$SET" "$W/settings.keep"
run "$BASE" "$W/repo" "$W/orca"
want "S30c the model the installer set" "ok        the model set for Claude sessions in this repository is claude-opus-5-6 (.claude/settings.json)"
wantnot "S30c the model the installer set: nothing more to say" "The guide recommends"
wantnot "S30c the model is in the commit too" "does not hold .claude/settings.json with the model set here"
printf '{"model":"claude-sonnet-5-6"}\n' > "$SET"
run "$BASE" "$W/repo" "$W/orca"
want "S30c another model: reported as it is" "ok        the model set for Claude sessions in this repository is claude-sonnet-5-6 (.claude/settings.json)"
want "S30c another model, not committed: the commit is said to lack it" "HEAD does not hold .claude/settings.json with the model set here (claude-sonnet-5-6)"
want "S30c another model, not committed: the guide itself still counts as committed" "ok        the guide is committed in HEAD"
want "S30c another model: the recommendation is named" "The guide recommends claude-opus-5-6 at high for the session that coordinates"
printf '{"model":"claude-haiku-5-5"}\n' > "$LSET"
run "$BASE" "$W/repo" "$W/orca"
want "S30c a person's local file wins over the shared one" "ok        the model set for Claude sessions in this repository is claude-haiku-5-5 (.claude/settings.local.json)"
printf '{"env":{}}\n' > "$LSET"
run "$BASE" "$W/repo" "$W/orca"
want "S30c a local file that names no model leaves it to the shared one" "ok        the model set for Claude sessions in this repository is claude-sonnet-5-6 (.claude/settings.json)"
rm "$LSET"
for unusable in 'not json' '{"model":7}' '{"model":""}' '["claude-opus-5-6"]' '{"model":"claude-opus-5-6"}\n{}' '{"model":"\\r"}' '{"model":"claude-opus-5-6","env":Infinity}'; do
  printf '%b\n' "$unusable" > "$SET"
  run "$BASE" "$W/repo" "$W/orca"
  want "S30c a file no model can be read from ($unusable)" "LIMITED   no model can be read from: .claude/settings.json"
  wantnot "S30c a file no model can be read from ($unusable): the installer is not offered, since it would leave the file alone" "LIMITED   no model is set"
done
printf '{"env":{}}\n' > "$SET"
run "$BASE" "$W/repo" "$W/orca"
want "S30c a file that names no model" "LIMITED   no model is set for Claude sessions in this repository"
rm "$SET"
run "$BASE" "$W/repo" "$W/orca"
want "S30c no settings file" "LIMITED   no model is set for Claude sessions in this repository"
want "S30c no settings file: the installer is the fix" "fix: $TPL/.orca/install.sh $W/repo"
want "S30c no settings file: or by hand" "or name a model yourself in .claude/settings.json"
wantrc "S30c no settings file: still exit 0" 0
cp "$W/settings.keep" "$SET"

# S31 a new worktree gets what is in the commit it starts from
run "$BASE" "$W/repo" "$W/orca"
want "S31 committed" "ok        the guide is committed in HEAD, so a new git worktree that starts there gets it too"
wantnot "S31 nothing is said about a remote that is not there" "origin/HEAD"
commit_in() { git -C "$1" add -A && git -C "$1" -c user.email=t@example.invalid -c user.name=t commit -qm "$2"; }
git init -q "$W/staged"
git -C "$W/staged" symbolic-ref HEAD refs/heads/main
"$TPL/.orca/install.sh" "$W/staged" > /dev/null
git -C "$W/staged" add -A
run "$BASE" "$W/staged" "$W/orca"
want "S31b staged is not committed" "UNKNOWN   could not find out whether the guide is committed"
wantnot "S31b not called committed" "the guide is committed in"
git -C "$W/staged" reset -q
git -C "$W/staged" add .orca/README.md
git -C "$W/staged" -c user.email=t@example.invalid -c user.name=t commit -qm part
run "$BASE" "$W/staged" "$W/orca"
want "S31c part of it is committed" "HEAD does not hold all of the guide"
want "S31c names a missing file" ".orca/routing.md"
want "S31c names the pointers" "CLAUDE.md AGENTS.md"
# the pointer file is committed, without the block
git -C "$W/repo" show HEAD:AGENTS.md > "$W/agents.md"
echo "mine" > "$W/repo/AGENTS.md"; commit_repo; cp "$W/agents.md" "$W/repo/AGENTS.md"
run "$BASE" "$W/repo" "$W/orca"
want "S31d a committed file without the block" "HEAD does not hold all of the guide"
want "S31d the checkout itself is fine" "ok        AGENTS.md holds the pointer block"
commit_repo
# committed here, but not in the remote's branch
git clone -q "$W/staged" "$W/clone" 2> /dev/null
"$TPL/.orca/install.sh" "$W/clone" > /dev/null
commit_in "$W/clone" rest
run "$BASE" "$W/clone" "$W/orca"
want "S31e committed here" "ok        the guide is committed in HEAD"
want "S31e but not pushed" "origin/HEAD does not hold all of the guide"
# one pointer file may be a link to the other, as the installer allows
# alias "label" yes|no "link text"
alias_case() {
  rm "$W/repo/AGENTS.md"; ln -s "$3" "$W/repo/AGENTS.md"; commit_repo
  run "$BASE" "$W/repo" "$W/orca"
  if [ "$2" = yes ]; then want "S31g $1" "ok        the guide is committed in HEAD"
  else want "S31g $1" "HEAD does not hold all of the guide"; fi
}
alias_case "a link to the other pointer file" yes CLAUDE.md
alias_case "the same with ./" yes ./CLAUDE.md
cp "$W/repo/CLAUDE.md" "$W/repo/OTHER.md"
alias_case "a link to another file" no OTHER.md
alias_case "a link out of the folder" no "$W/repo/CLAUDE.md"
rm "$W/repo/AGENTS.md"; cp "$W/repo/CLAUDE.md" "$W/repo/AGENTS.md"
rm "$W/repo/CLAUDE.md"; ln -s AGENTS.md "$W/repo/CLAUDE.md"; commit_repo
run "$BASE" "$W/repo" "$W/orca"
want "S31g the reverse" "ok        the guide is committed in HEAD"
rm "$W/repo/AGENTS.md"; ln -s CLAUDE.md "$W/repo/AGENTS.md"; commit_repo
rm "$W/repo/CLAUDE.md" "$W/repo/AGENTS.md"; cp "$W/agents.md" "$W/repo/CLAUDE.md"; cp "$W/agents.md" "$W/repo/AGENTS.md"
run "$BASE" "$W/repo" "$W/orca"
want "S31g two links to each other" "HEAD does not hold all of the guide"
commit_repo
# a guide file that is committed as a link or a folder is not the guide file
mv "$W/repo/.orca/setup.md" "$W/repo/setup.md"; ln -s ../setup.md "$W/repo/.orca/setup.md"
rm "$W/repo/.orca/workers.md"; mkdir "$W/repo/.orca/workers.md"; echo x > "$W/repo/.orca/workers.md/x"
commit_repo
rm -r "$W/repo/.orca/workers.md"; "$TPL/.orca/install.sh" "$W/repo" > /dev/null 2>&1
run "$BASE" "$W/repo" "$W/orca"
want "S31h entries of the wrong kind" "without the pointer block: .orca/workers.md .orca/setup.md"
fi

kill "$SERVER" 2> /dev/null; wait "$SERVER" 2> /dev/null
echo "passed=$pass failed=$fail"
rm -rf "$W"
[ "$fail" -eq 0 ]
