# Setting up a machine for this guide

The rest of this folder assumes a particular set of tools, sign-ins and accounts. This page lists them and how to add each one, so that the guide behaves the same on another machine.

At any point, run the check. It looks at this machine and this repository, changes nothing, and prints what is present, what is missing, what it could not find out, why each gap matters and the command or setting that fixes it. When an OpenAI API key is stored or set in `OPENAI_API_KEY`, it makes one free request to OpenAI to test it; add `--offline` to leave out everything that needs the network:

```sh
.orca/check.sh
```

It covers Orca itself (installed, running, able to start a worker on a chosen model and effort, its skills and status hooks, the repository added as a project), the two agents and whether each is signed in, every model the guide names, the OpenAI API key, the MCP servers in `mcp-servers.json`, the optional local tools, and the guide's files in the repository. Step 7 covers the two things a shell cannot see.

Run with `--fix`, the check also applies the three fixes that are plain Orca commands: installing Orca's skills for the agents, switching on its agent status hooks, and adding the repository to Orca as a project. It runs each command, checks again, and counts a fix only when the check then passes; if one cannot be confirmed, it says so and exits with status 1. It never applies a fix because a question went unanswered. The first two change the whole machine, not one repository, which is why it does nothing unless asked. It never installs an agent, signs in anywhere, adds an MCP server or copies the guide into a repository; those stay as printed steps.

```sh
.orca/check.sh --fix
```

Agents: if a worker will not start, a model is refused or a tool is missing, run the check and give the user its findings instead of guessing. Run it without `--fix` unless the user asks for the fixes.

## Accounts

The guide routes work across several providers. Each person uses their own accounts; nothing here shares a login.

| Account | Used for | Without it |
|---|---|---|
| Claude subscription with Claude Code | Claude workers, which are most first choices | The guide does not work as written |
| ChatGPT plan that includes Codex | GPT workers, including the reviewer for Claude-written changes | The guide does not work as written |
| Anthropic's approval for Mythos models | Rows that name `claude-mythos-5-2` | Those rows use the fallback each one names |
| OpenAI API key with credit | Image models on the direct route. It is never used for text models; those go through Codex | Images go through fal instead |
| fal account with credit | Image editing, vector logos, video, audio, 3D | No media generation beyond Codex's built-in images |

## Steps

Each step ends with a command that confirms it. The commands were checked against each tool's own documentation in December 2026; if one has changed, follow the linked page.

### 1. Orca

```sh
brew install --cask stablyai/orca/orca
```

Or download it from <https://orca.dev/download>. Use the full cask name; a bare `orca` is an unrelated package. Open Orca, then register its command under **Settings → General → Orca CLI**.

Confirm: `orca status` shows `runtimeReachable: true`. On Linux the command is `orca-ide`.

Three things about Orca itself can be set from the command line. The check reports each one that is not in place, with the same command, and `.orca/check.sh --fix` runs them for you:

```sh
orca skills install --skill orchestration --skill orca-cli   # Orca's own guides, for every agent
orca agent hooks on                                          # shows each agent's working, waiting and done states
orca repo add --path /path/to/repository                     # makes the repository a project in Orca
```

The first two apply to the whole machine, not to one repository. Everything else about Orca in these steps is done in the app or in a browser.

### 2. The two agents

| Agent | Install | Sign in |
|---|---|---|
| Claude Code | `curl -fsSL https://claude.ai/install.sh \| bash` | Run `claude` once and sign in |
| Codex | `npm install -g @openai/codex` | Run `codex` once and choose "Sign in with ChatGPT" |

Orca finds each agent by itself once its command is on your `PATH`. If one is missing from the list, open **Settings → Agents**: switch it on, or put the full path of its command in that row's **Command** field.

Confirm: `orca agent installed` lists `claude` and `codex`.

