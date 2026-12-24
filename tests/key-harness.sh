#!/usr/bin/env bash
# Tests for .orca/openai-key.sh. usage: tests/key-harness.sh <guide-directory>
# Uses dummy keys only, and nothing leaves this machine: a stand-in curl on PATH turns requests for
# api.openai.com to a local server. On a Mac the Keychain test uses its own item name ("orca-delegation-guide-selftest") and deletes it.
set -u
# Starting PowerShell is slow, so the Windows tests are a part of their own, and both parts run at once,
# each with its own folders and server.
if [ $# -eq 1 ]; then
  parts="$(mktemp -d)"
  for part in main windows; do bash "$0" "$1" "$part" > "$parts/$part" 2>&1 & done
  wait
  grep -hv '^passed=' "$parts/main" "$parts/windows"
  total="$(grep -h '^passed=' "$parts/main" "$parts/windows" | awk -F '[= ]' '{ n++; p += $2; f += $4 } END { if (n == 2) print "passed=" p " failed=" f }')"
  rm -rf "$parts"
  echo "${total:-FAIL a part of the tests did not finish}"
  case "$total" in *" failed=0") exit 0 ;; esac
  exit 1
fi
TPL="$1"
PART="$2"
K="$TPL/.orca/openai-key.sh"
W="$(mktemp -d)"
mkdir -p "$W/net" "$W/bin" "$W/linux" "$W/quick" "$W/tmp" "$W/cfg" "$W/ss" "$W/win" "$W/http" "$W/home" "$W/fake"
DUMMY="sk-proj-selftest_0123456789-ABCDEFGHIJ"
OTHER="sk-proj-selftest_other_9876543210-ZYXW"
ITEM=orca-delegation-guide-selftest
pass=0
fail=0
ok() { pass=$((pass + 1)); echo "PASS $1"; }
no() { fail=$((fail + 1)); echo "FAIL $1${2:+  ($2)}"; }
is() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1" "got [$2], wanted [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1" "wanted text: $3; got: $2" ;; esac; }
hasnot() { case "$2" in *"$3"*) no "$1" "must not contain: $3" ;; *) ok "$1" ;; esac; }

# --- a stand-in for OpenAI: answers with the status and body in $W/http, and notes what it was sent
cat > "$W/server.py" <<'EOF'
import http.server, os, sys
d = sys.argv[1]
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        n = int(self.headers.get("Content-Length") or 0)
        with open(os.path.join(d, "last"), "w") as f:
            f.write(self.command + "\n" + str(self.headers) + "\n" + self.rfile.read(n).decode())
        with open(os.path.join(d, "seen"), "a") as f:
            f.write(self.path + " " + (self.headers.get("Authorization") or "-") + "\n")
        code = int(open(os.path.join(d, "code")).read().strip())
        if self.path == "/v1/elsewhere": code = 200
        body = open(os.path.join(d, "body")).read().encode()
        self.send_response(code); self.send_header("Content-Type", "application/json")
        if code == 302: self.send_header("Location", "/v1/elsewhere")
        cut = 100 if os.path.exists(os.path.join(d, "short")) else 0
        self.send_header("Content-Length", str(len(body) + cut)); self.end_headers(); self.wfile.write(body)
    do_POST = do_DELETE = do_GET
    def log_message(self, *a): pass
s = http.server.HTTPServer(("127.0.0.1", 0), H)
open(os.path.join(d, "port"), "w").write(str(s.server_address[1]))
s.serve_forever()
EOF
echo 200 > "$W/http/code"; echo '{"data":[]}' > "$W/http/body"
python3 "$W/server.py" "$W/http" & SERVER=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$W/http/port" ] && break; sleep 0.3; done
PORT="$(cat "$W/http/port")"
[ -n "$PORT" ] || { echo "FAIL the stand-in for OpenAI did not start"; exit 1; }
# The stand-in curl sends what is meant for OpenAI to that server and leaves the rest to the real curl,
# so the key still travels as it does in use. It notes its arguments and environment, and refuses any
# other address. "unreachable" means that nothing answers.
cat > "$W/net/curl" <<EOF
#!/bin/bash
[ "\$*" = "-q --version" ] && exec /usr/bin/curl -q --version
env > "$W/curl.env"; printf '%s\\n' "\$@" > "$W/curl.args"
[ ! -f "$W/http/unreachable" ] || { cat > /dev/null; printf 000; exit 7; }
args=()
for a in "\$@"; do
  case "\$a" in
    https://api.openai.com/*) a="http://127.0.0.1:$PORT\${a#https://api.openai.com}" ;;
    =https) a="=http" ;;
    *://*) echo "\$a" >> "$W/stray"; exit 99 ;;
  esac
  args[\${#args[@]}]="\$a"
done
exec /usr/bin/curl "\${args[@]}"
EOF
chmod +x "$W/net/curl"
echo '{"n":1}' > "$W/body.json"

# --- a stand-in secret-tool, backed by files. "down" means no keyring is running, "broken" that it
# answers with an error, "locked" that it holds something it does not hand over, "hangs" that it never
# answers, ignores a polite request to stop and has a helper that does the same, "locks" that it locks
# itself after the next write, "mute" that its search fails without a word, "odd" that a lookup ends with
# a status it does not use, "noisy" that it prints a warning and works, "lines" that a lookup fails and prints
# lines of which the last looks like a success, "two" that it finds a value of two lines
cat > "$W/bin/secret-tool" <<'EOF'
#!/bin/bash
echo "$*" >> "$SS/log"
if [ -f "$SS/down" ]; then echo "secret-tool: Cannot autolaunch D-Bus without X11 \$DISPLAY" >&2; exit 1; fi
if [ -f "$SS/broken" ]; then echo "secret-tool: Remote peer disconnected" >&2; exit 1; fi
if [ -f "$SS/hangs" ]; then trap '' TERM; /bin/sleep 15 & exec /bin/sleep 15; fi
[ ! -f "$SS/noisy" ] || echo "secret-tool: a warning" >&2
cmd="$1"; shift
[ "$cmd" = store ] && { case "$1" in --label=*) shift ;; esac; }
name="$(printf '%s' "$*" | tr ' /' '__')"
case "$cmd" in
  store) cat > "$SS/$name" || exit 1; [ ! -f "$SS/locks" ] || touch "$SS/locked" ;;
  search) [ ! -f "$SS/mute" ] || exit 1; [ ! -f "$SS/$name" ] || echo "[/org/freedesktop/secrets/collection/login/1]" ;;
  lookup) [ ! -f "$SS/lines" ] || { printf 'x\n0:%s' "$(cat "$SS/lines")"; exit 1; }
    [ ! -f "$SS/two" ] || { printf 'x\n%s' "$(cat "$SS/two")"; exit 0; }
    [ ! -f "$SS/odd" ] || exit 3; [ ! -f "$SS/locked" ] || exit 1; [ -f "$SS/$name" ] || exit 1; cat "$SS/$name" ;;
  clear) rm -f "$SS/$name" ;;
esac
EOF
printf '#!/bin/bash\necho Linux\n' > "$W/bin/uname"
chmod +x "$W/bin/secret-tool" "$W/bin/uname"
cp "$W/bin/uname" "$W/linux/uname"                                   # Linux without secret-tool
# a stand-in for timeout, which a Mac does not have; the quick one shortens the deadline
cat > "$W/bin/timeout" <<'EOF'
#!/usr/bin/perl
my ($after, $limit) = "@ARGV[0..2]" eq "-k 2 10" ? (2, 10) : die "timeout: not the expected options\n";
splice @ARGV, 0, 3;
my ($hit, $pid) = (0, fork);
if (!$pid) { setpgrp; exec @ARGV; exit 127 }
$SIG{ALRM} = sub { if ($hit++) { kill "KILL", -$pid } else { kill "TERM", -$pid; alarm $after } };
alarm $limit;
1 until waitpid($pid, 0) == $pid;
exit($hit ? ($? & 127) == 9 ? 137 : 124 : ($? & 127) ? 128 + ($? & 127) : $? >> 8);
EOF
sed 's/(2, 10)/(1, 1)/' "$W/bin/timeout" > "$W/quick/timeout"
chmod +x "$W/bin/timeout" "$W/quick/timeout"

# Every run has a clean environment, the sandbox's folders and the tests' own Keychain item, and finds no
# answer of an earlier run.
clean() { rm -f "$W/resp.json"; env -i HOME="$W/home" XDG_CONFIG_HOME="$W/cfg" ORCA_GUIDE_KEY_SERVICE="$ITEM" SS="$W/ss" "$@"; }
# k "<extra env assignments>" command...
k() { local extra="$1"; shift; clean PATH="$W/net:/usr/bin:/bin:/opt/homebrew/bin" $extra bash "$K" "$@"; }
# the Authorization header that the stand-in for OpenAI received since the last `: > seen`
seen() { sed 's/^[^ ]* //' "$W/http/seen"; }
# the same, for a request made with k and the given environment
sends() { : > "$W/http/seen"; k "$1" image "$W/body.json" "$W/resp.json" > /dev/null 2>&1; seen; }

F="ORCA_GUIDE_KEY_STORE=file"
KF="$W/cfg/orca-delegation-guide/openai-api-key"
sh -c : & DEAD=$!; wait "$DEAD"      # the number of a process that has ended
no_plain_file() { # <name> <function> <reason>
  CMD=(status); out="$($2 2>&1)"
  is "$1: status starts as before" "$(printf '%s\n' "$out" | head -1)" "No OpenAI API key is stored."
  has "$1: status says why" "$out" "$3"; has "$1: status names the way to use a file" "$out" "ORCA_GUIDE_KEY_STORE=file"
  CMD=(set); out="$(printf '%s\n' "$DUMMY" | $2 2>&1)"; rc=$?
  is "$1: set exits 1" "$rc" 1; has "$1: set says why" "$out" "$3"; has "$1: set names the way to use a file" "$out" "ORCA_GUIDE_KEY_STORE=file"
  [ ! -e "$KF" ] && ok "$1: set wrote no plain file" || no "$1: set wrote no plain file"
}

