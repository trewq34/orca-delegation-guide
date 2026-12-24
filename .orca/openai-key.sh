#!/usr/bin/env bash
# Keeps the OpenAI API key for the guide's image route in the operating system's
# own secret store, and makes images with it without showing it.
#
#   .orca/openai-key.sh set       store a key: asks for it without showing it,
#                                 or reads one line from a pipe
#   .orca/openai-key.sh status    say whether a key is available and where from;
#                                 never prints the key
#   .orca/openai-key.sh test      ask OpenAI whether it accepts the key (a free request)
#   .orca/openai-key.sh image <body.json> <response-file>
#                                 send the JSON file to OpenAI's image endpoint, which
#                                 costs money, and keep the answer if it worked;
#                                 <response-file> must not exist yet
#   .orca/openai-key.sh remove    delete the stored key
#
# Where the key is stored:
#
#   macOS                       the default keychain, which is the login keychain
#                               unless you have changed it
#   Windows (WSL or Git Bash)   a file in your Windows profile, encrypted for your
#                               Windows account by Windows data protection (DPAPI)
#   Linux with a keyring        the desktop keyring (GNOME Keyring, KWallet), through
#                               secret-tool
#   only if you ask for it      a file that only your account can read; not encrypted
#
# The first of these that works on the machine is used, except the plain file. To
# choose one yourself, set ORCA_GUIDE_KEY_STORE to keychain, dpapi, secret-service
# or file. A plain file that is already there is read without asking.
#
# If OPENAI_API_KEY is set in the environment, it is used instead of the stored key.
#
# The key is for image models only; GPT text models are used through Codex.
# It never appears on a command line: it is read from the terminal or a pipe, and
# passed to the store and to curl on standard input.

# This script handles a secret, so it is never traced, and nothing it assigns is
# exported. Unsetting the names it uses for the key drops any export flag they
# inherited (a function's local variable would otherwise keep that flag), and the
# key is taken out of the environment of the programs it runs. So is SSLKEYLOGFILE,
# which makes curl write down what is needed to decrypt a recorded connection.
set +x +a 2> /dev/null
set -u
unset KEY KEY_FROM ENV_KEY FOUND key reply body listed
ENV_KEY="${OPENAI_API_KEY:-}"
unset OPENAI_API_KEY SSLKEYLOGFILE

SERVICE="${ORCA_GUIDE_KEY_SERVICE:-orca-delegation-guide}"
ACCOUNT="openai-api-key"
CHOSEN_STORE="${ORCA_GUIDE_KEY_STORE:-}"
FILE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/orca-delegation-guide"
FILE="$FILE_DIR/openai-api-key"
API="https://api.openai.com/v1"
IMAGE_SECONDS=180

# Paths in the commands this script suggests are quoted for the shell.
quoted() { printf '%q' "$1"; }
ME="$(quoted "$0")"

die() { echo "openai-key: $*" >&2; exit 1; }
usage() { awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$0"; }

# The service name becomes one word of a `security` command, so it must be one word.
case "$SERVICE" in
  "" | *[!A-Za-z0-9._-]*) die "ORCA_GUIDE_KEY_SERVICE may hold only letters, digits, dots, hyphens and underscores" ;;
esac
case "$CHOSEN_STORE" in
  "" | keychain | dpapi | secret-service | file) ;;
  *) die "ORCA_GUIDE_KEY_STORE may be keychain, dpapi, secret-service or file, and only one of them. No store was read or changed" ;;
esac

# A key is one word of letters, digits, hyphens and underscores.
looks_like_key() {
  case "$1" in
    "" | *[!A-Za-z0-9_-]*) return 1 ;;
  esac
  [ "${#1}" -ge 20 ]
}

# mac, windows (WSL, Git Bash, Cygwin) or linux
os_kind() {
  case "$(uname -s)" in
    Darwin) echo mac ;;
    MINGW* | MSYS* | CYGWIN*) echo windows ;;
    *)
      if [ -n "${WSL_DISTRO_NAME:-}" ] || grep -qi microsoft /proc/version 2> /dev/null; then
        echo windows
      else
        echo linux
      fi
      ;;
  esac
}
# True where file modes mean what they say. Under Git Bash they are made up.
modes_are_real() {
  case "$(uname -s)" in
    MINGW* | MSYS* | CYGWIN*) return 1 ;;
  esac
  return 0
}

