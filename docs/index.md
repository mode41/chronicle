# Chronicle documentation

Chronicle detects the architecture decisions made in your AI coding agent sessions, yours and the ones the agent makes on its own, and documents them as ADRs in your repository, autonomously in the background. No account, no telemetry.

```bash
apm install mode41/chronicle
```

APM detects your agent; if it finds none or several, add `--target` with your agents, for example `--target claude,codex` ([details](getting-started.md)).

Approve or implement a plan, or settle a decision in conversation, and ADRs appear in `docs/decisions/`. Use `/log-decision` and `/chronicle-review` any time.

## Supported agents

**Claude Code** is verified end to end with a live agent: plans turn into ADRs, the agent records decisions made in chat, `/log-decision`, `/chronicle-review` and `/chronicle-status` work, and audit mode is available. No extra setup.

**Codex, Gemini CLI, Cursor, GitHub Copilot and OpenCode are in preview.** Chronicle installs its full support for them, including hooks where the agent has them, but it hasn't been verified with a live agent yet. Please try it and tell us how it went: [report a test](https://github.com/mode41/chronicle/issues/new?template=agent-test-report.md). How to test: [Testing a preview agent](harnesses.md#testing-a-preview-agent). Details per agent: [agent support](harnesses.md).

## Contents

- [Getting started](getting-started.md)
- [How it works](how-it-works.md)
- [Agent support in detail](harnesses.md)
- [Behavior reference](behavior.md): in-depth, event by event
- [Customization](customization.md)
- [Why ADRs](why-adrs.md)
- [Scaling up](scaling-up.md)
