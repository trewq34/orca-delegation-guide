# Starting and running workers

Orca's own guide is the authority on mechanics. Fetch it once per session and follow it:

```sh
"${ORCA_CLI_COMMAND:-orca}" skills get orchestration
```

Inside an Orca session `ORCA_CLI_COMMAND` holds the right command. Outside one, on Linux, use the name `setup.md` gives and never a bare `orca`, which is a different program there.

This file adds the user's policy and what was learned in testing. Where the two differ on whether to use subagents or whether to pass a model, this folder wins (`README.md`, rules 1 and 2).

## The command

```sh
"${ORCA_CLI_COMMAND:-orca}" orchestration worker-start --environment local --worktree current \
  --agent <agent> --model <model-id> --effort <level> \
  --task-title '<short title>' --spec-file <path-to-brief>
```

- Take `<agent>`, `<model-id>` and `<level>` from `routing.md`. `--effort` is refused without `--model`.
- `--environment local` keeps the worker on this machine.
- `--worktree current` shares your checkout. It is this guide's usual choice, and the flag is always passed. "Which worktree" below says when to use another value.
- For a one-line brief use `--spec '<text>'` in single quotes. For anything longer, write the brief to a file outside the repository (for example under `$TMPDIR`) and pass `--spec-file`. Never use heredocs; they can hang the shell.
- Add `--keep-open` when the user wants to watch the worker or talk to it afterwards.

Two examples, one per agent:

```sh
# Bug fix: Claude worker
"${ORCA_CLI_COMMAND:-orca}" orchestration worker-start --environment local --worktree current \
  --agent claude --model claude-opus-5-6 --effort high \
  --task-title 'Fix date parsing bug' --spec-file "$TMPDIR/brief-bug.md"

# Review of Claude-written changes: Codex worker
"${ORCA_CLI_COMMAND:-orca}" orchestration worker-start --environment local --worktree current \
  --agent codex --model gpt-6.2-sol --effort high \
  --task-title 'Review date parsing fix' --spec-file "$TMPDIR/brief-review.md"
```

The two examples show the form. It was run for both agents on 2026-12-23, on the machine the guide was written on (`claude-haiku-5-5` at `medium` and `gpt-6.2-sol` at `medium`), and each had the project's `CLAUDE.md` or `AGENTS.md` in its context. On 2026-12-24 it was run for every model and effort pair that `routing.md` names, and Orca reported each started as asked. If a start is refused, do only what the command prints and tell the user.

## Which worktree

A worker can share your checkout, join a worktree that already exists, or get a new one. `--worktree` decides:

| `--worktree` | The worker runs in | Use it when |
|---|---|---|
| `current` | Your own checkout | The usual choice: workers that only read, and workers that edit different files |
| `'path:<absolute path>'`, with no `--repo`, `--name` or `--base-branch` | A worktree Orca already knows. Another of your workers may have made it, and may still be open in it | A different job on what that worktree holds: a review by another model, or the next step on another model |
| `new-child --name <short-name>` | A new git worktree on a new branch | Workers would get in each other's way in a shared checkout (below), or the user wants the work on its own branch |

To give the same worker more work, send it a follow-up instead of starting a second worker in its worktree. Leave alone any worktree that neither you nor your workers created and the user did not name.

### What goes wrong in a shared checkout

A checkout has one set of files, one checked-out branch and one git staging area. Workers that share one must not:

- edit the same files at the same time, or run a build, formatter, generator or package install that rewrites files another worker is using (lock files, generated code, build output)
- stage, commit, stash, reset or switch branch. One worker's commit takes in whatever another has staged, and `git stash` takes away every worker's uncommitted edits to tracked files. In a shared checkout the workers edit and report; any commit there is yours to make, and only when the user wants one.

If workers have to commit, or their builds write to the same places, give each its own worktree. Do the same when you cannot tell where their builds write.

### What a new worktree starts with

