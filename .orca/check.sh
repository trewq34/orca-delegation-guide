#!/usr/bin/env bash
# Checks this machine and a repository against what the Orca delegation guide expects.
#
#   .orca/check.sh [--fix] [--offline] [<repository-directory>]
#
# The directory is the current one unless you name another. Without --fix the check
# only looks: nothing is installed or changed. Every problem is printed with why it
# matters and how to fix it. Four levels are used:
#
#   MISSING   the guide does not work as written until this is fixed
#   LIMITED   the guide still works, with something reduced: a fallback model or route,
#             or less help from Orca
#   OPTIONAL  a local tool that some rows use to check their own output
#   UNKNOWN   the check could not find out, for example because a command it asked
#             failed. This is not a gap, and --fix changes nothing because of it
#
# The check uses the network for two things. --offline leaves out both:
#
#   - when an OpenAI API key is stored, or set in OPENAI_API_KEY, a plain run
#     makes one request to OpenAI with it, to see whether it is accepted (this is free)
#   - it asks Orca which models each agent offers, and Orca may ask the providers
#
# --fix applies the three fixes that are plain Orca commands, and nothing else:
#
#   - installs Orca's skills for the agents      (changes the whole machine)
#   - switches on Orca's agent status hooks      (changes the whole machine)
#   - adds the repository to Orca as a project
#
# Everything else needs the Orca app, a browser or a decision, and is only printed.
#
# Exit status: 0 when nothing is MISSING, 1 otherwise. It is also 1 when something the
# guide cannot work without is UNKNOWN, and when --fix tried a fix and could not confirm
# that it worked. Set-up steps: .orca/setup.md

# A key in the environment is for the key script alone. It is taken out of the
# environment here, before any other program is started, and nothing below is traced or
# exported by a setting this shell inherited.
set +x +a 2> /dev/null
set -u
unset env_key
env_key="${OPENAI_API_KEY:-}"
unset OPENAI_API_KEY
# With CDPATH set, `cd` can go to another folder of the same name, and prints where it went.
unset CDPATH

usage() { awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$0"; }

fix=0
offline=0
target=""
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help) usage; exit 0 ;;
    --fix) fix=1 ;;
    --offline) offline=1 ;;
    -*) echo "unknown option: $1     (see --help)" >&2; exit 2 ;;
    *)
      if [ -n "$target" ]; then echo "give one repository directory, not several" >&2; exit 2; fi
      target="$1"
      ;;
  esac
  shift
done
[ -n "$target" ] || target="."
[ -d "$target" ] || { echo "not a directory: $target" >&2; exit 2; }
# full_path DIRECTORY: its one real path, or a failure when it cannot be opened
full_path() { (cd "$1" 2> /dev/null && pwd -P); }
given="$target"
target="$(full_path "$given")" || { echo "cannot open the directory: $given     (check its permissions, then run this again)" >&2; exit 2; }
src="$(full_path "$(dirname "$0")")" || { echo "cannot open the directory this script is in: $(dirname "$0")     (check its permissions, then run this again)" >&2; exit 2; }

missing=0
limited=0
optional=0
unknown=0
unknown_needed=0
fixable=0
fixed=0
unconfirmed=0
fix_out=""

section() { printf '\n%s\n' "$1"; }
ok() { printf '  ok        %s\n' "$1"; }
note() { printf '            %s\n' "$1"; }

# Prints a command so that it can be pasted into a shell, whatever its words hold.
quoted() {
  local out
  out="$(printf '%q ' "$@")"
  printf '%s' "${out% }"
}

# report LEVEL "what" "why" "fix line" ["more fix lines" ...]
report() {
  local level="$1" what="$2" why="$3" first=1 line
  shift 3
  case "$level" in
    MISSING) missing=$((missing + 1)) ;;
    LIMITED) limited=$((limited + 1)) ;;
    OPTIONAL) optional=$((optional + 1)) ;;
  esac
  printf '  %-9s %s\n' "$level" "$what"
  [ -n "$why" ] && printf '            why: %s\n' "$why"
  for line in "$@"; do
    if [ "$first" -eq 1 ]; then
      printf '            fix: %s\n' "$line"
      first=0
    else
      printf '                 %s\n' "$line"
    fi
  done
}

# ask COMMAND...: runs a command that only looks. Its output goes into $answer and its
# error output into $trouble, which is for explaining a failure and nothing else: a
# command that worked may still print a warning there. $asked keeps the command for a
# message. Both outputs come back through one pipe, with a control character between them.
asked=""
answer=""
trouble=""
ask() {
  local both rc between=$'\036'
  asked="$(quoted "$@")"
  both="$({ trouble="$("$@" 2>&1 >&3 3>&-)"; } 3>&1; rc=$?; printf '%s' "$between$trouble"; exit "$rc")"
  rc=$?
  trouble="${both##*"$between"}"
  answer="$(printf '%s' "${both%"$between"*}")"
  return "$rc"
}

# answer_lines NAME: the lines of $answer that begin with this name. Comparing them with
# the one line expected rules out an answer with anything added, or one that says both.
answer_lines() { printf '%s\n' "$answer" | grep "^$1"; }