if [ "$PART" = main ]; then
# ================================================================ plain file
out="$(k "$F" status 2>&1)"; rc=$?
is "file: status with nothing stored exits 1" "$rc" 1
has "file: status says nothing is stored" "$out" "No OpenAI API key is stored"
has "file: status names where set would put it" "$out" "a file only your account can read (it is not encrypted)"
out="$(printf '%s\n' "$DUMMY" | k "$F" set 2>&1)"; rc=$?
is "file: set from a pipe exits 0" "$rc" 0
has "file: set says where it went" "$out" "The key is now kept in $W/cfg/orca-delegation-guide/openai-api-key"
hasnot "file: set does not print the key" "$out" "$DUMMY"
is "file: stored value" "$(cat "$W/cfg/orca-delegation-guide/openai-api-key")" "$DUMMY"
is "file: mode is 600" "$(ls -l "$W/cfg/orca-delegation-guide/openai-api-key" | cut -c1-10)" "-rw-------"
is "file: directory mode is 700" "$(ls -ld "$W/cfg/orca-delegation-guide" | cut -c1-10)" "drwx------"
out="$(k "$F" status 2>&1)"; rc=$?
is "file: status exits 0" "$rc" 0
hasnot "file: status does not print the key" "$out" "$DUMMY"
hasnot "file: no warning at 600" "$out" "Warning"
chmod 644 "$W/cfg/orca-delegation-guide/openai-api-key"
has "file: says when others can read it" "$(k "$F" status 2>&1)" "other accounts on this machine can read that file"
chmod 600 "$W/cfg/orca-delegation-guide/openai-api-key"
is "file: image sends the key" "$(sends "$F")" "Bearer $DUMMY"
out="$(printf '%s\n' "$OTHER" | k "$F" set 2>&1)"
is "file: set replaces the old key" "$(sends "$F")" "Bearer $OTHER"

# ================================================================ validation
printf '%s\n' "$DUMMY" | k "$F" set > /dev/null 2>&1
out="$(printf '\n' | k "$F" set 2>&1)"; rc=$?
is "set: empty input exits 1" "$rc" 1; has "set: empty input message" "$out" "no key was given"
out="$(k "$F" set < /dev/null 2>&1)"; rc=$?
is "set: no input at all exits 1" "$rc" 1
out="$(printf 'not a key "at all"; rm -rf x\n' | k "$F" set 2>&1)"; rc=$?
is "set: junk exits 1" "$rc" 1; has "set: junk message" "$out" "does not look like an API key"
out="$(printf 'sk-short\n' | k "$F" set 2>&1)"; rc=$?
is "set: short exits 1" "$rc" 1; has "set: short message" "$out" "too short"
is "set: a refused key changes nothing" "$(sends "$F")" "Bearer $DUMMY"
out="$(printf '  %s \r\n' "$DUMMY" | k "$F" set 2>&1)"; rc=$?
is "set: spaces and a carriage return are trimmed" "$(cat "$W/cfg/orca-delegation-guide/openai-api-key")" "$DUMMY"
out="$(printf 'abcdefghijklmnopqrstuvwxyz012345\n' | k "$F" set 2>&1)"; rc=$?
is "set: no sk- prefix still stores" "$rc" 0; has "set: no sk- prefix warns" "$out" 'OpenAI keys start with "sk-"'
out="$(printf '%s\nsecond line\n' "$DUMMY" | k "$F" set 2>&1)"
is "set: only the first line is read" "$(sends "$F")" "Bearer $DUMMY"

# ================================================================ usage and guards
k "$F" > /dev/null 2>&1; is "usage: no command exits 2" "$?" 2
k "$F" bogus > /dev/null 2>&1; is "usage: unknown command exits 2" "$?" 2
k "$F" set extra > /dev/null 2>&1; is "usage: a key given as an argument is refused" "$?" 2
has "usage: help text" "$(k "$F" --help 2>&1)" "Where the key is stored"
hasnot "usage: help stops before the code" "$(k "$F" --help 2>&1)" "set -u"

# a setting that is not exactly one store is refused before any store is touched
printf '#!/bin/bash\necho "$*" >> "%s"\ncat > /dev/null\n' "$W/security.log" > "$W/fake/security"; chmod +x "$W/fake/security"
for v in keyring "file keychain" "file,keychain" " file"; do
  for c in status "set" "test" remove "image $W/body.json $W/resp.json"; do
    out="$(printf '%s\n' "$OTHER" | clean PATH="$W/fake:$W/net:/usr/bin:/bin" ORCA_GUIDE_KEY_STORE="$v" bash "$K" $c 2>&1)"; rc=$?
    is "store name [$v]: ${c%% *} exits 1" "$rc" 1; has "store name [$v]: ${c%% *} lists the ones there are" "$out" "may be keychain, dpapi, secret-service or file"
  done
done
[ ! -e "$W/security.log" ] && ok "store name: no store was asked" || no "store name: no store was asked" "$(cat "$W/security.log")"
is "store name: the stored key is unchanged" "$(cat "$W/cfg/orca-delegation-guide/openai-api-key")" "$DUMMY"
rm "$W/fake/security"

# ================================================================ environment variable
out="$(k "$F OPENAI_API_KEY=$OTHER" status 2>&1)"
has "env: status names the variable" "$out" "in the OPENAI_API_KEY environment variable"
is "env: the variable wins over the stored key" "$(sends "$F OPENAI_API_KEY=$OTHER")" "Bearer $OTHER"
has "env: set warns that the variable wins" "$(printf '%s\n' "$DUMMY" | k "$F OPENAI_API_KEY=$OTHER" set 2>&1)" "is used instead of the stored key"

for c in "test" "image $W/body.json $W/resp.json"; do
  out="$(clean PATH="$W/net:/usr/bin:/bin" ORCA_GUIDE_KEY_STORE=file OPENAI_API_KEY='not a key' bash "$K" $c 2>&1)"; is "env: ${c%% *} refuses a variable that holds no key" "$?" 1
  has "env: ${c%% *} says to correct or unset it" "$out" "Correct it, or unset it"; hasnot "env: ${c%% *} does not suggest storing a key" "$out" "openai-key.sh set"
done

# ================================================================ test (against the stand-in)
: > "$W/http/seen"
out="$(k "$F" test 2>&1)"; rc=$?
is "test: 200 exits 0" "$rc" 0; has "test: 200 message" "$out" "OpenAI accepts the key."
is "test: the key reached the server as a bearer header" "$(tail -1 "$W/http/seen")" "/v1/models Bearer $DUMMY"
echo 401 > "$W/http/code"; echo '{"error":{"message":"Incorrect API key provided: sk-proj-***HIJ.","code":"invalid_api_key"}}' > "$W/http/body"
out="$(k "$F" test 2>&1)"; rc=$?
is "test: invalid key exits 2" "$rc" 2; has "test: invalid key message" "$out" "OpenAI rejected the key (HTTP 401)"
hasnot "test: the server's error text is not repeated" "$out" "Incorrect API key"
echo '{"error":{"message":"You have insufficient permissions for this operation. Missing scopes: api.model.read"}}' > "$W/http/body"
out="$(k "$F" test 2>&1)"; rc=$?
is "test: restricted key exits 0" "$rc" 0; has "test: restricted key message" "$out" "restricted key"
echo 429 > "$W/http/code"; echo '{"error":{"code":"insufficient_quota"}}' > "$W/http/body"
out="$(k "$F" test 2>&1)"; rc=$?
is "test: 429 is inconclusive (exit 3)" "$rc" 3; has "test: 429 message" "$out" "rate limit, so the key was not tested"
echo 401 > "$W/http/code"; echo '{"error":{"message":"Incorrect API key. (Unrelated note: missing scopes are listed elsewhere.)","code":"invalid_api_key"}}' > "$W/http/body"
out="$(k "$F" test 2>&1)"; is "test: an invalid key is rejected even if the text mentions scopes" "$?" 2
echo 401 > "$W/http/code"; echo '{"error":{"message":"Unauthorized"}}' > "$W/http/body"
out="$(k "$F" test 2>&1)"; is "test: a bare 401 is a rejection" "$?" 2
echo 403 > "$W/http/code"; echo '{"error":{"message":"Country, region, or territory not supported","code":"unsupported_country_region_territory"}}' > "$W/http/body"
out="$(k "$F" test 2>&1)"; rc=$?
is "test: a 403 that is not about the key is inconclusive (exit 3)" "$rc" 3; has "test: regional 403 message" "$out" "for a reason other than the key"
echo 403 > "$W/http/code"; echo '{"error":{"message":"You have insufficient permissions for this operation. Missing scopes: api.model.read"}}' > "$W/http/body"
out="$(k "$F" test 2>&1)"; is "test: a 403 for missing scopes is a restricted key (exit 0)" "$?" 0
echo 500 > "$W/http/code"
out="$(k "$F" test 2>&1)"; rc=$?
is "test: 500 exits 3" "$rc" 3; has "test: 500 message" "$out" "answered HTTP 500"
touch "$W/http/unreachable"; out="$(k "$F" test 2>&1)"; rc=$?; rm "$W/http/unreachable"
is "test: unreachable exits 3" "$rc" 3; has "test: unreachable message" "$out" "could not be reached"
echo 200 > "$W/http/code"; echo '{"data":[]}' > "$W/http/body"

