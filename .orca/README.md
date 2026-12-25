# Orca delegation guide

This folder tells an agent session running in Orca when to hand work to another model, which model and effort to use, and how to start the worker. It also says which changes need an independent review. Read this file at the start of every session, before you begin the first task, even if you do not expect to delegate: whether to delegate is one of the things it decides. If you are a worker, your brief is enough for the task it gives you; if the user later gives you other work directly, read this file first and follow it for that work. Open the other files when you reach the step that needs them.

| File | Read it when |
|---|---|
| `routing.md` | You are choosing the model and effort for a piece of work |
| `workers.md` | You are about to start, brief, check or retry a worker |
| `mcp-and-media.md` | The work needs an MCP server, an image, video, audio or 3D asset, or a local tool such as a PDF or image converter |
| `setup.md` | Something the guide depends on is missing or refused, or the user asks how to set up a machine |
| `local.md`, if it exists | Always, straight after this file. It holds this repository's own additions, and where it differs from the rest of the guide it wins |

`check.sh` compares this machine, Orca and this repository with what the guide expects, and prints a fix for each gap. Run plainly it changes nothing, though it makes one free request to OpenAI to test the key when one is stored or set in `OPENAI_API_KEY` (`--offline` leaves that out), so run it whenever a worker will not start, a model is refused or a tool is missing. `check.sh --fix` also applies three of the fixes, two of which change Orca for the whole machine; run it that way only when the user asks. `mcp-servers.json` lists the MCP servers the guide uses; they are added in Orca's settings, and no agent loads the file by itself. `openai-key.sh` keeps the OpenAI API key for image models in the operating system's secret store and makes images at OpenAI with it, without ever printing it; `mcp-and-media.md` shows how to use its `image` command. These two scripts can reach the stored key, so do not run a copy that someone else has changed (on a branch or pull request, say) until the user has looked at the change. `pointer.md` and `install.sh` are how the guide is copied into a repository; leave them alone unless the user asks you to install or update it.

The models, efforts and prices here were last checked on 2026-12-23, on the machine the guide was written on. On 2026-12-24 every model and effort pair that `routing.md` names as a pick or fallback was started as a worker on that machine, and each ran as asked.

## The rules

These come from the user and apply to every session, whichever agent you are.

