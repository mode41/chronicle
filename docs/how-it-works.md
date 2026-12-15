# How it works

This is the overview. The [behavior reference](behavior.md) covers every event, message, state file and log entry in detail.

Chronicle has three parts:

- **`chronicle`** (in the `chronicle-adr` skill): a bash script that owns numbering, file names, templates, status changes, sign-offs, the index and the git guard. The model only writes prose.
- **`chronicle-hook`**: one hook engine shared by all agents. Each agent's hook package calls it with `--harness <name>`, and it translates that agent's hook payloads and outputs.
- **Skills, agent, rule**: `chronicle-adr` (procedure and quality bar), `log-decision`, `chronicle-review`, `chronicle-status`, the `decision-logger` subagent, and a short instruction.

## Plan capture

1. **Proposed.** When the agent presents a plan (`PreToolUse(ExitPlanMode)` in Claude Code, `BeforeTool(exit_plan_mode)` in Gemini), Chronicle stores it as *pending*. This also happens when you reject the dialog. With `capture.planAccept: false` nothing is stored.
2. **Promoted**, whichever comes first:
   - the plan is approved (`PostToolUse(ExitPlanMode)`), or
   - the first file edit inside the project while a plan is pending, i.e. you started implementing some other way (Esc → question → "go ahead"), or
   - `/log-decision`. This one is done by the agent, not a hook: it runs `chronicle plans done <id>`, which archives the plan and ends its reminders, then records the plan's decisions.
3. **On promotion** Chronicle re-reads the plan file, so later revisions count, and archives it to `<decisionsDir>/_plans/` (unless `archivePlans` is `false`). It then tells the agent to record **one ADR per decision** in the plan, Status Accepted, decided by you, linked to the archive. This is extra context; it doesn't interrupt the turn.
   With `capture.planAccept: false` there is no pending plan, so nothing is promoted.
4. A plan that is never implemented produces no ADR. The next session reminds you of it once, by name; `chronicle plans` lists it until it is recorded.

## Decisions made in conversation

The agent records them itself. The rule Chronicle installs tells it to record each settled design decision in the same turn, with the `decision-logger` subagent or the `chronicle-adr` skill. That covers a choice you state ("let's go with SQLite"), a short acceptance of the agent's proposal ("ok, do that") and choices the agent makes while implementing (a new dependency, a library, a data model). No hook is involved, so this works the same in every agent that sees the rule, including OpenCode.

Why not a hook? A hook at the end of the turn runs after the agent has already acted, so it can only add a redundant turn. A keyword filter can't tell "ok, do that" from "use a map instead of a loop". The agent knows when a decision is settled, so it records it, and the hooks only handle plans.

## Who decided, and who signed off

Status says where a decision is in its life: Accepted means it's being implemented, even when the agent chose it on its own. So each ADR also records who made the choice:

- **You** chose or agreed to it, or approved the plan it comes from: `Decided by: <your git user.name>`. It counts as signed off by you right away.
- **The agent** chose it on its own, such as a library picked while implementing: `Decided by: agent · Signed off: no`.

Review those and sign them off: ask the agent ("sign off ADR 3"), or run the script's `sign-off` command. The agent never signs off on its own. The index and `chronicle list` show what's still unsigned, and the git guard reminds you at commit time. A later agent or teammate can then tell an implemented agent choice from one a person has weighed.

## What slips through

What slips through is caught by:

- `/chronicle-review`: the agent goes through the conversation, lists decisions without an ADR and records the ones you pick. Use it at the end of longer sessions.
- `chronicle guard`: a git hook or CI step that warns when dependency manifests, Dockerfiles, IaC or CI config change without a new ADR, or when an ADR in the commit is an unsigned agent decision or still has a `TODO: reason not stated`.
- **Audit mode** (optional, `"judge": {"mode": "audit"}`): at the end of each turn, a small model reads your last message and the agent's reply and logs the decisions it sees and whether an ADR was written. It never messages or blocks the agent, and it records nothing itself, so a session looks the same with and without it. Only `/chronicle-status` shows the result: with audit mode on it adds a list of possible misses. Use it to find out how well the rule works for your agent and your way of working, then turn it off. See [Audit mode](getting-started.md#audit-mode-optional).

The audit judge is your agent's CLI with a small model, run in an empty temp directory with `CHRONICLE_JUDGE=1` and hooks disabled where possible, under a single-judge lock, so its own session can't run Chronicle again. It reads only text from documented hook fields (your prompt, the agent's reply), not the transcript.

Everything Chronicle does is logged to `.chronicle/log.jsonl`. `/chronicle-status` summarizes it. Any internal error in the engine results in "allow": Chronicle can fail, but it can't wedge your agent.

## Bookkeeping

`chronicle new --title … --status … --decided-by …` allocates the next 4-digit number, slugifies the title, refuses duplicates, fills the template (including who decided and the sign-off) and prints the path. `supersede N --by M` and `sign-off N` are the script's only edits to an existing ADR; besides them, the agent only replaces a `TODO: reason not stated` with a reason you gave. `index` regenerates `docs/decisions/README.md`. `guard` checks commits for decision-heavy changes without an ADR, and for ADRs in the commit that are unsigned agent decisions or still have a `TODO: reason not stated`.