# ================================================================ review fixes
# an existing file that others can read is replaced, never written into
chmod 644 "$KF"
printf '%s\n' "$OTHER" | k "$F" set > /dev/null 2>&1
is "file: replacing a loose file leaves it 600" "$(ls -l "$KF" | cut -c1-10)" "-rw-------"
is "file: no temporary file is left behind" "$(ls -A "$W/cfg/orca-delegation-guide" | tr '\n' ' ')" "openai-api-key "
# a link at the store path is replaced, not followed
echo "untouched" > "$W/elsewhere"; rm -f "$KF"; ln -s "$W/elsewhere" "$KF"
out="$(printf '%s\n' "$DUMMY" | k "$F" set 2>&1)"; is "file: set over a link exits 0" "$?" 0
is "file: the link's target is untouched" "$(cat "$W/elsewhere")" "untouched"
[ ! -L "$KF" ] && [ -f "$KF" ] && ok "file: the store path is now a real file" || no "file: the store path is now a real file"
is "file: the real file holds the key" "$(cat "$KF")" "$DUMMY"
# a personal .curlrc cannot log the header
printf 'trace-ascii = "%s"\n' "$W/trace.log" > "$W/home/.curlrc"
env -i HOME="$W/home" PATH=/usr/bin:/bin curl -sS -o /dev/null "http://127.0.0.1:$PORT/v1/models" 2> /dev/null
[ -s "$W/trace.log" ] && ok "curlrc: the trace setting is live for an ordinary curl" || no "curlrc: the trace setting is live for an ordinary curl"
rm -f "$W/trace.log"
out="$(k "$F" test 2>&1)"; has "curlrc: test still works" "$out" "OpenAI accepts the key."
[ ! -e "$W/trace.log" ] && ok "curlrc: the script's curl wrote no trace" || no "curlrc: the script's curl wrote no trace" "$(grep -c Bearer "$W/trace.log") header lines logged"
rm -f "$W/home/.curlrc" "$W/trace.log"
# no setting changes where the key goes
k "$F ORCA_GUIDE_OPENAI_URL=http://127.0.0.1:$PORT/v1" test > /dev/null 2>&1
is "address: test asks OpenAI whatever the environment says" "$(tail -1 "$W/curl.args")" "https://api.openai.com/v1/models"
k "$F ORCA_GUIDE_OPENAI_URL=http://127.0.0.1:$PORT/v1" image "$W/body.json" "$W/resp.json" > /dev/null 2>&1
is "address: so does image" "$(tail -1 "$W/curl.args")" "https://api.openai.com/v1/images/generations"
has "address: only https is allowed" "$(tr '\n' ' ' < "$W/curl.args")" "--proto =https "
# tracing cannot show the key
out="$(clean PATH="$W/net:/usr/bin:/bin" ORCA_GUIDE_KEY_STORE=file bash -x "$K" image "$W/body.json" "$W/resp.json" 2>&1)"
hasnot "trace: bash -x shows no key" "$out" "$DUMMY"
out="$(clean PATH="$W/net:/usr/bin:/bin" ORCA_GUIDE_KEY_STORE=file SHELLOPTS=xtrace bash "$K" status 2>&1)"
hasnot "trace: inherited tracing shows no key" "$out" "$DUMMY"
out="$(clean PATH="$W/net:/usr/bin:/bin" ORCA_GUIDE_KEY_STORE=file bash -x "$K" test 2>&1)"
hasnot "trace: bash -x test shows no key" "$out" "$DUMMY"
# the key never reaches the environment of a program the script runs
fk() { clean PATH="$W/fake:$W/net:/usr/bin:/bin" ORCA_GUIDE_KEY_STORE=file "$@"; }
for c in "test" "image $W/body.json $W/resp.json"; do
  rm -f "$W/curl.env"; fk KEY=placeholder key=placeholder found=placeholder FOUND=placeholder value=placeholder ENV_KEY=placeholder bash "$K" $c > /dev/null 2>&1
  [ -s "$W/curl.env" ] && ok "environment: ${c%% *} ran the stand-in curl" || no "environment: ${c%% *} ran the stand-in curl"
  hasnot "environment: ${c%% *} does not pass on a stored key through inherited names" "$(cat "$W/curl.env")" "$DUMMY"
  fk OPENAI_API_KEY="$OTHER" SSLKEYLOGFILE="$W/tls.log" HTTPS_PROXY="http://127.0.0.1:9" bash "$K" $c > /dev/null 2>&1
  hasnot "environment: ${c%% *} does not pass on OPENAI_API_KEY" "$(cat "$W/curl.env")" "$OTHER"
  hasnot "environment: ${c%% *} does not pass on SSLKEYLOGFILE" "$(cat "$W/curl.env")" "SSLKEYLOGFILE"
  has "environment: ${c%% *} passes on HTTPS_PROXY" "$(cat "$W/curl.env")" "HTTPS_PROXY=http://127.0.0.1:9"
  hasnot "arguments: ${c%% *} does not put the key on curl's command line" "$(cat "$W/curl.args")" "$OTHER"
done
# curl must be new enough to read a header from standard input
for v in 7.54.1 7.55.0; do
  printf '#!/bin/bash\n[ "$*" = "-q --version" ] && { echo "curl %s (stand-in)"; exit 0; }\ntouch "%s"; cat > /dev/null; printf "{}\\n401"\n' "$v" "$W/old.sent" > "$W/fake/curl"; chmod +x "$W/fake/curl"
  rm -f "$W/old.sent"; out="$(fk bash "$K" test 2>&1)"; rc=$?
  if [ "$v" = 7.55.0 ]; then is "curl: 7.55.0 is new enough" "$rc" 2; continue; fi
  is "curl: too old is inconclusive (exit 3)" "$rc" 3; has "curl: too old message" "$out" "curl 7.54.1 is too old; this script needs 7.55.0 or newer, so the key was not tested."
  out="$(fk bash "$K" image "$W/body.json" "$W/resp.json" 2>&1)"; rc=$?
  is "curl: image refuses one that is too old" "$rc" 1; has "curl: image says so" "$out" "Nothing was sent"
  [ ! -e "$W/old.sent" ] && ok "curl: nothing was sent with it" || no "curl: nothing was sent with it"
done
# a service name must be one word
out="$(clean PATH="$W/net:/usr/bin:/bin" ORCA_GUIDE_KEY_SERVICE="personal project" bash "$K" status 2>&1)"; rc=$?
is "service: a name with a space is refused" "$rc" 1; has "service: message" "$out" "may hold only letters"
# something that is not a key is never sent
: > "$W/http/seen"
ML="$(printf '%s\nX-Injected: 1' "$DUMMY")"
out="$(clean PATH="$W/net:/usr/bin:/bin" ORCA_GUIDE_KEY_STORE=file OPENAI_API_KEY="$ML" bash "$K" image "$W/body.json" "$W/resp.json" 2> /dev/null)"; rc=$?
is "not a key: a two-line variable is refused" "$rc" 1; is "not a key: nothing is printed" "$out" ""; is "not a key: nothing is sent" "$(seen)" ""
out="$(clean PATH="$W/net:/usr/bin:/bin" ORCA_GUIDE_KEY_STORE=file OPENAI_API_KEY="$ML" bash "$K" status 2>&1)"; rc=$?
is "not a key: status exits 1" "$rc" 1; has "not a key: status says why" "$out" "What is kept in the OPENAI_API_KEY environment variable is not an API key"
echo 'something else entirely !!' > "$KF"
out="$(k "$F" status 2>&1)"; rc=$?
is "not a key: a damaged stored value exits 1" "$rc" 1; has "not a key: a damaged stored value is named" "$out" "is not an API key, so it is not used"
out="$(k "$F" image "$W/body.json" "$W/resp.json" 2>&1)"; is "not a key: image refuses a damaged value" "$?" 1; is "not a key: a damaged value is not sent" "$(seen)" ""
printf '%s\n' "$DUMMY" | k "$F" set > /dev/null 2>&1
# a mistyped command is not repeated back
out="$(k "$F" "$OTHER" 2>&1)"; rc=$?
is "argument: a pasted key exits 2" "$rc" 2; hasnot "argument: it is not repeated" "$out" "$OTHER"
# a removal that fails says so
chmod 500 "$W/cfg/orca-delegation-guide"
out="$(k "$F" remove 2>&1)"; rc=$?
chmod 700 "$W/cfg/orca-delegation-guide"
is "remove: a failure exits 1" "$rc" 1; has "remove: a failure is reported" "$out" "Could not remove the key"
hasnot "remove: a failure is not called 'nothing found'" "$out" "No stored key was found"
is "remove: the key is still there after the failure" "$(cat "$KF")" "$DUMMY"
# Git Bash: file modes are made up there, so they are neither trusted nor warned about
printf '#!/bin/bash\necho MINGW64_NT-10.0-22631\n' > "$W/fake/uname"; chmod +x "$W/fake/uname"; chmod 644 "$KF"
out="$(clean PATH="$W/fake:$W/net:/usr/bin:/bin" ORCA_GUIDE_KEY_STORE=file bash "$K" status 2>&1)"
has "git bash: the plain file is described honestly" "$out" "protected only by that folder's Windows permissions"
hasnot "git bash: no chmod advice that would not work" "$out" "chmod 600"
rm -f "$W/fake/uname" "$W/fake/curl"; chmod 600 "$KF"

# ================================================================ image
OUT="$W/out"; mkdir "$OUT"
img() { rm -f "$OUT/r.json"; k "$F" image "$W/body.json" "$OUT/r.json" 2>&1; }
says() { echo "$1" > "$W/http/code"; printf '%s' "$2" > "$W/http/body"; }
PICTURE='{"data":[{"b64_json":"YSBwaWN0dXJl"}]}'
says 200 "$PICTURE"; : > "$W/http/seen"
out="$(img)"; rc=$?
is "image: exits 0" "$rc" 0; is "image: says where the answer is" "$out" "The response is in $OUT/r.json"
is "image: the answer is whole" "$(cat "$OUT/r.json")" "$PICTURE"
is "image: the answer is private" "$(ls -l "$OUT/r.json" | cut -c1-10)" "-rw-------"
is "image: it went to the image endpoint with the key" "$(cat "$W/http/seen")" "/v1/images/generations Bearer $DUMMY"
is "image: as a POST" "$(head -1 "$W/http/last")" "POST"
has "image: as JSON" "$(cat "$W/http/last")" "Content-Type: application/json"
is "image: with the file as its body" "$(tail -1 "$W/http/last")" '{"n":1}'
has "image: with the fixed time limit" "$(tr '\n' ' ' < "$W/curl.args")" "--max-time 180 "
is "image: no other file is left" "$(ls -A "$OUT")" "r.json"
# failed <name> <text>...: one line with the texts, and no file is left
failed() {
  local n="$1" t; shift
  out="$(img)"; rc=$?
  is "$n: exits 1" "$rc" 1; is "$n: says it in one line" "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" "1"
  for t in "$@"; do has "$n: says $t" "$out" "$t"; done
  has "$n: says that nothing was kept" "$out" "Nothing was kept"; is "$n: nothing is kept" "$(ls -A "$OUT")" ""
}
says 401 '{"error":{"message":"Incorrect API key provided: sk-proj-***HIJ.","code":"invalid_api_key"}}'
failed "image, key rejected" "HTTP 401" "invalid_api_key"
hasnot "image, key rejected: the error text is not repeated" "$out" "Incorrect"
says 400 '{"error":{"message":"said \"code\": \"from_the_text\"","code":"sk-proj-ABC"}}'
failed "image, odd error code" "HTTP 400"
hasnot "image, odd error code: it is not repeated" "$out" "sk-proj"; hasnot "image, odd error code: nor one from the text" "$out" "from_the_text"
# of the body, only a known code in error.code itself is named
known() { says "$1" "$2"; out="$(img)"; has "image, known code: $3 is named" "$out" "(HTTP $1, $3)"; }
known 429 '{ "error": {
  "message": "quota \"code\": \"x\" {b}", "type": "t", "param": null, "code": "insufficient_quota" } }' insufficient_quota
