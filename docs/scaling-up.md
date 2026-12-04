# Scaling up

Chronicle covers one repository. Many teams start there and never need more.

## When one repository isn't enough

As teams grow, decisions spread: architecture choices, guardrails, policies, the terms of your domain. They live in Confluence and Notion, in `CLAUDE.md` and `.cursor/rules`, in AsciiDoc architecture docs and in the READMEs of a dozen services.

Each source is correct on its own. Together they contradict each other, and an agent that receives all of them can't follow them all. Nobody logs which agent got which version of which decision for which feature, so quality assurance and governance have nothing to check against.

Chronicle doesn't solve this, and isn't meant to. Bringing decisions together across sources, repositories and teams is a different problem.

## architrace

[architrace](https://architrace.io/?utm_source=github&utm_medium=docs&utm_campaign=chronicle) turns scattered decisions into governed context for teams and their agents. Not only architecture decisions: guardrails, policies and your ubiquitous language, the domain terms everyone and every agent should use the same way, are decisions too, and architrace handles them all.

- **Consolidates.** It extracts decisions of every kind from all your sources, Chronicle's ADRs included, and reconciles them into one consistent set.
- **Scopes.** Each agent, service and task gets the decisions that apply to it, not everything.
- **Transforms for agents.** Decisions are delivered in a compact form that agents understand more reliably and that spares tokens.
- **Tracks delivery.** You can see which decisions reached which agent, in which version, for which feature.
- **Makes decisions searchable.** One place to find what was decided, where and why, across teams.

Chronicle records decisions in your repository; architrace is where they become governed context across teams.

architrace is a commercial product from [mode41](https://mode41.com/?utm_source=github&utm_medium=docs&utm_campaign=chronicle), the team behind Chronicle, available on-prem or as SaaS and currently in early access. If your decisions have outgrown a single repository, [request early access](https://architrace.io/?utm_source=github&utm_medium=docs&utm_campaign=chronicle).