# ------------------------------------------------------------------ the stores
#
# Each store has four functions, named after it. They return
#   0  it worked (for _read: a value was found and is in FOUND)
#   1  the store answered, and nothing is stored there
#   2  this machine has no such store, or it is switched off
#   3  the store is there, but it failed, refused, or gave an unknown answer
# and for 2 and 3 they say why in WHY, in whole sentences of this script's own: what
# a program printed is never repeated.
#   _ready          can a key be written here?
#   _read
#   _write <key>
#   _remove         0 only when no copy of the key is left. It deletes only regular
#                   files whose names have exactly the form that _write uses. Files that
#                   merely start the same way go into LEFT_ALONE, unopened, one to a line
FOUND=""
WHY=""
LEFT_ALONE=""

# ------------------------------------------------------------- macOS Keychain

# No keychain is named, so `security` writes to the default keychain and looks in
# all those on the user's search list.
keychain_ready() {
  command -v security > /dev/null 2>&1 && return 0
  WHY="The \`security\` command was not found."
  return 2
}
# 44 is how `security` says that there is no such item.
keychain_result() {
  case "$1" in
    0) return 0 ;;
    44) return 1 ;;
  esac
  WHY="The Keychain is locked or refused the request."
  return 3
}
keychain_read() {
  keychain_ready || return
  FOUND="$(security find-generic-password -a "$ACCOUNT" -s "$SERVICE" -w 2> /dev/null)"
  keychain_result $?
}
# `security -i` reads its command from standard input, which keeps the key out of
# the process list. The key and the service name have been checked to be one word each.
keychain_write() {
  printf 'add-generic-password -U -a %s -s %s -w %s\n' "$ACCOUNT" "$SERVICE" "$1" | security -i > /dev/null 2>&1 && return 0
  WHY="The Keychain is locked or refused the request."
  return 3
}
keychain_remove() {
  keychain_ready || return
  security delete-generic-password -a "$ACCOUNT" -s "$SERVICE" > /dev/null 2>&1
  keychain_result $? || return
  security find-generic-password -a "$ACCOUNT" -s "$SERVICE" > /dev/null 2>&1
  keychain_result $?
  case $? in
    1) return 0 ;;
    0) WHY="One copy was deleted, but another keychain on this Mac holds one too. Run the same command again." ;;
  esac
  return 3
}

# ------------------------------------------- Windows data protection (DPAPI)