known 400 '{"error":{"code":"content_policy_violation","message":"m"}}' content_policy_violation
unknown() { says 400 "$2"; out="$(img)"; has "image, $1: only the status is given" "$out" "(HTTP 400)"; }
unknown "a code that is not known" '{"error":{"message":"m","code":"skproj0123456789abcdef"}}'
unknown "a known code elsewhere in the body" '{"error":{"details":{"code":"insufficient_quota"},"code":"other"}}'
unknown "a known code in the error text" '{"error":{"message":"\"code\":\"insufficient_quota\"","code":"other"}}'
: > "$W/http/seen"; says 302 ''; failed "image, redirected" "HTTP 302"
is "image, redirected: the other address got no request" "$(cat "$W/http/seen")" "/v1/images/generations Bearer $DUMMY"
/usr/bin/curl -q -sSL --noproxy "*" -o /dev/null "http://127.0.0.1:$PORT/v1/models"
has "image, redirected: an ordinary curl told to follow does reach it" "$(cat "$W/http/seen")" "/v1/elsewhere"
says 200 "$PICTURE"; touch "$W/http/short"; failed "image, cut short" "HTTP 200" "not all of it"; rm "$W/http/short"
touch "$W/http/unreachable"; failed "image, unreachable" "HTTP 000"; rm "$W/http/unreachable"
# something appears under the name of the answer meanwhile: it stays, and the answer is not lost
printf '#!/bin/bash\n[ "$*" = "-q --version" ] && { echo "curl 8.0.0 (stand-in)"; exit 0; }\ncat > /dev/null; while [ "$1" != -o ]; do shift; done; echo answer > "$2"; $APPEAR; printf 200\n' > "$W/fake/curl"; chmod +x "$W/fake/curl"
for appear in "cp $W/older $OUT/r.json" "ln -s $W/older $OUT/r.json" "ln -s $W/none $OUT/r.json" "mkdir $OUT/r.json"; do
  echo "theirs" > "$W/older"; rm -rf "$OUT"/.openai* "$OUT/r.json"
  out="$(fk APPEAR="$appear" bash "$K" image "$W/body.json" "$OUT/r.json" 2>&1)"; rc=$?; n="image, ${appear%% /*} meanwhile"
  is "$n: exits 1" "$rc" 1; is "$n: the other file is unchanged" "$(cat "$W/older")" "theirs"
  case "$appear" in cp*) is "$n: and still there" "$(cat "$OUT/r.json")" "theirs" ;; *) { [ -L "$OUT/r.json" ] || [ -d "$OUT/r.json" ]; } && ok "$n: and still there" || no "$n: and still there" ;; esac
  [ ! -e "$W/none" ] && ok "$n: nothing is written through a link" || no "$n: nothing is written through a link"
  case "$appear" in mkdir*) is "$n: and nothing was left inside it" "$(ls -A "$OUT/r.json")" "" ;; esac
  part="$(ls "$OUT"/.openai-image.* 2> /dev/null)"; is "$n: the answer is kept" "$(cat "${part:-/dev/null}")" "answer"; has "$n: and named" "$out" "The answer is in ${part:-no file}"
done
rm -rf "$OUT"/.openai* "$OUT/r.json"
# the answer to a failed call cannot be deleted
printf '#!/bin/bash\n[ "$*" = "-q --version" ] && { echo "curl 8.0.0 (stand-in)"; exit 0; }\ncat > /dev/null; while [ "$1" != -o ]; do shift; done; echo part > "$2"; chmod 500 "%s"; printf 401\n' "$OUT" > "$W/fake/curl"; chmod +x "$W/fake/curl"
out="$(fk bash "$K" image "$W/body.json" "$OUT/r.json" 2>&1)"; rc=$?; chmod 700 "$OUT"; stuck="$(ls -A "$OUT")"
is "image, answer that cannot be deleted: exits 1" "$rc" 1; hasnot "image, answer that cannot be deleted: does not claim otherwise" "$out" "Nothing was kept"
has "image, answer that cannot be deleted: names it" "$out" "$OUT/${stuck:-none} could not be deleted"; rm -f "$OUT/$stuck" "$W/fake/curl"
# interrupted while the answer comes in
printf '#!/bin/bash\n[ "$*" = "-q --version" ] && { echo "curl 8.0.0 (stand-in)"; exit 0; }\ncat > /dev/null; while [ "$1" != -o ]; do shift; done; echo part > "$2"; touch "%s"; /bin/sleep 1; printf 200\n' "$W/part" > "$W/fake/curl"; chmod +x "$W/fake/curl"
rm -f "$OUT/r.json"; (exec env -i HOME="$W/home" XDG_CONFIG_HOME="$W/cfg" PATH="$W/fake:/usr/bin:/bin" ORCA_GUIDE_KEY_STORE=file bash "$K" image "$W/body.json" "$OUT/r.json" > /dev/null 2>&1) & P=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -e "$W/part" ] && break; sleep 0.2; done
kill -TERM "$P"; wait "$P"; is "image, interrupted: exits 1" "$?" 1; is "image, interrupted: nothing is kept" "$(ls -A "$OUT")" ""
rm "$W/fake/curl"
: > "$W/http/seen"
refused() { local n="$1" want="$2"; shift 2; out="$(k "$F" "$@" 2>&1 < "$W/body.json")"; rc=$?; is "image refuses: $n" "$rc" "$want"; }
refused "no files" 2 image
refused "one file" 2 image "$W/body.json"
refused "anything after the two files" 2 image "$W/body.json" "$OUT/r.json" --url
refused "a body that is not there" 1 image "$W/none.json" "$OUT/r.json"
refused "a folder as the body" 1 image "$W" "$OUT/r.json"
refused "standard input as the body" 1 image - "$OUT/r.json"
refused "standard input by another name" 1 image /dev/stdin "$OUT/r.json"
refused "and by a third" 1 image /dev/fd/0 "$OUT/r.json"
refused "a folder for the answer" 1 image "$W/body.json" "$OUT"
refused "an answer in a folder that is not there" 1 image "$W/body.json" "$W/none/r.json"
refused "a device for the answer" 1 image "$W/body.json" /dev/null
cp "$W/body.json" "$W/same.json"; refused "one file as both" 1 image "$W/same.json" "$W/same.json"; is "image: and leaves that file alone" "$(cat "$W/same.json" 2>&1)" '{"n":1}'
is "image: nothing was written for a refused call" "$(ls -A "$OUT")" ""
# whatever is there under the name of the answer stays as it is, whether the call could work or not
echo "mine" > "$W/mine"; cp "$KF" "$W/key.copy"
for body in "$W/body.json" "$W/none.json"; do
  for f in "$W/mine" "$KF"; do
    refused "a file that exists, ${f##*/} (body: ${body##*/})" 1 image "$body" "$f"; has "image: says that it must not exist yet" "$out" "already exists"
  done
  ln -s "$W/mine" "$OUT/link"; ln -s "$W/none" "$OUT/dangling"; mkfifo "$OUT/pipe"; mkdir "$OUT/folder"
  for f in link dangling pipe folder; do refused "a $f that exists (body: ${body##*/})" 1 image "$body" "$OUT/$f"; done
  is "image: they are all still there" "$(ls -A "$OUT" | tr '\n' ' ')" "dangling folder link pipe "; rm -r "$OUT"/*
done
is "image: the file is unchanged" "$(cat "$W/mine")" "mine"; is "image: the stored key is unchanged" "$(cat "$KF")" "$(cat "$W/key.copy")"
clean PATH="$W/net:/usr/bin:/bin" ORCA_GUIDE_KEY_STORE=file OPENAI_API_KEY='not a key' bash "$K" image "$W/body.json" "$W/mine" > /dev/null 2>&1
is "image: nor does a call without a key change it" "$(cat "$W/mine")" "mine"
refused "a pasted key" 2 image "$OTHER"; hasnot "image: a pasted key is not repeated" "$out" "$OTHER"
is "image: nothing was sent for a refused call" "$(cat "$W/http/seen")" ""; is "image: nor written" "$(ls -A "$OUT")" ""
(cd "$OUT" && cp "$W/body.json" ./-b.json && k "$F" image -b.json -r.json > /dev/null 2>&1); is "image: names that start with a hyphen are files" "$(cat "$OUT/-r.json" 2>/dev/null)" "$PICTURE"
for c in "header" "request /v1/models"; do
  out="$(k "$F" $c 2>&1)"; is "${c%% *}: the command is gone" "$?" 2; hasnot "${c%% *}: no key is printed" "$out" "$DUMMY"
done
# the example in mcp-and-media.md, run as written against the stand-in
mkdir -p "$W/doc/.orca" "$W/docbin"; cp "$K" "$W/doc/.orca/"
awk '/^```sh$/ { b = ""; on = 1; next } /^```$/ { if (on && b ~ /openai-key.sh image/) printf "%s", b; on = 0 } on { b = b $0 "\n" }' "$TPL/.orca/mcp-and-media.md" > "$W/doc/example.sh"
printf '#!/bin/bash\n[ "$*" = -d ] && exec /usr/bin/mktemp -d "%s/doc.XXXXXX"\nexec /usr/bin/mktemp "$@"\n' "$W/tmp" > "$W/docbin/mktemp"; chmod +x "$W/docbin/mktemp"
example() { (cd "$W/doc" && clean PATH="$W/docbin:$W/net:/usr/bin:/bin:/opt/homebrew/bin" ORCA_GUIDE_KEY_STORE=file bash example.sh 2>&1); }
if command -v jq > /dev/null 2>&1; then
  out="$(example)"
  is "example: makes the picture" "$(cat "$W/tmp"/doc.*/image.png 2>/dev/null)" "a picture"
  has "example: names it" "$out" "$(ls "$W/tmp"/doc.*/image.png 2>/dev/null || echo none)"
  has "example: sends the prompt as JSON" "$(tail -20 "$W/http/last" | jq -r '.prompt? // empty' 2>/dev/null || sed -n '/^{/,$p' "$W/http/last")" "bicycle"
  for body in '{"data":[]}' '{"data":[{"b64_json":null}]}' '{"data":[{"b64_json":""}]}' '{"data":[{"url":"x"}]}' 'null' '' 'not JSON' '{"data":[{"b64_json":"no*base64"}]}'; do
    rm -rf "$W/tmp"/doc.*; says 200 "$body"; out="$(example)"; rc=$?
    [ "$rc" -ne 0 ] && ok "example, no picture in [$body]: fails" || no "example, no picture in [$body]: fails"
    hasnot "example, no picture in [$body]: names no picture" "$out" "image.png"
  done
  rm -rf "$W/tmp"/doc.*
  says 401 '{"error":{"message":"Incorrect API key provided: sk-proj-***HIJ.","code":"invalid_api_key"}}'
  out="$(example)"
  has "example: an error is named by status and code" "$out" "HTTP 401, invalid_api_key"
  hasnot "example: the error text is not shown" "$out" "Incorrect"
  is "example: only the body is left after an error" "$(ls -A "$W/tmp"/doc.*)" "body.json"
