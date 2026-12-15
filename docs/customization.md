# Customization

Everything is configured in `.chronicle.json` in the project root (next to `.git/`, not inside `.chronicle/`). The file is optional and so is every key: whatever you leave out keeps its default. To see the configuration that is actually in effect, run `chronicle config` ([where the script is](#the-chronicle-script)).

You don't have to write the file by hand: `/chronicle-status` offers to create it, or run the [`chronicle` script](#the-chronicle-script)'s `init [--template T] [--dir D]`, e.g. `bash .claude/skills/chronicle-adr/scripts/chronicle init --template adr-extended`. `init` writes only the settings you give it; everything else keeps following Chronicle's defaults.

The most effective setting isn't in this file: it's the rule the agent follows. If you want it stricter or looser for your project ("record every new dependency", "don't record test tooling"), add a line to your own `AGENTS.md`, `CLAUDE.md` or rules next to Chronicle's.

```json
{
  "decisionsDir": "docs/decisions",
  "template": "adr-nygard",
  "archivePlans": true,
  "capture": { "planAccept": true },
  "judge": { "mode": "off", "model": null, "timeoutSec": 20 },
  "logger": { "model": null },
  "guard": { "mode": "warn", "paths": ["package.json", "go.mod", "Dockerfile*", "*.tf", "..."] }
}
```

Changes take effect immediately, at the next hook call or command; no restart or reinstall is needed. The exception is `logger.model`, which applies from the next session. They never touch existing ADRs.

| Key | Default | What it changes |
|---|---|---|
| `decisionsDir` | `docs/decisions` | Where new ADRs, `_plans/` and the index go, relative to the project root. See [Moving the decisions folder](#moving-the-decisions-folder). |
| `template` | `adr-nygard` | Template for **new** ADRs: `adr-nygard`, `adr-extended` (frontmatter, alternatives, rationale), `adr-lightweight`, or a path such as `./docs/my-adr-template.md`. Existing ADRs keep their format. See [Templates](#templates). |
| `archivePlans` | `true` | `true`: an implemented plan is copied word for word to `<decisionsDir>/_plans/`, and its ADRs link to it. `false`: the plan isn't copied and its ADRs have no plan link; the agent is still asked to record the plan's decisions. |
| `capture.planAccept` | `true` | `false`: proposed plans aren't stored, so they are neither archived nor turned into ADRs by the hook, and there is no session-start reminder; `archivePlans` then only affects `chronicle plans done`. The rule, `/log-decision` and `/chronicle-review` keep working, so the agent may still record decisions from a plan on its own. |
| `judge.mode` | `off` | `audit`: after every turn a small model checks your last message and the agent's reply and logs the decisions it sees. It never interrupts the agent and records nothing. With `audit`, `/chronicle-status` also lists possible misses; with `off` it can't. See [Audit mode](getting-started.md#audit-mode-optional). |
| `judge.model` | `null` | Only used in audit mode. `null` = `haiku` for Claude Code and the CLI's default model elsewhere, which may be a large, slow one: set a small model for Codex, Gemini, Cursor and Copilot. The value is passed to the CLI's model option as is. |
| `judge.timeoutSec` | `20` | Only used in audit mode. How long a judge call may take before it is stopped and logged as `audit-unavailable`. Keep it below 55: the stop hook itself is killed after 60 s. |
| `logger.model` | `null` | Model for the `decision-logger` subagent. `null` = the session model. A string applies to every agent; an object such as `{"claude": "haiku", "opencode": "anthropic/claude-haiku-4-5"}` sets one per agent. See [A smaller model for the decision-logger](#a-smaller-model-for-the-decision-logger). |
| `guard.mode` | `warn` | Only used by [`chronicle guard`](#git-guard). `warn` prints a message and lets the commit through; `block` stops the commit. |
| `guard.paths` | dependency manifests, Dockerfiles, IaC, CI config | Only used by the guard. Globs for files that usually carry a decision. **Your list replaces the default list**, it doesn't add to it; run `chronicle config` to copy the defaults first. |

## A smaller model for the decision-logger

The `decision-logger` subagent writes the ADRs. By default it runs on the same model as your session. Its work is mostly mechanical (the main agent hands it the decision, the script does the bookkeeping), so a smaller model usually does just as well and costs fewer tokens:

```json
{ "logger": { "model": "haiku" } }
```

Model names differ per agent. If your team uses several agents, set one per agent:

```json
{ "logger": { "model": { "claude": "haiku", "copilot": "claude-haiku-4.5", "opencode": "anthropic/claude-haiku-4-5" } } }
```

The keys are `claude`, `copilot`, `cursor` and `opencode`. How the setting reaches the agent:

| Agent | How |
|---|---|
| Claude Code, Copilot, Cursor | At session start, Chronicle's hook tells the agent to pass the model when it invokes `decision-logger`. Takes effect in the next session. |
| OpenCode | OpenCode reads a subagent's model from its own config. Run `/chronicle-status`, which offers it, or the [`chronicle` script](#the-chronicle-script)'s `agent-config` (`bash .agents/skills/chronicle-adr/scripts/chronicle agent-config`): it writes the model to `agent.decision-logger.model` in `opencode.json`. Restart OpenCode afterwards. |
| Codex | Codex can't set a model for one subagent. `default_subagent_model` in Codex's `config.toml` sets it for all subagents, if that suits you. |
| Gemini CLI | No subagent is installed; the skill runs in the main agent, so there's nothing to set. |

Limits on the agents' side: in Copilot, when the session model is "Auto", subagents always use the session model. In Cursor, on legacy request-based plans without Max Mode, subagents run on Composer regardless.

## Moving the decisions folder

Changing `decisionsDir` only affects what happens next. Existing ADRs stay where they are, and Chronicle no longer sees them: numbering starts again at 0001 in the new folder, and duplicate checks, `chronicle list`, the index, `/chronicle-review` and the audit judge only look at the new folder. To move, move the files too (`git mv docs/decisions/* adr/`), then change the setting. Keep the path relative to the project root; the git guard doesn't recognize ADRs in an absolute path.

## Templates

The template applies to ADRs created from then on. Chronicle fills these placeholders: `{number}`, `{title}`, `{ISO date}`, `{uuid}`, `{decided by}`, `{signed off}` and the status placeholder `{Proposed | Accepted | Deprecated | Superseded by ADR-XXXX}`. A custom template can also contain these frontmatter lines, which Chronicle fills when they apply:

- `supersedes:` gets `ADR-NNNN` when the new ADR replaces an older one.
- `links: []` gets the archived plan's path. Templates without it, such as `adr-nygard`, get a "Source plan:" line at the end instead.

For the index and `chronicle list` to show a status and date, keep a `status:` frontmatter line or a `## Status` section, a `Date:` or `date:` line, and the title as the first `# ` heading. For the sign-off, keep a `Signed off: {signed off}` text or `signed-off: {signed off}` frontmatter line; without one, `chronicle sign-off` adds it below the date line.

## Changing the ADR prose style

Edit the quality bar in the `chronicle-adr` skill (`.claude/skills/chronicle-adr/SKILL.md` or `.agents/skills/chronicle-adr/SKILL.md`). APM treats locally edited files as yours and won't overwrite them on update unless you pass `--force`. Prefer contributing changes upstream.

## The `chronicle` script

Agents call it for you; you need it for the git guard and for checks. It is installed inside the `chronicle-adr` skill, so the path depends on the agent: `.claude/skills/chronicle-adr/scripts/chronicle` for Claude Code, `.agents/skills/chronicle-adr/scripts/chronicle` for the others (use whichever exists in your project). Run it from the project root with `bash <path> <command>`; `bash <path> help` lists all commands:

| Command | Does |
|---|---|
| `config` | Prints the effective configuration (defaults plus `.chronicle.json`). |
| `init [--template T] [--dir D]` | Writes `.chronicle.json` and creates the decisions folder. |
| `list` | Number, status, title and sign-off of every ADR: `no`, `<name>, <date>`, or `-` for an ADR without the field. |
| `new --title T [--status Proposed\|Accepted] [--decided-by user\|agent] [--supersedes N] [--plan PATH]` | Creates the next ADR from the template and prints its path. Refuses a title whose file name already exists. `--decided-by user` writes your git `user.name` and counts as signed off; `agent` (the default) writes `Signed off: no`. |
| `supersede N --by M` | Sets ADR N's status to "Superseded by ADR-M". |
| `sign-off N [N...] [--by NAME]` | Records that a person reviewed ADR N: sets its sign-off to `NAME, <date>`. NAME defaults to git `user.name`. Leaves an ADR that is already signed off unchanged. |
| `index` | Regenerates `<decisionsDir>/README.md`. |
| `next-number` | Prints the number the next ADR will get. |
| `plans` | Plans proposed but not implemented: id, date, title, plan file. |
| `plans done ID` | Marks a plan as recorded: archives it to `_plans/` (unless `archivePlans` is `false`), prints the archive path for `new --plan`, and ends its reminders. `/log-decision` does this for you. |
| `agent-config` | Writes `logger.model` into the agent's own config where the agent needs it there (OpenCode: `opencode.json`). Leaves the file alone if `logger.model` is unset for OpenCode or Chronicle isn't installed for OpenCode. |
| `guard [--staged \| --range A..B]`, `guard install` | See below. |

## Git guard

The guard is a safety net that works without any agent. It checks a commit's files against `guard.paths`. If one matches and the commit adds no new ADR, it prints the matching files. Any new ADR in the commit satisfies it, related or not. It also lists the ADRs the commit adds or changes that are agent decisions nobody has signed off (`Signed off: no`), or that still contain `TODO: reason not stated`. The message gives the `sign-off` command to run after your review. Superseded ADRs are skipped.

- `guard install` installs it as the git pre-commit hook. `/chronicle-status` offers to run it for you when the guard isn't installed, and to repair a hook whose script path is gone. If you already have a pre-commit hook, it doesn't touch it and prints the line to add to it instead.
- `guard --staged` checks the staged files; that's what the hook runs.
- `guard --range origin/main..HEAD` checks a range of commits, for CI.
- With `guard.mode: warn` (default) it only prints; with `block` the commit fails. `git commit --no-verify` skips it once.

**Before uninstalling Chronicle, remove the guard** (`.git/hooks/pre-commit`, or the line you added). The hook calls the script inside the installed skill; once that is gone, every commit fails until the hook is removed.

## Turning parts off

- No plan capture: `"capture": {"planAccept": false}`. The rule and manual capture keep working.
- Plans as ADRs, but no archived copies: `"archivePlans": false`.
- No audit: `"judge": {"mode": "off"}` (the default).
- No git guard: don't install it, or remove `.git/hooks/pre-commit` (or the guard line in your own hook).
- Only some agents: name them in `--target`, for example `apm install mode41/chronicle --target claude` or `--target claude,codex`.