# unsure LEVEL "what could not be found out" ["line" ...]
# LEVEL is what a gap here would be. Without lines of its own it names the last command asked.
unsure() {
  local level="$1" what="$2" line
  shift 2
  unknown=$((unknown + 1))
  [ "$level" = MISSING ] && unknown_needed=$((unknown_needed + 1))
  printf '  UNKNOWN   could not find out %s\n' "$what"
  if [ $# -eq 0 ]; then
    set -- "this command failed, or its answer could not be read: $asked" \
      "run it yourself to see what it says, then run this check again"
  fi
  for line in "$@"; do note "$line"; done
}

# settle STATE GAP APPLY "when it is fine" "what is unknown" "what the fix does"
# One of the three things --fix can put right. STATE, GAP and APPLY are functions:
# STATE returns 0 when all is well, 1 when there is a gap and 2 when it could not find
# out; GAP reports the gap; APPLY is the fix. A fix is only run for a gap that STATE is
# sure of, and only counts as fixed when STATE then says that all is well.
settle() {
  local state="$1" gap="$2" apply="$3" fine="$4" question="$5" doing="$6" now tried=0
  "$state"
  now=$?
  if [ "$now" -eq 1 ] && [ "$fix" -eq 1 ]; then
    tried=1
    printf '  fixing    %s\n' "$doing"
    fix_out="$("$apply" 2>&1)"
    "$state"
    now=$?
  fi
  case "$now" in
    0)
      if [ "$tried" -eq 1 ]; then
        fixed=$((fixed + 1))
        printf '  fixed     %s\n' "$fine"
      else
        ok "$fine"
      fi
      return 0
      ;;
    1)
      fixable=$((fixable + 1))
      "$gap"
      ;;
    *) unsure LIMITED "$question" ;;
  esac
  if [ "$tried" -eq 1 ]; then
    unconfirmed=$((unconfirmed + 1))
    if [ "$now" -eq 1 ]; then
      note "--fix ran that command and the check still fails. The command's last output:"
    else
      note "--fix ran that command, and whether it worked could not be confirmed. The command's last output:"
    fi
    printf '%s\n' "$fix_out" | tail -3 | sed 's/^/              /'
  fi
}

# ------------------------------------------------------- the folder and git

# Sets git_layout, and project_dir, the folder that Orca would hold as the project:
#
#   none      not in a git repository
#   main      an ordinary checkout
#   linked    a git worktree; project_dir is its main checkout, which is what Orca adds
#   unclear   in a repository, but no main checkout can be named; git_unclear says why
git_layout=unclear
git_unclear=""
project_dir="$target"
# git_path FOLDER OPTION: the full path that `git rev-parse OPTION` gives in FOLDER
git_path() {
  local found
  found="$(git -C "$1" rev-parse "$2" 2> /dev/null)" || return 1
  (cd "$1" && full_path "$found")
}
read_git_layout() {
  local own shared main
  if ! ask env LC_ALL=C git -C "$target" rev-parse --is-inside-work-tree; then
    # Any other error (a repository owned by another account, a worktree whose
    # repository has moved, no git at all) does not mean that this is a plain folder.
    case "$trouble" in
      *"not a git repository (or any"*) [ -e "$target/.git" ] || git_layout=none ;;
    esac
    [ "$git_layout" = none ] || git_unclear="git cannot read this folder. To see why, run: $(quoted git -C "$target" status)"
    return
  fi
  if [ "$answer" != true ]; then
    git_unclear="this is a bare repository or git's own folder, not a checkout with files in it"
    return
  fi
  own="$(git_path "$target" --git-dir)"
  shared="$(git_path "$target" --git-common-dir)"
  if [ -n "$own" ] && [ "$own" = "$shared" ]; then
    git_layout=main
    return
  fi
  # Git lists the main checkout first, but only works its path out from where the
  # repository is kept. That is wrong when the two are apart, so the answer counts only
  # when that folder really is a checkout of this repository.
  main=""
  if ask git -C "$target" worktree list --porcelain; then
    main="${answer%%$'\n'*}"
    main="$(full_path "${main#worktree }")"
  fi
  if [ -n "$main" ] && [ "$(git -C "$main" rev-parse --is-inside-work-tree 2> /dev/null)" = true ] \
    && [ "$(git_path "$main" --git-dir)" = "$shared" ]; then
    git_layout=linked
    project_dir="$main"
  else
    git_unclear="this is a git worktree, and git does not say where its main checkout is"
  fi
}
read_git_layout

# ---------------------------------------------------------------- Orca itself

find_orca() {
  local candidate="${ORCA_CLI_COMMAND:-}"
  if [ -n "$candidate" ]; then
    if [ -x "$candidate" ]; then echo "$candidate"; return 0; fi
    if command -v "$candidate" > /dev/null 2>&1; then command -v "$candidate"; return 0; fi
  fi
  # On Linux a bare `orca` is usually the GNOME screen reader, so it is not tried there.
  if command -v orca-ide > /dev/null 2>&1; then command -v orca-ide; return 0; fi
  case "$(uname -s)" in
    Darwin)
      if command -v orca > /dev/null 2>&1; then command -v orca; return 0; fi
      for candidate in /Applications/Orca.app "$HOME/Applications/Orca.app"; do
        if [ -x "$candidate/Contents/Resources/bin/orca" ]; then
          echo "$candidate/Contents/Resources/bin/orca"
          return 0
        fi
      done
      ;;
    MINGW* | MSYS* | CYGWIN*)
      for candidate in orca orca.exe; do
        if command -v "$candidate" > /dev/null 2>&1; then command -v "$candidate"; return 0; fi
      done
      ;;
  esac
  return 1
}

section "Orca"
ORCA=""
orca_ready=0
orca_skip="Orca is not running"
update_orca="update Orca: brew upgrade --cask stablyai/orca/orca     (or Check for Updates in the app)"
if ORCA="$(find_orca)"; then
  version="$("$ORCA" --version 2> /dev/null | head -1)"
  ok "Orca command found: $ORCA${version:+ (version $version)}"
  ask "$ORCA" status
  status_rc=$?
  reachable="$(answer_lines runtimeReachable)"
  # Everything below, the fixes included, depends on this, so the command has to succeed too.
  if [ "$status_rc" -eq 0 ] && [ "$reachable" = "runtimeReachable: true" ]; then
    ok "Orca is running"
    orca_ready=1
  elif [ "$reachable" = "runtimeReachable: false" ]; then
    report MISSING "Orca is installed but not running" \
      "no worker can start, and agents, models and MCP servers cannot be checked" \
      "$(quoted "$ORCA" open)" \
      "or open the Orca app yourself; then run this check again"
  else
    orca_skip="it is not known whether Orca is running"
    unsure MISSING "whether Orca is running" \
      "this command failed, or its answer could not be read: $asked" \
      "if the Orca app is closed, open it; then run this check again"
  fi
  if ! command -v orca > /dev/null 2>&1 && ! command -v orca-ide > /dev/null 2>&1; then
    note "the command is not on your PATH; register it under Settings → General → Orca CLI"
    note "(inside Orca's own terminals and agent sessions it is always available)"
  fi