else
  echo "SKIP example: jq is not installed"
fi
says 200 "$PICTURE"

# ================================================================ suggested commands can be pasted
ODD="$W/a \$HOME b"; mkdir -p "$ODD/orca-delegation-guide"; cp "$K" "$ODD/openai-key.sh"
out="$(env -i HOME="$W/home" XDG_CONFIG_HOME="$ODD" PATH=/usr/bin:/bin ORCA_GUIDE_KEY_STORE=file bash "$ODD/openai-key.sh" status 2>&1)"
cmd="$(printf '%s\n' "$out" | sed -n 's/^[^`]*`\(.*\) set` would.*/\1/p')"; eval "words=($cmd)" 2> /dev/null
is "pasted: the script's own path is one word" "${words[0]:-}" "$ODD/openai-key.sh"
echo "$DUMMY" > "$ODD/orca-delegation-guide/openai-api-key"; chmod 644 "$ODD/orca-delegation-guide/openai-api-key"
out="$(env -i HOME="$W/home" XDG_CONFIG_HOME="$ODD" PATH=/usr/bin:/bin ORCA_GUIDE_KEY_STORE=file bash "$K" status 2>&1)"
cmd="$(printf '%s\n' "$out" | sed -n 's/.*Fix: \(chmod 600 .*\)$/\1/p')"; eval "$cmd" 2> /dev/null
is "pasted: the chmod command works" "$(ls -l "$ODD/orca-delegation-guide/openai-api-key" | cut -c1-10)" "-rw-------"

# ================================================================ plain file: who can read it, and links
KD="$W/cfg/orca-delegation-guide"
# denied <name> <text>: status, test and image all refuse, say why, and send nothing
denied() {
  local c
  : > "$W/http/seen"
  for c in status "test" "image $W/body.json $W/resp.json"; do
    out="$(k "$F" $c 2>&1)"; rc=$?
    is "$1: ${c%% *} exits 1" "$rc" 1; has "$1: ${c%% *} says why" "$out" "$2"
  done
  is "$1: nothing is sent" "$(cat "$W/http/seen")" ""
}
chmod 640 "$KF"; denied "loose file" 'other accounts on this machine can read that file. Fix: chmod 600'
has "loose file: status starts as check.sh expects" "$(k "$F" status 2>/dev/null | head -1)" "What is kept in $KF"
chmod 600 "$KF"; mv "$KF" "$W/target"; ln -s "$W/target" "$KF"
denied "linked file" "It is a link"
out="$(k "$F" remove 2>&1)"; is "linked file: remove exits 1" "$?" 1; has "linked file: remove says why" "$out" "Delete the link and the file it leads to"
rm "$KF"; mv "$W/target" "$KF"
mv "$KD" "$W/elsedir"; ln -s "$W/elsedir" "$KD"; chmod 755 "$W/elsedir"
denied "linked folder" "is a link"
out="$(printf '%s\n' "$OTHER" | k "$F" set 2>&1)"; is "linked folder: set exits 1" "$?" 1; has "linked folder: set says why" "$out" "Replace it with a real folder"
is "linked folder: the key behind it is unchanged" "$(cat "$W/elsedir/openai-api-key")" "$DUMMY"
is "linked folder: its mode is unchanged" "$(ls -ld "$W/elsedir" | cut -c1-10)" "drwxr-xr-x"
out="$(k "$F" remove 2>&1)"; is "linked folder: remove exits 1" "$?" 1
[ -f "$W/elsedir/openai-api-key" ] && ok "linked folder: nothing behind it was deleted" || no "linked folder: nothing behind it was deleted"
rm "$KD"; mv "$W/elsedir" "$KD"; chmod 700 "$KD"
# a drive that does not keep permissions, as under /mnt/c in WSL
printf '#!/bin/bash\n/bin/ls "$@" | sed "s/^\\([-d]\\)rw[-x]------/\\1rwxrwxrwx/"\n' > "$W/fake/ls"; chmod +x "$W/fake/ls"
out="$(printf '%s\n' "$OTHER" | fk bash "$K" set 2>&1)"; rc=$?; rm "$W/fake/ls"
is "no permissions: set exits 1" "$rc" 1; has "no permissions: set says why" "$out" "does not keep file permissions"
is "no permissions: the old key is unchanged" "$(cat "$KF")" "$DUMMY"
is "no permissions: no other file is left" "$(ls -A "$KD")" "openai-api-key"
# interrupted between writing the new file and moving it into place
printf '#!/bin/bash\nkill -TERM $PPID; exit 1\n' > "$W/fake/mv"; chmod +x "$W/fake/mv"
out="$(printf '%s\n' "$OTHER" | fk bash "$K" set 2>&1)"; rc=$?; rm "$W/fake/mv"
is "interrupted: set exits 1" "$rc" 1; has "interrupted: says the old key is unchanged" "$out" "A key that was there before is unchanged"
is "interrupted: and it is" "$(cat "$KF")" "$DUMMY"
is "interrupted: no second copy is left" "$(ls -A "$KD")" "openai-api-key"

# ================================================================ remove
# the new file of a `set` that is still running is left alone, and said to be there
echo "$OTHER" > "$KD/.openai-api-key.$SERVER.AbCdEf"
out="$(k "$F" remove 2>&1)"; is "remove, during a set: exits 1" "$?" 1; has "remove, during a set: says so" "$out" 'Another `set` is writing a key there now'
[ -e "$KD/.openai-api-key.$SERVER.AbCdEf" ] && ok "remove, during a set: its file is left alone" || no "remove, during a set: its file is left alone"
rm "$KD/.openai-api-key.$SERVER.AbCdEf"; printf '%s\n' "$DUMMY" | k "$F" set > /dev/null 2>&1
# what a killed `set` left behind goes too, or is reported
for left in ".openai-api-key.$DEAD.AbCdEf"; do
  rm -f "$KF"; echo "$OTHER" > "$KD/$left"; chmod 500 "$KD"
  out="$(k "$F" remove 2>&1)"; is "remove, leftover that cannot go: exits 1" "$?" 1; has "remove, leftover that cannot go: is named" "$out" "$left could not be deleted"
  hasnot "remove, leftover that cannot go: not 'nothing found'" "$out" "No stored key was found"
  chmod 700 "$KD"; out="$(k "$F" remove 2>&1)"; is "remove, leftover: exits 0" "$?" 0; is "remove, leftover: nothing is left" "$(ls -A "$KD")" ""
  has "remove, leftover: says that it removed something" "$out" "Removed the key"
done
# what this version does not write under exactly that name is left alone unread, named, and makes remove fail
soon() { clean PATH="$W/net:/usr/bin:/bin" "$@" perl -e 'alarm 10; exec @ARGV' bash "$K" remove 2>&1; }
others="$(printf '%s\n' .openai-api-key.backup .openai-api-key.AbCdEf .openai-api-key.12.notes .openai-api-key.x.AbCdEf .openai-api-key.$DEAD.AbCdEf.old openai-api-key.txt ".openai-api-key.$DEAD.LinkTo" ".openai-api-key.$DEAD.PipeTo" ".openai-api-key.$DEAD.Folder" | sort)"
echo "$OTHER" > "$W/target"
printf '%s\n' "$others" | while IFS= read -r f; do
  case "$f" in *LinkTo) ln -s "$W/target" "$KD/$f" ;; *PipeTo) mkfifo "$KD/$f" ;; *Folder) mkdir "$KD/$f" ;; *) echo "$OTHER" > "$KD/$f" ;; esac
