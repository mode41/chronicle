# Behavior reference

This page describes exactly what Chronicle does, event by event: what it reads, what it writes, what it tells the agent, and what it never does. It is meant for people who want to understand, debug or extend Chronicle. For a shorter overview, see [How it works](how-it-works.md). Agents other than Claude Code are in [preview](harnesses.md#testing-a-preview-agent): their behavior follows their documented hook payloads but hasn't been verified live.

The source of truth is `packages/engine/chronicle-hook` (the hook engine) and `packages/core/.apm/skills/chronicle-adr/scripts/chronicle` (the bookkeeping script).

## Contents

1. [Components](#1-components)
2. [Session lifecycle](#2-session-lifecycle)
3. [Event reference](#3-event-reference)
4. [Plan capture in detail](#4-plan-capture-in-detail)
5. [Decisions made in conversation](#5-decisions-made-in-conversation)
6. [Audit mode and the judge](#6-audit-mode-and-the-judge)
7. [Loop safety](#7-loop-safety)
8. [What the agent is told](#8-what-the-agent-is-told)
9. [Writing an ADR](#9-writing-an-adr)
10. [Files and state](#10-files-and-state)
11. [The activity log](#11-the-activity-log)
12. [Failure behavior](#12-failure-behavior)
13. [Per-agent differences](#13-per-agent-differences)
14. [What Chronicle does not capture](#14-what-chronicle-does-not-capture)
15. [Privacy and data flow](#15-privacy-and-data-flow)

## 1. Components

| Component | Where it lives after install | Job |
|---|---|---|
| Hook engine `chronicle-hook` | `.claude/hooks/…/scripts/`, `.codex/hooks/…`, etc. (one copy per agent) | Reacts to the agent's hook events: plan capture, ADR write tracking and the optional audit. Never writes ADR prose itself and never blocks a turn. |
| Judge prompt `judge-prompt.md` | next to the engine | Instructions for the small model used in audit mode. |
| `chronicle` script | inside the `chronicle-adr` skill folder | Numbering, file names, templates, status changes, sign-offs, index, git guard. Deterministic. |
| `chronicle-adr` skill | `.claude/skills/`, `.agents/skills/` | Procedure and quality bar for writing an ADR. |
| `decision-logger` subagent | the agent's agents folder | Runs the skill in its own context so ADR writing doesn't fill up the main conversation. |
| `log-decision`, `chronicle-review`, `chronicle-status` | skills, plus commands or prompts where the agent supports them | Manual capture, sweep and diagnostics. |
| Rule | `.claude/rules/`, `.cursor/rules/`, `.github/instructions/` at install; `AGENTS.md` (and `GEMINI.md` via import) after a one-time `apm compile` setup ([how](getting-started.md#add-the-chronicle-rule-to-agentsmd-codex-gemini-cli-opencode)) | The standing instruction to record each settled decision in the same turn. This is how decisions made in conversation get recorded. It works without hooks, but nothing enforces it. |

The engine is called as `chronicle-hook --harness <claude|codex|gemini|cursor|copilot> <event>`. It reads the agent's hook JSON on stdin and always prints exactly one JSON object and exits 0.

## 2. Session lifecycle

A typical session in Claude Code, which supports every path:

```
session starts ──► SessionStart        model hint for decision-logger (if set); remind about an unimplemented plan (if any)
user prompt   ──► UserPromptSubmit     record the turn start and the prompt text
agent plans   ──► PreToolUse(ExitPlanMode)   store plan as pending
  approved    ──► PostToolUse(ExitPlanMode)  promote: archive plan, ask for one ADR per decision
  or rejected ──► (pending stays) … first project edit ──► PostToolUse(Edit) promotes it
user and agent settle something ──► the agent records it itself (the rule), via decision-logger or the skill
agent edits   ──► PostToolUse(Edit…)   ADR written? remember the time. Plan pending? promote.
turn ends     ──► Stop                 audit mode only: judge the exchange and log the result
```

Other agents follow the same lifecycle with their own event names (section 13). Where an event doesn't exist, that step is skipped.

## 3. Event reference

Each row is one logical engine event. The engine maps it to the agent's native name.

| Engine event | Claude Code | Codex | Gemini CLI | Cursor | Copilot | What Chronicle does |
|---|---|---|---|---|---|---|
| `session-start` | `SessionStart` | `SessionStart` | `SessionStart` | `sessionStart` | `sessionStart` | Deletes session state older than 7 days. If `logger.model` is set, tells the agent which model to pass to `decision-logger` (section 8). If an earlier session left a plan that was never implemented, reminds once (section 4, "Never implemented"). |
| `prompt` | `UserPromptSubmit` | `UserPromptSubmit` | `BeforeAgent` | `beforeSubmitPrompt` | `userPromptSubmitted` | Records when the turn started and stores the prompt text (the documented `prompt` field) for audit mode. Outputs nothing. |
| `pre-tool` | `PreToolUse(ExitPlanMode)` | — | `BeforeTool(exit_plan_mode)` | — | `preToolUse` | If the tool is the plan tool, stores the plan as pending. Never blocks the tool. |
| `post-tool` | `PostToolUse(ExitPlanMode\|Edit\|Write\|MultiEdit\|NotebookEdit)` | `PostToolUse(apply_patch\|Edit\|Write)` | `AfterTool(exit_plan_mode\|write_file\|replace)` | `postToolUse(Write)` | `postToolUse` | Plan tool: promote (Claude Code) or store as pending (others). Edit tool: note ADR writes, promote a pending plan on the first project edit. Other tools: nothing. |
| `reply` | — | — | — | `afterAgentResponse` | — | Stores the final reply text for the following `stop` in audit mode (Cursor's `stop` doesn't include it). |
| `stop` | `Stop` | `Stop` | `AfterAgent` | `stop` | `agentStop` | Audit mode only (section 6). Always returns "allow". |

Chronicle never registers `SubagentStop`.

## 4. Plan capture in detail

A plan moves through three states: **none → pending → promoted**. Promotion happens at most once per plan.

### Pending

- **Trigger:** the agent calls its plan tool (`ExitPlanMode` / `exit_plan_mode`). The `pre-tool` hook fires *before* the user sees the approval dialog, so a plan is stored as pending even if the user rejects it or presses Esc.
- **What is stored:** the plan text (from the tool input), the plan file path if the agent has one (`planFilePath`, Gemini's `plan_filename`, Copilot's session `plan.md`), and a timestamp. It goes into `.chronicle/state/<session>/pending-plan.json`.
- **Revisions:** a later plan-tool call overwrites the pending plan. Only the latest one counts.
- **Logged as** `plan-pending`.
- **With `capture.planAccept: false`** nothing is stored, so there is no promotion and no reminder.

### Promoted

Whichever of these comes first:

| Trigger | Agents | Why it exists |
|---|---|---|
| `PostToolUse(ExitPlanMode)` | Claude Code | This event only fires when the user approved the plan. |
| First edit of a file inside the project while a plan is pending | Claude Code, Gemini, Codex*, Cursor*, Copilot | Covers "Esc → ask a question → go ahead": you never approved the dialog, but implementation started. |
| `/log-decision` with no arguments | all | Not a hook: the agent records the decisions of the plan being implemented, or of an earlier pending plan you name. For a pending plan it runs `chronicle plans done <id>` first, which archives the plan (unless `archivePlans` is `false`), logs `plan-promoted` and ends its reminders. |

\* Codex and Cursor have no plan tool event, so they never have a pending plan. The edit trigger only matters where a plan was stored.

Edits that **don't** promote a plan: files in the decisions directory (including `_plans/` and ADRs), files in `.chronicle/`, and files outside the project (for example Claude Code's own plan file under `~/.claude/plans/`).

**On promotion** Chronicle:

1. Re-reads the plan file if there is one, so edits the agent made to the plan after proposing it are included.
2. Deletes the pending state.
3. If `archivePlans` is on (the default), writes the plan word for word to `<decisionsDir>/_plans/<UTC timestamp>-<slug of the first line>.md`.
4. Adds context to the agent. The agent's turn is **not** interrupted. The message asks it to record one ADR per distinct decision in the plan, with Status Accepted and `--decided-by user` (you approved the plan, so the ADRs count as signed off by you), passing `--plan <archive>` so each ADR links back to the plan, and to skip task steps that involve no choice.
5. Logs `plan-promoted` with the archive path.

**Why archive the plan?** Agents keep plans outside the repository (Claude Code under `~/.claude/plans/`): on one machine, unversioned, not shared with the team, and open to later revision or cleanup. Each ADR covers one decision; the plan holds how they fit together: scope, order of steps, the options weighed and how the decisions depend on each other. The archived copy is committed with the ADRs and the code, so reviewers see it in the same diff, and each ADR's link to the plan it came from keeps working for everyone.

If `archivePlans` is `false`, step 3 is skipped and the message doesn't ask for `--plan`. If `capture.planAccept` is `false`, plans are never stored as pending in the first place; in Claude Code an approved plan is dropped without archiving and nothing is asked of the agent.

### Never implemented

A pending plan that is never promoted produces no ADR and no archive. At the next session start Chronicle reminds you **once**: it names the plan (its first line, date and file) and suggests `/log-decision`. In Claude Code and Gemini CLI the reminder is shown to you directly (`systemMessage`) and also given to the agent; in Cursor and Copilot only the agent gets it, and mentions it in its first reply. The plan is then marked `pending-plan.reminded.json` and isn't mentioned again. It stays listed by `chronicle plans` and `/chronicle-status` until it is recorded (`/log-decision`) or its session state expires. With `capture.planAccept: false` there are no reminders. Session state is deleted after 7 days.

## 5. Decisions made in conversation

No hook decides whether a decision was made. The agent does, following the rule that Chronicle installs:

- Record each settled design decision **in the same turn**, with the `decision-logger` subagent if available, otherwise the `chronicle-adr` skill. One ADR per decision.
- This includes decisions the user settles briefly ("ok", "do that", "option B" after options were laid out) and decisions the agent makes while implementing: adding or dropping a dependency, picking a library, pattern, data model, storage or protocol, changing module boundaries or a convention.
- Routine steps, bug fixes and refactors without a design change are not recorded.
- When implementing an approved plan, record its decisions first.
- Record who decided: `--decided-by user` when the user chose or agreed to it (or approved the plan), `--decided-by agent` when the agent chose it on its own. Never run `sign-off` unless the user asks and names the ADRs.
- When the user gives a reason an ADR marks `TODO: reason not stated`, replace that TODO with it and change nothing else.
- Never record a decision twice: check `chronicle list`, and don't start a second `decision-logger` for the same decision.

The rule's full text is in `packages/core/.apm/instructions/chronicle.instructions.md`. Where each agent reads it is listed in section 13. An agent that can't see the rule (Codex, Gemini CLI or OpenCode without the `AGENTS.md` setup) records nothing on its own.

**Why not a hook?** A hook at the end of the turn runs after the agent has already acted: by then the agent has usually started `decision-logger` itself, so making it continue only adds a redundant turn. Keyword filters miss real phrasings ("ok do that", "use Postgres", "I'll use SQLite") and match ordinary ones ("use a map instead of a loop"). Reading the conversation from agent transcripts would also pick up injected text that isn't conversation. So the agent detects decisions, and the judge is an optional audit that only measures.

**What catches misses:**

| Safety net | When | Works in |
|---|---|---|
| Plan capture (section 4) | a plan is approved or implemented | Claude Code, Gemini CLI, Copilot CLI |
| `/chronicle-review` | you run it, usually at the end of a session | every agent |
| `chronicle guard` | at commit or in CI: dependency manifests, Dockerfiles, IaC or CI config changed without a new ADR, or an ADR in the commit that is an agent decision nobody signed off or has an open `TODO: reason not stated` | no agent needed |
| Audit mode (section 6) | after every turn, if switched on; logs only | every agent with hooks |

## 6. Audit mode and the judge

Audit mode is off by default. Switch it on with `"judge": {"mode": "audit"}`. It measures how well the rule works; it doesn't record anything or talk to the agent, so the session looks the same as without it. Its only output is `audit` entries in the log, which `/chronicle-status` turns into a list of possible misses.

At every `stop`:

1. If `judge.mode` isn't `audit`, allow. Nothing else happens; this is the default.
2. If the agent signals a continuation caused by some stop hook (`stop_hook_active`; Copilot sends it in snake_case too, Chronicle also accepts `stopHookActive`), or on Cursor the turn didn't complete (`status` other than `completed`), allow.
3. Get the reply from the documented hook field: `last_assistant_message` (Claude Code, Codex), `prompt_response` (Gemini), the stored `afterAgentResponse` text (Cursor). Copilot's `agentStop` has no reply field, so Chronicle reads the last `assistant.message` entry with text from the transcript (`events.jsonl`), skipping ephemeral and subagent messages. Claude Code versions without `last_assistant_message` fall back to the transcript the same way, accepting only the main agent's `type: "assistant"` entries. Codex always sends the field; when it's null the turn produced no text and nothing is judged. If there is no reply, allow.
4. Build the input: `USER:` the prompt stored at the last prompt event (up to 3,000 characters) and `ASSISTANT:` the reply (up to 5,000 characters). Nothing else from the conversation is used.
5. Note whether an ADR was written during this turn (the last ADR write is newer than the turn start).
6. Run the judge under the lock. Log `audit` with the decisions and `adr_this_turn`, or `audit-unavailable` if the judge couldn't run or answered with something unparseable.
7. Allow. Always.

`/chronicle-status` compares the audited decisions that had no ADR in their turn with `chronicle list` by meaning, so a background `decision-logger` that finished after the turn isn't counted as a miss, and offers `/log-decision` for the rest.

**Cost:** one small-model call per turn, and the end of each turn waits for it (usually a few seconds; at most `judge.timeoutSec`).

### The judge call

A single non-interactive call to your agent's own CLI:

| Agent | Command |
|---|---|
| Claude Code | `claude -p --model haiku --output-format json --tools "" --no-session-persistence --settings '{"disableAllHooks":true}'` |
| Codex | `codex exec -s read-only --ephemeral --skip-git-repo-check -c features.hooks=false [-m <model>] -` |
| Gemini CLI | `gemini --output-format json [-m <model>] -p <prompt>` |
| Cursor | `agent -p --mode ask --output-format json [--model <model>] <prompt>` |
| Copilot | `copilot -s --no-custom-instructions --no-ask-user [--model <model>] -p <prompt>` |

- **Model:** `judge.model`. If unset, Claude Code uses `haiku` and the other agents use their CLI's default. Set a small model there.
- **Environment:** an empty temporary directory as the working directory (so no project hooks or instructions load), `CHRONICLE_JUDGE=1`, and a timeout of `judge.timeoutSec` (default 20 s). The timeout uses `timeout` where it's installed, otherwise a shell watchdog that ends the judge and its child processes (on macOS, for example). The temporary directory is deleted afterwards.
- **Input:** the judge prompt, the titles of up to 60 existing ADRs, and the prompt/reply pair.
- **Expected output:** `{"decisions":[{"title":"<noun phrase>","final":true|false}]}`. Chronicle accepts the answer wrapped in the CLI's JSON envelope or surrounded by text. Titles are cut to 120 characters.
- **What counts as a decision:** a *settled* choice between alternatives, adopting, replacing or dropping a dependency, a change to data flow, boundaries, storage, deployment or security, or a new convention. It doesn't count options listed without a choice, routine implementation, decisions already covered by an existing ADR, or text that only reports that an ADR was written.
- **Override for testing:** `CHRONICLE_JUDGE_CMD="<shell command>"` replaces the CLI. The prompt arrives on stdin.

## 7. Loop safety

Chronicle's hooks never block a turn, never make the agent continue and never retry, so they can't cause a continue loop. The only remaining risk is a **fork loop** in audit mode: the judge is itself an agent session that could load the same hooks and start another judge. Guards against it:

- `CHRONICLE_JUDGE=1` makes the engine exit before doing anything.
- The judge runs in an empty temp directory, so project hooks don't load, and with hooks disabled where the CLI allows it (Claude Code, Codex).
- A lock (`.chronicle/state/judge.lock`, cleared after 60 s if stale) allows only one judge at a time.

Each is tested on its own. Chronicle never hooks `SubagentStop`.

## 8. What the agent is told

Chronicle talks to the agent in exactly these situations. The wording is in the engine.

| Situation | Channel | Interrupts the turn? |
|---|---|---|
| Plan promoted | added context on the tool result | no |
| Unimplemented plan from an earlier session (once per plan) | added context at session start; in Claude Code and Gemini CLI also a message shown to you | no |
| `logger.model` set (every session) | added context at session start, to the agent only: "when you invoke the decision-logger subagent, set its model to …". The plan-promotion message names the model too. Not sent in Codex and Gemini CLI, which can't choose a subagent's model per call. | no |

Everything else the agent knows about Chronicle comes from the rule and the skills. Audit mode tells the agent nothing.

## 9. Writing an ADR

The agent (usually the `decision-logger` subagent) follows the `chronicle-adr` skill:

1. Split the input into distinct decisions. One ADR per decision. Task steps with no choice are left out.
2. Run `chronicle list`. Same subject and same choice → skip it. Same subject with a different choice → the new ADR supersedes the old one, and the user is told.
3. Status: Accepted if approved or being implemented, Proposed otherwise, or whatever status Chronicle's message gave. Decided by: `user` if you chose or agreed to it, or approved the plan it comes from; `agent` if the agent chose it on its own. When unsure, the agent uses `agent`, which is also the script's default, so a decision is never marked as signed off by mistake.
4. `chronicle new --title "<noun phrase>" --status <S> --decided-by <user|agent> [--supersedes N] [--plan <archive>]`:
   - takes the next 4-digit number (highest existing number + 1, gaps are kept);
   - turns the title into a slug and **refuses** if an ADR with that slug already exists;
   - fills in number, title, date, status, an id (extended template), who decided and the sign-off: `--decided-by user` writes your git `user.name` (or `user`) and signs it off with today's date; `agent` writes `Signed off: no`;
   - prints the path;
   - records the time in `.chronicle/state/last-adr`, which audit mode reads.
5. The agent fills in Context, Decision, Consequences and, where the template has them, Alternatives / Rationale, using only what is in the conversation. If a reason is missing, it doesn't make one up: it marks the gap `TODO: reason not stated` and asks you one question. When you answer, the agent replaces exactly that TODO with your reason and changes nothing else. The git guard warns when an ADR with an open TODO is committed.
6. When superseding, `chronicle supersede N --by M` changes the old ADR's Status line.
7. When you have reviewed a decision the agent made, `chronicle sign-off N` sets its sign-off to your git `user.name` and the date. The agent runs it only when you ask and name the ADRs. Filling in a missing reason, superseding and signing off are the only changes ever made to an existing ADR. A changed decision always gets a new ADR that supersedes the old one.
8. `chronicle index` regenerates `<decisionsDir>/README.md`, with a Signed off column.

Chronicle also notices ADRs that an agent writes without the script. Any edit to `<decisionsDir>/NNNN-*.md` counts as an ADR written.

## 10. Files and state

**In your repository (commit these):**

| Path | Content |
|---|---|
| `docs/decisions/NNNN-<slug>.md` | One ADR per decision |
| `docs/decisions/_plans/<ts>-<slug>.md` | Approved plans, word for word |
| `docs/decisions/README.md` | Generated index |
| `.chronicle.json` | Config (optional) |
| `apm.yml`, `apm.lock.yaml` | Your APM dependencies |

**Local, gitignored** (`.chronicle/` writes its own `.gitignore`):

| Path | Content |
|---|---|
| `.chronicle/log.jsonl` | Activity log (section 11) |
| `.chronicle/state/last-adr` | Time of the last ADR write (all sessions) |
| `.chronicle/state/judge.lock` | Present while a judge runs |
| `.chronicle/state/<session>/turn-start` | Turn start time |
| `…/last-prompt` | Your last prompt in this session (used only by audit mode) |
| `…/pending-plan.json` | Plan waiting for promotion |
| `…/pending-plan.reminded.json` | Unimplemented plan you were already reminded of |
| `…/last-reply` | Cursor only: the last reply text |

Session folders are deleted after 7 days. You can delete `.chronicle/` at any time; Chronicle then forgets pending plans.

## 11. The activity log

Each line of `.chronicle/log.jsonl` has `ts`, `harness`, `event`, `session` and `action`:

| `action` | Meaning |
|---|---|
| `plan-pending` | A plan was stored as pending |
| `plan-promoted` | A plan was promoted; `archive` holds its path |
| `plan-reminder` | A new session was reminded of unimplemented plans |
| `audit` | Audit mode judged a turn; `decisions` holds its answer, `adr_this_turn` whether an ADR was written in that turn |
| `audit-unavailable` | Audit mode couldn't run the judge (CLI missing, not logged in, timeout, unparseable answer, or another judge still running) |

With audit mode off, a normal turn logs nothing. `/chronicle-status` summarizes the log. For a bug report, the relevant lines are usually enough.

## 12. Failure behavior

- **Any internal error** (missing `jq`, unreadable state, malformed input, a crash): the engine prints `{}`, which means "allow", and exits 0. Chronicle can fail to capture, but it can't block or break your agent.
- **Judge failure (audit mode):** logged as `audit-unavailable`; the turn ends normally.
- **Hook timeout:** the stop hook is registered with a 60 s timeout and all other hooks with 10 s. The audit judge's own timeout (20 s by default) keeps the stop hook well inside its limit.
- **Malformed `.chronicle.json`:** the hooks fall back to built-in defaults. `chronicle` itself stops with "invalid JSON in .chronicle.json", so the agent will report it when it tries to write an ADR.
- **Platforms:** the scripts need bash 3.2 or later, `jq` and standard Unix tools. They run on Linux, macOS and WSL, but not in agents running natively on Windows. Only Linux has been tested.

## 13. Per-agent differences

| | Claude Code | Codex | Gemini CLI | Cursor | Copilot |
|---|---|---|---|---|---|
| Where the agent reads the rule | `.claude/rules/chronicle.md` | `AGENTS.md` (set up once) | `GEMINI.md` → `@./AGENTS.md` (set up once) | `.cursor/rules/chronicle.mdc` | `.github/instructions/chronicle.instructions.md` |
| Plan events | pre and post `ExitPlanMode` | none | `BeforeTool` / `AfterTool(exit_plan_mode)` | none | `pre`/`postToolUse` (unverified) |
| Plan promotion | approval or first edit | — | first write (`AfterTool` doesn't prove approval) | — | first edit |
| Audit: prompt from | `UserPromptSubmit.prompt` | `UserPromptSubmit.prompt` | `BeforeAgent.prompt` | `beforeSubmitPrompt.prompt` | `userPromptSubmitted.prompt` |
| Audit: reply from | `last_assistant_message` | `last_assistant_message` | `prompt_response` | `afterAgentResponse.text`, stored for `stop` | transcript, last `assistant.message` |
| Hook commands | absolute (`${CLAUDE_PROJECT_DIR}`) | relative to repo root | relative | relative | relative |

OpenCode has no hooks: it reads the rule from `AGENTS.md`, and there is no plan capture or audit mode.

## 14. What Chronicle does not capture

- Decisions made outside an agent session (meetings, chat, code written by hand). Use `/log-decision`.
- Decisions the agent doesn't recognize or forgets to record despite the rule. `/chronicle-review` and the git guard are the safety nets; audit mode shows how often it happens.
- Anything in Codex, Gemini CLI or OpenCode without the `AGENTS.md` setup, unless you run `/log-decision` or `/chronicle-review`.
- Plans in Codex, Cursor and OpenCode as plans. The rule asks the agent to record a plan's decisions when it starts implementing, but the plan isn't archived.
- Copilot in VS Code most likely runs Chronicle's Copilot hooks (it shares the Copilot CLI's hook runtime), but this is untested.

## 15. Privacy and data flow

- Chronicle has no server, no account and no telemetry.
- By default nothing leaves your machine beyond what your agent already sends.
- In audit mode, each turn makes one **judge call**: your last prompt (up to 3,000 characters), the agent's reply (up to 5,000 characters) and your existing ADR titles, sent through *your* agent CLI with *your* credentials to the same provider your agent already uses. No other conversation content, instructions or files are included.
- `.chronicle/log.jsonl` contains decision titles, and `.chronicle/state/<session>/last-prompt` your last prompt. Both stay local and are gitignored.
- The hooks run shell scripts from the package with your user's permissions. Review them before you install, as with any package that ships hooks. See [SECURITY.md](../SECURITY.md).