else
  report MISSING "Orca is not installed" \
    "the whole guide is about starting workers through Orca" \
    "brew install --cask stablyai/orca/orca     (or download it from https://orca.dev/download)" \
    "open Orca, then register its command under Settings → General → Orca CLI"
fi

if [ "$orca_ready" -eq 1 ]; then
  # Can this build do what the guide asks of it?
  if ! ask "$ORCA" orchestration worker-start --help && [[ "$trouble" != *"Unknown command"* ]]; then
    unsure MISSING "whether this Orca can start workers on a chosen model and effort"
  elif printf '%s\n' "$answer" | grep -q -- '--model' && printf '%s\n' "$answer" | grep -q -- '--effort'; then
    ok "this Orca can start workers on a chosen model and effort"
  else
    report MISSING "this Orca cannot start a worker on a chosen model and effort" \
      "every worker in the guide is started with an explicit model and effort" \
      "$update_orca"
  fi

  if ask "$ORCA" skills get orchestration; then
    ok "Orca's worker guide is available (orca skills get orchestration)"
  else
    case "$trouble" in
      *"Unknown skill"* | *"Unknown command"*)
        report MISSING "this Orca build has no orchestration guide" \
          "the guide relies on it for the mechanics of starting workers" \
          "$update_orca"
        ;;
      *) unsure MISSING "whether this Orca has its worker guide" ;;
    esac
  fi

  # absent_skills holds "--skill <name>" for each of Orca's two skills that is not installed.
  absent_skills=()
  skills_state() {
    local s
    absent_skills=()
    ask "$ORCA" skills installed || return 2
    for s in orchestration orca-cli; do
      printf '%s\n' "$answer" | grep -q "^$s (" || absent_skills+=(--skill "$s")
    done
    [ "${#absent_skills[@]}" -eq 0 ] && return 0
    [ "$answer" = "No installed skills found." ] && return 1
    # A skill is only called missing from a list that is whole: for each skill a line with
    # its name and ID, then two indented lines.
    printf '%s\n' "$answer" | LC_ALL=C awk '
      NR % 3 == 1 ? !/^[^ ]+ \([^ ()]+\)$/ : !/^  / { odd = 1 }
      END { exit odd || NR % 3 }
    ' && return 1
    return 2
  }
  skills_gap() {
    local names="${absent_skills[*]}"
    report LIMITED "Orca's skills are not installed for the agents (missing: ${names//--skill /})" \
      "agents load these to know how to start workers and how to report back as one; without them they depend on being told each time" \
      "$(quoted "$ORCA" skills install "${absent_skills[@]}")" \
      "this installs them for every project on this machine; add --local to install for the current project only"
  }
  skills_apply() { "$ORCA" skills install "${absent_skills[@]}"; }
  settle skills_state skills_gap skills_apply \
    "Orca's skills are installed for the agents (orchestration, orca-cli)" \
    "whether Orca's skills are installed for the agents" \
    "installing Orca's skills for the agents, for every project on this machine"

  hooks_state() {
    ask "$ORCA" agent hooks status || return 2
    case "$(answer_lines agentStatusHooksEnabled)" in
      "agentStatusHooksEnabled: true") return 0 ;;
      "agentStatusHooksEnabled: false") return 1 ;;
    esac
    return 2
  }
  hooks_gap() {
    report LIMITED "Orca's agent status hooks are off" \
      "Orca shows each agent's working, waiting and done states through these hooks; with them off you cannot see at a glance what a worker is doing" \
      "$(quoted "$ORCA" agent hooks on)"
  }
  hooks_apply() { "$ORCA" agent hooks on; }
  settle hooks_state hooks_gap hooks_apply \
    "Orca's agent status hooks are on" \
    "whether Orca's agent status hooks are on" \
    "switching on Orca's agent status hooks, for the whole machine"

  # A linked git worktree belongs to the project of its main checkout, so that is
  # the folder to look for in Orca, and the folder --fix adds. Whether it is yes or no,
  # the answer has to be about that very folder, and a no has to be exactly what Orca
  # prints for a missing project.
  no_project="No project matches --repo \"path:$project_dir\".
