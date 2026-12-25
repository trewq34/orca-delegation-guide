# Routing: which model and effort for which work

Every pick here is for an Orca worker (see `README.md`, rule 1). Find the row that matches the task, start the worker with that model and effort, and use the fallback only when the first choice is unavailable or the row says when to prefer it. A fallback is a substitute, not a second attempt: for a worker that failed, see "Retries".

## The model decides the agent

Pass the model ID exactly as written. Its form tells you which `--agent` to use.

| Model IDs | `--agent` | Paid from | Effort levels |
|---|---|---|---|
| `claude-mythos-5-2`, `claude-fable-5-2`, `claude-opus-5-6`, `claude-sonnet-5-6`, `claude-haiku-5-5`, `claude-opus-5-5` | `claude` | Claude subscription | `low` `medium` `high` `xhigh` `max` |
| `gpt-6.3-astra`, `gpt-6.2-sol`, `gpt-6.1-terra`, `gpt-6-luna` | `codex` | ChatGPT subscription | `low` `medium` `high` `xhigh` `max` (plus `ultra` on all but Luna, and `persistent` on Astra; see below) |

GPT models are used through `codex` and nowhere else. Do not reach them with an OpenAI API key: the key that `mcp-and-media.md` describes is for image models only.

## Effort rules by family

The same label means different things in each family, so do not carry a level from one family to another. Where a row names an effort, the row wins; these rules are for work no row covers and for choosing within the range a row gives.

- **Claude Opus 5.6 and Sonnet 5.6:** `low` and `medium` are real options. Use `high` for bug fixes and whenever nobody will re-check the result. `xhigh` and `max` rarely pay: on Opus 5.6, `max` adds a few points for more than four times the run time.
- **Claude Mythos 5.2 and Fable 5.2:** `high` when it does the work. Do not use `max` for coding: it scored lower than `high` in testing, cost about six times as much and timed out on one attempt in six. The security row is the one exception.
- **Claude Haiku 5.5:** `medium`.
- **GPT models:** never below `medium`; at `low`, Astra and Sol lose a large share of their ability. Use `xhigh` and `max` only where a row says so. Do not use `ultra` or `persistent` on a worker unless the user asks. `ultra` lets Codex start sub-agents of its own, which `README.md` rule 1 forbids. `persistent` uses far more of the allowance, and its measured gains are the maker's own, on a few very long tasks.

When two picks are of comparable quality and reliability for the task, the cheaper one per solved task wins. Nobody publishes how fast each model uses a subscription, so the guide goes by API price per solved task in the one benchmark that measures it. There the order from cheapest, each at the effort the benchmark ran it, is: `gpt-6.2-sol` (`max`), `claude-sonnet-5-6` (`high`), `claude-opus-5-6` (`high`), `gpt-6.3-astra` (`max`), `claude-haiku-5-5` (`max`; cheap per token, but poor at coding), `claude-fable-5-2` (`high`; about six times Opus 5.6).

Cost should decide on a small, self-contained task with a clear right answer. In the tests of 2026-12-23 and 2026-12-24 that a script could score (a Terraform module, questions on a long PDF, data analysis, an incident, copy with hard limits) every candidate got full marks, the cheapest included; the rows they cover give the detail.

## Limits on specific models

- **Mythos and Fable share one usage allowance and use many tokens.** Run at most one Mythos or Fable worker at a time, and only for rows that name it. Whether either is covered by a plan or billed as extra usage depends on the plan, so check before the first such worker on a new account. Claude's usage limits were doubled until 3 January 2027, which covers the days this guide was tested: expect about half that room afterwards.
- **Safeguard fallback.** A Fable 5.2 or Opus 5.6 session that trips a safety filter is moved to an older model and stays there for the rest of the run. Mythos 5.2 does not have the cyber filter, which is why it is the pick for security review and vulnerability finding.
- **Work Opus 5.6 will not do.** Opus 5.6 refuses work on model pretraining, and Opus 5.6 and Sonnet 5.6 pass most research in cryptography, number theory, complexity theory and quantum algorithms to the 5.5 models. For that work use `claude-mythos-5-2` or `claude-opus-5-5`.
- **Small models misreport.** Check the claims of `claude-haiku-5-5` and `gpt-6-luna` before relying on them.

## Defaults to avoid