# ConvertFrom-SecureString encrypts with the signed-in Windows account, so the file
# can be read back only by that account on that computer. That is true on Windows
# only: elsewhere PowerShell merely encodes the text. So every script asks .NET, not
# the environment, whether this is Windows, and stops if it is not.
# Exit statuses: 4 no such file, 5 an error, 8 no profile folder, 9 not Windows.
dpapi_prelude='$ErrorActionPreference = "Stop"
trap { exit 5 }
if ([System.Environment]::OSVersion.Platform -ne "Win32NT") { exit 9 }
if (-not $env:LOCALAPPDATA) { exit 8 }
$dir = Join-Path $env:LOCALAPPDATA "orca-delegation-guide"
$file = Join-Path $dir "openai-api-key.dpapi"
function Read-Protected([string]$path) {
  $s = Get-Content -LiteralPath $path | ConvertTo-SecureString
  (New-Object System.Net.NetworkCredential("", $s)).Password
}
'
# Runs a PowerShell script after the lines above. It is passed encoded, so nothing in
# it needs quoting for two shells, and standard input stays free for the key.
powershell_run() {
  local ps encoded
  for ps in powershell.exe pwsh.exe \
    /mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe \
    /c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe ""; do
    command -v "$ps" > /dev/null 2>&1 && break
  done
  [ -n "$ps" ] || return 127
  encoded="$(printf '%s%s' "$dpapi_prelude" "$1" | iconv -f UTF-8 -t UTF-16LE 2> /dev/null | base64 | tr -d '\r\n')"
  [ -n "$encoded" ] || return 10
  "$ps" -NoProfile -NonInteractive -EncodedCommand "$encoded"
}
# dpapi_result <exit status> <what an error means>
dpapi_result() {
  case "$1" in
    0) return 0 ;;
    4) return 1 ;;
    8) WHY="Windows did not say where your profile folder is (LOCALAPPDATA is not set)." ;;
    9) WHY="The PowerShell that was found is not running on Windows, where alone it can encrypt the key." ;;
    10) WHY="The \`iconv\` and \`base64\` commands are needed, and one of them was not found." ;;
    126 | 127) WHY="PowerShell was not found, or cannot be started; under WSL, access to Windows programs may be switched off." ;;
    5)
      WHY="$2"
      return 3
      ;;
    *)
      WHY="PowerShell was started but did not finish as expected."
      return 3
      ;;
  esac
  return 2
}
dpapi_ready() {
  powershell_run '' < /dev/null > /dev/null 2>&1
  dpapi_result $? "PowerShell reported an error."
}
dpapi_read() {
  FOUND="$(powershell_run '
if (-not (Test-Path -LiteralPath $file)) { exit 4 }
[Console]::Out.Write((Read-Protected $file))
' < /dev/null 2> /dev/null)"
  dpapi_result $? "Windows could not decrypt the file. It is damaged, or it was written by another Windows account."
}
# The new file is written beside the old one and read back before it takes its
# place, so a write that fails or is cut short leaves the old key as it was. Its name
# holds the number of the process that is writing it.
dpapi_write() {
  printf '%s\n' "$1" | powershell_run '
$k = @($input)[0]
if (-not $k) { $k = [Console]::In.ReadLine() }
$k = ([string]$k).Trim()
[System.IO.Directory]::CreateDirectory($dir) | Out-Null
$new = "$file.$PID.new"
try {
  ConvertTo-SecureString -String $k -AsPlainText -Force | ConvertFrom-SecureString | Set-Content -LiteralPath $new -Encoding ASCII
  if ((Read-Protected $new) -cne $k) { throw "read back something else" }
  if (Test-Path -LiteralPath $file) { [System.IO.File]::Replace($new, $file, [NullString]::Value) }
  else { [System.IO.File]::Move($new, $file) }
} finally {
  if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new -Force }
}
' > /dev/null 2>&1
  dpapi_result $? "Windows could not encrypt the key or write the file. A key that was there before is unchanged."
}
# Deletes the file, hidden or not, and what a `set` that was killed outright left
# beside it.
dpapi_remove() {
  local names rc
  names="$(powershell_run '
function Get-Entries { if (Test-Path -LiteralPath $dir) { Get-ChildItem -LiteralPath $dir -Force | Where-Object { $_.Name -like "openai-api-key*" } } }
function Test-Own($f) {
  $f.Name -match "^openai-api-key\.dpapi(\.[0-9]+\.new)?\z" -and -not $f.PSIsContainer -and
    -not ($f.Attributes -band [System.IO.FileAttributes]::ReparsePoint)
}
$own = @()
foreach ($f in @(Get-Entries)) { if (Test-Own $f) { $own += $f } else { [Console]::Out.WriteLine($f.FullName) } }
if ($own.Count -eq 0) { exit 4 }
foreach ($f in $own) {
  if ($f.Name -match "\.([0-9]+)\.new\z" -and (Get-Process -Id $Matches[1] -ErrorAction SilentlyContinue)) { throw "being written" }
  Remove-Item -LiteralPath $f.FullName -Force
}
if (@(Get-Entries | Where-Object { Test-Own $_ }).Count -ne 0) { throw "something is left" }
' < /dev/null 2> /dev/null)"
  rc=$?
  case "$rc:$names" in [045]:?*) LEFT_ALONE="$LEFT_ALONE"$'\n'${names//$'\r'/} ;; esac
  dpapi_result "$rc" "Windows could not delete every copy, or a \`set\` is still running."
}

# ------------------------------------------------------------- Linux keyring

# Ten seconds, then two more until a hard stop, so a keyring that is waiting for a
# window nobody can see does not hang the script.
keyring() { LC_ALL=C timeout -k 2 10 secret-tool "$@"; }