- **The project's base ref, not your checkout.** In the test that was `origin/main`, so a commit that had not been pushed was missing. When the task has to build on such commits, add `--base-branch` with the branch that holds them; otherwise leave the default.
- **No uncommitted edits.** A worker that needs them has to work in your checkout. Committing them so that a new worktree gets them is the user's decision.
- **No untracked files, and no ignored files unless a `.worktreeinclude` file lists them** (next point). That can leave out this guide and `local.md`; without them, put the limits from `local.md` in the brief.
- **`.worktreeinclude` brings ignored files along.** Orca copies the paths listed in that file into every new worktree, but only the paths that git ignores. In the test the file was at the root of the project's main checkout. A listed path that is untracked and not ignored is not copied. The installer's `--local-only` makes git ignore `.orca` and each pointer file it says it kept out of commits, so a `.worktreeinclude` that lists those same paths carries them, `local.md` included, into each new worktree. A pointer file that git tracks is never copied; it arrives as last committed, with the pointer block only if that was committed. The file works without being committed, and listing it in `.git/info/exclude` keeps it out of `git status`. Creating or changing it is for the user to decide. In the first new worktree afterwards, check that `.orca/README.md`, `.orca/local.md` and the pointer block arrived.
- **It may stay open.** When the start receipt says `keptOpen=true`, the worker stays open after it finishes. Removing the worktree, below, ends it.

### Reviewing a change in a shared checkout

Tell the reviewer exactly which change to review: the files; a patch made with `git diff HEAD -- <paths>`, which leaves out files git does not track yet, so name those as well; or a commit range. Say that other uncommitted edits belong to other work and are not to be reviewed. The check on the reviewer's provider applies here as it does to any review (`README.md`, step 4). In the test, a reviewer asked for "the uncommitted changes" in a checkout that held two workers' edits read eight files and reported both workers' defects as one review. A reviewer given the file name read that file and reported its defect alone.

### Bringing the work back

1. Say in the brief whether the worker may commit. If it may, it commits on its own branch in its worktree, and does not push or merge. If not, it leaves its edits uncommitted and reports the files.
2. Have the change reviewed (the review rows in `routing.md`). First check that `local.md` allows the reviewer's provider (`README.md`, step 4). Start the reviewer in that worktree with `'path:<worktree path>'` and name the commit range, or the files if the edits are uncommitted. If the change is edited after that, have the edits reviewed too (`README.md`, rule 5).
3. Land the change only when the user asked for that, and on the branch they meant. If they did not ask, tell them the branch name and leave it. The project's own rules for landing changes come first: look in its `CLAUDE.md`, `AGENTS.md` and contributing guide, and at any protection on the branch.
   - The user's request to land the change covers committing it, and pushing its branch and opening a pull request where the project works that way.
   - If the worker left its edits uncommitted, commit the reviewed version on the worker's branch first. A merge or a pull request takes only what is committed.
   - Before pushing or merging, check that the branch will land exactly the intended changes, no more and no less, and that any required review covers that version.
   - Follow the project's rules from start to finish, whether they ask for a pull request or something else, and do not bypass its approvals or checks.
   - Merge locally only if the project allows it or has no rules on this. Check which branch your checkout is on (`git branch --show-current`) and that no worker is still editing there, then `git merge <branch>`.
4. Once the change has landed, or when the user says to, remove the worktree you created. Make sure no worker is still working in it and nothing in it is still wanted: removal stops its sessions and deletes the folder, ignored files included. Use the `workspace=` value from its start receipt:

   ```sh
   "${ORCA_CLI_COMMAND:-orca}" worktree rm --worktree 'id:<workspace value>' --delete-branch --json
   ```

   In the test this refused while the worktree held uncommitted changes, and named them. Do not add `--force` unless the user asks: it discards them. It ended the worker that was kept open there. It deleted the branch when the branch was merged (`branchDeleteOutcome` was `deleted`) and kept an unmerged one with its commits (`preserved`). Orca's help says older versions follow their own rule for the branch and may not report the outcome, so read the result and check with `git branch --list <branch>`. When the branch is not merged, leave out `--delete-branch` unless the user wants the branch gone.

A general request to clean up covers the worktrees you created whose branches are merged. Ask before removing one that holds unmerged commits or uncommitted work, or one you did not create.

Tested on 2026-12-24 in a scratch repository with five workers, Claude and Codex: `path:` and `new-child`, `--base-branch`, the `.worktreeinclude` copy (also after a fresh `--local-only` install), the two reviews, the merge and the removal. `current` is what every other worker test behind this guide used. The two effects of a shared staging area were shown with git alone. The tests started `new-child` with `--repo`, from a session in another project; the form without `--repo` was not run. The point about builds and generators was not tested, nor was a repository without a remote.

## Starting several