Always pass `--agent`, `--model` and `--effort` together. Left alone, the launchers choose badly for worker use. These are the defaults seen on 2026-12-23 on the machine the guide was written on; another machine's may differ, which is one more reason to pass all three:

| Launcher | What it would pick | Why not |
|---|---|---|
| `codex` | `gpt-6-astra` at `ultra` | An older model at the most expensive effort |
| `claude` | `claude-fable-5-2` | Heavy token use, draining the allowance shared with Mythos |
| `codex` with only a model | `low` on `gpt-6.3-astra`, `gpt-6.2-sol` and `gpt-6.1-terra` | Below the `medium` floor for GPT models |

Use full model IDs, not the aliases `opus`, `sonnet`, `haiku` or `fable[1m]`; an alias moves to a newer model without these tables being re-checked. Leave the `-healthcare`, `cyber` and `daybreak` variants alone unless the user asks for one.

## Evidence grades

Each row carries a grade. Where the choice of model and the choice of effort rest on different evidence, the cell gives a grade for each. *Strong*: independent results on current models agree with the maker's guidance. *Moderate*: one independent result, or agreement only among interested parties. *Thin*: maker claims, small samples, or tests on older models. *None*: a pick by analogy. Follow thin and ungraded rows by default, but a user preference or a result in front of you outweighs them.

The benchmarks behind the coding rows measure application code, and none found covers infrastructure code. In a test on 2026-12-24 the first pick and the fallback of the feature row and of the scoped-edit row each built a Terraform module that passed all 30 hidden test cases, so use the coding rows as the starting point for Terraform. Other infrastructure code (Kubernetes, Helm, access policy) is untested.

## Coding