Documentation: [Claude Code](https://code.claude.com/docs/en/setup), [Codex](https://github.com/openai/codex), [agents in Orca](https://orca.dev/docs/agents/supported).

### 3. The OpenAI API key

The key is used for image models only (`mcp-and-media.md`). Create one at <https://platform.openai.com/api-keys>; the account needs credit. A restricted key is enough if it may create images.

```sh
.orca/openai-key.sh set
```

It asks for the key without showing it and stores it in the secret store that belongs to the operating system. Using it needs curl 7.55.0 or newer, which still goes through a proxy set in `HTTPS_PROXY` and trusts the certificates your system trusts, so a company proxy that inspects HTTPS traffic can read the key.

| System | Where the key is kept | Protected by |
|---|---|---|
| macOS | Your default keychain, which is the login keychain unless you have changed it | The keychain's own password: for the login keychain, that of your macOS account |
| Windows, from WSL or Git Bash | A file in your Windows profile (`%LOCALAPPDATA%\orca-delegation-guide`) | Windows data protection, which encrypts it for your Windows account |
| Linux with a desktop keyring | GNOME Keyring or KWallet, through `secret-tool` (and the `timeout` command) | Your login keyring |
| Anything else (a server, a container, WSL with Windows access switched off), and only if you ask for it | `~/.config/orca-delegation-guide/openai-api-key` | File permissions only; it is not encrypted |

The script uses the first of the first three that works and says which one it used. If none of them can be used, or one fails, it stops, says why, and stores nothing. To accept a plain file instead, ask for it:

```sh
ORCA_GUIDE_KEY_STORE=file .orca/openai-key.sh set
```

A plain file that is already there is read without that setting, unless it is a link, belongs to another account or can be read by others; the script then says how to put it right. Some drives keep no file permissions, such as the Windows drives under WSL, and it does not store a key on those. Under Git Bash it cannot tell: there a plain file is only as private as the permissions of its Windows folder.

On a Mac the script names no keychain. It writes to the default keychain and looks for the key in every keychain on your search list; `security default-keychain` shows which one is the default.

The guide's scripts need bash, so on Windows run them in WSL or Git Bash.

To pipe a key in instead of typing it, send it on standard input, for example `pbpaste | .orca/openai-key.sh set` on a Mac. Never pass it as an argument; the script refuses one. If `OPENAI_API_KEY` is already set in your environment, the script uses that and you can skip this step.

Confirm: `.orca/openai-key.sh status` says where the key is kept, and `.orca/openai-key.sh test` asks OpenAI whether it accepts it, which costs nothing. The check runs the same test each time, unless you add `--offline`. `.orca/openai-key.sh remove` deletes the stored key. If it could not look in a store or delete from it, it says which one and ends with an error. It does the same when files with similar names lie beside the key: it deletes only files it wrote itself, and lists the others, which may hold a key, for you to look at.

### 4. MCP servers in Orca

The servers the guide uses are listed in `.orca/mcp-servers.json`. Today that is one server, fal. They are added once in Orca, which signs in once and hands each server to every agent it starts.

1. Copy the file's contents. On a Mac: `pbcopy < .orca/mcp-servers.json`
2. Open **Settings → MCP servers** and choose **Add a server**, then **Custom server**.
3. Paste and choose **Add**. Orca's documentation says this box accepts an `mcpServers` block; if it refuses the paste, paste the server's `url` from the file instead.
4. Sign in to each server in the browser window that opens. A row says **Needs sign-in** until you do.
5. Leave each server switched on for all agents and for new workspaces.

If a server is already set up inside Claude Code or Codex, it appears under **In your agents**; choose **Move to Orca**.

**Servers for one repository.** A server that only one project needs is set up in Orca as well, not in the repository. Add it as above, then choose where it is offered: each server's page has a **Workspaces** checklist, and **Settings → Repository → MCP servers** shows the same choice as one switch per server for that repository. To use one service with different credentials in two repositories, add it once for each under its own name (for example `tracker-acme` and `tracker-beta`), sign each one in, and tick only its repository. This paragraph follows Orca's documentation; the switches were not tried when the guide was written.

Confirm: `orca mcp list` shows every server named in the file. The check does this comparison, and also reports a server that is switched off for an agent or for new workspaces. It needs `jq` for that; without it, it marks the servers UNKNOWN. Recent versions of macOS include `jq`; elsewhere install it with your package manager. Documentation: [MCP servers in Orca](https://orca.dev/docs/agents/mcp-servers).

Why the list is not a `.mcp.json` at the top of the repository: only Claude Code loads that file. Codex keeps its servers in its own settings, so it would not see it, and Claude sessions would get a second copy of the server with a separate sign-in. A repository file with the credentials kept in Orca's project secrets does not work for workers either. Tested on 2026-12-25 with Orca 1.4.322: a Claude worker loaded a server from `.mcp.json` and a Codex worker one from `.codex/config.toml`, but neither received a project secret, because Orca gives those to terminals and workers run as chats. A Claude session started in a terminal did receive it, after Orca was restarted, and first stopped at Claude Code's question about the new server. A secret whose name begins with `ORCA_` reached nothing. Nothing loads `.orca/mcp-servers.json` by itself. It is the list to paste into Orca and the list the check compares against. To add a server to the guide, add it to `.orca/mcp-servers.json` in the guide's own repository, `trewq34/orca-delegation-guide`, and say when to use it in `mcp-and-media.md`.

### 5. Local tools (optional)

Some rows use these to check their own output. The guide works without them, with weaker checks.

```sh
brew install poppler imagemagick ffmpeg graphviz d2
npm install -g @mermaid-js/mermaid-cli
```

### 6. The guide in a repository

Run the installer from a clone of the guide's own repository, against a directory that already exists. It works the same on an existing repository and on a new one with no commits:

```sh
gh repo clone trewq34/orca-delegation-guide ~/git/orca-delegation-guide
~/git/orca-delegation-guide/.orca/install.sh /path/to/repository
```

The installer puts a short block that names the guide into `AGENTS.md`. If there is no `CLAUDE.md`, it creates one with the single line `@AGENTS.md`, so Claude loads the block and the rest of `AGENTS.md` through that import. `CLAUDE.md` is created with the block itself in these cases:

- `AGENTS.md` cannot be given the block: it is a link to a file elsewhere, not an ordinary file, or a file you cannot read and write, its marker lines are damaged, or writing it fails.
- The installer runs with `--local-only`. An existing `CLAUDE.md` that holds nothing but imports, `AGENTS.md` among them, stays that way; to change that, delete it and run the installer again.

If a run stops before `CLAUDE.md` has become the import, the file keeps the block, and a later run does not turn it into the import.

A `CLAUDE.md` that is already there gets the block itself too, unless it holds nothing but imports, `AGENTS.md` is one of them and `AGENTS.md` can be given the block. The installer says what it did with each file and names what it could not write.

The installer also sets a model for Claude sessions in that repository, in its `.claude/settings.json`, which is committed with the guide; `--no-model` leaves that file alone. Add `--local-only` to keep the guide out of that repository's commits. The `README.md` at the top of the guide's repository says what that does and where it falls short.

### 7. Check, then test

Run `.orca/check.sh` in the repository and fix anything marked MISSING. For anything marked UNKNOWN, run the command it names to see why.

The check works from a shell, so two things are beyond it: whether a worker really starts on the model you asked for, and whether Orca's sign-in to an MCP server works from inside an agent. To test both end to end, open a session in Orca in the repository and send:

> Start one launch-test worker on each of `claude-haiku-5-5` at `medium` and `gpt-6.2-sol` at `medium`. Each must do three things without reading or changing any files: say whether its instructions include a section titled "Delegation in Orca"; call the fal server's `check_account_status` tool once, which is free, and report only the status word it returns (`ready`, `blocked` or `unknown`), leaving out any account details; and if it has no such tool or the call fails, say exactly what happened instead of working around it. Report the model and effort each one ran with.

Both should report the requested model and effort, answer yes to the section, and report `ready`. What the other answers mean:

| A worker reports | Meaning | Fix |
|---|---|---|
| A different model or effort | Orca did not pass the choice through, or the model is not on this account | Run the check and look at the models section |
| No "Delegation in Orca" section | That agent is not loading the pointer file | Run the installer again; the check's last section shows which file is missing the block |
| No fal tools | The server is not handed to that agent | **Settings → MCP servers**: switch the server on for that agent and for the workspace |
| A sign-in or authorisation error | Orca's sign-in to the server is missing or has expired | **Settings → MCP servers**, open the server, and sign in (or **Sign in again** from the **⋯** menu) |
| `blocked` | fal is signed in, but the account cannot run paid work, usually because of a billing block | Follow the recovery steps the tool returns; searching and pricing still work |
| `unknown` | fal is signed in but could not tell | Ask again later; this is not a set-up fault |

The test costs nothing at fal. It uses a small amount of each plan's allowance for the two workers.

Orca has a check of its own that overlaps with this one: `orca vm env doctor` looks at the agent commands and their sign-in, whether the git remote accepts a push (as a dry run), and free disk space. It knows nothing about this guide's models or servers, so run it as well as `.orca/check.sh` when a worker fails for a reason this check does not explain.

## Settings that change how it behaves

Three things are set per person in Orca and are not controlled by this guide:

- **Agent permissions.** By default Orca starts agents with their permission prompts switched off, so a worker can run commands and edit files without asking. **Settings → Agents → Agent Permissions** switches between that (**Yolo**) and **Manual**. Choose deliberately; the guide's advice to give workers narrow tasks matters most in the default mode. The check cannot see this setting.
- **Which agents and workspaces get an MCP server.** Each server's page under **Settings → MCP servers** has a switch per agent and a checklist of workspaces. **Settings → Repository → MCP servers** has the same choice for one repository (step 4). The check reports a server that is switched off for an agent or for new workspaces.
- **Which account an agent uses.** An account added under **Settings → AI Provider Accounts** (or with `orca account add`) replaces the agent's own sign-in for sessions that Orca starts. The check accepts either.

## What will still differ between people

- **Models and effort levels** depend on each account and plan. The check lists the models that are missing; `orca agent models --agent <id> --json` shows the effort levels each one accepts.
- **Costs** for images, video and API use come out of each person's own fal and OpenAI credit.
- **Claude account connectors** such as Linear are optional and personal. `mcp-and-media.md` only says when to use them if they are there.
- **Prices and rankings** in the guide were correct in December 2026 and will drift.
