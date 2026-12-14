---
name: log-decision
description: Manually record an architectural decision as an ADR. Use when the user runs /log-decision (or $log-decision), asks to log, record or document a decision, or wants to record the plan being implemented.
---

# /log-decision

1. Work out what to record, in this order:
   - the decision the user described with the command, if any;
   - otherwise, if a plan was approved or is being implemented in this session and has no ADRs yet, its decisions;
   - otherwise, a plan from `chronicle plans` (proposed but never implemented, e.g. one the session-start reminder named) that the user wants recorded;
   - otherwise, the most recent finalized decision in this conversation.
2. If the reason for the decision or the rejected alternatives are unclear, ask the user ONE focused question. Do not guess.
3. If you record a plan's decisions and the plan is listed by `chronicle plans`, first run `chronicle plans done <id>`. It archives the plan and prints the archive path (nothing if `archivePlans` is false) and ends the reminders for it. Pass that path as `--plan` to each `chronicle new`.
4. Record it with the **chronicle-adr** skill (delegate to the `decision-logger` subagent if your harness has it). One ADR per decision. Status `Accepted` if the user confirms it is final, otherwise `Proposed`. `--decided-by user` if the user describes, chose or confirms the decision (or approved its plan), `--decided-by agent` if you chose it on your own.
5. Report each new ADR path in one line.