# keyring_problem <exit status> <what secret-tool printed>
keyring_problem() {
  WHY="The keyring refused the request or gave an answer that this script does not know."
  case "$1" in 124 | 137) WHY="The keyring did not answer within ten seconds; it may be waiting to be unlocked." ;; esac
  case "$2" in
    *"autolaunch D-Bus"* | *"dbus-launch"* | *"org.freedesktop.secrets was not provided"* | \
      *"Could not connect: No such file"* | *"Could not connect: Connection refused"*)
      WHY="No keyring is running in this session."
      return 2
      ;;
  esac
  return 3
}
# secret-tool gives the same silent answer, status 1, for a key that is not there and
# for one in a keyring that stayed locked. `search` tells them apart, because it also
# lists what is locked: only when it succeeds and lists nothing is there no key.
secret_service_read() {
  local errors said listed rc c
  for c in secret-tool timeout; do
    command -v "$c" > /dev/null 2>&1 && continue
    WHY="The \`$c\` command is not installed."
    return 2
  done
  if ! errors="$(mktemp 2> /dev/null)"; then
    WHY="A temporary file could not be made. Check that there is room in the folder for temporary files."
    return 3
  fi
  FOUND="$(keyring lookup service "$SERVICE" account "$ACCOUNT" 2> "$errors")"
  rc=$?
  said="$(cat "$errors")"
  rm -f "$errors"
  if [ "$rc" -eq 0 ]; then
    case "$FOUND" in *$'\n'*) ;; *) return 0 ;; esac
    FOUND=""
    WHY="The keyring holds more than one line there, which is not a key. Delete it with: secret-tool clear service $SERVICE account $ACCOUNT"
    return 3
  fi
  if [ "$rc" -ne 1 ] || [ -n "$FOUND$said" ]; then
    FOUND=""
    keyring_problem "$rc" "$said"
    return
  fi
  listed="$(keyring search service "$SERVICE" account "$ACCOUNT" 2>&1)"
  rc=$?
  if [ "$rc" -eq 0 ] && [ -z "$listed" ]; then return 1; fi
  keyring_problem "$rc" "$listed" || rc=$?
  case "$listed" in "[/"*) WHY="The keyring holds the key but did not hand it over; it is probably locked. Unlock it and try again." ;; esac
  return "$rc"
}
secret_service_ready() {
  secret_service_read
  case $? in 0 | 1) return 0 ;; 2) return 2 ;; esac
  return 3
}
secret_service_write() {
  local said
  said="$(printf '%s' "$1" | keyring store --label="OpenAI API key (Orca delegation guide)" \
    service "$SERVICE" account "$ACCOUNT" 2>&1 > /dev/null)" && return 0
  keyring_problem $? "$said"
  return 3
}
secret_service_remove() {
  secret_service_read || return
  keyring clear service "$SERVICE" account "$ACCOUNT" > /dev/null 2>&1
  secret_service_read
  case $? in
    1) return 0 ;;
    0) WHY="The keyring still holds it." ;;
  esac
  return 3
}

# ----------------------------------------------------------------- plain file

# True when the permission bits of a file keep everyone else out.
is_private() { [ "$(ls -ld "$1" 2> /dev/null | cut -c5-10)" = "------" ]; }

file_ready() { return 0; }
# Is there a file, and is it a real one in a real folder? Links are never followed:
# they could lead the key somewhere else, or bring in something that is not the key.
file_check() {
  if [ -L "$FILE_DIR" ]; then
    WHY="The folder $FILE_DIR is a link, which this script does not follow. Replace it with a real folder, then run: $ME set"
  elif [ -d "$FILE_DIR" ] && ! { [ -r "$FILE_DIR" ] && [ -x "$FILE_DIR" ]; }; then
    WHY="Your account cannot look inside the folder. Fix: chmod 700 $(quoted "$FILE_DIR")"
  elif [ -L "$FILE" ]; then
    WHY="It is a link, which this script does not follow. Delete the link and the file it leads to, then run: $ME set"
  elif [ ! -e "$FILE" ]; then
    return 1
  elif [ -f "$FILE" ]; then
    return 0
  else
    WHY="It is not a file. Move it away, then run: $ME set"
  fi
  return 3
}
file_read() {
  file_check || return
  if modes_are_real && [ ! -O "$FILE" ]; then
    WHY="The file belongs to another account. Use that account, or delete the file and run: $ME set"
  elif modes_are_real && ! is_private "$FILE"; then
    WHY="It is not safe there, because other accounts on this machine can read that file. Fix: chmod 600 $(quoted "$FILE")"
  elif FOUND="$(head -n 1 "$FILE" 2> /dev/null)"; then
    return 0
  else
    WHY="Your account cannot read the file. Fix: chmod 600 $(quoted "$FILE")"
  fi
  return 3
}
# The key is written to a new private file, which then takes the place of the old
# one in a single step. So it is never written into a file that others can read,
# and never through a link to somewhere else. The new file is deleted if anything
# goes wrong on the way, including an interruption. Its name holds the number of
# the process that is writing it.
file_write() {
  if [ -L "$FILE_DIR" ]; then
    file_check
    return 3
  fi
  (
    umask 077
    tmp=""
    trap '[ -z "$tmp" ] || rm -f "$tmp"' EXIT
    trap 'exit 1' HUP INT TERM
    mkdir -p "$FILE_DIR" && chmod 700 "$FILE_DIR" || exit 1
    if [ -d "$FILE" ] && [ ! -L "$FILE" ]; then exit 1; fi
    tmp="$(mktemp "$FILE_DIR/.openai-api-key.$$.XXXXXX")" || exit 1
    if modes_are_real && ! is_private "$tmp"; then exit 5; fi
    printf '%s\n' "$1" > "$tmp" && [ "$(head -n 1 "$tmp")" = "$1" ] || exit 1
    if [ -L "$FILE" ]; then rm -f "$FILE" || exit 1; fi
    mv -f "$tmp" "$FILE" || exit 1
    tmp=""
  ) 2> /dev/null
  case $? in
    0) return 0 ;;
    5) WHY="The folder is on a drive that does not keep file permissions, so other accounts could read the key there. Set XDG_CONFIG_HOME to a folder on another drive, such as one in your Linux home directory." ;;
    *) WHY="The file could not be written. A key that was there before is unchanged." ;;
  esac
  return 3
}
# Deletes the file and what a `set` that was killed outright left beside it, but not
# the new file of a `set` that is still running. The file itself comes last, so one that
# is put in place meanwhile is not missed.
file_remove() {
  local f none=1
  file_check
  [ $? -ne 3 ] || return 3
  for f in "$FILE_DIR"/.openai-api-key* "$FILE_DIR"/openai-api-key?* "$FILE"; do
    [ -e "$f" ] || [ -L "$f" ] || continue
    if [ "$f" != "$FILE" ]; then
      if ! [[ "${f##*/}" =~ ^\.openai-api-key\.([0-9]+)\.[A-Za-z0-9]{6}$ ]] || [ -L "$f" ] || [ ! -f "$f" ]; then
        LEFT_ALONE="$LEFT_ALONE"$'\n'"$f"
        continue
      fi
      if kill -0 "${BASH_REMATCH[1]}" 2> /dev/null; then
        WHY="Another \`set\` is writing a key there now, in $f. Try again when it has finished."
        return 3
      fi
    fi
    none=0
    rm -f "$f" 2> /dev/null
    if [ -e "$f" ] || [ -L "$f" ]; then
      WHY="$f could not be deleted. Check the permissions of its folder."
      return 3
    fi
  done
  return "$none"
}

