# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.6.0] - 2026-12-15

### Added
- ADRs record who made a decision and whether a person signed it off. `Accepted` only says a decision is being implemented, even when the agent chose it on its own; a later agent or teammate couldn't tell that apart from a decision someone weighed.
  - `chronicle new --decided-by user|agent`. `user` writes your git `user.name` and counts as signed off; `agent` (the default) writes `Signed off: no`. Decisions from an approved plan count as yours.
  - `chronicle sign-off N [N...] [--by NAME]` records a review. The agent runs it only when you ask and name the ADRs.
  - All three templates have the new `{decided by}` and `{signed off}` placeholders. `chronicle list` has a 4th column and the index a "Signed off" column. ADRs written before show `-`.
  - The git guard also warns about ADRs a commit adds or changes that are agent decisions nobody has signed off (blocks with `guard.mode: block`). Superseded ADRs are skipped.
- The git guard warns about ADRs in a commit that still contain `TODO: reason not stated`.
- `/chronicle-status` checks the git guard: it offers to install it when it is missing, and to repair a hook whose script path no longer exists.

### Changed
- Existing ADRs are no longer strictly immutable for the agent: when you give a reason an ADR marks `TODO: reason not stated`, the agent replaces exactly that TODO with it. Changing the decision itself still means a new ADR that supersedes the old one. Superseding and signing off are the only other changes.
- The git guard's message says first whether the commit goes ahead (`warn`) or is blocked (`block`); the `--no-verify` hint appears only when it blocks.
- With `guard.mode: block`, the new sign-off and TODO checks can stop commits that passed before.

### Fixed
- A `&` or `\` in an ADR title is now written literally.

## [0.5.0] - 2026-12-05

### Changed
- The `chronicle-adr` script is now called `chronicle`, because it does more than ADRs: `chronicle init`, `chronicle guard install`, `chronicle plans`. It stays in the `chronicle-adr` skill's folder (`.claude/skills/chronicle-adr/scripts/chronicle`), and the skill keeps its name. If you installed the git guard, run `chronicle guard install` again.
- `chronicle init` writes only the settings you pass, so later changes to Chronicle's defaults still apply. A file written by an earlier `init` keeps its copied values; delete the keys you didn't change to follow the defaults again.

### Fixed
- Getting started: the `AGENTS.md` setup now says `apm compile --target codex` (or `gemini`, `opencode`). A plain `apm compile` compiles for the targets in `apm.yml`, and when Claude Code is among them, APM leaves the rule out of `AGENTS.md`.

## [0.4.0] - 2026-12-05

### Changed
- `apm install mode41/chronicle` now installs the hooks for every agent you target. Codex, Gemini CLI, Cursor and GitHub Copilot stay in preview until they are verified with a live agent. If you installed `packages/core` and a hook package separately, uninstall both and install `mode41/chronicle --target <agents>`.

### Added
- An issue template for agent test reports.
- `logger.model` in `.chronicle.json`: run the `decision-logger` subagent on a smaller model, as one model for every agent or one per agent. Claude Code, Copilot and Cursor get it as a session-start hint; for OpenCode, the new `chronicle-adr agent-config` writes it to `opencode.json`.

### Fixed
- `chronicle-adr new --plan` no longer links a plan file outside the project, such as the agent's own `~/.claude/plans/`. That link was dead for everyone else and exposed a home path. It now warns and leaves the link out.
- The `decision-logger` writes `TODO: reason not stated` only for a reason that is really missing, once per gap. It no longer adds empty "rejected alternatives" TODOs when no alternative was discussed.

## [0.3.0] - 2026-12-04

First public release. Claude Code is supported and verified end to end; Codex, Gemini CLI, Cursor, GitHub Copilot and OpenCode are in preview.

### Added
- Distribution as an [APM](https://github.com/microsoft/apm) package: `apm install mode41/chronicle --target claude`. One core package (skills, templates, `decision-logger` agent, rule) and one hook package per agent; the hook packages of preview agents install separately.
- A rule, installed for every agent, that tells the agent to record each settled decision in the same turn, one ADR per decision, including quick acceptances and choices the agent makes while implementing.
- Plan capture: plans are tracked when proposed and turned into ADRs when approved or when implementation starts; approved plans are archived verbatim and linked from their ADRs. An unimplemented plan is named once at the start of the next session.
- `chronicle-adr` script for numbering, templates, supersede, the index and a git `guard` (pre-commit or CI).
- Skills `chronicle-adr`, `log-decision`, `chronicle-review` and `chronicle-status`.
- Optional audit mode (`"judge": {"mode": "audit"}`): a small model, run through the agent's own CLI, logs decisions it sees after each turn and whether an ADR was written; `/chronicle-status` lists possible misses.
- Three ADR templates: `adr-nygard` (default), `adr-extended`, `adr-lightweight`.
- Unit tests (`make test`) and an APM install test (`make test-apm`).

[Unreleased]: https://github.com/mode41/chronicle/compare/v0.6.0...HEAD
[0.6.0]: https://github.com/mode41/chronicle/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/mode41/chronicle/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/mode41/chronicle/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/mode41/chronicle/releases/tag/v0.3.0
