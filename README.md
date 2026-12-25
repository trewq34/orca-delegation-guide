# Orca delegation guide

Instructions that tell agent sessions in Orca when to hand work to another model, which model and effort to use, and how to start the worker. The guide lives inside each repository that wants it. Nothing is installed machine-wide.

## What is here

| Path | What it is |
|---|---|
| `.orca/README.md` | The rules, when to delegate, and the steps. Agents read it at the start of every session, except workers, who follow their brief for the task it gives them |
| `.orca/routing.md` | Use case to model and effort, with fallbacks |
| `.orca/workers.md` | How to start, brief, check and retry Orca workers |
| `.orca/mcp-and-media.md` | MCP servers, media generation routes and costs, local tools |
| `.orca/setup.md` | How to set up a machine so the guide works the same there |
| `.orca/check.sh` | Checks a machine, Orca and a repository, and prints a fix for each thing that is missing |
| `.orca/mcp-servers.json` | The MCP servers the guide uses, in the form Orca's settings accept. Nothing loads it by itself |
| `.orca/openai-key.sh` | Stores the OpenAI API key for image models in the operating system's secret store, and makes images at OpenAI with it without printing it |
| `.orca/pointer.md` | The short block that goes into `CLAUDE.md` and `AGENTS.md` |
| `.orca/install.sh` | Copies the guide into a repository, new or existing, and sets a model for Claude sessions there |
| `CLAUDE.md`, `AGENTS.md` | Copies of the pointer block. Orca does not read `.orca/` by itself; these are the files Claude and Codex load when a session starts |
| `tests/`, `.github/workflows/guide-tests.yml` | Tests for the three scripts, and the GitHub workflow that runs them. They belong to this repository; the installer does not copy them |
| `LICENSE` | The licence the guide is shared under, MIT No Attribution (MIT-0). Anyone may copy the guide without keeping a notice, so the installer does not copy the licence |

## Set up a machine

The guide assumes Orca with Claude Code and Codex signed in, the servers in `.orca/mcp-servers.json` added in Orca, and an OpenAI API key stored for image models. [`.orca/setup.md`](.orca/setup.md) lists the steps and the accounts each one needs. To see what a machine is missing and how to fix it, run:

```sh
.orca/check.sh
```

It changes nothing. When an OpenAI API key is stored or set in `OPENAI_API_KEY`, it makes one free request to OpenAI to test it; `--offline` leaves out everything that needs the network. Each gap is printed with why it matters and the command or setting that closes it, and anything it could not find out is marked UNKNOWN. Add `--fix` and it applies the three fixes that are plain Orca commands (its skills for the agents, its status hooks, and adding the repository as a project); the first two change the whole machine. Everything else stays a printed step. It checks Orca too: that it is running, can start a worker on a chosen model and effort, has its skills and status hooks in place, lists both agents and the MCP servers, and has the repository as a project.

A shell cannot see whether a worker really starts on the model asked for, or whether Orca's sign-in to an MCP server works inside an agent. Step 7 of the set-up guide has a short worker test for both.

MCP servers are added in Orca's settings and nowhere else, so there is one sign-in for both agents. That is why this repository has no `.mcp.json`: only Claude Code would load it.

## Add it to a repository

Clone this repository once, then run the installer against each repository that should have the guide. It works the same on an existing repository and on a new one with no commits. The directory has to exist first. For a new project, create its directory and run `git init` there, or clone its empty repository.

```sh
gh repo clone trewq34/orca-delegation-guide ~/git/orca-delegation-guide
~/git/orca-delegation-guide/.orca/install.sh /path/to/repository
```

The installer copies the guide into `.orca/` and puts the pointer block into `CLAUDE.md` and `AGENTS.md`. It appends the block to a file that has none and refreshes a block that is already there; the rest of the file is left alone. A missing `AGENTS.md` is created with the block. A missing `CLAUDE.md` is created as the one line `@AGENTS.md`, because Claude Code does not read `AGENTS.md` by itself: through that import Claude gets the block and whatever else `AGENTS.md` says. If `AGENTS.md` cannot be given the block, for example because it is a link to a file elsewhere, its marker lines are damaged or writing it fails, `CLAUDE.md` is created with the block itself. The same goes for `--local-only`, below. If `CLAUDE.md` is already there as an ordinary file of no more than 64 KiB that holds nothing but imports, one of them a line that reads `@AGENTS.md` or `@./AGENTS.md`, Claude gets the block through that import. Once `AGENTS.md`, an ordinary file too, holds the block, `CLAUDE.md` gets none, and a whole copy it already holds is taken out. In every other case, a heading or a sentence beside the import among them, `CLAUDE.md` is treated as above. Nothing else comes across: this README, the licence, the tests and the workflow stay here. It never writes through a symbolic link: it names the link, leaves it alone and installs the rest, or installs nothing if `.orca` itself is a link. If one of the two files is a link to the other, the block goes into the real file only.

