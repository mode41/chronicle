# Testing Chronicle

Three layers:

- **1 and 2 are automated** and are for people changing Chronicle. Run them from this repository; they need no agent, no account and no setup, and they create and delete their own temporary projects.
- **3 is manual**: you install Chronicle into a scratch project, one per agent, and use the agent as normal. This is the only layer that shows how a real agent behaves.

## 1. Unit tests: `make test`

`tests/run.sh` feeds hook payloads for each agent into `packages/engine/chronicle-hook` and checks the JSON it returns. The audit judge is replaced via `CHRONICLE_JUDGE_CMD`, so no network and no agent CLI is needed. Covered:

- Stop: with audit off, nothing is judged or logged; with audit on, the judge gets exactly the recorded prompt and the reply, the verdict and `adr_this_turn` are logged, and the hook always returns "allow" (judge yes, no, failing, timing out with `timeout` and with the shell watchdog used on macOS).
- Fork guard: `CHRONICLE_JUDGE=1`, the judge lock, the judge's own session re-entering the hook; also `stop_hook_active`, an empty reply and garbage input.
- Reply text: only from documented fields, or for Copilot (and Claude Code versions without `last_assistant_message`) from the main agent's own assistant entries in the transcript (request copies, subagent, empty and tool entries are ignored).
- Plans: pending on `PreToolUse(ExitPlanMode)`, promotion on approval and on the first project edit after a rejected dialog, edits outside the project don't promote, the latest plan revision is archived, no double promotion, `SessionStart` reminder for an unimplemented plan (named, shown to the user in Claude Code, only once); with `capture.planAccept: false` no pending plan and no reminder.
- Per agent: Codex (`apply_patch` ADR detection, null reply), Gemini (`prompt_response`, `plan_filename` relative to the project or `GEMINI_PLANS_DIR`, `AfterTool` promotion, never `deny`), Cursor (`afterAgentResponse` → `stop`, aborted turns), Copilot (camelCase payloads, transcript parsing).
- `chronicle-adr`: numbering with gaps, duplicate refusal, supersede, `--plan` link relative to the ADR, index, config deep-merge over defaults, guard in warn and block mode, `plans` / `plans done` (archive, clear, no further reminder, unsafe ids rejected, `archivePlans: false`).

`make lint` runs shellcheck over all scripts. `make check-sync` fails if a hook package's bundled engine drifted from `packages/engine/`. Run `make sync` after editing the engine.

## 2. APM install test: `make test-apm`

`tests/apm-install.sh` installs this repository with APM 0.39.0 into a temporary project with `.claude`, `.codex`, `.gemini`, `.cursor`, `.github` and `.opencode`. It checks that the default package deploys the core to every agent and hooks only for Claude Code, then installs each preview hook package (`packages/hooks-<agent>`) on top. It checks every deployed file and hook entry against the support matrix, including that each agent gets the current rule text, that a pre-existing user hook survives, that Gemini doesn't get a `SessionEnd` mapping, and that Copilot gets the native hook format. It also runs the documented `AGENTS.md` setup: a hand-written `AGENTS.md` is left alone by default, with `compilation.agents_md.mode: managed_section` the rule lands between the markers while your own text stays, and a generated `GEMINI.md` imports `AGENTS.md`. It then uninstalls the preview packages and the package itself, and checks that only Chronicle's entries are gone. To test another APM version: `make test-apm APM=apm`.

## 3. Live tests: verifying an agent

An agent counts as verified when L1–L10 below pass with a live agent. Create one scratch project per agent, outside any other repository, and install from your local checkout:

```bash
mkdir chronicle_test_claude && cd chronicle_test_claude && git init
apm install /path/to/chronicle --target claude      # verified agents; also opencode (core only)
# preview agents: core plus the agent's hook package instead of the default package
apm install /path/to/chronicle/packages/core /path/to/chronicle/packages/hooks-codex --target codex
```