Next step: Run \`orca repo list\` to see each project id and name."
  project_state() {
    local rc
    if ask "$ORCA" repo show --repo "path:$project_dir"; then
      [ "$(printf '%s\n' "$answer" | sed -n 's/^path: //p')" -ef "$project_dir" ] || return 2
      return 0
    else
      rc=$?
    fi
    [ "$rc" -eq 1 ] && [ -z "$answer" ] && [ "$trouble" = "$no_project" ] && return 1
    return 2
  }
  add_project=("$ORCA" repo add --path "$project_dir")
  [ "$git_layout" = none ] && add_project+=(--kind folder)
  project_fine="this folder is added to Orca as a project"
  project_bad="this folder is not added to Orca as a project"
  if [ "$git_layout" = linked ]; then
    project_fine="this folder is a git worktree of a project added to Orca ($project_dir)"
    project_bad="this folder is a git worktree of $project_dir, which is not added to Orca as a project"
  fi
  project_gap() {
    report LIMITED "$project_bad" \
      "sessions and workers for it cannot be started from Orca until it is" \
      "$(quoted "${add_project[@]}")" \
      "or add it in the Orca app"
  }
  project_apply() { "${add_project[@]}"; }
  if [ "$git_layout" != unclear ]; then
    settle project_state project_gap project_apply "$project_fine" \
      "whether $project_fine" "adding $project_dir to Orca as a project"
  elif project_state; then
    ok "$project_fine"
  else
    unsure LIMITED "which project this folder belongs to" "$git_unclear" \
      "Orca does not hold this folder itself as a project, or could not say; add its main checkout to Orca as a project if it is not there yet"
  fi
fi

# --------------------------------------------------------------------- agents

section "Agents"
installed=""
no_list="$orca_skip"
if [ "$orca_ready" -eq 1 ]; then
  if ask "$ORCA" agent installed; then
    no_list=""
    installed="$(printf '%s\n' "$answer" | awk '{print $1}')"
  else
    no_list="Orca's list of agents could not be read"
    unsure MISSING "which agents Orca lists"
  fi
fi
has_agent() { printf '%s\n' "$installed" | grep -qx -- "$1"; }

# check_agent ID LEVEL "name" "why" "install command" "sign-in step"
check_agent() {
  local id="$1" level="$2" name="$3" why="$4" install="$5" signin="$6"
  if has_agent "$id"; then
    ok "$name is available to Orca as \"$id\""
    return 0
  fi
  if command -v "$id" > /dev/null 2>&1; then
    if [ -z "$no_list" ]; then
      report "$level" "$name is installed, but Orca does not list it" "$why" \
        "in Orca open Settings → Agents and switch $name on" \
        "if it lives in an unusual place, put its full path in that row's Command field"
    else
      ok "$name is installed ($no_list, so its listing was not checked)"
    fi
  elif [ "$orca_ready" -eq 1 ] && [ -n "$no_list" ]; then
    note "$name is not on your PATH; whether Orca has it from somewhere else is not known"
  else
    report "$level" "$name is not installed" "$why" "$install" "$signin" \
      "Orca finds it by itself once it is on your PATH; confirm with: orca agent installed"
  fi
  return 1
}

# An account added inside Orca replaces the agent's own sign-in for sessions Orca starts.
# Returns 0 when Orca holds one, 1 when it does not and 2 when it could not say.
orca_manages_account() {
  [ "$orca_ready" -eq 1 ] || return 1
  ask "$ORCA" account list --agent "$1" || return 2
  printf '%s\n' "$answer" | grep '(active)' | grep -qv '^ *system '
}

# check_signin ID "name" "fix"
# The agent's own answer is never printed: it holds the account's email and organisation.
check_signin() {
  local id="$1" name="$2" fix="$3" managed state=in
  command -v "$id" > /dev/null 2>&1 || return 0
  orca_manages_account "$id"
  managed=$?
  if [ "$managed" -eq 0 ]; then
    ok "$name uses an account managed by Orca"
    return 0
  fi
  local asked_orca="$asked"
  case "$id" in
    claude)
      ask claude auth status || state=unknown
      printf '%s' "$answer" | grep -Eq '"loggedIn"[[:space:]]*:[[:space:]]*false' && state=out
      ;;
    codex)
      if ! ask codex login status; then
        state=unknown
        printf '%s' "$answer$trouble" | grep -qi 'not logged in' && state=out
      fi
      ;;
    *) return 0 ;;
  esac
  if [ "$state" = in ]; then
    ok "$name is signed in"
  elif [ "$state" = unknown ]; then
    unsure MISSING "whether $name is signed in"
  elif [ "$managed" -eq 2 ]; then
    asked="$asked_orca"
    unsure MISSING "whether Orca holds an account for $name, which is not signed in by itself"
  else
    report MISSING "$name is not signed in" \
      "its workers start but cannot do any work" \
      "$fix" \
      "or let Orca hold the account, with this command or under Settings → AI Provider Accounts:" \
      "$(quoted "${ORCA:-orca}" account add --agent "$id")"
  fi
}

check_agent claude MISSING "Claude Code" \
  "most first choices in routing.md are Claude models" \
  "curl -fsSL https://claude.ai/install.sh | bash     (or: brew install --cask claude-code)" \
  "then run \`claude\` once and sign in"
check_signin claude "Claude Code" "claude auth login     (or run \`claude\` and follow the prompt)"

check_agent codex MISSING "Codex" \
  "GPT workers cannot start, including the reviewer for Claude-written changes" \
  "npm install -g @openai/codex     (or: brew install --cask codex)" \
  "then run \`codex\` once and choose \"Sign in with ChatGPT\""
check_signin codex "Codex" "codex login     (choose \"Sign in with ChatGPT\")"

# --------------------------------------------------------------------- models

section "Models the guide routes work to"
routing="$target/.orca/routing.md"
[ -f "$routing" ] || routing="$src/routing.md"

if [ -n "$no_list" ]; then
  note "skipped: $no_list"
elif [ "$offline" -eq 1 ]; then
  note "skipped, because of --offline: Orca may ask the providers for their lists"
elif [ ! -f "$routing" ]; then
  note "skipped: no routing.md found"
else
  # The first table in routing.md lists every model the guide uses. Reading only that
  # section leaves out the models the guide names as defaults to avoid.
  id_pattern='`(claude-[a-z]+-[0-9][0-9a-z-]*|gpt-[0-9][0-9a-z.-]*)`'
  ids="$(awk '/^## The model decides the agent/ { on = 1; next } /^## / { on = 0 } on' "$routing" | grep -o -E "$id_pattern" | tr -d '`' | sort -u)"
  if [ -z "$ids" ]; then
    ids="$(grep -o -E "$id_pattern" "$routing" | tr -d '`' | sort -u)"
  fi
  # model_list ID "name": sets $models. An agent that offers no model at all has not answered.
  model_list() {
    models=""
    has_agent "$1" || return 0
    if ask "$ORCA" agent models --agent "$1" && [ -n "$answer" ]; then
      models="$(printf '%s\n' "$answer" | cut -f1)"
    else
      unsure LIMITED "which models $2 offers"
    fi
  }
  model_list claude "Claude Code"
  list_claude="$models"
  model_list codex "Codex"
  list_codex="$models"

  miss_mythos=""
  miss_claude=""
  miss_gpt=""
  found=0
  skipped=0
  for id in $ids; do
    case "$id" in
      claude-*) agent=claude; list="$list_claude" ;;
      *) agent=codex; list="$list_codex" ;;
    esac
    if ! has_agent "$agent"; then
      skipped=$((skipped + 1))
      continue
    fi
    [ -n "$list" ] || continue
    if printf '%s\n' "$list" | grep -qxF -- "$id"; then
      found=$((found + 1))
      continue
    fi
    case "$id" in
      claude-mythos-*) miss_mythos="$miss_mythos $id" ;;
      claude-*) miss_claude="$miss_claude $id" ;;
      *) miss_gpt="$miss_gpt $id" ;;
    esac
  done

  [ "$found" -gt 0 ] && ok "$found models are offered on this machine"
  [ "$skipped" -gt 0 ] && note "$skipped models were not checked because their agent is missing (see above)"

  [ -n "$miss_mythos" ] && report LIMITED "not offered to this account:$miss_mythos" \
    "rows that name it use their fallback instead" \
    "nothing to install: Mythos models are offered only to organisations Anthropic has approved"
  [ -n "$miss_claude" ] && report LIMITED "not offered by Claude Code here:$miss_claude" \
    "rows that name these use their fallback" \
    "update Claude Code (run: claude update) and check that your plan includes these models"
  [ -n "$miss_gpt" ] && report LIMITED "not offered by Codex here:$miss_gpt" \
    "rows that name these use their fallback" \
    "update Codex (npm install -g @openai/codex) and check that your ChatGPT plan includes these models"
