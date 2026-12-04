# Chronicle documentation

Chronicle detects the architecture decisions made in your AI coding agent sessions, yours and the ones the agent makes on its own, and documents them as ADRs in your repository, autonomously in the background. No account, no telemetry.

```bash
apm install mode41/chronicle --target claude
```

Approve or implement a plan, or settle a decision in conversation, and ADRs appear in `docs/decisions/`. Use `/log-decision` and `/chronicle-review` any time.

## Supported agents

**Claude Code** is verified end to end with a live agent: plans turn into ADRs, the agent records decisions made in chat, `/log-decision`, `/chronicle-review` and `/chronicle-status` work, and audit mode is available. No extra setup.

**Codex, Gemini CLI, Cursor, GitHub Copilot and OpenCode are in preview.** Their support is implemented and unit-tested but not yet verified with a live agent. Installing Chronicle there gives you the rule, the skills and the `decision-logger` agent; hooks (plan capture, audit mode) and full support arrive agent by agent. To try an agent's hooks early, see [Try a preview agent](harnesses.md#try-a-preview-agent). Details per agent: [agent support](harnesses.md).

## Contents

- [Getting started](getting-started.md)
- [How it works](how-it-works.md)
- [Agent support in detail](harnesses.md)
- [Behavior reference](behavior.md): in-depth, event by event
- [Customization](customization.md)
- [Why ADRs](why-adrs.md)
- [Scaling up](scaling-up.md)
