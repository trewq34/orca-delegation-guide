<!-- orca-delegation:start -->
# Delegation in Orca

This workspace carries the user's guide for working in Orca: `.orca/README.md`. Read it at the start of every session, before you begin the first task, and follow it. Do this even if you do not expect to delegate: the guide decides when work goes to another model and which changes need an independent review. Read it again if it is no longer in your context.

Three rules from it apply at all times:

- Delegate only through Orca workers (`orca orchestration worker-start`). Do not use subagents of any kind: no Agent or Task tool, forks, workflows, or an agent's built-in sub-agents. This covers searches, reads and research too. Small tasks you do yourself.
- Give every worker an explicit agent, model and effort taken from `.orca/routing.md`. Do not rely on launcher defaults.
- Before a change is merged, deployed or sent to someone, have a model from a different family than its author review it. This includes changes you made yourself, and the review must cover the final version. The guide says how, and what to do if this repository does not allow the reviewer's provider.

If the user names a model, agent or effort, or explicitly asks for a tool that works through subagents, their request wins for that task. It does not cancel the review; only the user saying to skip the review does.

If you are a worker yourself (Orca's instructions in your prompt give you a Task ID and a Dispatch ID of your own), then for that task do the work you were given, do not delegate further, and leave the guide and the review to the session that started you. If the user later gives you other work directly, read the guide and follow it for that work, as any other session does.
<!-- orca-delegation:end -->