fi

# ------------------------------------------------------------- OpenAI API key

section "OpenAI API key (image models only)"
keytool="$src/openai-key.sh"
if [ ! -f "$keytool" ]; then
  note "skipped: openai-key.sh is not next to this script"
else
  key_why="the direct OpenAI image route in mcp-and-media.md is unavailable; the same image models can be reached through fal, paid from fal credit"
  # The key script is the only program that is given a key from the environment.
  run_keytool() {
    if [ -n "$env_key" ]; then OPENAI_API_KEY="$env_key" bash "$keytool" "$1"; else bash "$keytool" "$1"; fi
  }
  key_status="$(run_keytool status 2> /dev/null)"
  key_rc=$?
  key_line="$(printf '%s\n' "$key_status" | head -n 1)"
  # A key in the environment is used instead of the stored one, so storing another
  # would change nothing: the fix is then to the variable.
  case "$key_line" in
    *"OPENAI_API_KEY environment variable"*) key_fix=("correct OPENAI_API_KEY, or unset it to use the stored key; while it is set it is used instead") ;;
    *) key_fix=("$(quoted "$keytool" set)" "this asks for the key without showing it") ;;
  esac
  if [ "$key_rc" -eq 0 ]; then
    ok "$key_line"
    printf '%s\n' "$key_status" | sed -n '2,$p' | while IFS= read -r line; do note "$line"; done
    if [ "$offline" -eq 1 ]; then
      note "not tested, because of --offline"
    else
      note "this makes one request to OpenAI with the key, which is free; --offline leaves it out"
      key_test="$(run_keytool test 2>&1)"
      case $? in
        0) ok "$key_test" ;;
        2) report LIMITED "$key_test" "$key_why" "${key_fix[@]}" ;;
        3) note "$key_test" ;;
        *) note "the key could not be tested${key_test:+: $key_test}" ;;
      esac
    fi
  else
    case "$key_line" in
      "What is kept"*) report LIMITED "$key_line" "$key_why" "${key_fix[@]}" ;;
      "No OpenAI API key"*)
        report LIMITED "no OpenAI API key is stored" "$key_why" "${key_fix[@]}" \
          "$(printf '%s\n' "$key_line" | sed -n 's/^.* would keep it /it would be kept /p')"
        ;;
      *)
        asked="$(quoted "$keytool" status)"
        unsure LIMITED "whether an OpenAI API key is stored"
        ;;
    esac
  fi
fi

# ---------------------------------------------------------------- MCP servers

# json FILTER...: runs jq on standard input. On Windows jq ends its lines with a carriage
# return, which is taken off.
json() {
  local out
  out="$(jq -r "$@" 2> /dev/null)" || return 1
  printf '%s' "${out//$'\r'/}"
}
# Prints a line for each name in $wanted: the name, "yes" or "no" for whether Orca has
# that server, whether it is on for new workspaces, in how many workspaces it is off, and
# the agents it is off for. Fails when a value is missing or of another type, and when
# Orca has two servers of that name.
compare_servers='
  def must(kind): if type == kind then . else error("unexpected") end;
  (.result.servers | must("array")) as $have
  | $wanted | split("\n")[] as $name
  | [$have[] | select((.name | must("string") | ascii_downcase) == ($name | ascii_downcase))]
  | if length > 1 then error("ambiguous") else .[0] end
  | if . == null then [$name, "no"] else
      [$name, "yes",
       (.enabledForNewWorkspaces | must("boolean") | tostring),
       (.disabledWorkspaceCount | must("number") | tostring),
       (.agentsOff | must("array") | map(must("string")) | join(", "))]
    end
  | join("\u001f")'

section "MCP servers in Orca"
servers_file="$target/.orca/mcp-servers.json"
[ -f "$servers_file" ] || servers_file="$src/mcp-servers.json"

if [ "$orca_ready" -ne 1 ]; then
  note "skipped: $orca_skip"
elif [ ! -f "$servers_file" ]; then
  note "skipped: no mcp-servers.json found"
