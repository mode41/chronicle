# Getting started

1. **Install APM** 0.39 or later (once per machine): `pipx install apm-cli` or `uv tool install apm-cli`, or use `uvx --from apm-cli apm …` without installing. Older versions don't install the rule for Claude Code.
2. **Add Chronicle** from your project root:
   ```bash
   apm install mode41/chronicle
   ```
   APM detects your agent from the files it keeps in your project, such as `.claude/`, `.cursor/`, `.codex/` or `GEMINI.md`. If it finds none or several, name them: `--target claude`, `codex`, `gemini`, `cursor`, `copilot` or `opencode`, or several at once: `--target claude,codex`. Commit `apm.yml` and `apm.lock.yaml` so your team gets the same setup with a plain `apm install`. What "preview" means: [below](#what-to-expect-in-your-agent).
   **Claude Code, Cursor and Copilot:** that's it, no `apm compile` needed. **Codex, Gemini CLI and OpenCode:** also [add the rule to `AGENTS.md`](#add-the-chronicle-rule-to-agentsmd-codex-gemini-cli-opencode) once.
3. **Check it**: run `/chronicle-status` in your agent (in Codex: `$chronicle-status`). It checks that your agent can see the rule and that hooks run. On a fresh install it asks which ADR template you want (Nygard, extended or lightweight) and creates `.chronicle.json` with it, and it offers to install the [git guard](customization.md#git-guard). Chronicle also works without the file, on its defaults.
4. **Try it.** Ask your agent for a plan (in Claude Code, switch to plan mode with Shift+Tab):
   > *Plan how this project should handle configuration. Compare environment variables vs. a YAML file. Pick one and explain the trade-offs.*

   Approve the plan, or just say "go ahead". The agent writes an ADR such as `docs/decisions/0001-configuration-via-environment-variables.md`, and where the agent has a plan event (Claude Code, Gemini CLI, Copilot CLI) Chronicle also archives the plan to `docs/decisions/_plans/`.
5. **Mid-session**: settle something in chat ("let's go with SQLite instead of Redis for the cache"). The agent records it in the same turn, because Chronicle's rule tells it to.
6. **Review what the agent decided.** Each ADR says who decided: your git `user.name` for decisions you made or approved (these count as signed off), `agent` with `Signed off: no` for choices the agent made on its own, such as a library it picked while implementing. Read those, and when you agree, ask the agent to "sign off ADR 3" ([details](how-it-works.md#who-decided-and-who-signed-off)).
7. **Commit** the ADRs with the code they explain. Run `/chronicle-review` at the end of longer sessions.

## What to expect in your agent

**Claude Code** is verified end to end with a live agent: plans turn into ADRs, the agent records decisions made in chat, `/log-decision`, `/chronicle-review` and `/chronicle-status` work, and audit mode is available. No extra setup.

**Codex, Gemini CLI, Cursor, GitHub Copilot and OpenCode are in preview.** Chronicle installs its full support for them, including hooks where the agent has them, but it hasn't been verified with a live agent yet. Please try it and tell us how it went: [report a test](https://github.com/mode41/chronicle/issues/new?template=agent-test-report.md). How to test: [Testing a preview agent](harnesses.md#testing-a-preview-agent). Details per agent: [agent support](harnesses.md).

## Add the Chronicle rule to AGENTS.md (Codex, Gemini CLI, OpenCode)

Only for Codex, Gemini CLI and OpenCode. Claude Code, Cursor and Copilot get the rule at install; skip this section.

Chronicle ships a short rule: "record each settled design decision in the same turn; when implementing an approved plan, record its decisions first". It is how decisions get recorded without you asking, on every agent. Codex and OpenCode only read it from `AGENTS.md`, and Gemini CLI reads it through `GEMINI.md`. Without this step these agents don't know about Chronicle unless you run `/log-decision` or `/chronicle-review`.

`apm install` never writes to `AGENTS.md`. `apm compile` does, if you name the agents that read it:

```bash
apm compile --target codex          # or gemini, opencode; several: --target codex,gemini
```

Name them even if `apm.yml` already lists them. A plain `apm compile` compiles for the targets in `apm.yml`. If Claude Code is among them, APM leaves the rule out of `AGENTS.md`, because `.claude/rules/` already delivers it to Claude Code (`Instructions already in .claude/rules/ -- omitting them from AGENTS.md`). In a Claude Code-only project it writes no `AGENTS.md` at all, and none is needed.

What `apm compile` does with the file depends on whether you already have one.

**You have no `AGENTS.md`.** The command above creates it.

APM creates `AGENTS.md` and owns all of it. Each later `apm compile` regenerates the whole file and **overwrites anything you wrote in it**. If you want to keep your own instructions in `AGENTS.md`, set it up as in the next case instead.

**You have an `AGENTS.md`, or want to write in it yourself.** By default `apm compile` won't touch a hand-written `AGENTS.md`. It prints `Protected AGENTS.md: hand-authored file will not be overwritten` and does nothing. To give APM one section of the file:

1. Add this to your project's `apm.yml`:
   ```yaml
   compilation:
     agents_md:
       mode: managed_section
   ```
2. Add the two markers to `AGENTS.md` where the generated text should go:
   ```markdown
   <!-- apm:start -->
   <!-- apm:end -->
   ```
3. Run `apm compile --target codex` (or your agents, as above). APM fills in the text between the markers and leaves everything else in the file alone.

If you do step 1 without step 2, `apm compile` stops with `Managed-section markers not found in the target file`. You can choose other markers with `start_marker` / `end_marker` next to `mode`. Commit `apm.yml` and `AGENTS.md` so your team gets the same setup.

**When to compile again.** With the same `--target`, after `apm update` (the rule may change), and after installing or removing other APM packages that ship instructions.

**Uninstalling.** `apm uninstall` doesn't change `AGENTS.md`, and a later `apm compile` with nothing to compile writes nothing. Delete Chronicle's text yourself: the "Architectural decisions (Chronicle)" section between the markers, or the whole file if APM generated it.

**Gemini CLI** reads `GEMINI.md`. Compile `AGENTS.md` as above. If you have no `GEMINI.md`, `apm compile --target gemini` writes one that imports `AGENTS.md`. If you have your own, add the line `@./AGENTS.md` to it.

**Claude Code, Cursor and Copilot** need no setup: they get the rule at install, in `.claude/rules/chronicle.md`, `.cursor/rules/chronicle.mdc` and `.github/instructions/chronicle.instructions.md`.

`/chronicle-status` checks whether your agent can see the rule.

## Audit mode (optional)

Audit mode answers one question: **how many decisions does the agent miss?** It is a measuring tool for the rest of Chronicle. It doesn't record ADRs, doesn't remind the agent and doesn't change how a session looks.

Turn it on in `.chronicle.json` in the project root:

```json
{ "judge": { "mode": "audit" } }
```

**What happens.** At the end of every turn, the stop hook sends your last message, the agent's reply and the titles of the existing ADRs to a small model, through your agent's own CLI (`claude -p --model haiku` for Claude Code; set `judge.model` for the other agents, which otherwise use their CLI's default model). The judge lists the decisions it sees that no existing ADR covers. Chronicle writes that list to `.chronicle/log.jsonl`, together with whether an ADR was written in that turn. That's all: the agent never sees the result.

**What you notice during a session.** Nothing, except that each turn ends a few seconds later (at most `judge.timeoutSec`, default 20 s). The agent behaves exactly as without audit mode, so if it records every decision on its own, audit mode simply confirms that.

**Where you see the result: `/chronicle-status`.** With audit mode on, the status report gets an audit summary that it can't give otherwise:

- how many turns were audited and how many decisions the judge saw,
- **possible misses**: decisions with no ADR in their turn and no matching ADR since (a background `decision-logger` that finished after the turn doesn't count as a miss),
- `audit-unavailable` entries, if the judge couldn't run (CLI missing, not logged in, timeout).

It offers `/log-decision` for each possible miss. They are *possible* misses because the judge is a small model and can be wrong in both directions.

**When to use it.** When you start with Chronicle, switch to another agent, or change the rule, run it for a few sessions to see how reliable the agent is. Then turn it off again (`"mode": "off"`): it costs one small model call per turn and adds the wait. Without audit mode, `/chronicle-review` is the way to sweep a session for missed decisions.

Want to know exactly what happens on each event? See the [behavior reference](behavior.md).
