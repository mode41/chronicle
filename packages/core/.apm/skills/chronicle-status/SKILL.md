---
name: chronicle-status
description: Show whether Chronicle is set up and working in this repository (config, whether the agent can see the rule, hook activity, audit results, pending plans, git guard) and help fix problems. Use when the user runs /chronicle-status or asks whether Chronicle is working.
disable-model-invocation: true
---

# /chronicle-status

Report briefly, in this order:

1. **Config**: run `chronicle config` (script path: see the chronicle-adr skill). Show decisions dir, template, `judge.mode` (`off` or `audit`) and `logger.model` ("session model" when unset). If `.chronicle.json` is missing, offer to create it with `chronicle init --template <T>` and ask which template the user wants (`adr-nygard` default, `adr-extended`, `adr-lightweight`). Mention that Chronicle also works without the file, on its defaults.
2. **Rule**: the agent records decisions because of the Chronicle rule, so check that it can see it:
   - Claude Code: `.claude/rules/chronicle.md`. Cursor: `.cursor/rules/chronicle.mdc`. Copilot: `.github/instructions/chronicle.instructions.md`.
   - Codex and OpenCode: `AGENTS.md` contains "Architectural decisions (Chronicle)". Gemini CLI: the same, and `GEMINI.md` imports `@./AGENTS.md`.
   - If it is missing, explain that the agent won't record decisions on its own and point to "Add the Chronicle rule to AGENTS.md" in Chronicle's getting-started guide.
3. **Records**: number of ADRs (`chronicle list`) and the three most recent.
4. **Hook activity**: read `.chronicle/log.jsonl`. Summarize plans pending and archived (`plan-pending`, `plan-promoted`).
   - With `judge.mode: off` (the default), say in one line that missed decisions aren't measured, and that `"judge": {"mode": "audit"}` in `.chronicle.json` adds a list of possible misses here (one small model call per turn).
   - With `judge.mode: audit`, also summarize `audit` entries: turns audited, decisions the judge saw, and how many had `adr_this_turn: false`. For those, compare the titles with `chronicle list` by meaning (a background `decision-logger` may have finished after the turn ended). List the ones with no matching ADR as possible misses and offer `/log-decision`. Mention `audit-unavailable` entries (the judge CLI is missing, not logged in, or timed out).
   - If the log is empty and a plan was approved, hooks may not be running. Tell the user how to enable them for their harness:
     - Codex: open `/hooks` and trust the Chronicle hooks (needed again after each update).
     - Gemini CLI: accept the hook trust prompt; hooks only run in trusted folders.
     - APM approval gate on: run `apm approve chronicle`.
     - OpenCode and Copilot in VS Code have no Chronicle hooks; that is fine, the rule, `/log-decision` and `/chronicle-review` work there.
5. **Logger model**: only if `logger.model` is set.
   - OpenCode (`.opencode/agents/decision-logger.md` exists): run `chronicle agent-config` and report what it did; OpenCode picks the change up when it restarts.
   - Codex: say that Codex can't set a model for one subagent, so `decision-logger` uses the session model there.
6. **Pending**: run `chronicle plans` (plans proposed but not yet implemented: id, date, title, plan file). Offer `/log-decision` for them. With `capture.planAccept: false` none are kept.
7. **Git guard**: look for the text `chronicle guard` in the pre-commit hook (`$(git rev-parse --git-path hooks)/pre-commit`). `chronicle` is the script from the chronicle-adr skill, not a command on the user's PATH: whenever you show the user a command, give it in full, e.g. `bash .claude/skills/chronicle-adr/scripts/chronicle guard install`.
   - Installed: show `guard.mode` (`warn` or `block`). If the script path in the hook no longer exists (Chronicle was moved, renamed or uninstalled), every commit fails: offer `chronicle guard install` to repair it.
   - Not installed: say in one line what it does (at each commit it warns when dependency manifests, Dockerfiles, IaC or CI config change without a new ADR, and when an ADR in the commit is an agent decision nobody has signed off or still has a `TODO: reason not stated`; it works without any agent) and offer to install it with `chronicle guard install`. Run it only if the user agrees. If it reports an existing pre-commit hook, show the line it prints for the user to add; never edit their hook yourself.
   - When you install it, mention that it must be removed (`.git/hooks/pre-commit`, or the guard line) before uninstalling Chronicle, or commits fail.
