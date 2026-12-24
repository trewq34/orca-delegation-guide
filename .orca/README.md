# Orca delegation guide

This folder tells an agent session running in Orca when to hand work to another model, which model and effort to use, and how to start the worker. Read this file before you delegate anything. Open the other files when you reach the step that needs them.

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
3. **What the user says in the conversation wins.** If they name an agent, model or effort for a task, use it, and start a worker for it even when the task is small. If their choice goes against a limit in `routing.md` (an effort below a family's floor, for example), use it and say so in one line. If they explicitly invoke a skill or tool that works through subagents (a review command, a workflow), that request stands for that task; tell them it will use subagents and carry on unless they redirect it.
4. **Ask before spending money or sharing private material.** Paid media generation and extra providers are covered in `mcp-and-media.md` and "Data boundaries" in `workers.md`.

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

Do not start a worker for a task that takes fewer steps than writing its brief. A worker starts with none of your context and costs a start-up, a brief and a report.

## Steps

1. Name the task type and find its row in `routing.md`. If two rows fit, pick the more specific one; if neither is more specific, the one that matches the riskiest part of the work.
2. Check the row's "Needs" column. If a tool or MCP server is missing, see `mcp-and-media.md`; tell the user what is missing instead of quietly using a weaker route.
3. Write a self-contained brief and start the worker as `workers.md` describes: at most about four at once, then end your turn. Orca wakes you when a worker reports.
4. When a worker reports, check its evidence before you rely on it. For changes that matter (anything that will be merged, deployed or sent to someone), have a model from a different family review them (the review rows in `routing.md`). The reviewer's provider then sees the changes: if `local.md` does not allow that, use a second model from the permitted family and tell the user the review was not independent.
5. If a worker failed, follow "Retries" in `routing.md` for the model and effort, and "Retries" in `workers.md` for the commands.
6. Report to the user per task: the outcome, the evidence, and anything still open.

## Your own seat

The session that coordinates is not a worker, and you cannot change your own model; the user sets it. The research behind this guide recommends `claude-mythos-5-2` at `medium` for the coordinator (`high` for large plans), with `claude-fable-5-2` as the backup. If you are running on something else, carry on and follow the same tables.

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