# ------------------------------------------------------------ choosing a store

# The stores that can exist on this system, best first. Windows rarely has a
# keyring, so there one counts only if secret-tool, which writes to it, is installed.
candidate_stores() {
  if [ -n "$CHOSEN_STORE" ]; then
    echo "$CHOSEN_STORE"
    return 0
  fi
  case "$(os_kind)" in
    mac) echo "keychain file" ;;
    windows)
      if command -v secret-tool > /dev/null 2>&1; then echo "dpapi secret-service file"; else echo "dpapi file"; fi
      ;;
    *) echo "secret-service file" ;;
  esac
}
# Reads as the end of "the key is kept ..." and "a key is available ...".
store_name() {
  case "$1" in
    keychain) echo "in the macOS Keychain, as the item \"$SERVICE\"" ;;
    dpapi) echo "in your Windows profile, encrypted for your Windows account" ;;
    secret-service) echo "in the desktop keyring" ;;
    file)
      if modes_are_real; then
        echo "in $FILE, a file only your account can read (it is not encrypted)"
      else
        echo "in $FILE, protected only by that folder's Windows permissions (it is not encrypted)"
      fi
      ;;
    env) echo "in the OPENAI_API_KEY environment variable" ;;
  esac
}
# The same, for messages about a problem: the plain file is then not said to be private.
store_place() { if [ "$1" = file ]; then echo "in $FILE"; else store_name "$1"; fi; }
# The store itself, as the object of a sentence.
store_title() {
  case "$1" in
    keychain) echo "the macOS Keychain" ;;
    dpapi) echo "Windows data protection" ;;
    secret-service) echo "the desktop keyring" ;;
    file) echo "the plain file" ;;
  esac
}
# store_do ready|read|write|remove <store> [key]
store_do() {
  local rc
  FOUND=""
  WHY=""
  "${2//-/_}_$1" ${3+"$3"}
  rc=$?
  FOUND=${FOUND//[$'\r\n']/}
  return "$rc"
}

# Sets STORE to the store `set` writes to: the first one that works. The plain file
# is not encrypted, so it is only ever used when it was asked for by name. Returns 1
# when there is none, with the reasons in REASONS, one to a line. A store that fails
# is not silently swapped for another one.
STORE=""
REASONS=""
first_store() {
  local rc
  REASONS=""
  for STORE in $(candidate_stores); do
    if [ "$STORE" = file ] && [ "$CHOSEN_STORE" != file ]; then continue; fi
    store_do ready "$STORE"
    rc=$?
    [ "$rc" -ne 0 ] || return 0
    REASONS="$REASONS"$'\n'"Cannot use $(store_title "$STORE"). $WHY"
    [ "$rc" -eq 2 ] || return 1
  done
  return 1
}
how_to_use_the_file() { echo "To keep the key in a plain file that is not encrypted, run: ORCA_GUIDE_KEY_STORE=file $ME set"; }

# Sets KEY and KEY_FROM. Returns 1 when there is no key, 2 when something is there
# but is not a key, and 3 when a store failed, with the reason in WHY. For 2 and 3
# KEY is left empty, so it can never be sent, and no other store is tried: it could
# hold an older key. Stores this machine does not have are passed over and noted in
# SKIPPED.
KEY=""
KEY_FROM=""
SKIPPED=""
load_key() {
  if [ -n "$ENV_KEY" ]; then
    KEY_FROM=env
    looks_like_key "$ENV_KEY" || return 2
    KEY="$ENV_KEY"
    return 0
  fi
  for KEY_FROM in $(candidate_stores); do
    store_do read "$KEY_FROM"
    case $? in
      0)
        looks_like_key "$FOUND" || return 2
        KEY="$FOUND"
        return 0
        ;;
      1) ;;
      2) SKIPPED="$SKIPPED"$'\n'"Could not look in $(store_title "$KEY_FROM"). $WHY" ;;
      *) return 3 ;;
    esac
  done
  return 1
}
# Stops with the right message when no usable key was loaded.
need_key() {
  load_key
  case "$?:$KEY_FROM" in
    0:*) return 0 ;;
    2:env) die "OPENAI_API_KEY holds something that is not an API key, so it was not used. Correct it, or unset it to use the stored key" ;;
    2:*) die "what is kept $(store_name "$KEY_FROM") is not an API key, so it was not used. Store a key with: $ME set" ;;
    3:*) die "what is kept $(store_place "$KEY_FROM") cannot be used. $WHY" ;;
    *) die "no OpenAI API key is stored. Run: $ME set$SKIPPED" ;;
  esac
}

