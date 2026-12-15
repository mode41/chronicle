<div align="center">
  <img src=".github/logo.png" width="300" alt="Chronicle Logo">
</div>

# Chronicle

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![CI](https://github.com/mode41/chronicle/actions/workflows/ci.yml/badge.svg)](https://github.com/mode41/chronicle/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/mode41/chronicle)](https://github.com/mode41/chronicle/releases)
[![Stars](https://img.shields.io/github/stars/mode41/chronicle?style=flat)](https://github.com/mode41/chronicle/stargazers)

**Chronicle detects the architecture decisions made in your coding agent sessions and documents them as ADRs in your repo, autonomously in the background.** That includes the decisions the agent makes on its own, which would otherwise be silently dropped.

Chronicle is an open-source agent package built with [APM](https://github.com/microsoft/apm). It works with Claude Code, Codex, Gemini CLI, Cursor, GitHub Copilot and OpenCode: Claude Code is verified end to end, the others are in [preview](#supported-agents).

https://github.com/user-attachments/assets/12410edf-82b8-4fb2-8d21-80f19516ee56

*Video: Chronicle in action in Claude Code.*

## Prerequisites

Chronicle requires [APM](https://github.com/microsoft/apm) and jq

## Install

From the root of your project:

```bash
apm install mode41/chronicle
```

APM detects your agent from the files it keeps in your project, such as `.claude/`, `.cursor/`, `.codex/` or `GEMINI.md`. If it finds none or several, name them: `--target claude`, `codex`, `gemini`, `cursor`, `copilot` or `opencode`, or several at once: `--target claude,codex`.

No APM yet? Install it once with `pipx install apm-cli` or `uv tool install apm-cli` (version 0.39 or later). Commit `apm.yml` and `apm.lock.yaml` so your team gets the same setup with a plain `apm install`.

## Quickstart in 3 steps

**1. Install** with the command above. Your agent picks Chronicle up in the next session. Claude Code, Cursor and Copilot need nothing more, no `apm compile`. For Codex, Gemini CLI and OpenCode, also add Chronicle's rule to `AGENTS.md` once ([how](docs/getting-started.md#add-the-chronicle-rule-to-agentsmd-codex-gemini-cli-opencode)).

**2. Check the setup.** Run `/chronicle-status` (in Codex: `$chronicle-status`). It checks that the agent can see Chronicle's rule, and on a fresh install asks which ADR template you want and creates `.chronicle.json`. It also offers to install the optional git guard.

**3. Make a decision.** Tell the agent something like *"let's use Postgres for the primary store"*. In the same turn, an ADR appears in `docs/decisions/`:

```markdown
# 0001. Postgres for primary store

Date: 2026-04-27

Decided by: Sam Rivera · Signed off: Sam Rivera, 2026-04-27

## Status

Accepted

## Decision

Use Postgres 16 as the primary transactional store. Schema migrations managed
via dbmate. Connection pooling via pgbouncer in transaction mode.
```

Full examples: [`examples/decisions/`](examples/decisions/). Next steps: [Getting started](docs/getting-started.md).

## What it does

- **Decisions are recorded as you or your agent make them.** A short rule tells the agent to record each settled decision in the same turn.
- **Plans become ADRs.** When you approve a plan, or start implementing one without approving it, chronicle archives the plan and the agent writes one ADR per decision in it.
- **Manual capture is always there.** `/log-decision` records a decision, and `/chronicle-review` sweeps the conversation for unrecorded ones.
- **Agent-made decisions are marked.** An ADR records who decided: you (your git `user.name`, signed off at once) or the agent on its own (`Signed off: no` until you review it and sign it off). Accepted means implemented; sign-off means a person weighed it.
- **Bookkeeping is deterministic.** A script handles numbering, file names, templates, status changes and the index.
- **Optional audit mode** measures how many decisions the agent misses: a cheap judge model logs decisions without an ADR, and `/chronicle-status` lists them. See [Audit mode](docs/getting-started.md#audit-mode-optional).
- **Nothing gets in your way.** Hooks only add context. They never block a turn or make the agent continue.
- **No account, no telemetry.** Everything stays in your repository.

## Supported agents

| Agent | Status | Decisions in chat | Plans → ADRs | Audit mode |
|---|---|---|---|---|
| Claude Code | ✅ verified | ✅ | ✅ | ✅ |
| Codex | preview | ✅ via `AGENTS.md` | ❌ no plan event | ✅ |
| Gemini CLI | preview | ✅ via `AGENTS.md` | ✅ | ✅ |
| Cursor | preview | ✅ | ❌ no plan event | ✅ |
| GitHub Copilot | preview | ✅ | ⚠️ Copilot CLI only | ✅ |
| OpenCode | preview | ✅ via `AGENTS.md` | ❌ no hooks | ❌ no hooks |

Every agent gets the rule, the `chronicle-adr` skill, `/log-decision`, `/chronicle-review` and `/chronicle-status`. Where an agent has no plan event, the rule still asks it to record a plan's decisions when it implements one.

**Preview** means Chronicle installs its full support for the agent, but it hasn't been verified with a live agent yet. Please try it and tell us how it went: [report a test](https://github.com/mode41/chronicle/issues/new?template=agent-test-report.md). Codex and Gemini CLI ask you once to trust the hooks (in Codex via `/hooks`, needed only for audit mode).

Details per agent: [agent support](docs/harnesses.md).

## Requirements

- [APM](https://github.com/microsoft/apm) 0.39 or later
- `bash` 3.2 or later, `jq`, `git`
- Linux, macOS or Windows with WSL. The hooks are bash scripts, so agents running natively on Windows can't run them. Tested on Linux so far.

## Usage

Mostly, work as usual. You do not have to do anything you are not already doing for it to extract ADRs.

- **Approve a plan**, or say "go ahead" and start implementing: ADRs appear in `docs/decisions/`, the plan in `docs/decisions/_plans/`.
- **Settle something in conversation**: the agent records it in the same turn.
- **`/log-decision [what you decided]`** records something by hand.
- **`/chronicle-review`** finds decisions that slipped through, at the end of a session.
- **`/chronicle-status`** checks the setup and recent activity.
- **Review the ADRs** in your diff like any other file, and commit them with the code they explain. For decisions the agent made on its own, sign off the ones you agree with: ask the agent ("sign off ADR 3"), or run `bash .claude/skills/chronicle-adr/scripts/chronicle sign-off 3` (other agents: `.agents/skills/…`). The index shows what is still unsigned.

**Git guard (optional).** `bash .claude/skills/chronicle-adr/scripts/chronicle guard install` (other agents: `.agents/skills/…`) adds a pre-commit hook that warns when dependency manifests, Dockerfiles, IaC or CI config change without a new ADR, and when an ADR in the commit is an agent decision nobody has signed off or still has a `TODO: reason not stated`. It works without any agent. Details: [Git guard](docs/customization.md#git-guard).

## What you get

```
docs/decisions/
  0001-postgres-for-primary-store.md       one ADR per decision (template of your choice)
  0002-sqlite-for-local-cache.md
  README.md                                generated index: number, title, status, date, sign-off
  _plans/20261125T093815Z-cache-layer.md   approved plans, verbatim, linked from their ADRs
.chronicle.json                            config, in the project root (optional)
.chronicle/                                local state and activity log (self-gitignored)
```

## Configuration

`.chronicle.json` in the project root. All keys are optional:

```json
{
  "decisionsDir": "docs/decisions",
  "template": "adr-nygard",
  "archivePlans": true,
  "capture": { "planAccept": true },
  "judge": { "mode": "off", "model": null, "timeoutSec": 20 },
  "logger": { "model": null },
  "guard": { "mode": "warn" }
}
```

Templates: `adr-nygard` (default), `adr-extended` (frontmatter, alternatives, rationale), `adr-lightweight`. What each key does: [Customization](docs/customization.md).

## Update and uninstall

```bash
apm update mode41/chronicle
apm uninstall mode41/chronicle
```

**If you installed the git guard, remove it first** (`.git/hooks/pre-commit`, or the guard line in it): it calls a script that uninstalling removes, so commits would fail.

Uninstalling removes Chronicle's hooks, scripts, skills, agent and rule and leaves your other hooks alone. Your ADRs, plans and `.chronicle.json` stay: they are your records. Delete the local `.chronicle/` folder if you like.

## Documentation

- [Getting started](docs/getting-started.md)
- [How it works](docs/how-it-works.md): capture flows, the rule, who decided and sign-off, audit mode
- [Agent support](docs/harnesses.md): full matrix, preview agents, per-agent notes
- [Behavior reference](docs/behavior.md): every event, message, file and log entry
- [Customization](docs/customization.md)
- [Why ADRs](docs/why-adrs.md)
- [Scaling up](docs/scaling-up.md)

## Contributing

Issues and pull requests are welcome, and so are [test reports](https://github.com/mode41/chronicle/issues/new?template=agent-test-report.md) from people trying a preview agent. `make all` lints and runs the unit tests; `make test-apm` installs the package into a fixture project. See [CONTRIBUTING.md](CONTRIBUTING.md) and [TESTING.md](TESTING.md).

Please report security issues privately as described in [SECURITY.md](SECURITY.md). This project follows a [Code of Conduct](CODE_OF_CONDUCT.md) and is released under the [MIT license](LICENSE).

## About

Chronicle is an open-source project by [mode41](https://mode41.com/?utm_source=github&utm_medium=readme&utm_campaign=chronicle), the team behind [architrace](https://architrace.io/?utm_source=github&utm_medium=readme&utm_campaign=chronicle). Chronicle records decisions locally, in your repository; architrace is where they become governed context across teams (see [Scaling up](docs/scaling-up.md)).

If Chronicle is useful to you, a ⭐ on [GitHub](https://github.com/mode41/chronicle) helps others find it.