else
  absent_servers=""
  present_servers=""
  if ! command -v jq > /dev/null 2>&1; then
    unsure LIMITED "which servers mcp-servers.json lists, and whether Orca has them" \
      "reading them needs jq, which is not installed: install jq with your package manager, then run this check again"
  elif ! wanted="$(json '.mcpServers | if type == "object" and all(.[]; type == "object") then keys_unsorted[] else error("unexpected") end' < "$servers_file")"; then
    unsure LIMITED "which servers mcp-servers.json lists" \
      "this file is not in the form it should have: $servers_file"
  elif [ -z "$wanted" ]; then
    note "mcp-servers.json declares no servers"
  elif ! ask "$ORCA" mcp list --json || ! rows="$(printf '%s' "$answer" | json --arg wanted "$wanted" "$compare_servers")" || [ -z "$rows" ]; then
    unsure LIMITED "which MCP servers Orca has"
  else
    while IFS=$'\037' read -r name there new_workspaces off_count off_for; do
      if [ "$there" = no ]; then
        absent_servers="$absent_servers, $name"
        continue
      fi
      present_servers="$present_servers, $name"
      ok "$name is configured in Orca"
      if [ -n "$off_for" ]; then
        report LIMITED "$name is switched off for: $off_for" \
          "workers on those agents will not see its tools" \
          "in Orca open Settings → MCP servers and switch $name on for those agents"
      fi
      if [ "$new_workspaces" = false ]; then
        report LIMITED "$name is switched off for new workspaces" \
          "sessions and workers in a workspace created from now on will not see its tools" \
          "in Orca open Settings → MCP servers and switch $name on for new workspaces"
      fi
      if [ "$off_count" != 0 ]; then
        note "$name is switched off in $off_count existing workspace(s); that is a per-workspace choice"
      fi
    done <<< "$rows"
  fi
  if [ -n "$absent_servers" ]; then
    if command -v pbcopy > /dev/null 2>&1; then
      copy_step=("pbcopy < $(quoted "$servers_file")" "that copies the server list")
    else
      copy_step=("copy the contents of $servers_file")
    fi
    report LIMITED "listed in mcp-servers.json but not configured in Orca: ${absent_servers#, }" \
      "the rows in mcp-and-media.md that use these servers are unavailable to every agent" \
      "${copy_step[@]}" \
      "in Orca open Settings → MCP servers → Add a server → Custom server, paste, and choose Add" \
      "then sign in to each server whose row says \"Needs sign-in\""
  fi
  if [ -n "$present_servers" ]; then
    note "Sign-in is held by Orca and cannot be read from a shell. To confirm it, run the"
    note "worker test in setup.md (step 7): each worker calls a free tool on the server."
  fi
fi

# ---------------------------------------------------------------- local tools

section "Local tools (optional)"
brew_pkgs=""
npm_pkgs=""
# check_tool "package" "manager" "purpose" command [command ...]
check_tool() {
  local pkg="$1" manager="$2" purpose="$3" cmd absent=""
  shift 3
  for cmd in "$@"; do
    command -v "$cmd" > /dev/null 2>&1 || absent="$absent $cmd"
  done
  if [ -z "$absent" ]; then
    ok "$pkg"
    return 0
  fi
  optional=$((optional + 1))
  printf '  %-9s %s is not installed (no%s): %s\n' OPTIONAL "$pkg" "$absent" "$purpose"
  if [ "$manager" = npm ]; then npm_pkgs="$npm_pkgs $pkg"; else brew_pkgs="$brew_pkgs $pkg"; fi
}
check_tool poppler brew "reading long PDFs and scans" pdftoppm pdftotext
check_tool imagemagick brew "cropping and zooming into screenshots and charts" magick
check_tool ffmpeg brew "pulling frames out of recordings and videos" ffmpeg
check_tool graphviz brew "rendering Graphviz diagrams to check them" dot
check_tool d2 brew "rendering D2 diagrams to check them" d2
check_tool @mermaid-js/mermaid-cli npm "rendering Mermaid diagrams to check them" mmdc
if [ -n "$brew_pkgs" ]; then
  if command -v brew > /dev/null 2>&1; then
    note "fix: brew install$brew_pkgs"
  else
    note "fix: install with your package manager:$brew_pkgs     (on a Mac, Homebrew: https://brew.sh)"
  fi
fi
[ -n "$npm_pkgs" ] && note "fix: npm install -g$npm_pkgs"

# ------------------------------------------------------- the guide in a repo

section "The guide in $target"
if [ "$src" != "$target/.orca" ] && [ -f "$src/install.sh" ]; then
  installer=("$(quoted "$src/install.sh" "$target")")
else
  installer=("gh repo clone trewq34/orca-delegation-guide"
    "$(quoted orca-delegation-guide/.orca/install.sh "$target")")
fi

# The files that install.sh copies.
guide_files="README.md routing.md workers.md mcp-and-media.md setup.md mcp-servers.json pointer.md install.sh check.sh openai-key.sh"
absent=""
present=""
for f in $guide_files; do
  if [ -f "$target/.orca/$f" ]; then present="$present $f"; else absent="$absent $f"; fi
done
if [ -z "$absent" ]; then
  ok "the guide files are in .orca/"
elif [ -z "$present" ]; then
  report MISSING "the guide is not installed here" \
    "sessions in this repository have no routing or worker instructions" \
    "${installer[@]}"
else
  report MISSING "the guide is incomplete here (missing from .orca/:$absent)" \
    "its files refer to each other, so sessions are sent to instructions or scripts that are not there" \
    "${installer[@]}"
fi