done
for stored in no yes; do
  [ "$stored" = no ] || printf '%s\n' "$DUMMY" | k "$F" set > /dev/null 2>&1
  n="remove, similar names (key stored: $stored)"; out="$(soon ORCA_GUIDE_KEY_STORE=file)"
  is "$n: exits 1" "$?" 1; is "$n: they are all left alone" "$(ls -A "$KD" | sort)" "$others"; has "$n: says that they may hold a key" "$out" "may hold a key"
  hasnot "$n: does not say that nothing was found" "$out" "No stored key was found"; hasnot "$n: shows nothing from them" "$out" "$OTHER"
  while IFS= read -r f; do has "$n: names $f" "$out" "$KD/$f"; done <<EOF
$others
EOF
  case "$stored" in yes) has "$n: says that the key was removed" "$out" "Removed the key kept in" ;; *) hasnot "$n: claims no removal" "$out" "Removed" ;; esac
done
is "remove, similar names: a link's target is unchanged" "$(cat "$W/target")" "$OTHER"
rm -r "$KD"/.openai* "$KD"/openai*
printf '%s\n' "$DUMMY" | k "$F" set > /dev/null 2>&1
out="$(k "$F" remove 2>&1)"; has "remove: says what it removed" "$out" "Removed the key kept in $W/cfg"
k "$F" status > /dev/null 2>&1; is "remove: status is 1 afterwards" "$?" 1
has "remove: nothing left to remove" "$(k "$F" remove 2>&1)" "No stored key was found."
out="$(k "$F" image "$W/body.json" "$W/resp.json" 2>&1)"; rc=$?
is "image: no key exits 1" "$rc" 1; has "image: no key message" "$out" "Run:"
out="$(k "$F" test 2>&1)"; is "test: no key exits 1" "$?" 1

# ================================================================ macOS Keychain (real, own item name)
if [ "$(/usr/bin/uname -s)" = Darwin ]; then
  # The Keychain is found through the real home directory; the file path stays in the sandbox.
  KC="HOME=$HOME"
  security delete-generic-password -a openai-api-key -s orca-delegation-guide-selftest > /dev/null 2>&1
  out="$(k "$KC" status 2>&1)"; rc=$?
  is "keychain: nothing stored exits 1" "$rc" 1
  has "keychain: chosen by default on a Mac" "$out" 'would keep it in the macOS Keychain, as the item "orca-delegation-guide-selftest"'
  out="$(printf '%s\n' "$DUMMY" | k "$KC" set 2>&1)"; rc=$?
  is "keychain: set exits 0" "$rc" 0; has "keychain: set says where" "$out" "The key is now kept in the macOS Keychain"
  is "keychain: the item holds the key" "$(security find-generic-password -a openai-api-key -s orca-delegation-guide-selftest -w 2>/dev/null)" "$DUMMY"
  [ ! -e "$W/cfg/orca-delegation-guide/openai-api-key" ] && ok "keychain: no plain file was written" || no "keychain: no plain file was written"
  is "keychain: image sends the key" "$(sends "$KC")" "Bearer $DUMMY"
  has "keychain: status" "$(k "$KC" status 2>&1)" "available in the macOS Keychain"
  printf '%s\n' "$OTHER" | k "$KC" set > /dev/null 2>&1
  is "keychain: set replaces" "$(sends "$KC")" "Bearer $OTHER"
  has "keychain: test through the stand-in" "$(k "$KC" test 2>&1)" "OpenAI accepts the key."
  has "keychain: remove" "$(k "$KC" remove 2>&1)" "Removed the key kept in the macOS Keychain"
  security find-generic-password -a openai-api-key -s orca-delegation-guide-selftest -w > /dev/null 2>&1
  is "keychain: the item is gone" "$?" 44
  # a Keychain that is locked is neither empty nor passed over
  mkdir -p "$W/mac"; printf '#!/bin/bash\nexit 36\n' > "$W/mac/security"; chmod +x "$W/mac/security"
  printf '%s\n' "$OTHER" | k "$F" set > /dev/null 2>&1; : > "$W/http/seen"
  ml() { clean PATH="$W/mac:$W/net:/usr/bin:/bin" bash "$K" "$@" 2>&1; }
  out="$(ml status)"; is "keychain: locked, status exits 1" "$?" 1; has "keychain: locked, status says so" "$out" "The Keychain is locked"
  ml image "$W/body.json" "$W/resp.json" > /dev/null; is "keychain: locked, image exits 1" "$?" 1; is "keychain: locked, no older key is sent" "$(seen)" ""
  out="$(ml remove)"; is "keychain: locked, remove exits 1" "$?" 1; has "keychain: locked, remove says so" "$out" "Could not remove the key kept in the macOS Keychain"
  hasnot "keychain: locked is not 'nothing found'" "$out" "No stored key was found"
  k "$F" remove > /dev/null 2>&1
  # a second copy in another keychain is not called removed
  mkdir -p "$W/mac2"; printf '#!/bin/bash\nexit 0\n' > "$W/mac2/security"; chmod +x "$W/mac2/security"
  out="$(clean PATH="$W/mac2:/usr/bin:/bin" bash "$K" remove 2>&1)"; is "keychain: a copy that remains exits 1" "$?" 1
  has "keychain: a copy that remains is reported" "$out" "another keychain on this Mac holds one too"
  # a Keychain that cannot store must not fall back to a plain file by itself
  out="$(printf '%s\n' "$DUMMY" | env -i HOME="$HOME" XDG_CONFIG_HOME="$W/cfg" PATH="$W/mac:/usr/bin:/bin" ORCA_GUIDE_KEY_SERVICE=orca-delegation-guide-selftest bash "$K" set 2>&1)"; rc=$?
  is "keychain: a failing store exits 1" "$rc" 1
  has "keychain: failure is the Keychain's" "$out" "could not store the key in the macOS Keychain"
  has "keychain: failure names the explicit way to use a file" "$out" "ORCA_GUIDE_KEY_STORE=file"
  [ ! -e "$W/cfg/orca-delegation-guide/openai-api-key" ] && ok "keychain: failure did not write a plain file" || no "keychain: failure did not write a plain file"
fi

# a read that gives the right value and then fails does not confirm a write
printf '#!/bin/bash\n[ "$1" = -i ] && { cat > /dev/null; exit 0; }\necho "%s"; exit 36\n' "$DUMMY" > "$W/fake/security"; chmod +x "$W/fake/security"
out="$(printf '%s\n' "$DUMMY" | clean PATH="$W/fake:/usr/bin:/bin" ORCA_GUIDE_KEY_STORE=keychain bash "$K" set 2>&1)"; rc=$?; rm "$W/fake/security"
is "failed read back: set exits 1" "$rc" 1; has "failed read back: set says so" "$out" "could not be read back"

# ================================================================ Linux: keyring through secret-tool (stand-in)
lx() { clean PATH="$W/bin:$W/net:/usr/bin:/bin" "$@" bash "$K" "${CMD[@]}"; }
CMD=(status); out="$(lx 2>&1)"
has "linux: keyring chosen when it answers" "$out" "would keep it in the desktop keyring"
CMD=(set); out="$(printf '%s\n' "$DUMMY" | lx 2>&1)"; rc=$?
is "linux: set exits 0" "$rc" 0; has "linux: set says where" "$out" "The key is now kept in the desktop keyring."
is "linux: the keyring holds the key, with no newline added" "$(cat "$W/ss"/*openai-api-key | od -c | tail -2 | head -1 | grep -c '\\n')" "0"
[ ! -e "$W/cfg/orca-delegation-guide/openai-api-key" ] && ok "linux: no plain file when the keyring works" || no "linux: no plain file when the keyring works"
CMD=(image "$W/body.json" "$W/resp.json"); : > "$W/http/seen"; lx > /dev/null 2>&1; is "linux: image sends the key" "$(seen)" "Bearer $DUMMY"
hasnot "linux: the key is on no command line" "$(cat "$W/ss/log")" "$DUMMY"
: > "$W/ss/log"; CMD=(status); lx > /dev/null 2>&1; is "linux: a read is one lookup" "$(grep -c '^lookup' "$W/ss/log")" "1"
touch "$W/ss/noisy"; CMD=(status); lx > /dev/null 2>&1; is "linux: a warning beside the key does no harm" "$?" 0; rm "$W/ss/noisy"
CMD=(remove); has "linux: remove" "$(lx 2>&1)" "Removed the key kept in the desktop keyring"
# no keyring: a plain file is written only when it is asked for by name
nk() { clean PATH="$W/linux:$W/net:/usr/bin:/bin" "$@" bash "$K" "${CMD[@]}"; }
no_plain_file "no secret-tool" nk 'The `secret-tool` command is not installed.'
if ! PATH=/usr/bin:/bin command -v timeout > /dev/null 2>&1; then
  cp "$W/bin/secret-tool" "$W/linux/"; no_plain_file "no timeout command" nk 'The `timeout` command is not installed.'; rm "$W/linux/secret-tool"
fi
touch "$W/ss/down"
no_plain_file "keyring down" lx "No keyring is running in this session."
CMD=(set); out="$(printf '%s\n' "$DUMMY" | lx ORCA_GUIDE_KEY_STORE=file 2>&1)"; rc=$?
is "linux: the file by name exits 0" "$rc" 0; has "linux: set says it is a plain file" "$out" "(it is not encrypted)"
CMD=(status); out="$(lx 2>&1)"; is "linux: an existing file is still read" "$?" 0
has "linux: status says the keyring was not looked in" "$out" "Could not look in the desktop keyring"
CMD=(image "$W/body.json" "$W/resp.json"); : > "$W/http/seen"; lx > /dev/null 2>&1; is "linux: image sends the key from the file" "$(seen)" "Bearer $DUMMY"
for c in "test" "image $W/body.json $W/resp.json"; do
  CMD=($c); lx > "$W/said" 2> "$W/noted"; is "linux: ${c%% *} with the file works" "$?" 0
  is "linux: ${c%% *} notes what was not looked in, as status does" "$(cat "$W/noted")" "$(CMD=(status); lx 2> /dev/null | sed -n 2p)"
  hasnot "linux: ${c%% *} notes it on standard error only" "$(cat "$W/said")" "Could not look"