- Start independent workers together, up to about four at once, from one shell command. Orca's guide has the shell form in `references/parallel-start.md`; take only the form from it, and keep this file's flags (`--agent`, `--model`, `--effort`, and `--worktree current` unless the workers need separate worktrees). Start the rest as those return.
- Read each start receipt and do what it says. Then end your turn. Orca wakes you with each worker's report. Do not poll or run watch scripts; a script that checks the mailbox takes your mail and leaves Orca nothing to wake you with.
- Give workers that edit at the same time separate sets of files, or separate worktrees ("Which worktree").
- Run at most one Mythos or Fable worker at a time; they share one allowance.

## The brief

A worker starts with none of your context, so the brief is everything it knows. Include:

- the goal and what it is for, so the worker can make sensible choices at the edges
- the exact files or paths involved, what the worker may edit, and what it must leave alone
- constraints that are not obvious from the code
- what "done" means and the evidence to send back: the commands it ran and their output, not a statement that it worked
- the tools or MCP servers it needs, with an instruction to report a missing one instead of working around it
- what it may do beyond editing files: which commands, services and accounts it may use. Anything live, billable or sent outside the machine needs the user's approval first, and "read-only" should say so for tools as well as files
- for a worker in a new worktree, the limits from `local.md` that apply. Files that are not committed do not appear in a new worktree, so the worker may not have this guide or `local.md` unless a `.worktreeinclude` file carries them ("Which worktree")
- for read-only work, the sentence "Do not edit, create or delete any files"
- for a review, the changes themselves and what to look for, not your own conclusion
- the line "Do the work yourself. Do not start subagents or further workers", because the user's rule applies to workers too
- the line "Do not commit or push", unless the user asked for that

Ask for a short report: what changed, the evidence, and anything unresolved.

## When a worker reports

1. Check the settings in the report. The `worker_done` message carries the model and effort Orca started the worker with. If they differ from what you asked for, say so to the user, and treat the result as the work of the model that ran; run it again only if the user wants that. A model changed during the run (the safeguard fallback in `routing.md`) does not show there.
2. Check the evidence. Re-run a check yourself only where the report has a gap or contradicts something you know.
3. Treat what `claude-haiku-5-5` and `gpt-6-luna` report as leads to confirm, not as facts.
4. For changes that matter, arrange the review that `README.md` asks for (rule 5 and step 4), later edits included.
5. For follow-up work on the same task, continue the same worker with `orca orchestration send --to dispatch:<dispatch_id> --subject '<title>' --body '<instruction>'` instead of starting a new one. Start a new worker for unrelated work or for an independent review.
6. A reported failure stays a failure. Do not mark it completed.

## Retries

Read the failed worker's output first:

```sh
"${ORCA_CLI_COMMAND:-orca}" orchestration worker-read --dispatch <dispatch_id>
```

- If it skipped steps or stopped early, start the same task again with the same model one effort step higher, never past the limits in `routing.md`. If no higher effort is allowed, or you cannot tell what went wrong, treat it as a wrong approach (the next point). This form keeps the brief the task had (run on 2026-12-24):

  ```sh
  "${ORCA_CLI_COMMAND:-orca}" orchestration worker-start --environment local \
    --task <task_id> --retry-of <dispatch_id> \
    --agent <agent> --model <model-id> --effort <level>
  ```

- If its approach was wrong, the brief has to change. Start a new task with `--spec-file` as in "The command", on the model that "Retries" in `routing.md` names, and put what went wrong in the new brief.
- One retry in all. If the second attempt fails too, stop and report both attempts to the user. A third model rarely fixes what a clearer brief would.
- Do not retry after a refusal, a missing permission or a change that may have half-happened; report it.
- If `worker-start` itself fails, do only what the command prints. Do not rerun it on your own.

## Data boundaries

Each provider that runs a worker receives the brief and every file that worker reads.

- **Claude and Codex workers** run on the user's two subscriptions, and they are the only workers this guide uses. Anthropic receives what a Claude worker reads, and OpenAI what a Codex worker reads.
- **A repository's `local.md`** may mark its contents as confidential and add limits of its own. Read it straight after `README.md`.
- **Text models are never reached with an API key.** GPT models go through Codex. The OpenAI API key in `mcp-and-media.md` is for image models only.
- **Outside services** (search, media generation, any provider) must not receive the user's name, email, employer or project details in a query, prompt or file unless the user asks for that.