# Reads a file on standard input and prints its pointer block, without spaces at the ends
# of lines. Returns 0 when the block is there once and whole, 1 when there is no marker
# line, and 2 for anything else. A marker line is the marker, then only spaces or tabs,
# then perhaps a carriage return; install.sh goes by the same rule.
pointer_block() {
  LC_ALL=C awk '
    { sub(/[ \t]*\r?$/, "") }
    $0 == "<!-- orca-delegation:start -->" { starts++; if (ends) wrong = 1; inside = 1 }
    inside { block = block $0 "\n"; if (index($0, ".orca/README.md")) named = 1 }
    $0 == "<!-- orca-delegation:end -->" { ends++; if (!inside) wrong = 1; inside = 0 }
    END {
      if (!starts && !ends) exit 1
      if (starts != 1 || ends != 1 || wrong || !named) exit 2
      printf "%s", block
    }
  '
}
# imports_only [with-block]: reads a CLAUDE.md on standard input and succeeds if it holds
# nothing but imports, one of them AGENTS.md: every line is empty or an import and nothing
# else (@ and a path, from the first column), one of them reads @AGENTS.md or
# @./AGENTS.md, and the file is no more than 64 KiB. Claude then loads AGENTS.md with the
# file, and install.sh leaves the block out of CLAUDE.md. Any other line fails the test.
# With the argument, one whole pointer block may be in the file as well, and its lines are
# not looked at. install.sh goes by the same rule.
imports_only() {
  LC_ALL=C tr '\000' '\001' | LC_ALL=C awk -v block="${1:-}" '
    { bytes += length($0) + 1; if (bytes > 65536) bad = 1 }
    { sub(/[ \t]*\r?$/, "") }
    $0 == "<!-- orca-delegation:start -->" { if (block == "" || starts || ends) bad = 1; starts++; inside = 1; next }
    $0 == "<!-- orca-delegation:end -->" { if (!inside) bad = 1; ends++; inside = 0; next }
    inside { next }
    $0 == "" { next }
    index($0, "\r") || index($0, "\001") { bad = 1; next }
    $0 == "@AGENTS.md" || $0 == "@./AGENTS.md" { found = 1; next }
    /^@[^ \t`<>]+$/ { next }
    { bad = 1 }
    END { exit (found && !bad && !inside) ? 0 : 1 }
  '
}
pointer="$target/.orca/pointer.md"
[ -f "$pointer" ] || pointer="$src/pointer.md"
expected_block=""
[ -f "$pointer" ] && expected_block="$(pointer_block < "$pointer")"
# Whether Claude gets the block through an import: CLAUDE.md is nothing but imports,
# AGENTS.md among them, and AGENTS.md holds one whole block. As in install.sh, both
# have to be ordinary files and not links. "also" is the same with a whole block in
# CLAUDE.md as well, which Claude then loads twice.
through_import=no
if [ -f "$target/CLAUDE.md" ] && [ ! -L "$target/CLAUDE.md" ] &&
  [ -f "$target/AGENTS.md" ] && [ ! -L "$target/AGENTS.md" ] &&
  pointer_block < "$target/AGENTS.md" > /dev/null; then
  if imports_only < "$target/CLAUDE.md"; then
    through_import=yes
  elif imports_only with-block < "$target/CLAUDE.md"; then
    through_import=also
  fi
fi
for f in CLAUDE.md AGENTS.md; do
  case "$f" in
    CLAUDE.md) readers="Claude sessions" ;;
    *) readers="Codex sessions" ;;
  esac
  state=1
  if [ -f "$target/$f" ]; then
    block="$(pointer_block < "$target/$f")"
    state=$?
  fi
  if [ "$f" = CLAUDE.md ] && [ "$through_import" = yes ]; then
    ok "$f imports AGENTS.md, which holds the pointer block"
  elif [ "$f" = CLAUDE.md ] && [ "$through_import" = also ] && [ "$state" -eq 0 ]; then
    report LIMITED "$f holds the pointer block and also imports AGENTS.md, which holds it too" \
      "$readers may load the pointer block twice" \
      "${installer[@]}"
  elif [ "$state" -eq 0 ] && [ "$block" = "${expected_block:-$block}" ]; then
    ok "$f holds the pointer block"
  elif [ "$state" -eq 0 ]; then
    report LIMITED "$f holds a pointer block that differs from pointer.md" \
      "$readers follow an older or edited version of the rules in it" \
      "${installer[@]}"
  elif [ "$state" -eq 2 ]; then
    report MISSING "$f holds a damaged pointer block" \
      "$readers may never learn that the guide exists" \
      "in $f delete the orca-delegation:start and orca-delegation:end lines and the text between them, then run:" \
      "${installer[@]}"
  else
    report MISSING "$f does not hold the pointer block" \
      "$readers never learn that the guide exists" \
      "${installer[@]}"
  fi
done

# The model set for Claude sessions in this repository. Claude Code reads the local
# settings file after the shared one, so the local file is looked at first. install.sh
# writes the same model and effort into the shared file, or into the local one with
# --local-only. A session started with a model of its own, as every worker is, uses
# neither.
seat_model="claude-opus-5-6"
seat_effort="high"
# model_in: reads a settings file on standard input and prints the model it names, or
# nothing if it names none. Fails if the file is not one JSON object, if it holds a
# number that JSON cannot (jq reads those, Claude Code does not), or if its "model"
# entry is not a name. install.sh goes by the same rules.
model_in() {
  json -s 'def name: type == "string" and length > 0 and (explode | all(.[]; . > 32 and . < 127));
    if length != 1 or (.[0] | type) != "object" then error("not one object")
    elif ([.[0] | .. | numbers | select(isinfinite or isnan)] | length) > 0 then error("not JSON")
    else .[0] | if has("model") | not then "" elif (.model | name) then .model else error("not a name") end
    end'
}
if [ -z "$absent" ]; then
  if ! command -v jq > /dev/null 2>&1; then
    note "skipped: which model is set for Claude sessions here (reading the files in .claude/ needs jq)"
  else
    set_in=""
    set_to=""
    unusable=""
    for f in .claude/settings.local.json .claude/settings.json; do
      [ -s "$target/$f" ] || continue
      if ! set_to="$(model_in < "$target/$f")"; then
        unusable="$unusable $f"
        set_to=""
        continue
      fi
      if [ -n "$set_to" ]; then set_in="$f"; break; fi
    done
    if [ -n "$unusable" ]; then
      report LIMITED "no model can be read from:$unusable" \
        "each has to hold one JSON object, and a \"model\" entry in it has to be a model name; the installer leaves such a file alone" \
        "correct the file, or its \"model\" entry, by hand: see \"Your own seat\" in .orca/README.md"
    fi
    if [ -n "$set_in" ] && [ "$set_to" = "$seat_model" ]; then
      ok "the model set for Claude sessions in this repository is $set_to ($set_in)"
    elif [ -n "$set_in" ]; then
      ok "the model set for Claude sessions in this repository is $set_to ($set_in)"
      note "The guide recommends $seat_model at $seat_effort for the session that coordinates: see \"Your own seat\" in .orca/README.md."
    elif [ -z "$unusable" ]; then
      report LIMITED "no model is set for Claude sessions in this repository" \
        "a session started here runs on this machine's default model, which may not be the one the guide recommends for the session that coordinates" \
        "${installer[@]}" \
        "or name a model yourself in .claude/settings.json: see \"Your own seat\" in .orca/README.md"
    fi
  fi
fi

if [ -z "$absent" ] && [ "$src" != "$target/.orca" ]; then
  stale=""
  for f in $guide_files; do
    if [ -f "$src/$f" ] && ! cmp -s "$src/$f" "$target/.orca/$f"; then stale="$stale $f"; fi
  done
  if [ -z "$stale" ]; then
    ok "this copy matches the one the check was run from"
  else
    report LIMITED "this copy differs from the one the check was run from (differs:$stale)" \
      "sessions here follow an older or locally edited version of the guide" \
      "${installer[@]}" \
      "repository-specific notes belong in .orca/local.md, which the installer never touches"
  fi
fi

# A new git worktree holds only what is in the commit it starts from. That is usually the
# commit checked out here or the remote's main branch, so both are looked at.
if [ -z "$absent" ] && [ "$git_layout" != none ]; then
  looked=0
  for ref in HEAD origin/HEAD; do
    git -C "$target" rev-parse --verify --quiet "$ref^{commit}" > /dev/null 2>&1 || continue
    ask git -C "$target" ls-tree "$ref" .orca/ CLAUDE.md AGENTS.md || continue
    looked=1
    # Only ordinary files count, not links or folders of the same name.
    committed="$(printf '%s\n' "$answer" | awk -F '\t' '/^100/ { print $2 }')"
    is_committed() { printf '%s\n' "$committed" | grep -qxF -- "$1"; }
    lacking=""
    for f in $guide_files; do
      is_committed ".orca/$f" || lacking="$lacking .orca/$f"
    done
    for f in CLAUDE.md AGENTS.md; do
      from="$f"
      if ! is_committed "$f"; then
        # One of the two may be a link to the other, which git stores as that name.
        case "$f $(git -C "$target" show "$ref:./$f" 2> /dev/null)" in
          "CLAUDE.md AGENTS.md" | "CLAUDE.md ./AGENTS.md") from=AGENTS.md ;;
          "AGENTS.md CLAUDE.md" | "AGENTS.md ./CLAUDE.md") from=CLAUDE.md ;;
        esac
      fi
      if is_committed "$from" && git -C "$target" show "$ref:./$from" 2> /dev/null | pointer_block > /dev/null; then
        continue
      fi
      # A committed CLAUDE.md may get the block by importing a committed AGENTS.md that holds it.
      if [ "$f" = CLAUDE.md ] && is_committed CLAUDE.md && is_committed AGENTS.md &&
        git -C "$target" show "$ref:./CLAUDE.md" 2> /dev/null | imports_only &&
        git -C "$target" show "$ref:./AGENTS.md" 2> /dev/null | pointer_block > /dev/null; then
        continue
      fi
      lacking="$lacking $f"
    done
    # The model for Claude sessions travels with the commit only in the shared settings file.
    if [ "${set_in:-}" = .claude/settings.json ] &&
      [ "$(git -C "$target" show "$ref:./.claude/settings.json" 2> /dev/null | model_in)" != "$set_to" ]; then
      note "$ref does not hold .claude/settings.json with the model set here ($set_to). Until that file is committed,"
      note "a new git worktree or another clone starts Claude sessions on its own default."
    fi
    if [ -z "$lacking" ]; then
      ok "the guide is committed in $ref, so a new git worktree that starts there gets it too"
    else
      note "$ref does not hold all of the guide. Not there, or without the pointer block:$lacking"
      note "A worker in a new git worktree that starts there will not see the whole guide. Commit these files"
      note "(origin/HEAD changes once they are pushed or merged), or accept that they cover this checkout only."
      note "Where git ignores them, a .worktreeinclude file can carry them: see \"Which worktree\" in .orca/workers.md."
    fi
  done
  if [ "$looked" -eq 0 ]; then
    unsure LIMITED "whether the guide is committed" \
      "neither HEAD nor origin/HEAD can be read here, for example because nothing is committed yet" \
      "until it is committed, a worker in a new git worktree will not see the guide"
  fi
fi

# -------------------------------------------------------------------- summary

section "Summary"
printf '  %d to fix before the guide works as written (MISSING)\n' "$missing"
printf '  %d that limit it; the guide still works with these (LIMITED)\n' "$limited"
printf '  %d optional local tools not installed (OPTIONAL)\n' "$optional"
printf '  %d that could not be found out (UNKNOWN)\n' "$unknown"
if [ "$fix" -eq 1 ]; then
  [ "$unconfirmed" -gt 0 ] && printf '  %d tried by --fix and not confirmed; the output of each command is above\n' "$unconfirmed"
  printf '  %d fixed by --fix; anything still listed above needs the app, a browser or a decision\n' "$fixed"
elif [ "$fixable" -gt 0 ]; then
  printf '  %d of these can be applied for you: run this check again with --fix\n' "$fixable"
fi
printf '  Set-up steps for everything above: %s\n' "$src/setup.md"

[ "$missing" -eq 0 ] && [ "$unknown_needed" -eq 0 ] && [ "$unconfirmed" -eq 0 ]