done
CMD=("test"); is "linux: the result of test still comes first" "$(lx 2>&1 | head -1)" "OpenAI accepts the key."
CMD=(remove); out="$(lx 2>&1)"; is "linux: remove exits 1 when a store was not checked" "$?" 1
has "linux: remove still removes the file" "$out" "Removed the key kept in $KF"; has "linux: remove names what it did not check" "$out" "Could not check the desktop keyring"
has "linux: remove with nothing found but a store unchecked" "$(lx 2>&1)" "Could not check the desktop keyring"
hasnot "linux: that is not 'nothing found'" "$(lx 2>&1)" "No stored key was found"
rm "$W/ss/down"
# a keyring that fails is not passed over for an older key in the file, and is not called empty
CMD=(set); printf '%s\n' "$DUMMY" | lx > /dev/null 2>&1
keyring_fails() { # <name> <text>
  CMD=(set); printf '%s\n' "$OTHER" | lx ORCA_GUIDE_KEY_STORE=file > /dev/null 2>&1; : > "$W/http/seen"
  CMD=(status); out="$(lx 2>&1)"; is "$1: status exits 1" "$?" 1; has "$1: status says why" "$out" "$2"
  CMD=(image "$W/body.json" "$W/resp.json"); lx > /dev/null 2>&1; is "$1: image exits 1" "$?" 1; is "$1: no older key is sent" "$(seen)" ""
  CMD=(set); out="$(printf '%s\n' "$OTHER" | lx 2>&1)"; is "$1: set exits 1" "$?" 1; has "$1: set says why" "$out" "$2"
  CMD=(remove); out="$(lx 2>&1)"; is "$1: remove exits 1" "$?" 1; has "$1: remove says why" "$out" "$2"
  hasnot "$1: remove does not say 'nothing found'" "$out" "No stored key was found"; hasnot "$1: remove claims nothing for the keyring" "$out" "Removed the key kept in the desktop keyring"
}
touch "$W/ss/broken"; keyring_fails "keyring error" "refused the request"; CMD=(status); hasnot "keyring error: its own words are not repeated" "$(lx 2>&1)" "Remote peer"; rm "$W/ss/broken"
touch "$W/ss/odd"; keyring_fails "keyring, unknown answer" "an answer that this script does not know"; rm "$W/ss/odd"
printf '%s' "$OTHER" > "$W/ss/lines"; keyring_fails "keyring, failed lookup of several lines" "an answer that this script does not know"; rm "$W/ss/lines"
printf '%s' "$OTHER" > "$W/ss/two"; keyring_fails "keyring, value of two lines" "more than one line"; rm "$W/ss/two"
CMD=(remove); lx > /dev/null 2>&1; touch "$W/ss/mute"; keyring_fails "keyring, silent failed search" "refused the request"; rm "$W/ss/mute"
CMD=(set); printf '%s\n' "$DUMMY" | lx > /dev/null 2>&1
touch "$W/ss/locked"; keyring_fails "keyring locked" "it is probably locked"; rm "$W/ss/locked"
touch "$W/ss/hangs"
hx() { clean PATH="$W/quick:$W/bin:$W/net:/usr/bin:/bin" bash "$K" "$@" 2>&1; }
for c in status remove; do
  began=$SECONDS; out="$(hx $c)"; rc=$?; took=$((SECONDS - began))
  is "keyring hangs: $c exits 1" "$rc" 1; has "keyring hangs: $c says so" "$out" "did not answer within ten seconds"
  [ "$took" -lt 10 ] && ok "keyring hangs: $c gives up" || no "keyring hangs: $c gives up" "took $took s"
done
began=$SECONDS; out="$(printf '%s\n' "$OTHER" | hx set)"; rc=$?; took=$((SECONDS - began))
is "keyring hangs: set exits 1" "$rc" 1; has "keyring hangs: set says so" "$out" "did not answer within ten seconds"
[ "$took" -lt 10 ] && ok "keyring hangs: set gives up" || no "keyring hangs: set gives up" "took $took s"
rm "$W/ss/hangs"
# written, but not readable afterwards: not the same as a failed write
touch "$W/ss/locks"; CMD=(set); out="$(printf '%s\n' "$OTHER" | lx 2>&1)"; is "written but unverified: set exits 1" "$?" 1
has "written but unverified: set says the key was written" "$out" "the key was written in the desktop keyring, but it could not be read back"
rm -f "$W/ss/locks" "$W/ss/locked"; CMD=(remove); lx > /dev/null 2>&1

fi
# ================================================================ Windows from WSL (PowerShell stand-in: pwsh)
if [ "$PART" != windows ]; then
  :
elif command -v pwsh > /dev/null 2>&1; then
  WIN="$W/win"; PWSH="$(command -v pwsh)"; mkdir -p "$W/windows" "$W/notwindows" "$W/fulldisk" "$W/nowindows"
  # one stand-in answers as if it ran on Windows, one does not, one runs with a full disk
  cat > "$W/windows/powershell.exe" <<EOF