# When the key came from a store although a better one could not be looked in, says so
# as `status` does.
note_skipped() { [ -z "$SKIPPED" ] || echo "${SKIPPED#?}" >&2; }

# --------------------------------------------------------------- calling OpenAI

# Older versions of curl do not read a header from standard input; they would send
# the request without the key. Prints what is wrong with curl, or nothing.
curl_problem() {
  local version major minor
  if ! command -v curl > /dev/null 2>&1; then
    echo "curl is not installed"
    return
  fi
  version="$(curl -q --version 2> /dev/null < /dev/null | awk 'NR == 1 && $1 == "curl" { print $2 }')"
  major="${version%%.*}"
  minor="${version#*.}"
  minor="${minor%%.*}"
  case "$major$minor" in
    "" | *[!0-9]*) echo "curl did not say which version it is, and this script needs 7.55.0 or newer" ;;
    *)
      if [ "$major" -lt 7 ] || { [ "$major" -eq 7 ] && [ "$minor" -lt 55 ]; }; then
        echo "curl $version is too old; this script needs 7.55.0 or newer"
      fi
      ;;
  esac
}
# api_curl <seconds> <endpoint> [curl options]. -q comes first: it stops curl reading a
# personal .curlrc, which could log the header. curl's own messages are dropped.
api_curl() {
  local seconds="$1" endpoint="$2"
  shift 2
  printf 'Authorization: Bearer %s\n' "$KEY" |
    curl -q -H @- -sS --proto "=https" --max-time "$seconds" "$@" "$API/$endpoint" 2> /dev/null
}

# ---------------------------------------------------------------- the commands

cmd_set() {
  local key
  if [ -t 0 ]; then
    printf 'Paste the OpenAI API key and press Return (it will not be shown): ' >&2
    IFS= read -rs key || true
    printf '\n' >&2
  else
    IFS= read -r key || true
  fi
  key="$(printf '%s' "$key" | tr -d ' \t\r\n')"
  [ -n "$key" ] || die "no key was given; nothing was changed"
  case "$key" in
    *[!A-Za-z0-9_-]*) die "that does not look like an API key: it holds characters a key never has. Nothing was changed" ;;
  esac
  looks_like_key "$key" || die "that is too short to be an API key. Nothing was changed"

  first_store ||
    die "found no place to store the key (asked for: ${CHOSEN_STORE:-any}). Nothing was changed.$REASONS"$'\n'"$(how_to_use_the_file)"
  if ! store_do write "$STORE" "$key"; then
    [ "$STORE" = file ] || WHY="$WHY"$'\n'"$(how_to_use_the_file)"
    die "could not store the key $(store_place "$STORE"). $WHY"
  fi
  if ! store_do read "$STORE" || [ "$FOUND" != "$key" ]; then
    die "the key was written $(store_place "$STORE"), but it could not be read back, so it may not work. ${WHY:+$WHY }A key that was there before may already be replaced. See what is there now with: $ME status"
  fi
  echo "The key is now kept $(store_name "$STORE")."
  case "$key" in
    sk-*) ;;
    *) echo "Note: OpenAI keys start with \"sk-\" and this one does not. Check it with: $ME test" ;;
  esac
  if [ -n "$ENV_KEY" ]; then
    echo "Note: OPENAI_API_KEY is set in this environment and is used instead of the stored key."
  fi
}

