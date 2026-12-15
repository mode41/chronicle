---
name: chronicle-adr
description: Record architectural or design decisions as ADR markdown files in this repository. Use when a design decision has been settled (including the user accepting your proposal, or you choosing a dependency, library or pattern while implementing), when a plan is approved or being implemented, when a Chronicle hook asks you to record decisions, or when the user asks to log a decision.
---

# Chronicle: record a decision as an ADR

You write the prose; the bundled script owns numbering, file names, templates, status changes and sign-offs. Never number or name ADR files yourself.

The script lives in this skill's folder: `scripts/chronicle` (for example `.claude/skills/chronicle-adr/scripts/chronicle` or `.agents/skills/chronicle-adr/scripts/chronicle`). Run it with `bash <path> <command>` from the repository root.

## Procedure

1. **Split.** Identify each distinct decision in your input (a plan, the conversation, or the user's description). One ADR per decision. A plan usually holds several; pure task steps with no choice between alternatives are not decisions.
2. **Check for overlap.** Run `chronicle list`. If an existing ADR covers the same subject:
   - same choice → skip it, it is already recorded;
   - different choice → the new ADR supersedes the old one (step 4 uses `--supersedes N`); tell the user.
3. **Choose the status and who decided.**
   - Status: `Accepted` when the plan was approved or the user agreed / it is being implemented; otherwise `Proposed`. Follow the status a Chronicle hook message gives you.
   - Decided by: `user` when the user chose it, agreed to it, or approved or green-lit the plan it comes from; `agent` when you chose it without the user weighing in on it, even if it is now implemented and `Accepted`. If unsure, `agent`. A decision by `user` counts as signed off by them (their git `user.name`); one by `agent` gets `Signed off: no` until a person reviews it.
4. **Create the file.** `chronicle new --title "<noun phrase>" --status <Accepted|Proposed> --decided-by <user|agent> [--supersedes N] [--plan <archived plan path>]`. It prints the new file's path and fills in number, date and status. Pass `--plan` only with the path `chronicle plans done` printed; never the agent's own plan file (e.g. under `~/.claude/plans/`), which nobody else can open.
5. **Fill in the sections** of the created file with Edit/Write. Keep every heading the template created. Replace each placeholder question with real content:
   - **Context**: the forces and constraints that made a decision necessary, taken from the conversation.
   - **Decision**: what was chosen, concretely (names, versions, scope).
   - **Consequences**: what becomes easier and what becomes harder.
   - **Alternatives / Why / Rationale** (where the template has them): name each rejected alternative and the reason it lost. If none was discussed, write "None discussed."
   - **Missing reasons:** write `TODO: reason not stated` only for a reason that is really missing (the decision's own, or why a named alternative lost), once, where it belongs. Don't add sections or lines the template lacks just to mark them TODO.
6. **If superseding**, run `chronicle supersede N --by M`.
7. Run `chronicle index` to refresh the decisions README, then report the new path(s) in one line each.

## Quality bar

- Title is a noun phrase: "Postgres for primary store", not "We will use Postgres".
- Active voice, concrete, short. No marketing.
- Never invent context, numbers or alternatives that are not in your input. If something essential is missing (usually the reason), ask the user one focused question instead of guessing.
- Never combine several decisions into one ADR.
- Never sign off a decision on your own. Run `chronicle sign-off N [N...]` only when the user asks for it in this turn and names the ADRs; it records their git `user.name`.
- An existing ADR changes in only three ways:
  - **Filling in a missing reason:** when the user gives a reason that an ADR marks `TODO: reason not stated`, replace exactly that TODO with it, in the user's terms. Change nothing else in the ADR.
  - **Superseding** (`chronicle supersede`), when the decision itself changes. Never edit the decision, its context or its consequences; write a new ADR that supersedes it.
  - **Signing off** (`chronicle sign-off`), when the user asks.

## First run

If `.chronicle.json` does not exist, the script uses defaults (`docs/decisions`, Nygard template). To configure, run `chronicle init [--template adr-nygard|adr-extended|adr-lightweight] [--dir docs/decisions]`.