#!/bin/bash
script="\$(printf '%s' "\${@: -1}" | base64 -d | iconv -f UTF-16LE -t UTF-8 | sed 's/\[System\.Environment\]::OSVersion\.Platform/"Win32NT"/g')"
encoded="\$(printf '%s' "\$script" | iconv -f UTF-8 -t UTF-16LE | base64 | tr -d '\r\n')"
exec "$PWSH" -NoProfile -NonInteractive -EncodedCommand "\$encoded"
EOF
  printf '#!/bin/bash\nexec "%s" "$@"\n' "$PWSH" > "$W/notwindows/powershell.exe"
  sed 's/^exec/export DOTNET_EnableWriteXorExecute=0; ulimit -f 0; exec/' "$W/windows/powershell.exe" > "$W/fulldisk/powershell.exe"
  chmod +x "$W"/*/powershell.exe
  # w <folder with a stand-in> [env assignments]: runs CMD under WSL
  w() { local ps="$1"; shift; clean PATH="$W/$ps:$W/bin:$W/net:/usr/bin:/bin" WSL_DISTRO_NAME=Ubuntu LOCALAPPDATA="$WIN" "$@" bash "$K" "${CMD[@]}"; }
  wx() { w windows "$@"; }
  # PowerShell on a system that is not Windows is never taken for Windows protection
  CMD=(status); has "wsl: PowerShell that is not on Windows is passed over" "$(w notwindows 2>&1)" "would keep it in the desktop keyring"
  CMD=(set); out="$(printf '%s\n' "$DUMMY" | w notwindows ORCA_GUIDE_KEY_STORE=dpapi 2>&1)"; rc=$?
  is "wsl: asking for it by name off Windows is refused" "$rc" 1; has "wsl: refusal message" "$out" "found no place to store the key (asked for: dpapi)"
  # whatever the environment says
  out="$(printf '%s\n' "$DUMMY" | w notwindows OS=Windows_NT ORCA_GUIDE_SELFTEST_NOT_WINDOWS=1 ORCA_GUIDE_KEY_STORE=dpapi 2>&1)"; rc=$?
  is "wsl: the environment does not make it Windows" "$rc" 1; has "wsl: the reason" "$out" "is not running on Windows"
  [ ! -e "$WIN/orca-delegation-guide" ] && ok "wsl: nothing was written off Windows" || no "wsl: nothing was written off Windows"
  # PowerShell that starts and fails is not passed over for an older key in the file; one that cannot start is
  CMD=(set); printf '%s\n' "$OTHER" | wx ORCA_GUIDE_KEY_STORE=file > /dev/null 2>&1; : > "$W/http/seen"
  printf '#!/bin/bash\nexit 1\n' > "$W/nowindows/powershell.exe"; chmod +x "$W/nowindows/powershell.exe"
  CMD=(status); out="$(w nowindows 2>&1)"; is "wsl: PowerShell fails, status exits 1" "$?" 1; has "wsl: PowerShell fails, status says so" "$out" "did not finish as expected"
  CMD=(image "$W/body.json" "$W/resp.json"); w nowindows > /dev/null 2>&1; is "wsl: PowerShell fails, no older key is sent" "$(seen)" ""
  CMD=(remove); out="$(w nowindows 2>&1)"; is "wsl: PowerShell fails, remove exits 1" "$?" 1
  CMD=(set); printf '%s\n' "$OTHER" | wx ORCA_GUIDE_KEY_STORE=file > /dev/null 2>&1
  printf 'MZ\0\1' > "$W/nowindows/powershell.exe"
  CMD=(status); out="$(w nowindows 2>&1)"; is "wsl: PowerShell cannot start, the file is read" "$?" 0; has "wsl: PowerShell cannot start, status says so" "$out" "Could not look in Windows data protection. PowerShell was not found, or cannot be started"
  CMD=(remove); wx ORCA_GUIDE_KEY_STORE=file > /dev/null 2>&1
  # no Windows profile to write to: passed over too
  CMD=(status); has "wsl: no LOCALAPPDATA, so the keyring is next" "$(clean PATH="$W/windows:$W/bin:$W/net:/usr/bin:/bin" WSL_DISTRO_NAME=Ubuntu bash "$K" status 2>&1)" "would keep it in the desktop keyring"
  CMD=(status); out="$(wx 2>&1)"
  has "wsl: Windows store chosen ahead of the keyring" "$out" "would keep it in your Windows profile, encrypted"
  CMD=(set); out="$(printf '%s\n' "$DUMMY" | wx 2>&1)"; rc=$?
  is "wsl: set exits 0" "$rc" 0; has "wsl: set says where" "$out" "The key is now kept in your Windows profile"
  [ -s "$W/win/orca-delegation-guide/openai-api-key.dpapi" ] && ok "wsl: the protected file exists" || no "wsl: the protected file exists"
  is "wsl: the file does not hold the key in clear text" "$(grep -c "$DUMMY" "$W/win/orca-delegation-guide/openai-api-key.dpapi")" "0"
  CMD=(image "$W/body.json" "$W/resp.json"); : > "$W/http/seen"; wx > /dev/null 2>&1; is "wsl: image sends the key" "$(seen)" "Bearer $DUMMY"
  CMD=(test); has "wsl: test through the stand-in" "$(wx 2>&1)" "OpenAI accepts the key."
  CMD=(set); printf '%s\n' "$OTHER" | wx > /dev/null 2>&1
  CMD=(image "$W/body.json" "$W/resp.json"); : > "$W/http/seen"; wx > /dev/null 2>&1; is "wsl: set replaces" "$(seen)" "Bearer $OTHER"
  # the disk is full: the write fails and the old key stays
  before="$(cat "$WIN/orca-delegation-guide/openai-api-key.dpapi")"
  CMD=(set); printf '%s\n' "$DUMMY" | w fulldisk ORCA_GUIDE_KEY_STORE=dpapi > /dev/null 2>&1; is "wsl: a failed write exits 1" "$?" 1
  is "wsl: a failed write leaves the old key" "$(cat "$WIN/orca-delegation-guide/openai-api-key.dpapi")" "$before"
  CMD=(remove); has "wsl: remove" "$(wx 2>&1)" "Removed the key kept in your Windows profile"
  [ ! -e "$W/win/orca-delegation-guide/openai-api-key.dpapi" ] && ok "wsl: the protected file is gone" || no "wsl: the protected file is gone"
  is "wsl: and so is what a killed write left" "$(ls -A "$W/win/orca-delegation-guide")" ""
  # a write that is still running is left alone, and one that was killed goes
  D="$WIN/orca-delegation-guide"; echo x > "$D/openai-api-key.dpapi.$SERVER.new"
  CMD=(remove); out="$(wx 2>&1)"; is "wsl: remove during a set exits 1" "$?" 1; is "wsl: remove during a set leaves its file" "$(ls -A "$D")" "openai-api-key.dpapi.$SERVER.new"
  rm "$D"/*; echo x > "$D/openai-api-key.dpapi.$DEAD.new"
  out="$(wx 2>&1)"; is "wsl: remove of what a killed set left exits 0" "$?" 0; is "wsl: it is gone" "$(ls -A "$D")" ""
  # what this version does not write under exactly that name is left alone and named; a hidden key is not missed
  others="$(printf '%s\n' openai-api-key.dpapi.bak openai-api-key.txt openai-api-key.dpapi.x.new openai-api-key.dpapi.1.new.txt "openai-api-key.dpapi.$DEAD$DEAD.new" | sort)"
  printf '%s\n' "$others" | while IFS= read -r f; do case "$f" in *"$DEAD$DEAD"*) ln -s "$W/target" "$D/$f" ;; *) echo mine > "$D/$f" ;; esac; done
  out="$(wx 2>&1)"; is "wsl: similar names: remove exits 1" "$?" 1; hasnot "wsl: similar names: remove claims nothing" "$out" "Removed"
  has "wsl: similar names: remove says that they may hold a key" "$out" "may hold a key"
  for f in $others; do has "wsl: similar names: remove names $f" "$out" "$D/$f"; done
  is "wsl: similar names: they are left alone" "$(ls -A "$D" | sort)" "$others"
  if command -v chflags > /dev/null 2>&1; then
    for f in openai-api-key.dpapi "openai-api-key.dpapi.$DEAD.new"; do
      echo x > "$D/$f"; chflags hidden "$D/$f"
      has "wsl: remove finds a hidden ${f##*.} file" "$(wx 2>&1)" "Removed the key"; is "wsl: remove deletes a hidden ${f##*.} file only" "$(ls -A "$D" | sort)" "$others"
    done
  fi
  rm -f "$D"/*
  ln -s "$W/target" "$D/openai-api-key.dpapi"; echo "mine" > "$W/target"
  out="$(wx 2>&1)"; is "wsl: a link in place of the key: remove exits 1" "$?" 1; [ -L "$D/openai-api-key.dpapi" ] && ok "wsl: a link in place of the key is left alone" || no "wsl: a link in place of the key is left alone"
  rm "$D"/*
  # something is in the way: the write fails and clears up after itself
  mkdir "$WIN/orca-delegation-guide/openai-api-key.dpapi"
  CMD=(set); out="$(printf '%s\n' "$DUMMY" | wx 2>&1)"; is "wsl: a write that cannot be put in place exits 1" "$?" 1
  has "wsl: it says so" "$out" "Windows could not encrypt the key or write the file"
  is "wsl: it leaves no other file" "$(ls -A "$WIN/orca-delegation-guide")" "openai-api-key.dpapi"
  rmdir "$WIN/orca-delegation-guide/openai-api-key.dpapi"
  # a damaged file reads as no key, not as an error dump
  mkdir -p "$W/win/orca-delegation-guide"; echo "not-a-protected-string" > "$W/win/orca-delegation-guide/openai-api-key.dpapi"
  CMD=(status); out="$(wx 2>&1)"; is "wsl: a damaged file reads as no key" "$?" 1; has "wsl: a damaged file is named as the reason" "$out" "could not decrypt the file"
  rm -f "$W/win/orca-delegation-guide/openai-api-key.dpapi"
  # a profile folder with brackets in its name is taken literally, not as a pattern
  WIN="$W/win/Dev[1]"; mkdir -p "$WIN" "$W/win/Dev1/orca-delegation-guide"; echo decoy > "$W/win/Dev1/orca-delegation-guide/openai-api-key.dpapi"
  CMD=(set); out="$(printf '%s\n' "$DUMMY" | wx 2>&1)"; is "wsl: set in a folder with brackets" "$?" 0
  [ -s "$WIN/orca-delegation-guide/openai-api-key.dpapi" ] && ok "wsl: the file is in the literal folder" || no "wsl: the file is in the literal folder"
  CMD=(image "$W/body.json" "$W/resp.json"); : > "$W/http/seen"; wx > /dev/null 2>&1; is "wsl: image sends the key from a folder with brackets" "$(seen)" "Bearer $DUMMY"
  CMD=(remove); wx > /dev/null 2>&1
  [ ! -e "$WIN/orca-delegation-guide/openai-api-key.dpapi" ] && ok "wsl: remove took the literal file" || no "wsl: remove took the literal file"
  is "wsl: the look-alike folder is untouched" "$(cat "$W/win/Dev1/orca-delegation-guide/openai-api-key.dpapi")" "decoy"
  WIN="$W/win"
  # PowerShell missing (interop switched off): falls to the keyring, then the file
  wn() { clean PATH="$W/bin:$W/net:/usr/bin:/bin" WSL_DISTRO_NAME=Ubuntu "$@" bash "$K" "${CMD[@]}"; }
  CMD=(status); has "wsl: without PowerShell the keyring is next" "$(wn 2>&1)" "would keep it in the desktop keyring"
  touch "$W/ss/down"; no_plain_file "wsl: without PowerShell or a keyring" wn "PowerShell was not found"; rm "$W/ss/down"
else
  echo "SKIP wsl: pwsh is not installed"
fi

if [ "$PART" = main ]; then
# ================================================================ typed at a terminal
rm -f "$W/resp.json"
python3 - "$K" "$W" "$DUMMY" <<'EOF' > "$W/tty.out" 2>&1
import os, pty, select, sys, time
script, w, key = sys.argv[1:4]
env = {"HOME": w + "/home", "XDG_CONFIG_HOME": w + "/cfg", "PATH": w + "/net:/usr/bin:/bin", "ORCA_GUIDE_KEY_STORE": "file"}
def run(args, feed=None):
    pid, fd = pty.fork()
    if pid == 0:
        os.execve("/bin/bash", ["bash", script] + args, env)
    out, sent, end = b"", False, time.time() + 20
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.2)
        if r:
            try: data = os.read(fd, 4096)
            except OSError: break
            if not data: break
            out += data
        if feed is not None and not sent and b"will not be shown" in out:
            time.sleep(0.3); os.write(fd, feed.encode() + b"\n"); sent = True
    _, status = os.waitpid(pid, 0)
    return out.decode(errors="replace"), os.waitstatus_to_exitcode(status)
o, rc = run(["set"], key)
print("SET_RC", rc); print("SET_PROMPTED", "will not be shown" in o); print("SET_ECHOED", key in o); print("SET_STORED", "The key is now kept" in o)
o, rc = run(["image", w + "/body.json", w + "/resp.json"])
print("IMAGE_RC", rc); print("IMAGE_LEAKED", key in o); print("IMAGE_ANSWERED", "The response is in" in o)
EOF
t="$(cat "$W/tty.out")"
has "terminal: set exits 0" "$t" "SET_RC 0"
has "terminal: set prompts" "$t" "SET_PROMPTED True"
has "terminal: the typed key is not shown" "$t" "SET_ECHOED False"
has "terminal: set stores" "$t" "SET_STORED True"
is "terminal: the typed key was stored" "$(cat "$W/cfg/orca-delegation-guide/openai-api-key" 2>/dev/null)" "$DUMMY"
has "terminal: image answers" "$t" "IMAGE_ANSWERED True"
has "terminal: image prints no key to a terminal" "$t" "IMAGE_LEAKED False"
has "terminal: image exits 0" "$t" "IMAGE_RC 0"

# ================================================================ nothing on a command line
grep -n 'add-generic-password' "$K" | grep -v 'printf' | grep -q . && no "no key in arguments: security is fed on standard input" || ok "no key in arguments: security is fed on standard input"
grep -nE '(curl|secret-tool|EncodedCommand).*(\$KEY|\$key|"\$1")' "$K" | grep -q . && no "no key in arguments: curl, secret-tool, PowerShell" || ok "no key in arguments: curl, secret-tool, PowerShell"

# ================================================================ what the documents say about the Keychain
has "documents: setup.md names the default keychain" "$(grep '^| macOS' "$TPL/.orca/setup.md")" "default keychain"
has "documents: so does the script" "$(k "$F" --help 2>&1)" "the default keychain"

has "documents: setup.md says what curl still uses" "$(cat "$TPL/.orca/setup.md")" "HTTPS_PROXY"
fi
[ ! -e "$W/stray" ] && ok "network: no request to any other address" || no "network: no request to any other address" "$(cat "$W/stray")"

kill "$SERVER" 2> /dev/null; wait "$SERVER" 2> /dev/null
echo "passed=$pass failed=$fail"
rm -rf "$W"
[ "$fail" -eq 0 ]