| Use case | Model and effort | Fallback | Needs | Evidence |
|---|---|---|---|---|
| Feature or refactor across several files | `claude-opus-5-6` `medium`; `high` when nobody re-checks it | `gpt-6.3-astra` `medium` | Tests the worker can run | Strong |
| Bug fix or root-cause debugging in existing code | `claude-opus-5-6` `high` | `gpt-6.3-astra` `high` | A way to reproduce the bug | Strong |
| Scoped edit: one module, one test file or one configuration file | `claude-sonnet-5-6` `medium`; `low` when a check covers what the edit is meant to do, not only its syntax | `gpt-6.2-sol` `medium` | A check of what the edit does (a test, a plan, a dry run); a lint or validate step at the least | Strong on the model; thin on the effort |
| Working web app from a spec, whether it takes minutes or many hours | `claude-sonnet-5-6` `high` | For a build of up to about an hour: `gpt-6.2-sol` `medium` (cheapest) or `gpt-6.3-astra` `max` (highest score). For a longer build: `gpt-6.3-astra` `xhigh` | A browser check. Looks are a separate task: see "Design as code" | Strong for a single app, which in the benchmark took this pick 14 minutes and `gpt-6.3-astra` an hour. Moderate on the model for a longer build: in the one such result the reports cite, this model scored level with `gpt-6.3-astra` at less than half the cost, at an effort the report does not give. The one-hour line between the two fallbacks is this guide's own. Two outside reviewers moved long web builds to this row, one at `high` and one at `max`; `high` follows the family rule that `max` rarely pays. Not tested here |
| Port between languages, or a long build that is not a web app | `gpt-6.3-astra` `xhigh`, retried once at `max` if it falls short | `claude-opus-5-6` `high` for a port; `claude-mythos-5-2` `high` for another long build | For a port, behaviour tests taken from the original program; for a build, tests the worker can run | Strong on the model for ports, measured at `max`; thin on the effort. Thin on the port fallback: two outside reviewers put `claude-opus-5-6` there in place of Mythos, and the score one of them gave for it could not be confirmed. Not tested here |
| Bounded terminal task with a verifier | `claude-opus-5-6` `medium` | `gpt-6.2-sol` `medium` | A check the worker can execute | Strong |
| Bulk mechanical edits | `claude-sonnet-5-6` `low` | `gpt-6-luna` `high` | Validate and lint afterwards | Moderate |
| Read-only search, summaries, classification | `claude-haiku-5-5` `medium` | `gpt-6-luna` `high` | A check on what it reports | Strong for lookups; thin for summaries |
| Long unattended run: many hours or more | Security review, and the work listed under "Work Opus 5.6 will not do", go by their own rows however long the run. Otherwise, for a run of hours: `claude-opus-5-6` `high`, except that a web app or a port goes by its own row. For a run of days: `claude-mythos-5-2` `high` whatever the work, web apps, ports and migrations included | `claude-mythos-5-2` `high` in place of Opus; `claude-fable-5-2` `high` in place of Mythos | Tight scope, checkpoints, hard limits on what it may change, and whatever the row for the kind of work needs (a live database change still needs its rehearsal and the user's approval) | Thin. Opus 5.6 beats Fable 5.2 (the same underlying model as Mythos 5.2) on two independent benchmarks of long tasks, and on a third, which prices each solved task, it costs about a sixth as much; the maker recommends Fable for days of unattended work. Two outside reviewers chose the split between hours and days. Not tested here |
| Retry after a failed attempt | See "Retries", after the last table | None | Read the failed worker's output first, and put what went wrong in the new brief | Thin: maker guidance, to raise the effort when steps were skipped, and to start with Opus 5.6 and move to Fable when it still falls short at a higher effort. Two outside reviewers asked for a middle step after `claude-sonnet-5-6`, and one of them after `gpt-6.2-sol` too; the other steps follow the same pattern and are this guide's own. Not tested here |

## Review

Have a model from a different family than the author do the review; it catches more than a second pass by the same family. `README.md` (rule 5 and step 4) says when a review is needed and what to do when the other family is not allowed. A test on 2026-12-24 with planted defects could not check that claim: reviewers from both families found them all.

| Use case | Model and effort | Fallback | Needs | Evidence |
|---|---|---|---|---|
| Review of changes written by a GPT model | `claude-opus-5-6` `low` or `medium`; `high` for risky changes | `claude-sonnet-5-6` `low` | Reviewers miss build and pipeline errors, so also run the build, the tests and any dry run the project has | Moderate on the model and effort (one vendor's test); thin on pairing families. In a test on 2026-12-24 this pick at `medium` and the fallback each found all 16 defects planted in a change, with no false alarms on that change |
| Review of changes written by a Claude model, including your own if you are one | `gpt-6.2-sol` `high` | `gpt-6.1-terra` `high` when a short, low-noise review matters | The same | Moderate on the model; thin on pairing families. In the same test this pick found all 16 planted defects and the fallback 15, with no false alarms on that change |

## Seeing and clicking

| Use case | Model and effort | Fallback | Needs | Evidence |
|---|---|---|---|---|
| Read a screenshot, chart or diagram | Do it in your own session. For a batch: `claude-opus-5-6` `medium`, `high` when exact chart values matter | `gpt-6.1-terra` `medium` for volume | A crop-and-zoom tool (ImageMagick); it helps more than a stronger model | Moderate |
| Drawings, schematics, dense professional files | `claude-opus-5-6` `high` | `claude-mythos-5-2` `high`; `gpt-6.3-astra` `high` | Pages sent as images, not as PDF | Moderate |
| Fix a bug reported with a screenshot | `claude-opus-5-5` `high` | `claude-mythos-5-2` `medium` | The image path in the brief | Moderate on the model; thin on the effort |
| Bulk scans and PDFs to text and tables | Run a specialist parser (PaddleOCR-VL) first, then give the text to the worker the task calls for | Read a few pages in your own session | The parser installed; poppler | Thin |
| Questions over long PDFs | `gpt-6.3-astra` `high` | `claude-opus-5-6` `high`, and first choice when an invented fact would be costly | Text extraction and page rendering (poppler or PyMuPDF), and code the worker can run on the text; the tools matter more than the model. A Codex worker on this model holds about 272,000 tokens, so it has to search a long document with code and cannot read it whole | Moderate. Benchmarks disagree on the order. In a test on 2026-12-23 both picks, and `claude-mythos-5-2` `high`, answered 30 of 30 questions on a 201-page report with these tools and invented nothing; the first pick was fastest |
| Watch a screen recording or demo video | Extract frames with ffmpeg, then `claude-opus-5-6` `medium` reads them | None through these agents | ffmpeg | None |
| Operate a desktop application | `claude-opus-5-6` `medium`; `high` at most | `claude-sonnet-5-6` `medium` | Computer-use access, which may only work in an interactive session | Strong on which model; none on effort |
| Test a web app by driving a browser | `claude-opus-5-6` `medium` | `claude-sonnet-5-6` `medium`; `gpt-6.2-sol` `high` with Playwright | Orca's built-in browser or Playwright; keep a scripted test for later runs | Thin |

## Design as code

| Use case | Model and effort | Fallback | Needs | Evidence |
|---|---|---|---|---|
| New interface or landing page from a brief | `gpt-6.3-astra` `xhigh`; `max` for several pages | `claude-mythos-5-2` `high` | Generated imagery (see `mcp-and-media.md`), a browser screenshot loop, a style brief | Strong on the model, though `claude-opus-5-6` was not ranked; thin on the effort |
| Components, or work inside an existing design system | `claude-opus-5-6` `high` for a new component or a new combination of existing ones; `claude-sonnet-5-6` `high` to repeat an established pattern | `claude-mythos-5-2` `high` in place of Opus | The design system or a reference in the brief | Thin: practitioner reports for both picks, none a head-to-head test. The one component board the reports cite puts Fable 5.2 joint first but has no row for Opus 5.6, Sonnet 5.6 or Astra, so it does not show Mythos ahead of them. Two outside reviewers chose this order to spare the Mythos allowance. Not tested here |
| Mock-up, screenshot or Figma file to code | `gpt-6.3-astra` `xhigh`; one retry at `max` if it falls short | `gpt-6.2-sol` `high` (value); `claude-mythos-5-2` `high` | A browser comparison against the original | Moderate on the model; thin on the effort |
| Check a build against its design and fix mismatches | `claude-sonnet-5-6` `medium` | `claude-opus-5-6` `medium` | Browser screenshots; one defect per round, two rounds at most | Thin |
| SVG icons and simple illustrations | `gpt-6.2-sol` `high` | `claude-mythos-5-2` `high`. For logos that must be true vectors, see `mcp-and-media.md` | Render the SVG and look at it | Moderate |
| Diagrams: Mermaid, D2, Graphviz, PlantUML, draw.io | `claude-opus-5-6` `medium` | `gpt-6.2-sol` `medium`. In the test a Codex worker could not start the browser that Mermaid's command-line renderer needs: render for it, or use a Claude worker | A renderer or validator in the loop; written layout rules; whether the source must stay easy to edit, because a tidier picture is often bought with layout tricks in the source | Thin: one blind test on 2026-12-24, three Mermaid diagrams. All three candidates drew every item correctly, and two judges gave the same order by a narrow margin: the fallback first for the cleanest source, this pick a point behind with the best pictures, `claude-sonnet-5-6` `medium` third |
| Charts and dashboards | `claude-opus-5-6` `high` | `gpt-6.3-astra` `high`; `claude-sonnet-5-6` `medium` for routine charts | Run the plot and look at it | Thin: one blind test on 2026-12-24, five charts from one brief. Two judges gave the same order: this pick first, `gpt-6.3-astra` `high` second, then `claude-sonnet-5-6` `medium` and `claude-opus-5-5` `high` too close to call |
| Slide deck as a .pptx file | `claude-opus-5-6` `high` | `gpt-6.3-astra` `max`; `claude-sonnet-5-6` `medium` for exact edits to an existing deck | python-pptx; slides rendered to images (LibreOffice) so the worker can look and fix | Thin: one blind test on 2026-12-23. Two judges both ranked this pick first, narrowly, over the fallback and `claude-mythos-5-2` `high`, and it was the fastest. No deck had a wrong number |
| Spreadsheet or financial model | `claude-sonnet-5-6` `high` for a routine workbook that can be recalculated and checked; `claude-opus-5-6` `high` when the modelling assumptions need judgement | `claude-opus-5-6` `high` in place of Sonnet; `claude-mythos-5-2` `high` in place of Opus | A way to recalculate the workbook | Moderate: on the one financial-modelling benchmark the reports cite, the two picks are half a point apart, which one reviewer reports is inside its error, and Sonnet 5.6 costs a third less. Where routine ends is the judgement of two outside reviewers. Not tested here |
| 3D scenes, games, Blender scripts, video rendered from code | `gpt-6.3-astra` `max` | `claude-mythos-5-2` `high`; `xhigh` for a showcase | A renderer and frames to inspect | Strong on the model, though `claude-opus-5-6` was not ranked; thin on the effort |
| Parametric CAD: CadQuery, OpenSCAD | `gpt-6.3-astra` `max` | `claude-opus-5-6` `high`; `gpt-6.2-sol` `max` (value) | A CAD kernel and an image zoom | Moderate |

## Writing and knowledge work

| Use case | Model and effort | Fallback | Needs | Evidence |
|---|---|---|---|---|
| Technical docs, READMEs, how-to guides | `gpt-6.3-astra` `high` | `claude-sonnet-5-6` `high` with a house example | An example document or style guide in the brief; the thing being documented, to run, so that every example is run before it is written down | Thin: one blind test on 2026-12-24, a README and a how-to guide for an undocumented tool. Both picks were accurate and every example ran. The two judges disagreed on first place, each preferring the writer from its own model family; both put `claude-opus-5-5` `high` behind the fallback |
| Long-form prose for readers, as a draft a person will edit | `claude-opus-5-5` `high` | `gpt-6.3-astra` `high`; `claude-mythos-5-2` `medium` when the user prefers its voice | Length and tone set in the brief; a human edit | Thin: readers' blind votes on chat replies, not long pieces. On the general board this pick at `high` is 3 points behind Fable 5.2 at `max`; on the creative-writing board the two are within 27 points and this pick costs a third as much per reply. Two outside reviewers chose it to spare the Mythos allowance. Not tested here |
| Product spec, requirements or plan in one pass | `claude-opus-5-6` `medium` | `claude-mythos-5-2` `high` | A second model reviewing the plan | Moderate |
| Summary that must not add facts | `claude-opus-5-6` `low` or `medium` | `claude-sonnet-5-6` `medium`; `gpt-6.2-sol` `medium` | The source text in the brief; spot checks | Thin |
| Web research report | `claude-mythos-5-2` `high` | `claude-opus-5-6` `high` | A search tool; link and claim checking | Thin |
| Finance, tax and legal research | `claude-opus-5-6` `high` | `claude-sonnet-5-6` `high` (budget); `claude-mythos-5-2` `high` for finance | Shell and web access; expert review | Strong |
| Legal or compliance document that must meet every listed criterion | `gpt-6.3-astra` `max` | `gpt-6.2-sol` `max` | Expert review | Strong for legal tasks, which is what the evidence measured. For other work with pass-or-fail criteria, use the row for that work and give the worker a check it can run |
| Translation and drafting in other languages | `gpt-6.3-astra` `high` | `claude-mythos-5-2` `medium` | A glossary and style guide | None for translation; thin for drafting in other languages |
| Copy with hard length or format limits | `gpt-6.2-sol` `medium` | `claude-opus-5-6` `medium` | The counting rules in the brief, and an instruction to check its own text against them with code | Thin: one test on 2026-12-24. Both met every limit on 26 pieces after checking their own text with a script. Do not understate the limits: with limits stated at 70%, the fallback still met them all but left a third of the room unused |

## Data, testing, security and operations

| Use case | Model and effort | Fallback | Needs | Evidence |
|---|---|---|---|---|
| Data analysis where a wrong figure is costly | `claude-opus-5-6` `high` | `gpt-6.3-astra` `high`, with a second check | Code run on the real data; the reporting rules in writing | Thin: one test on 2026-12-24. Both picks, and `claude-sonnet-5-6` `medium` and `gpt-6.2-sol` `medium`, answered 13 of 13 questions to the penny on an export with planted traps |
| SQL queries and multi-step SQL analysis | `gpt-6.2-sol` `medium` | `claude-sonnet-5-6` `medium`; `claude-opus-5-6` `medium` | A live schema and a query tool | Thin |
| Data pipelines: dbt, Airflow | `claude-opus-5-6` `medium` | `claude-mythos-5-2` `high` for large migrations | Documentation for the exact version in the brief | Thin |
| Live database change or migration | `gpt-6.2-sol` `high` | `claude-opus-5-6` `high` | A rehearsal on a copy; the user's approval before it runs | Thin |
| Unit tests for a module or a package, other than a test that reproduces a reported bug | `claude-sonnet-5-6` `medium` | `claude-opus-5-6` `medium`; `gpt-6.3-astra` `high` | A check that each test passes on the code as it stands and fails when the behaviour it covers is broken | Thin: one test on 2026-12-24, on a 280-line package. Of 285 machine-made broken copies of the code, this pick's tests caught 284, `claude-opus-5-6` 281 at both `medium` and `high`, and `gpt-6.3-astra` `high` 277. Unit tests for a large codebase were not tested |
| Integration tests of any size, and tests that reproduce a reported bug | `claude-opus-5-6` `high` | `gpt-6.3-astra` `high` | The same check. A test that reproduces a bug must fail before the fix and pass after it, and needs the steps or data that trigger the bug | Thin: the one board the reports cite for tests that reproduce real issues covers Claude models only, and on the previous generation Opus led Sonnet by 12 points; in a maker's example, low effort edited the code before running the reproduction. Two outside reviewers moved these tests off the unit-test pick, one for every case and one for the complex ones; the row follows the first, so that no integration or reproduction test falls between the two rows. Nothing found measures ordinary integration tests, which follow the reproduction result by analogy. Not tested here |
| Security review and vulnerability finding | `claude-mythos-5-2` `high`; `xhigh` for critical code, and `max` only if the user asks | `claude-opus-5-6` `high`, which may trip the cyber filter and fall back to an older model | A static analyser alongside; repeat scans | Moderate: independent on refusals; the Mythos score is the maker's own |
| Application code that must be secure | The coding row for the task | None | A scanner in the loop | Thin |
| Performance optimisation | `claude-opus-5-6` `high` | `gpt-6.3-astra` `max` | A timing harness the worker can run | Thin |
| Incident root-cause analysis | `claude-opus-5-6` `medium` | `gpt-6.2-sol` `high` | Logs, metrics, traces and the source code | Thin: one test on 2026-12-24. Both picks, and `claude-sonnet-5-6` `medium`, found the planted cause and ruled out three decoys with evidence |
| Automation that calls many tools or MCP servers | `claude-opus-5-6` `medium` | `claude-sonnet-5-6` `medium`; `gpt-6.3-astra` `medium` writing code that calls the tools | A list of what the worker may call and change; test accounts or a dry run for anything live | Strong for direct tool calls; none for MCP servers or for the effort |
| Extraction into a strict schema | `gpt-6.1-terra` `medium` | `claude-opus-5-6` `medium` | Schema validation and a spot check of meaning | Thin |
| Model training and fine-tuning work | `claude-opus-5-6` `high` | `claude-mythos-5-2` `high`, and first choice for pretraining, which Opus 5.6 refuses; `gpt-6.3-astra` `max` | A GPU sandbox | Thin |
| Research mathematics and scientific computing | `gpt-6.3-astra` `max` | `claude-mythos-5-2` `high` | None | Strong for mathematics; thin for scientific computing |

## Retries

One retry in all, and none after a refusal, a missing permission or a change that may have half-happened; `workers.md` gives the commands. What the failed worker did wrong decides the retry:

- **It skipped steps or stopped early.** The same model one effort step up, within "Effort rules by family". If that leaves no higher effort, treat it as a wrong approach.
- **Its approach was wrong, or you cannot tell which it was.** Go by the model that failed, whatever the task:

| The model that failed | Retry on |
|---|---|
| `claude-haiku-5-5` | `claude-sonnet-5-6` `high` |
| `gpt-6-luna`, `gpt-6.1-terra` | `gpt-6.2-sol` `high` |
| `claude-sonnet-5-6`, `claude-opus-5-5` | `claude-opus-5-6` `high` |
| `gpt-6.2-sol` | `gpt-6.3-astra` `high` |
| `claude-opus-5-6` | `claude-mythos-5-2` `high` |
| `gpt-6.3-astra` below `max` | `gpt-6.3-astra` `max` |
| `gpt-6.3-astra` at `max` | `claude-mythos-5-2` `high` |
| `claude-mythos-5-2`, `claude-fable-5-2` | `gpt-6.3-astra` `max` |

Where Mythos is not available, use `gpt-6.3-astra` `max` after `claude-opus-5-6`, and `claude-fable-5-2` `high` after `gpt-6.3-astra` at `max`.

## Where these picks come from

Two research reports written on 2026-12-23, which cite the makers' documentation and independent benchmarks. The reports are not part of this repository. Some rows also carry the result of a test run through Orca workers on 2026-12-23 or 2026-12-24. Each test used one task, so it can expose a wrong pick but cannot rank close models. On 2026-12-24 two reviewers from other model families, one GPT and one Gemini, read the guide and the reports. Where both disagreed with a pick, the row took theirs and says "not tested here"; the pick it replaced stays in the guide, as a fallback or as the pick for a narrower case. The user chose to apply those changes without the worker test that `README.md` asks for when a pick changes. Opus 5.6 and Sonnet 5.6 had been out for two days when the research ran, so their rows are the most likely to change.