The installer also sets a model for Claude sessions in that repository: the one the guide recommends for the session that coordinates, `claude-opus-5-6` at `high`. It writes the two entries into the repository's `.claude/settings.json`. Commit that file with the guide: the model then reaches every clone of the repository, and nothing has to be set on each machine. `.orca/check.sh` says when a commit does not hold it. Your own Claude settings and your other repositories stay as they are.

These are defaults for everyone who works in that repository. A person's own `.claude/settings.local.json` there wins over them, and a session started with a model of its own, as every worker is, does not use them; neither does one where an environment variable or a managed setting names the model.

A model the file already names is left alone, and so is everything else in it: an effort already there is kept, and the entries are added without rewriting the rest. Adding to a file that is already there takes `jq`; without it the installer leaves the file alone and prints the two entries. `--no-model` skips the step. "Your own seat" in `.orca/README.md` says when such a session hands over to a stronger model.

Add `--local-only` to keep the guide out of that repository's commits, for example in a shared or work repository:

```sh
~/git/orca-delegation-guide/.orca/install.sh --local-only /path/to/repository
```

This lists the guide in the repository's private `.git/info/exclude`. The model then goes into `.claude/settings.local.json`, your personal settings for that repository, which is kept out of commits in the same way; each machine that should have it runs the installer. It cannot hide a change to a file that git already tracks, whether that is `CLAUDE.md`, `AGENTS.md` or a guide file, and a rule in a `.gitignore` can override it; the installer says so when either applies. It exits with code 1 if git still shows guide files. If it can tell beforehand that it cannot use the exclude file, for example because the directory is not in a git repository or `.git` is a symbolic link, it installs nothing and exits with code 1.

With `--local-only` a missing `CLAUDE.md` is created with the block itself and not as an import: a new git worktree gets a tracked `AGENTS.md` as last committed, without the block. Claude then does not see what else `AGENTS.md` says. A `CLAUDE.md` that is already there and holds nothing but imports, `AGENTS.md` among them, stays that way, whether you wrote it or an earlier run without `--local-only` did, and the installer does not keep it out of commits; it prints a note. For the `--local-only` layout, delete `CLAUDE.md` and run the installer again: it is then created with the block, and kept out of commits unless git tracks it.

## Update the guide

Edit the files here, commit and push, then run the installer again in each repository. It replaces the guide files and refreshes the pointer block. If one of the block's two marker lines is missing, or they are repeated or out of order, it leaves that file unchanged and says what it found. It never touches `.orca/local.md`.

Before committing a change to a script, run the tests:

```sh
tests/run.sh
```

They drive `check.sh`, `install.sh` and `openai-key.sh` with stand-in commands and dummy keys, so they start no workers, call no outside service and spend nothing. On a Mac the key tests store a dummy key in the Keychain under their own item name and delete it. GitHub runs the same tests on Linux after each push that touches a script or a test.

## Notes for one repository

Put anything that applies to a single repository in that repository's `.orca/local.md`, for example "treat everything here as confidential". Agents read it straight after `.orca/README.md`, and it wins where it differs from the general guide.

## Things to know

- **Worktrees.** Files that are not committed do not appear in a new git worktree, and Orca starts a new worktree from the project's base ref, not from your checkout. So a worker in a new worktree sees the guide only if it is committed in that base, or if a `.worktreeinclude` file carries it: Orca copies the paths that file lists into each new worktree when git ignores them, as it does with the files that `--local-only` keeps out of commits. `.orca/workers.md` has the detail and the limits under "Which worktree".
- **Scripts that can reach the key.** `.orca/check.sh` and `.orca/openai-key.sh` can use the stored OpenAI key, and each repository has its own copy. In a repository that other people can commit to, a commit can change that copy, and keeping the guide out of git with `--local-only` does not prevent it: git replaces an ignored file when an incoming commit tracks the same path. There, run the copies in your own clone of the guide's repository instead, and look at any change to that repository's `.orca/` before running its scripts.
- **Sharing.** The guide holds no keys or account details, and each person signs in with their own accounts. The picks in `routing.md` rest on published benchmarks and on a few small tests run on one person's accounts and plans; each row says which. Check them against your own accounts before relying on them.
- **It goes stale.** Model IDs, effort levels and prices were checked on 2026-12-23. `.orca/check.sh` reports models the guide names that a machine no longer offers.