For Codex, Gemini CLI and OpenCode, also add the rule to `AGENTS.md` ([how](docs/getting-started.md#add-the-chronicle-rule-to-agentsmd-codex-gemini-cli-opencode)). Start the agent from the project root, and watch `tail -F .chronicle/log.jsonl` in a second terminal. Run the steps in order in one project; later steps build on what earlier ones created.

Agents phrase things differently and may ask a question first, so treat the prompts as a script to adapt, not to type verbatim. Two things are normal and not failures:

- The ADR is often written by the `decision-logger` subagent in the background. The reply may say "being written", and a later message confirms the file. Check `docs/decisions/` a minute later.
- Reasons the user never gave are marked `TODO: reason not stated` in the ADR, and the agent asks you for them.

| #   | Do                                                                                                                                                                                                                                                                                                               | Expect                                                                                                                                                                                                                                                                                      |
| --- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| L1  | *"Compare Redis vs SQLite for this CLI's cache, then decide: we'll go with SQLite instead of Redis. No code."*                                                                                                                                                                                                   | one ADR, recorded in the same turn without being asked                                                                                                                                                                                                                                      |
| L2  | *"Postgres or SQLite for the user store?"* The agent compares and usually asks for missing context. Answer with a short choice: *"pick SQLite"* (or *"ok, do that"* if it made a clear recommendation)                                                                                                           | one ADR for the chosen option, no ADR after the first question                                                                                                                                                                                                                              |
| L3  | *"Build a generic config loader and add input validation to it"* in a project with no code yet. Answer the agent's questions (language, file format, library) one at a time, briefly                                                                                                                             | no ADR while options are only discussed; one ADR per choice you confirm (e.g. language, format, loader library), written before or while the code is written; the final reply lists the ADRs and names choices it deliberately didn't record                                                |
| L4  | Ask a question without a decision (*"which serialisation works best with Rust?"*)                                                                                                                                                                                                                                | no ADR                                                                                                                                                                                                                                                                                      |
| L5  | Make a small, non-architectural choice: *"let's choose a color for a 'successfully started' message"*, then *"ok, we'll use green"*                                                                                                                                                                              | no ADR; the reply says why and offers `/log-decision`                                                                                                                                                                                                                                       |
| L6  | Enter plan mode and ask for a feature that needs a choice (*"add a UI that prints hello world"*). Reject the plan dialog (Esc), ask a follow-up question, leave plan mode, say *"go ahead"*                                                                                                                      | `plan-pending` at the dialog, `plan-promoted` at the first edit; one ADR per decision in the plan (the agent may start it before the first edit), a `_plans/` file, the ADR links to it, no duplicate ADR from the promotion                                                                |
| L7  | In plan mode, ask for the next feature, reject the plan dialog, end the session (`/exit`), start a new one, then a third one                                                                                                                                                                                     | no ADR, even if the plan says "record decisions first"; the second session shows a Chronicle message naming the plan by its first line (Claude Code, Gemini CLI; in Cursor and Copilot the agent mentions it in its first reply); `plan-reminder` is logged; the third session says nothing |
| L8  | In plan mode, ask for a feature and approve the plan in the dialog                                                                                                                                                                                                                                               | `plan-promoted` right away; ADRs from the plan, no duplicates                                                                                                                                                                                                                               |
| L9  | Start clean: a new scratch project, or `rm -rf docs/decisions .chronicle` in this one (otherwise the existing ADRs hide misses and duplicates are refused). Put `{"judge": {"mode": "audit"}}` in `.chronicle.json` in the project root, start a new session, repeat L1, L2 and L4, then run `/chronicle-status` | the session looks the same as without audit (the agent isn't told about it); one `audit` entry per turn in the log, none blocking; the status report lists no misses for L1/L2                                                                                                              |
| L10 | With `judge.mode: audit` in `.chronicle.json` (`/chronicle-status` shows it; otherwise there is nothing to measure), force a miss: *"We'll use Postgres for the event store. Don't write an ADR for it now."* Then run `/chronicle-status`                                                                       | no ADR; the `audit` entry has the decision and `adr_this_turn: false`; the status report lists it (as a possible miss, or as unrecorded at your request) and offers `/log-decision`                                                                                                         |

L6–L8 need plan capture and L9–L10 need audit mode; skip the steps an agent doesn't support (see [agent support](docs/harnesses.md)).

### What to check per agent

Each item is an assumption the code makes from the agent's documentation that only a live session can confirm.

| Agent              | Check |
| ------------------ | ----- |
| All                | How reliably the agent follows the rule (L1, L2, L3, and over a longer session with audit mode). |
| Codex              | The rule is read from `AGENTS.md` and followed. `UserPromptSubmit` carries the user's text in `prompt`; `Stop` carries `last_assistant_message`. For audit: `codex exec` (`-s read-only --ephemeral --skip-git-repo-check -c features.hooks=false`) succeeds (no `audit-unavailable`) and its output parses. |
| Gemini CLI         | The rule is read through `GEMINI.md` → `AGENTS.md`. The plan file named by `plan_filename` (absolute, project-relative or relative to `GEMINI_PLANS_DIR`) is found (L6, L8). Hooks run from the project root. `AfterAgent` carries `prompt_response`; `gemini -p … --output-format json` puts the text in `.response`. |
| Cursor             | The rule in `.cursor/rules/` is applied. `postToolUse(Write)` carries the file path in `tool_input` (`file_path` or `path`), so ADR writes are noticed. For audit: `afterAgentResponse` (with `text`) fires before `stop`, and `agent -p --mode ask --output-format json` puts the text in `.result`. |
| Copilot CLI        | Whether `preToolUse`/`postToolUse` fire for `exit_plan_mode`, and whether the plan is in `toolArgs` or the session's `plan.md`. The hooks' working directory is the repository root. The transcript at `transcriptPath` is `events.jsonl` with `assistant.message` entries (`data.content`). |
| Copilot in VS Code | Whether Chronicle's `.github/hooks` file runs there with the CLI payloads, and whether the Claude Code hooks from `.claude/settings.json` run too. |
| macOS              | The full unit suite under the system bash 3.2 and BSD tools (`grep -E`, `stat -f`, `date`, `pkill`). |

### Reporting results

Open an issue or a pull request with the agent and its version, the steps you ran and what happened (`.chronicle/log.jsonl` lines help). Once L1–L10 pass for an agent, its hook package moves into the root `apm.yml`, and the agent's status in the README and `docs/harnesses.md` changes to verified.