cmd_status() {
  load_key
  case $? in
    0)
      echo "An OpenAI API key is available $(store_name "$KEY_FROM").$SKIPPED"
      return 0
      ;;
    2) echo "What is kept $(store_name "$KEY_FROM") is not an API key, so it is not used." ;;
    3) echo "What is kept $(store_place "$KEY_FROM") cannot be used. $WHY" ;;
    *)
      if first_store; then
        echo "No OpenAI API key is stored. \`$ME set\` would keep it $(store_name "$STORE").$SKIPPED"
      else
        echo "No OpenAI API key is stored.$REASONS"
        how_to_use_the_file
      fi
      ;;
  esac
  return 1
}

# Prints OpenAI's error code from the body in a file, but only if the code is one of
# these. Everything else in an error is the server's own text, which can repeat part of
# the key. The pattern follows the body from its start to the `code` of `error` itself.
known_error_code() {
  local code before=' *\{ *"error" *: *\{( *"[^"]*" *: *("([^"\\]|\\.)*"|[^]["{},]*) *,)* *"code" *: *'
  for code in invalid_api_key insufficient_quota billing_hard_limit_reached rate_limit_exceeded \
    model_not_found content_policy_violation moderation_blocked; do
    if tr '\r\n\t' '   ' < "$1" 2> /dev/null | grep -qE "^$before\"$code\" *[,}]"; then
      echo "$code"
      return
    fi
  done
}

# The answer goes to a private file beside <response-file> and takes its place only
# when all of it arrived and OpenAI reported success. It never replaces anything: that
# private file is the only one this command deletes.
PART=""
# Deletes the private file, and says so if that does not work.
drop_part() {
  local part="$PART"
  PART=""
  [ -n "$part" ] || return 0
  rm -f "$part" 2> /dev/null
  [ -e "$part" ] || return 0
  echo "openai-key: $part could not be deleted. Delete it yourself: an error text in it can repeat part of the key" >&2
  return 1
}
cmd_image() {
  local body="$1" response="$2" problem http failed code kept=" Nothing was kept"
  case "$body" in -*) body="./$body" ;; esac
  case "$response" in -*) response="./$response" ;; esac
  if [ -e "$response" ] || [ -L "$response" ]; then
    die "$response already exists, and \`image\` replaces nothing. Name a response file that does not exist yet. Nothing was sent"
  fi
  # Standard input by another name is not a file: the key travels there.
  case "$body" in /dev/* | /proc/*) body="" ;; esac
  [ -f "$body" ] && [ -r "$body" ] || die "the first argument of \`image\` must be a JSON file that can be read. Nothing was sent"
  need_key
  note_skipped
  problem="$(curl_problem)"
  [ -z "$problem" ] || die "$problem. Nothing was sent"
  trap drop_part EXIT
  trap 'exit 1' HUP INT TERM
  PART="$(mktemp "$(dirname "$response")/.openai-image.XXXXXX" 2> /dev/null)" ||
    die "cannot write in the folder of the response file. Nothing was sent"
  http="$(api_curl "$IMAGE_SECONDS" images/generations -H 'Content-Type: application/json' \
    --data-binary "@$body" -o "$PART" -w '%{http_code}')"
  failed=$?
  if [ "$failed" -eq 0 ] && [ "$http" = 200 ]; then
    # A second name for the same file: unlike a move, this fails if the name is taken.
    # If a folder has taken it meanwhile, the second name lands inside that folder; it
    # is taken out again, so that the answer is in one place only.
    ln -n "$PART" "$response" 2> /dev/null
    if [ -d "$response" ] && [ "$PART" -ef "$response/${PART##*/}" ]; then
      rm -f "$response/${PART##*/}" 2> /dev/null
    fi
    if [ ! "$PART" -ef "$response" ]; then
      body="$PART"
      PART=""
      die "the image was made, but $response could not be written, or something else has that name now. The answer is in $body"
    fi
    drop_part
    echo "The response is in $response"
    return 0
  fi
  code="$(known_error_code "$PART")"
  case "$failed" in
    0) problem="OpenAI did not make the image" ;;
    28) problem="OpenAI did not finish within $IMAGE_SECONDS seconds" ;;
    *) problem="the answer did not arrive, or not all of it" ;;
  esac
  drop_part || kept=""
  die "$problem (HTTP ${http:-000}${code:+, $code}).$kept"
}