1. **Delegate only through Orca workers. Never use subagents.** Work happens in one of two places: your own session, or an Orca worker started with `orca orchestration worker-start`. Do not use the Agent or Task tool, forks, workflows, or an agent's built-in sub-agents. This includes searches, reads and research, which Orca's own orchestration guide would otherwise leave with subagents; the user's rule replaces that default. The reason is control: a worker runs on the model and effort you chose, shows up in Orca where the user can watch and steer it, and reports back through one channel. A subagent inherits your model and is invisible to the user.
2. **Give every worker an explicit agent, model and effort**, taken from `routing.md`. Those tables are the user's standing choice of model, so they satisfy the orchestration guide's condition that `--model` is added only when the user named one. Never rely on a launcher default: each one is wrong for worker use (see "Defaults to avoid" in `routing.md`).
3. **What the user says in the conversation wins.** If they name an agent, model or effort for a task, use it, and start a worker for it even when the task is small. If their choice goes against a limit in `routing.md` (an effort below a family's floor, for example), use it and say so in one line. If they explicitly invoke a skill or tool that works through subagents (a review command, a workflow), that request stands for that task; tell them it will use subagents and carry on unless they redirect it. None of these choices cancels the review in rule 5; only the user saying to skip it does. If they name the reviewer, use that one, but ask first if `local.md` does not allow its provider. If it is from the author's family, step 4 under "Steps" says what that means for merging.
4. **Ask before spending money or sharing private material.** Paid media generation and extra providers are covered in `mcp-and-media.md` and "Data boundaries" in `workers.md`.
5. **Changes that matter get an independent review, whoever made them.** Before a change is merged, deployed or sent to someone, have a model from a different family than its author review it, as step 4 under "Steps" describes. Work you did in your own session counts too, even if no other worker was involved. The review has to cover the final version: if anything changes after it, fixes for its findings and resolved merge conflicts included, have those edits reviewed as well before the change goes out. The same reviewer can do that if it meets the review requirements for those edits too: what counts is who made them.

## Do it yourself or start a worker

Decide this first; the rows in `routing.md` come afterwards, once you know the work is going to a worker.

Do the work in your own session when it is small or needs what you already know:

- answering a question, a quick edit, a single lookup, a handful of tool calls
- planning the session's own work, splitting it, checking results and writing the final answer, which are the coordinator's job (a plan or specification that is itself the thing the user asked for can go to a worker)
- anything where explaining the context to a worker would take longer than doing it

Start a worker when one of these holds:

- `routing.md` names a different model, or a higher effort, for the task than the one you are running on, and the task produces something that will be kept: a change, a document, a review, a report
- the work splits into independent pieces that can run at the same time
- the work is long or noisy (a broad search, bulk edits, a long build, many documents) and would fill your context
- you need a check that is not anchored on your own reasoning: a review of changes you made, or a verification of a result
- the user asks for workers, or names an agent or model

Do not start a worker for a task that takes fewer steps than writing its brief. A worker starts with none of your context and costs a start-up, a brief and a report. Rules 3 and 5 are the exceptions: a worker the user asked for, and the review of a change that matters, are started however small the task is.

## Steps

1. Name the task type and find its row in `routing.md`. If two rows fit, pick the more specific one; if neither is more specific, the one that matches the riskiest part of the work.
2. Check the row's "Needs" column. If a tool or MCP server is missing, see `mcp-and-media.md`; tell the user what is missing instead of quietly using a weaker route.
3. Write a self-contained brief and start the worker as `workers.md` describes: at most about four at once, then end your turn. Orca wakes you when a worker reports.
4. When a worker reports, check its evidence before you rely on it. For changes that matter (anything that will be merged, deployed or sent to someone), whether a worker made them or you did, have a model from a different family review them (the review rows in `routing.md`). The reviewer's provider then sees the changes: if `local.md` does not allow that, use a second model from the permitted family and tell the user the review was not independent. A review from the author's own family is not enough by itself to merge, deploy or send the change: unless `local.md` says it is, ask the user whether to go ahead on that review alone.
5. If a worker failed, follow "Retries" in `routing.md` for the model and effort, and "Retries" in `workers.md` for the commands.
6. Report to the user per task: the outcome, the evidence, and anything still open.

## Your own seat

The session that coordinates is not a worker, and you cannot change your own model. The installer sets a default for this repository: `.claude/settings.json` names `claude-opus-5-6` at `high` for Claude sessions here, unless that file already named a model or an effort, which stay as they were. The file is committed with the guide, so every clone has it; where the guide was installed with `--local-only`, the entry is in `.claude/settings.local.json` instead. The user changes it there, and a person's own `.claude/settings.local.json` wins over the shared file. A session started with a model of its own, as every worker is, uses neither. If you are running on something else, carry on and follow the same tables.

Opus is the seat for ordinary work. If you are a Claude session that coordinates, hand the work to a stronger lead when it is a plan that will run for days, or one of more than about ten workers whose results depend on each other. Do it before the work starts, not midway. Do not do it while you are doing a worker's task, if you already run on `claude-mythos-5-2` or `claude-fable-5-2`, or if the user has said which model should coordinate. The lead is a separate conversation, and it knows only what your hand-over tells it.

1. Find the lead: the first of `claude-mythos-5-2` and `claude-fable-5-2` that this workspace offers. If it offers neither, or the list cannot be read, stay in your seat.

   ```sh
   orca="${ORCA_CLI_COMMAND:-orca}"
   lead=""
   offered="$("$orca" agent models --agent claude --worktree current)" || offered=""
   for model in claude-mythos-5-2 claude-fable-5-2; do
     if printf '%s\n' "$offered" | grep -q "^$model[[:space:]]"; then lead="$model"; break; fi
   done
   ```

2. Write the hand-over to a file outside the repository, as you would a worker's brief, and keep its path in `brief_path`. Begin it with: "You are taking over as the session that coordinates this work. Before anything else, reply with one line that starts `Taking over` and names the model you run on. Then read `.orca/README.md`, and `.orca/local.md` if it exists, before you start work: you coordinate now, so the guide's rules, its reviews included, are yours to follow. Any Task or Dispatch IDs below belong to other workers." Then give the user's request in their own words; the workspace and branch; what has been decided, and what the user has and has not approved; what is done and where it is; workers still running, with their dispatch IDs; what is open, and what comes next. Leave keys and passwords out.

3. Start the lead. Use `medium`, or `high` when the plan itself is the hard part.

   ```sh
   brief="$(cat "$brief_path")" && [ -n "$brief" ] &&
     "$orca" agent launch --agent claude --worktree current \
       --model "$lead" --effort medium --prompt "$brief" --focus --json
   ```

   Keep the `sessionId` from the reply in `session_id`. If the command fails or times out, do not start a second one: do what its error says, which for a lost reply is the same command with `--retry-launch`.

4. Confirm that the lead took over, with `"$orca" agent read "$session_id"`. A launch succeeds even when the model cannot be used, so the reply to the launch is not enough.
   - It shows the `Taking over` line, and the line names the model you chose: go to step 5.
   - It says the model could not be used: nothing was started. If the other model is offered, start the lead on that one, once.
   - Neither yet: wait half a minute and read once more. If it is still neither, the lead may yet start late, so do not carry on as if it had not: tell the user that the hand-over is not confirmed and which tab it is in, and do no more work on the task until they say which session continues.

5. Tell the user in one line that the work continues in the new tab, and do no more work on the task.

Why Opus and not the stronger model throughout: the research behind this guide found two cost tests of the lead seat, both of the 5.5 generation, and in each a Fable-class lead cost more for the same result. The case for the stronger lead is the vendor's positioning and runs of many workers over days, which is where the hand-over applies. Checked on 2026-12-24: a Claude session that Orca started in a repository whose `.claude/settings.json` named a model ran on that model, and in Claude Code a model in `.claude/settings.local.json` won over the shared file; a launch as in step 3 started a session on `claude-mythos-5-2` that had this guide's pointer block; a session started with the opening line of step 2 answered with its `Taking over` line, which a read straight after the launch did not yet show and a read half a minute later did; and a launch with a model that cannot be used succeeded and left a session that only said so. `--focus` was not part of those runs, a real hand-over of work in progress was not made, and what the seat costs and how well it coordinates were not measured here.

## Keeping this current

Model IDs and effort levels change. Before the first worker of a session, or when a start is refused, compare against the live catalogue:

```sh
"${ORCA_CLI_COMMAND:-orca}" agent installed
"${ORCA_CLI_COMMAND:-orca}" agent models --agent claude
"${ORCA_CLI_COMMAND:-orca}" agent models --agent codex
```

If a model named here is gone, use the row's fallback and tell the user which file needs updating. Do not substitute a model the tables do not name without saying so.

The choices in `routing.md` age as well as the names. Tell the user they are due a second look when either maker ships a new model, when a model that a row names is withdrawn, or when three months have passed since the date above. A second look means: start with the rows whose first pick the change touches and the rows graded Thin or None; where a pick would change, test it through workers first (the same brief to each candidate, judged blind by models from two families) and write the result into the row; then update the date.

The guide is kept in its own repository, `trewq34/orca-delegation-guide` on GitHub, and installed from there into each repository that uses it. Lasting changes belong in that repository; an edit made only to an installed copy is overwritten by the next install. Notes that apply to one repository alone go in its `local.md`, which the installer never touches.
