# MCP servers, media generation and local tools

What is connected, when to use each thing, and what it costs. Written on 2026-12-23 against the set-up that `setup.md` describes; run `.orca/check.sh` to see what this machine has.

## MCP servers and when to use them

MCP servers for agents in Orca live in one place: Orca's own settings. Orca signs in to each server once and hands it to every agent it starts, so do not add a server to an agent's own config or to a `.mcp.json` in the repository. A server that only one repository needs is added there too, and offered to that repository alone (`setup.md`, step 4). The servers this guide uses are listed in `mcp-servers.json` in this folder. Nothing loads that file by itself; `setup.md` (step 4) says how to add its servers to Orca, and `check.sh` compares Orca's list with it. List what Orca has with:

```sh
"${ORCA_CLI_COMMAND:-orca}" mcp list --json
```

| Server | Comes from | Use it when | Do not use it when |
|---|---|---|---|
| `fal` | `mcp-servers.json`, added in Orca's MCP settings; on for new workspaces with no agent excluded | An image, video, audio, music or 3D asset must be generated or edited | The user has not approved the cost, or the input is private material |
| Linear | A connector on the user's Claude account, if they have added it; Claude sessions only | The task refers to a Linear issue or project, or the user asks. Orca also has `orca linear` commands that any agent can run, if Linear is connected in Orca (not checked) | Nothing in the task mentions Linear |
| Claude Docs | A connector on the user's Claude account, if they have added it; Claude sessions only | The user asks for a doc they can share and comment on | Notes, reports or plans nobody asked for as a doc; write a local file or answer in chat |
| Claude Fleets | A connector on the user's Claude account, if they have added it; Claude sessions only | The user asks for a "fleet" or a cloud task by name | As a way to delegate. Delegation goes through Orca workers (`README.md`, rule 1) |

Codex also has its own built-in tool servers (a JavaScript sandbox and a browser-control tool); there is nothing to configure.

Orca gives every agent some tools that are not MCP servers: a built-in browser for opening and testing web pages, computer use for desktop windows, and Linear and Jira commands. Run `"${ORCA_CLI_COMMAND:-orca}" skills list` to see the guides, and `skills get <name>` to read one.

### MCP servers in workers

Orca hands its MCP servers to the workers it starts, signed in. This was tested on 2026-12-23, on the machine the guide was written on: a Claude worker (`claude-haiku-5-5`) and a Codex worker (`gpt-6.2-sol`) each called fal's free `check_account_status` tool and got `ready`. Both saw the tool as `mcp__fal__check_account_status`. So Orca's one sign-in works from inside both agents.

- Name the server a worker needs in its brief, and tell it to report a missing server instead of working around it.
- If a worker reports the tools missing or a sign-in error, run that step in your own session and tell the user what you found. The table in `setup.md` (step 7) says what each answer means.

## Media generation

Text models do not make images, video or audio; those come from separate models reached through a tool. Calling such a tool is not delegation, so for one or two assets call it from your own session. For a batch, or when the assets are part of a larger build, give the whole job to a worker chosen from `routing.md` so the results stay out of your context.

### Ask before spending

Every route below costs money per item except the last two rows of the table, and nothing on the provider's side stops a runaway loop.

- Before generating, tell the user the model, the quality or size, how many items, and the estimated total, and wait for their go-ahead. fal's `estimate_cost` tool gives a quote for free.
- One approval covers what you described and no more. A new batch or a higher quality needs a new one.
- Never resubmit a fal job to check on it or recover it; that starts a second paid job. Read results with `wait_for_jobs`.
- Draft at the cheapest setting and raise quality only for the version the user picks. Put both prices in the quote, so the user can choose to skip the draft.

### Which route for which asset

| Asset | Model and setting | Route | Cost per item |
|---|---|---|---|
| Raster image: hero, marketing, photo-real, text inside the image | GPT Image 2.6 Sunburst at `medium`, or `high` when fine detail matters; `max` only for a hero image, and only when the user picks it from the quote | OpenAI Images API with the stored key (below), paid from the user's OpenAI API credit | About $0.04 at `medium`, $0.05 at `high`, $0.21 at `max`, for 1024×1024 |
| Drafts and iterations | GPT Image 2.5 Sunburst at `low` | The same | About $0.006 |
| Image editing | GPT Image 2.6 Sunburst Edit | fal endpoint `openai/gpt-image-2.6/sunburst/edit` | Quote it first |
| Logo or icon set that must be a true vector | Recraft V4.1 text to vector | fal endpoint `fal-ai/recraft/v4.1/text-to-vector`; `fal-ai/recraft/v4.1/pro/text-to-vector` for large, detailed artwork | $0.08; Pro $0.30 |
| Turn an existing image into SVG | Recraft Vectorize Pro | fal endpoint `recraft/vectorize/pro` | $0.04 |
| Remove a background | Recraft Remove Background | fal endpoint `recraft/remove-background` | $0.01 |
| Cheaper image models, video, voice, music, 3D | Look it up when needed with fal's `recommend_model`; rankings in these areas change within weeks | fal | Quote it first |
| Simple icon or mark | Hand-written SVG from a `gpt-6.2-sol` `high` worker | Codex worker | Covered by the subscription |
| Placeholder image when no spending is approved | Codex's built-in image generation (put `$imagegen` in the brief). It uses an older image model and drains the ChatGPT allowance three to five times faster than text work | The Codex worker doing the rest of the job; `gpt-6.2-sol` `medium` if the image is all it makes | Covered by the subscription |