# Exit status: 0 accepted, 2 rejected, 3 could not tell, 1 no key.
cmd_test() {
  local reply code body curl_status problem invalid=no restricted=no
  need_key
  problem="$(curl_problem)"
  if [ -n "$problem" ]; then
    echo "$problem, so the key was not tested."
    return 3
  fi
  reply="$(api_curl 20 models -w '\n%{http_code}')"
  curl_status=$?
  code="$(printf '%s\n' "$reply" | tail -n 1)"
  body="$(printf '%s\n' "$reply" | sed '$d')"
  # The body is never printed: OpenAI's error text repeats part of the key.
  if printf '%s' "$body" | grep -qE '"code"[[:space:]]*:[[:space:]]*"invalid_api_key"'; then invalid=yes; fi
  if printf '%s' "$body" | grep -qiE 'insufficient permissions|missing scopes'; then restricted=yes; fi

  if [ "$curl_status" -ne 0 ] || [ -z "$code" ] || [ "$code" = 000 ]; then
    echo "OpenAI could not be reached, so the key was not tested."
    return 3
  fi
  case "$code" in
    200)
      echo "OpenAI accepts the key."
      return 0
      ;;
    401 | 403)
      if [ "$invalid" = yes ]; then
        :
      elif [ "$restricted" = yes ]; then
        echo "OpenAI accepts the key. It is a restricted key that may not list models; make sure it is allowed to create images."
        return 0
      elif [ "$code" = 403 ]; then
        echo "OpenAI refused the request (HTTP 403) for a reason other than the key, such as a region it does not serve. The key was not tested."
        return 3
      fi
      echo "OpenAI rejected the key (HTTP $code)."
      return 2
      ;;
    429) echo "OpenAI answered with a rate limit, so the key was not tested. Try again in a minute." ;;
    *) echo "OpenAI answered HTTP $code, so the key was not tested." ;;
  esac
  return 3
}

# Ends with status 1 unless every store was checked, holds no key any more, and has
# nothing beside it that may hold one.
cmd_remove() {
  local s removed=0 left=0
  for s in $(candidate_stores); do
    store_do remove "$s"
    case $? in
      0)
        echo "Removed the key kept $(store_name "$s")."
        removed=1
        ;;
      1) ;;
      2)
        echo "Could not check $(store_title "$s"), so a key may still be kept there. $WHY" >&2
        left=1
        ;;
      *)
        echo "Could not remove the key kept $(store_place "$s"). $WHY" >&2
        left=1
        ;;
    esac
  done
  if [ "$removed" -eq 0 ] && [ "$left" -eq 0 ] && [ -z "$LEFT_ALONE" ]; then
    echo "No stored key was found."
  fi
  if [ "$left" -eq 1 ] && [ -z "$CHOSEN_STORE" ]; then
    echo "To deal with one store only, name it: ORCA_GUIDE_KEY_STORE=file $ME remove" >&2
  fi
  if [ -n "$LEFT_ALONE" ]; then
    echo "These were left alone, because this version of the script does not write files like them. Each may hold a key. Look at them, and delete them yourself if you do not need them:$LEFT_ALONE" >&2
  fi
  if [ -n "$ENV_KEY" ]; then
    echo "Note: OPENAI_API_KEY is still set in this environment; this script does not change it."
  fi
  [ "$left" -eq 0 ] && [ -z "$LEFT_ALONE" ]
}

case "$#:${1:-}" in
  1:set) cmd_set ;;
  1:status) cmd_status ;;
  1:test)
    cmd_test
    result=$?
    # After the result, whose first line others read.
    note_skipped
    exit "$result"
    ;;
  3:image) cmd_image "$2" "$3" ;;
  1:remove) cmd_remove ;;
  1:-h | 1:--help | 1:help) usage ;;
  1:image | [!1]:*)
    usage >&2
    exit 2
    ;;
  *)
    # The argument is not repeated: someone may have pasted a key here by mistake.
    echo "openai-key: that is not one of this script's commands (see --help). A key is never given as an argument." >&2
    exit 2
    ;;
esac
