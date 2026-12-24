<!-- orca-delegation:start -->
# Delegation in Orca

This workspace carries the user's guide for handing work to other models: `.orca/README.md`. Read it before you delegate anything, and follow it.

Two rules from it apply at all times:

- Delegate only through Orca workers (`orca orchestration worker-start`). Do not use subagents of any kind: no Agent or Task tool, forks, workflows, or an agent's built-in sub-agents. This covers searches, reads and research too. Small tasks you do yourself.
- Give every worker an explicit agent, model and effort taken from `.orca/routing.md`. Do not rely on launcher defaults.

If the user names a model, agent or effort, or explicitly asks for a tool that works through subagents, their request wins for that task.

If you are a worker yourself (your prompt has Task and Dispatch IDs), do the work you were given and do not delegate further.
<!-- orca-delegation:end -->