fal also carries the OpenAI Sunburst models (`openai/gpt-image-2.6/sunburst/text-to-image` and the 2.5 equivalent) at the same price as going direct. Use the direct route for those so the cost comes out of the user's OpenAI credits, and fal for everything else.

For a product demo or explainer video, the research favours video rendered from code with Remotion, written by a `gpt-6.3-astra` `max` or `claude-mythos-5-2` `high` worker, over a generated video. For transcribing private recordings, prefer a local model such as Whisper over a hosted service. Neither Remotion nor a local transcription model is part of the standard set-up; ask the user before installing one.

### The OpenAI Images API route

The OpenAI API key is for image models only. GPT text models are used through Codex, never with the key.

The key is kept in the operating system's own secret store by `.orca/openai-key.sh`: the Keychain on a Mac, a file encrypted for the Windows account under WSL or Git Bash, the desktop keyring on Linux (`setup.md`, step 3). Its `image` command sends one JSON file to OpenAI's image endpoint and adds the key itself, so the key is never printed, put on a command line or left in curl's environment:

```sh
work="$(mktemp -d)" &&
  jq -n --arg prompt 'A red bicycle on a plain background' \
    '{model: "gpt-image-2.5-sunburst", prompt: $prompt, size: "1024x1024", quality: "low", n: 1}' > "$work/body.json" &&
  .orca/openai-key.sh image "$work/body.json" "$work/response.json" &&
  jq -er '.data[0].b64_json | strings | select(. != "")' "$work/response.json" > "$work/image.b64" &&
  base64 -d < "$work/image.b64" > "$work/image.png" && echo "$work/image.png"
```

- Write the body with a JSON encoder, as here, not by pasting the prompt between quotes. For a prompt with an apostrophe or line breaks, put it in a file and use `--rawfile prompt prompt.txt` in place of `--arg prompt '...'`. Without `jq`, any other JSON encoder will do.
- `image` keeps the response only when OpenAI answered with success and all of it arrived. The response file must not exist yet: `image` replaces nothing, and refuses before it sends anything. So a failed call never leaves an older answer that looks like a new one. When a call fails, it prints the HTTP status, adds OpenAI's error code if it is one the script knows, and ends with an error. It never shows the error text, which can repeat part of the key.
- The example prints the path of the picture only if the response held one and it could be decoded. If it prints nothing, there is no picture to use.
- The response holds the image as base64 PNG in `data[0].b64_json`; delete it and `image.b64` once the image is decoded. `usage.output_tokens` times $30 per million is the cost of the output; the prompt, and any image sent in, are charged on top at lower rates.
- The example above was run as written on 2026-12-24, on a Mac: it returned a correct 1024×1024 image in 11 seconds. Its 196 output tokens cost $0.006, and its 13 prompt tokens a negligible amount on top. The ID `gpt-image-2.6-sunburst` comes from OpenAI's documentation and was not run in that test.
- If the call fails for lack of a key, run `.orca/openai-key.sh status` and tell the user what it says. `.orca/openai-key.sh test` asks OpenAI, for free, whether the key is accepted. Storing a key (`set`) is for the user to do.
- Quality levels are `low`, `medium`, `high`, `xhigh` and `max`. A complex prompt can take up to two minutes; `image` gives up after three.
- It needs curl 7.55.0 or newer and says so if yours is older. It does not read a personal `.curlrc`, so a proxy that is set only there is ignored; set `HTTPS_PROXY` instead.

### Using fal

- Start with `recommend_model`, giving it a description of the asset with nothing private in it, not the user's message as typed. It names a model and the tool to call. Get the price and the user's go-ahead ("Ask before spending") before you call that tool. Copy endpoint IDs exactly as returned.
- An agent's own instructions can require a different tool for some media. If a route in this file is not open to a worker, it says so in its report; it does not change provider by itself.
- `image_size` takes a name (`square_hd`, `square`, `portrait_4_3`, `portrait_16_9`, `landscape_4_3`, `landscape_16_9`, `auto`), not a pixel string such as `1024x1024`.
- The hosted server cannot read local paths. Using a local file as input means uploading it to fal, so the privacy rule below applies.

### Privacy and where files go

- Keep the user's name, email, employer and project details out of prompts. Do not upload work files or screenshots of private material to a media provider unless the user approves it for that task.
- Save generated files where the user says. Otherwise save them outside the repository, for example under `$TMPDIR`, and tell the user the path. Do not add binary assets to the repository unasked.

## Local tools some rows depend on

These are often not installed. `.orca/check.sh` lists which are present on this machine. Ask the user before installing anything.

| Tool | Command | Needed for |
|---|---|---|
| poppler | `pdftoppm`, `pdftotext` | Long PDFs, scans, sending pages as images |
| ImageMagick | `magick` | Cropping and zooming into screenshots and charts, which improves reading more than a stronger model does |
| ffmpeg | `ffmpeg` | Pulling frames out of screen recordings and videos |
| Graphviz | `dot` | Rendering Graphviz diagrams to check them |
| D2 | `d2` | Rendering D2 diagrams |
| Mermaid CLI | `mmdc` | Rendering and validating Mermaid diagrams |

All but the last are available from Homebrew (`brew install poppler imagemagick ffmpeg graphviz d2`); Mermaid CLI is the npm package `@mermaid-js/mermaid-cli`. When a row in `routing.md` needs a tool that is missing, say so to the user. The work can often still be done, but without the check that row relies on.
