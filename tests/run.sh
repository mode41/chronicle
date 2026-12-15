#!/usr/bin/env bash
# shellcheck disable=SC2015  # "cond && ok || fail" is intended: ok/fail never fail
# Chronicle unit tests: hook engine (all harnesses) and the chronicle script.
# No network, no real agent CLIs: the judge is replaced via CHRONICLE_JUDGE_CMD.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENGINE="$ROOT/packages/engine/chronicle-hook"
ADR_SRC="$ROOT/packages/core/.apm/skills/chronicle-adr"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

PASS=0; FAIL=0
ok()   { PASS=$((PASS + 1)); printf '  ok   %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf '  FAIL %s\n       %s\n' "$1" "$2"; }

# expect <name> <jq-filter-that-must-be-true> <json>
expect() {
  if jq -e "$2" >/dev/null 2>&1 <<< "$3"; then ok "$1"; else fail "$1" "got: $3"; fi
}

# new_project -> sets P; installs the skill where the engine looks for it
new_project() {
  P="$TMP/p$RANDOM$RANDOM"
  mkdir -p "$P/.claude/skills"
  cp -r "$ADR_SRC" "$P/.claude/skills/chronicle-adr"
  git -C "$P" init -q
}

JUDGE_IN="$TMP/judge-in"
JUDGE_YES="cat > $JUDGE_IN; echo '{\"decisions\":[{\"title\":\"SQLite for local cache\",\"final\":true}]}'"
JUDGE_NO="cat > $JUDGE_IN; echo '{\"decisions\":[]}'"
JUDGE_FAIL='exit 1'
JUDGE_NEVER="echo called > $TMP/judge-called; exit 1"

# hook <harness> <event> <json> [judge-cmd]
hook() {
  CHRONICLE_PROJECT_DIR="$P" CHRONICLE_JUDGE_CMD="${4:-$JUDGE_YES}" \
    bash "$ENGINE" --harness "$1" "$2" <<< "$3"
}
audit_on() { printf '{"judge":{"mode":"audit"}}' > "$P/.chronicle.json"; }
last_log() { tail -n1 "$P/.chronicle/log.jsonl" 2>/dev/null || echo '{}'; }
judge_not_called() { # judge_not_called <name>
  if [ -f "$TMP/judge-called" ]; then fail "$1" "judge was called"; rm -f "$TMP/judge-called"; else ok "$1"; fi
}

DECISION_MSG="We'll use SQLite instead of Redis for the local cache."

echo "== engine: stop with audit off (default)"
new_project
hook claude prompt '{"session_id":"s1","prompt":"Pick a cache."}' >/dev/null
out="$(hook claude stop "{\"session_id\":\"s1\",\"last_assistant_message\":\"$DECISION_MSG\"}" "$JUDGE_NEVER")"
expect "audit off -> allow" '. == {}' "$out"
judge_not_called "audit off -> no judge call"
[ ! -s "$P/.chronicle/log.jsonl" ] && ok "audit off -> nothing logged" || fail "audit off -> nothing logged" "$(cat "$P/.chronicle/log.jsonl")"

echo "== engine: audit mode"
new_project; audit_on
hook claude prompt '{"session_id":"a1","prompt":"Redis or SQLite? ok, do that."}' >/dev/null
out="$(hook claude stop "{\"session_id\":\"a1\",\"last_assistant_message\":\"$DECISION_MSG\"}")"
expect "audit: never blocks or messages" '. == {}' "$out"
expect "audit: verdict logged" '.action == "audit" and .decisions[0].title == "SQLite for local cache" and .adr_this_turn == false' "$(last_log)"
grep -q 'USER: Redis or SQLite? ok, do that.' "$JUDGE_IN" && grep -q "ASSISTANT: $DECISION_MSG" "$JUDGE_IN" \
  && ok "audit: judge sees the recorded prompt and the reply" || fail "audit: judge sees the recorded prompt and the reply" "$(cat "$JUDGE_IN")"

new_project; audit_on
hook claude prompt '{"session_id":"a2","prompt":"Pick a cache."}' >/dev/null
CHRONICLE_PROJECT_DIR="$P" bash "$P/.claude/skills/chronicle-adr/scripts/chronicle" new --title "SQLite for local cache" >/dev/null
hook claude stop "{\"session_id\":\"a2\",\"last_assistant_message\":\"$DECISION_MSG\"}" >/dev/null
expect "audit: ADR written this turn is recorded" '.action == "audit" and .adr_this_turn == true' "$(last_log)"

new_project; audit_on
hook claude prompt '{"session_id":"a3","prompt":"x"}' >/dev/null
hook claude post-tool "{\"session_id\":\"a3\",\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$P/docs/decisions/0001-x.md\"}}" >/dev/null
hook claude stop "{\"session_id\":\"a3\",\"last_assistant_message\":\"$DECISION_MSG\"}" >/dev/null
expect "audit: ADR file written by the agent counts" '.adr_this_turn == true' "$(last_log)"

new_project; audit_on
out="$(hook claude stop "{\"session_id\":\"a4\",\"last_assistant_message\":\"$DECISION_MSG\"}" "$JUDGE_FAIL")"
expect "audit: judge fails -> allow" '. == {}' "$out"
expect "audit: judge failure logged" '.action == "audit-unavailable"' "$(last_log)"

new_project; audit_on
out="$(hook claude stop "{\"session_id\":\"a5\",\"stop_hook_active\":true,\"last_assistant_message\":\"$DECISION_MSG\"}" "$JUDGE_NEVER")"
expect "audit: stop_hook_active -> allow" '. == {}' "$out"
judge_not_called "audit: stop_hook_active -> no judge call"
out="$(hook claude stop '{"session_id":"a5","last_assistant_message":""}' "$JUDGE_NEVER")"
judge_not_called "audit: empty reply -> no judge call"
out="$(CHRONICLE_JUDGE=1 hook claude stop "{\"session_id\":\"a6\",\"last_assistant_message\":\"$DECISION_MSG\"}" "$JUDGE_NEVER")"
expect "fork guard: CHRONICLE_JUDGE=1 -> allow" '. == {}' "$out"
judge_not_called "fork guard: CHRONICLE_JUDGE=1 -> no judge call"

new_project; audit_on
mkdir -p "$P/.chronicle/state"; mkdir "$P/.chronicle/state/judge.lock"
out="$(hook claude stop "{\"session_id\":\"a7\",\"last_assistant_message\":\"$DECISION_MSG\"}" "$JUDGE_NEVER")"
judge_not_called "judge lock held -> no second judge"
expect "judge lock held -> logged as unavailable" '.action == "audit-unavailable"' "$(last_log)"

new_project; audit_on
cat > "$TMP/recurse.sh" <<EOF
CHRONICLE_PROJECT_DIR="$P" bash "$ENGINE" --harness claude stop <<< '{"session_id":"inner","last_assistant_message":"We decided to use NATS instead of Kafka."}' > "$TMP/inner.out"
echo '{"decisions":[]}'
EOF
hook claude stop "{\"session_id\":\"s6\",\"last_assistant_message\":\"$DECISION_MSG\"}" "bash $TMP/recurse.sh" >/dev/null
expect "fork guard: hook inside the judge's session -> allow" '. == {}' "$(cat "$TMP/inner.out")"
[ ! -d "$P/.chronicle/state/inner" ] && ok "fork guard: inner run touched no state" || fail "fork guard: inner run touched no state" "state dir created"

out="$(printf 'not json' | CHRONICLE_PROJECT_DIR="$P" bash "$ENGINE" --harness claude stop)"
expect "garbage stdin -> allow" '. == {}' "$out"

echo "== engine: reply from the transcript only from real assistant entries"
new_project; audit_on
printf '%s\n' \
  '{"type":"api-request-blob","message":{"role":"assistant","content":[{"type":"text","text":"INJECTED architectural ADR text"}]}}' \
  '{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"Real reply."}]}}' \
  '{"type":"api-request-blob","message":{"role":"assistant","content":[{"type":"text","text":"INJECTED again"}]}}' > "$TMP/t1.jsonl"
hook claude stop "{\"session_id\":\"t1\",\"transcript_path\":\"$TMP/t1.jsonl\"}" "$JUDGE_NO" >/dev/null
# (no last_assistant_message field at all: older Claude Code)
grep -q 'ASSISTANT: Real reply.' "$JUDGE_IN" && ! grep -q INJECTED "$JUDGE_IN" \
  && ok "claude: transcript fallback ignores request blobs" || fail "claude: transcript fallback ignores request blobs" "$(cat "$JUDGE_IN")"
hook claude stop "{\"session_id\":\"t2\",\"transcript_path\":\"$TMP/t1.jsonl\",\"last_assistant_message\":\"\"}" "$JUDGE_NEVER" >/dev/null
judge_not_called "claude: empty last_assistant_message -> no fallback, no judge call"

echo "== engine: plans (Claude Code)"
new_project
PLAN='# Cache layer\n\nUse SQLite instead of Redis.'
hook claude pre-tool "{\"session_id\":\"pl\",\"tool_name\":\"ExitPlanMode\",\"tool_input\":{\"plan\":\"$PLAN\"}}" >/dev/null
[ -f "$P/.chronicle/state/pl/pending-plan.json" ] && ok "PreToolUse(ExitPlanMode) -> pending plan" || fail "PreToolUse(ExitPlanMode) -> pending plan" "no pending file"
out="$(hook claude post-tool "{\"session_id\":\"pl\",\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$HOME/.claude/plans/x.md\"}}")"
expect "edit outside project (plan file) does not promote" '. == {}' "$out"
out="$(hook claude post-tool "{\"session_id\":\"pl\",\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$P/src/app.ts\"}}")"
expect "rejected plan + first project edit -> promote" '.hookSpecificOutput.hookEventName == "PostToolUse" and (.hookSpecificOutput.additionalContext | test("ONE ADR PER DISTINCT"))' "$out"
ls "$P"/docs/decisions/_plans/*-cache-layer.md >/dev/null 2>&1 && ok "plan archived to _plans/" || fail "plan archived to _plans/" "$(ls -R "$P/docs" 2>&1)"
out="$(hook claude post-tool "{\"session_id\":\"pl\",\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$P/src/b.ts\"}}")"
expect "second edit -> no second promotion" '. == {}' "$out"

new_project
hook claude pre-tool "{\"session_id\":\"pa\",\"tool_name\":\"ExitPlanMode\",\"tool_input\":{\"plan\":\"$PLAN\"}}" >/dev/null
out="$(hook claude post-tool "{\"session_id\":\"pa\",\"tool_name\":\"ExitPlanMode\",\"tool_response\":{\"plan\":\"$PLAN\"}}")"
expect "approved plan -> promote immediately" '.hookSpecificOutput.additionalContext | test("approved plan")' "$out"
expect "plan promotion -> decided by the user" '.hookSpecificOutput.additionalContext | test("--decided-by user")' "$out"

new_project
printf '# Revised plan\n\nUse NATS.\n' > "$TMP/plan-file.md"
hook claude pre-tool "{\"session_id\":\"pr\",\"tool_name\":\"ExitPlanMode\",\"tool_input\":{\"plan\":\"# Old plan\",\"planFilePath\":\"$TMP/plan-file.md\"}}" >/dev/null
hook claude post-tool "{\"session_id\":\"pr\",\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$P/a.go\"}}" >/dev/null
grep -q "Use NATS" "$P"/docs/decisions/_plans/*.md 2>/dev/null && ok "promotion re-reads the latest plan revision" || fail "promotion re-reads the latest plan revision" "archive has old text"

new_project
hook claude pre-tool "{\"session_id\":\"old\",\"tool_name\":\"ExitPlanMode\",\"tool_input\":{\"plan\":\"$PLAN\"}}" >/dev/null
out="$(hook claude session-start '{"session_id":"new"}')"
expect "unimplemented plan -> SessionStart reminder names the plan" '.hookSpecificOutput.hookEventName == "SessionStart" and (.hookSpecificOutput.additionalContext | test("never implemented")) and (.hookSpecificOutput.additionalContext | test("Cache layer"))' "$out"
expect "unimplemented plan -> visible to the user (claude)" '.systemMessage | test("Cache layer")' "$out"
expect "plan reminder -> logged" '.action == "plan-reminder"' "$(tail -n1 "$P/.chronicle/log.jsonl")"
out="$(hook claude session-start '{"session_id":"newer"}')"
expect "plan reminder -> only once" '. == {}' "$out"
new_project
printf '# Copilot plan\n\nUse NATS.\n' > "$TMP/cp-plan.md"
hook copilot pre-tool "{\"sessionId\":\"old\",\"toolName\":\"exit_plan_mode\",\"toolArgs\":\"{\\\"planFilePath\\\":\\\"$TMP/cp-plan.md\\\"}\"}" >/dev/null
out="$(hook copilot session-start '{"sessionId":"new"}')"
expect "copilot: plan reminder as context only" '(.additionalContext | test("Copilot plan")) and (has("systemMessage") | not)' "$out"

new_project
printf '{"capture":{"planAccept":false}}\n' > "$P/.chronicle.json"
hook claude pre-tool "{\"session_id\":\"off\",\"tool_name\":\"ExitPlanMode\",\"tool_input\":{\"plan\":\"$PLAN\"}}" >/dev/null
[ ! -e "$P/.chronicle/state/off/pending-plan.json" ] && ok "planAccept false -> no pending plan" || fail "planAccept false -> no pending plan" "pending file written"
mkdir -p "$P/.chronicle/state/older"; printf '{"plan":"# Old","path":"","ts":"0"}' > "$P/.chronicle/state/older/pending-plan.json"
out="$(hook claude session-start '{"session_id":"new"}')"
expect "planAccept false -> no session-start reminder" '. == {}' "$out"

echo "== engine: decision-logger model hint"
HINT='set its model to .haiku.'
new_project
out="$(hook claude session-start '{"session_id":"m0"}')"
expect "logger.model unset -> no session-start context" '. == {}' "$out"
printf '{"logger":{"model":"haiku"}}' > "$P/.chronicle.json"
out="$(hook claude session-start '{"session_id":"m1"}')"
expect "logger.model -> SessionStart hint, nothing visible" "(.hookSpecificOutput.additionalContext | test(\"$HINT\")) and (has(\"systemMessage\") | not)" "$out"
out="$(hook copilot session-start '{"sessionId":"m2"}')"
expect "copilot: hint as additionalContext" ".additionalContext | test(\"$HINT\")" "$out"
out="$(hook codex session-start '{"session_id":"m3"}')"
expect "codex: no hint (no per-call model)" '. == {}' "$out"
printf '{"logger":{"model":{"claude":"sonnet","opencode":"anthropic/claude-haiku-4-5"}}}' > "$P/.chronicle.json"
out="$(hook claude session-start '{"session_id":"m4"}')"
expect "per-agent logger.model -> the agent's entry" '.hookSpecificOutput.additionalContext | test("model to .sonnet.")' "$out"
out="$(hook cursor session-start '{"session_id":"m5"}')"
expect "per-agent logger.model without the agent's entry -> no hint" '. == {}' "$out"
printf '{"logger":{"model":"haiku"}}' > "$P/.chronicle.json"
hook claude pre-tool "{\"session_id\":\"mo\",\"tool_name\":\"ExitPlanMode\",\"tool_input\":{\"plan\":\"$PLAN\"}}" >/dev/null
out="$(hook claude session-start '{"session_id":"m6"}')"
expect "hint and plan reminder together, user sees only the plan" "(.hookSpecificOutput.additionalContext | test(\"$HINT\")) and (.hookSpecificOutput.additionalContext | test(\"Cache layer\")) and (.systemMessage | test(\"model\") | not)" "$out"
printf '{"logger":{"model":"haiku"},"capture":{"planAccept":false}}' > "$P/.chronicle.json"
out="$(hook claude session-start '{"session_id":"m7"}')"
expect "planAccept false -> hint still given" ".hookSpecificOutput.additionalContext | test(\"$HINT\")" "$out"
printf '{"logger":{"model":"haiku"}}' > "$P/.chronicle.json"
hook claude pre-tool "{\"session_id\":\"mp\",\"tool_name\":\"ExitPlanMode\",\"tool_input\":{\"plan\":\"$PLAN\"}}" >/dev/null
out="$(hook claude post-tool "{\"session_id\":\"mp\",\"tool_name\":\"ExitPlanMode\",\"tool_response\":{\"plan\":\"$PLAN\"}}")"
expect "plan promotion names the model" '.hookSpecificOutput.additionalContext | test("decision-logger subagent [(]model .haiku.[)]")' "$out"
new_project
hook claude pre-tool "{\"session_id\":\"mq\",\"tool_name\":\"ExitPlanMode\",\"tool_input\":{\"plan\":\"$PLAN\"}}" >/dev/null
out="$(hook claude post-tool "{\"session_id\":\"mq\",\"tool_name\":\"ExitPlanMode\",\"tool_response\":{\"plan\":\"$PLAN\"}}")"
expect "plan promotion without logger.model names no model" '.hookSpecificOutput.additionalContext | test("[(]model ") | not' "$out"

echo "== engine: star suggestion"
VER="$(sed -n 's/^CHRONICLE_VERSION="\(.*\)"$/\1/p' "$ENGINE")"
MINOR="${VER%.*}"
adrs() { mkdir -p "$P/docs/decisions"; for i in $(seq 1 "$1"); do printf '# %s. A\n' "$i" > "$P/docs/decisions/000$i-a$i.md"; done; }
new_project; adrs 2
out="$(hook claude session-start '{"session_id":"s0"}')"
expect "star: fewer than 3 ADRs -> nothing" '. == {}' "$out"
adrs 3
out="$(hook claude session-start '{"session_id":"s1"}')"
expect "star: 3 ADRs -> shown to the user only" '(.systemMessage | test("recorded 3 decisions") and test("github.com/mode41/chronicle")) and (has("hookSpecificOutput") | not)' "$out"
[ "$(cat "$P/.chronicle/state/star-suggested")" = "$VER" ] && ok "star: version remembered" || fail "star: version remembered" "$(cat "$P/.chronicle/state/star-suggested" 2>&1)"
expect "star: logged" '.action == "star-suggested"' "$(last_log)"
out="$(hook claude session-start '{"session_id":"s2"}')"
expect "star: only once per version" '. == {}' "$out"
printf '%s.99\n' "$MINOR" > "$P/.chronicle/state/star-suggested"
out="$(hook claude session-start '{"session_id":"s3"}')"
expect "star: patch update -> nothing" '. == {}' "$out"
printf '0.0.1\n' > "$P/.chronicle/state/star-suggested"
out="$(hook gemini session-start '{"session_id":"s4"}')"
expect "star: minor update -> shown again, with what's new" ".systemMessage | test(\"updated to $VER\") and test(\"CHANGELOG\")" "$out"
printf '0.0.1\n' > "$P/.chronicle/state/star-suggested"
printf '{"logger":{"model":"haiku"}}' > "$P/.chronicle.json"
out="$(hook claude session-start '{"session_id":"s5"}')"
expect "star: with the model hint -> hint for the agent, star for the user" "(.systemMessage | test(\"updated to\")) and (.hookSpecificOutput.additionalContext | test(\"haiku\")) and (.hookSpecificOutput.additionalContext | test(\"star\") | not)" "$out"
printf '0.0.1\n' > "$P/.chronicle/state/star-suggested"
hook claude pre-tool "{\"session_id\":\"sp\",\"tool_name\":\"ExitPlanMode\",\"tool_input\":{\"plan\":\"$PLAN\"}}" >/dev/null
out="$(hook claude session-start '{"session_id":"s6"}')"
expect "star: with a plan reminder -> both visible, agent context without the star" "(.systemMessage | test(\"Cache layer\") and test(\"star\")) and (.hookSpecificOutput.additionalContext | test(\"star\") | not)" "$out"
for h in cursor copilot codex; do
  new_project; adrs 3
  out="$(hook "$h" session-start '{"session_id":"sx","sessionId":"sx"}')"
  expect "star: $h -> nothing (no user-only channel)" '. == {}' "$out"
done

echo "== chronicle: plans"
ADR="$ROOT/packages/core/.apm/skills/chronicle-adr/scripts/chronicle"
new_project
hook claude pre-tool "{\"session_id\":\"pp\",\"tool_name\":\"ExitPlanMode\",\"tool_input\":{\"plan\":\"$PLAN\"}}" >/dev/null
out="$(CHRONICLE_PROJECT_DIR="$P" bash "$ADR" plans)"
printf '%s' "$out" | grep -q $'^pp\t.*\tCache layer\t' && ok "plans lists the pending plan" || fail "plans lists the pending plan" "$out"
rel="$(CHRONICLE_PROJECT_DIR="$P" bash "$ADR" plans "done" pp)"
[ -f "$P/$rel" ] && case "$rel" in docs/decisions/_plans/*-cache-layer.md) true ;; *) false ;; esac \
  && ok "plans done archives and prints the path" || fail "plans done archives and prints the path" "$rel"
[ -z "$(CHRONICLE_PROJECT_DIR="$P" bash "$ADR" plans)" ] && ok "plans done clears the pending plan" || fail "plans done clears the pending plan" "still listed"
expect "plans done -> logged as promoted" '.action == "plan-promoted" and .harness == "cli"' "$(tail -n1 "$P/.chronicle/log.jsonl")"
out="$(hook claude session-start '{"session_id":"new"}')"
expect "plans done -> no reminder" '. == {}' "$out"
CHRONICLE_PROJECT_DIR="$P" bash "$ADR" plans "done" '../x' 2>/dev/null && fail "plans done rejects unsafe ids" "accepted" || ok "plans done rejects unsafe ids"
hook claude pre-tool "{\"session_id\":\"p2\",\"tool_name\":\"ExitPlanMode\",\"tool_input\":{\"plan\":\"$PLAN\"}}" >/dev/null
printf '{"archivePlans":false}\n' > "$P/.chronicle.json"
rel="$(CHRONICLE_PROJECT_DIR="$P" bash "$ADR" plans "done" p2)"
[ -z "$rel" ] && [ -z "$(CHRONICLE_PROJECT_DIR="$P" bash "$ADR" plans)" ] && ok "archivePlans false -> plans done clears without archiving" || fail "archivePlans false -> plans done clears without archiving" "$rel"

echo "== engine: Codex"
new_project; audit_on
hook codex prompt '{"session_id":"c1","turn_id":"t1","prompt":"Use SQLite?"}' >/dev/null
out="$(hook codex stop "{\"session_id\":\"c1\",\"turn_id\":\"t1\",\"last_assistant_message\":\"$DECISION_MSG\"}")"
expect "codex: audit -> allow" '. == {}' "$out"
grep -q 'USER: Use SQLite?' "$JUDGE_IN" && ok "codex: prompt recorded" || fail "codex: prompt recorded" "$(cat "$JUDGE_IN")"
out="$(hook codex post-tool "{\"session_id\":\"c1\",\"tool_name\":\"apply_patch\",\"tool_input\":{\"input\":\"*** Begin Patch\\n*** Add File: docs/decisions/0002-y.md\\n+x\\n*** End Patch\"}}")"
expect "codex: apply_patch ADR path detected" '. == {}' "$out"
[ -f "$P/.chronicle/state/last-adr" ] && ok "codex: ADR write marks last-adr" || fail "codex: ADR write marks last-adr" "missing"
hook codex stop "{\"session_id\":\"c2\",\"transcript_path\":\"$TMP/none.jsonl\",\"last_assistant_message\":null}" "$JUDGE_NEVER" >/dev/null
judge_not_called "codex: null last_assistant_message -> no judge call"

echo "== engine: Gemini CLI"
new_project; audit_on
hook gemini prompt '{"session_id":"g1","prompt":"Which DB?"}' >/dev/null
out="$(hook gemini stop "{\"session_id\":\"g1\",\"prompt\":\"Which DB?\",\"prompt_response\":\"$DECISION_MSG\"}")"
expect "gemini: audit -> allow (never deny)" '. == {}' "$out"
grep -q "ASSISTANT: $DECISION_MSG" "$JUDGE_IN" && ok "gemini: reply from prompt_response" || fail "gemini: reply from prompt_response" "$(cat "$JUDGE_IN")"
new_project
mkdir -p "$P/plans"; printf '# Gemini plan\n\nUse Postgres.\n' > "$P/plans/p.md"
hook gemini pre-tool '{"session_id":"g2","tool_name":"exit_plan_mode","tool_input":{"plan_filename":"plans/p.md"}}' >/dev/null
out="$(hook gemini post-tool "{\"session_id\":\"g2\",\"tool_name\":\"write_file\",\"tool_input\":{\"file_path\":\"$P/db.py\"}}")"
expect "gemini: plan_filename (project-relative) read + promoted on first write" '.hookSpecificOutput.hookEventName == "AfterTool" and (.hookSpecificOutput.additionalContext | test("approved plan"))' "$out"

new_project
mkdir -p "$TMP/gplans"; printf '# Plans-dir plan\n\nUse Redis.\n' > "$TMP/gplans/feature.md"
GEMINI_PLANS_DIR="$TMP/gplans" hook gemini pre-tool '{"session_id":"g3","tool_name":"exit_plan_mode","tool_input":{"plan_filename":"feature.md"}}' >/dev/null
hook gemini post-tool "{\"session_id\":\"g3\",\"tool_name\":\"replace\",\"tool_input\":{\"file_path\":\"$P/cache.py\"}}" >/dev/null
grep -q "Use Redis" "$P"/docs/decisions/_plans/*.md 2>/dev/null && ok "gemini: plan_filename resolved in GEMINI_PLANS_DIR" || fail "gemini: plan_filename resolved in GEMINI_PLANS_DIR" "no archive"

echo "== engine: Cursor"
new_project; audit_on
hook cursor prompt '{"conversation_id":"k1","prompt":"Pick one."}' >/dev/null
hook cursor reply "{\"conversation_id\":\"k1\",\"text\":\"$DECISION_MSG\"}" >/dev/null
out="$(hook cursor stop '{"conversation_id":"k1","status":"completed","loop_count":0}')"
expect "cursor: audit -> allow (no followup_message)" '. == {}' "$out"
grep -q "ASSISTANT: $DECISION_MSG" "$JUDGE_IN" && ok "cursor: reply from afterAgentResponse" || fail "cursor: reply from afterAgentResponse" "$(cat "$JUDGE_IN")"
out="$(hook cursor stop '{"conversation_id":"k3","status":"aborted","loop_count":0}' "$JUDGE_NEVER")"
judge_not_called "cursor: aborted -> no judge call"

echo "== engine: Copilot"
new_project; audit_on
printf '%s\n' \
  "{\"type\":\"user.message\",\"data\":{\"content\":\"pick one\"}}" \
  "{\"type\":\"assistant.message\",\"data\":{\"content\":\"$DECISION_MSG\"}}" \
  "{\"type\":\"tool.result\",\"data\":{\"content\":\"INJECTED\"}}" \
  "{\"type\":\"assistant.message\",\"agentId\":\"sub1\",\"data\":{\"content\":\"INJECTED subagent\"}}" \
  "{\"type\":\"assistant.message\",\"data\":{\"content\":\"\",\"toolRequests\":[]}}" > "$TMP/cp.jsonl"
hook copilot prompt '{"sessionId":"cp1","prompt":"pick one"}' >/dev/null
out="$(hook copilot stop "{\"sessionId\":\"cp1\",\"transcriptPath\":\"$TMP/cp.jsonl\",\"stopReason\":\"end_turn\"}")"
expect "copilot: audit -> allow" '. == {}' "$out"
grep -q "ASSISTANT: $DECISION_MSG" "$JUDGE_IN" && ! grep -q INJECTED "$JUDGE_IN" \
  && ok "copilot: reply from the last assistant.message" || fail "copilot: reply from the last assistant.message" "$(cat "$JUDGE_IN")"
out="$(hook copilot pre-tool '{"sessionId":"cp1","toolName":"bash","toolArgs":"{\"command\":\"ls\"}"}')"
expect "copilot: unrelated preToolUse -> allow" '. == {}' "$out"
out="$(hook copilot stop "{\"sessionId\":\"cp2\",\"stopHookActive\":true,\"transcriptPath\":\"$TMP/cp.jsonl\"}" "$JUDGE_NEVER")"
judge_not_called "copilot: camelCase stopHookActive -> no judge call"
out="$(hook copilot stop "{\"sessionId\":\"cp3\",\"stop_hook_active\":true,\"transcriptPath\":\"$TMP/cp.jsonl\"}" "$JUDGE_NEVER")"
judge_not_called "copilot: snake_case stop_hook_active (documented) -> no judge call"

echo "== engine: judge timeout"
for mode in timeout watchdog; do
  new_project
  printf '{"judge":{"mode":"audit","timeoutSec":1}}' > "$P/.chronicle.json"
  start=$(date +%s)
  if [ "$mode" = watchdog ]; then export CHRONICLE_FORCE_WATCHDOG=1; fi
  out="$(hook claude stop "{\"session_id\":\"to$mode\",\"last_assistant_message\":\"$DECISION_MSG\"}" 'sleep 8; echo "{\"decisions\":[]}"')"
  unset CHRONICLE_FORCE_WATCHDOG
  took=$(( $(date +%s) - start ))
  [ "$took" -le 5 ] && ok "judge killed after timeoutSec ($mode, ${took}s)" || fail "judge killed after timeoutSec ($mode)" "took ${took}s"
  expect "judge timeout ($mode) -> unavailable, allow" '.action == "audit-unavailable"' "$(last_log)"
done

echo "== chronicle"
new_project
A="$P/.claude/skills/chronicle-adr/scripts/chronicle"
export CHRONICLE_PROJECT_DIR="$P"
f1="$(bash "$A" new --title "Postgres for primary store" --status Accepted)"
[ "$(basename "$f1")" = "0001-postgres-for-primary-store.md" ] && ok "adr: first number + slug" || fail "adr: first number + slug" "$f1"
grep -q '^Accepted$' "$f1" && ok "adr: status filled" || fail "adr: status filled" "$(cat "$f1")"
bash "$A" new --title "Postgres for primary store" >/dev/null 2>&1 && fail "adr: duplicate slug refused" "created" || ok "adr: duplicate slug refused"
touch "$P/docs/decisions/0007-legacy.md"
f2="$(bash "$A" new --title "Redis for cache" --supersedes 1)"
[ "$(basename "$f2")" = "0008-redis-for-cache.md" ] && ok "adr: numbering continues after gaps" || fail "adr: numbering continues after gaps" "$f2"
bash "$A" supersede 1 --by 8 >/dev/null
grep -q '^Superseded by ADR-0008$' "$f1" && ok "adr: supersede rewrites only the status" || fail "adr: supersede rewrites only the status" "$(cat "$f1")"
mkdir -p "$P/docs/decisions/_plans"; printf '# P\n' > "$P/docs/decisions/_plans/p.md"
f3="$(cd "$P" && bash "$A" new --title "Plan link from root" --plan docs/decisions/_plans/p.md)"
grep -q '](_plans/p.md)' "$f3" && ok "adr: --plan link relative to the ADR (root-relative input)" || fail "adr: --plan link relative to the ADR (root-relative input)" "$(tail -n1 "$f3")"
f4="$(bash "$A" new --title "Plan link absolute" --plan "$P/docs/decisions/_plans/p.md")"
grep -q '](_plans/p.md)' "$f4" && ok "adr: --plan link relative to the ADR (absolute input)" || fail "adr: --plan link relative to the ADR (absolute input)" "$(tail -n1 "$f4")"
f5="$(bash "$A" new --title "Plan link outside" --plan "$P/plans/x.md")"
grep -q '](../../plans/x.md)' "$f5" && ok "adr: --plan link outside the decisions dir" || fail "adr: --plan link outside the decisions dir" "$(tail -n1 "$f5")"
OUTSIDE="$(mktemp -d)"; printf '# Private plan\n' > "${OUTSIDE:?}/private.md"
f6="$(bash "$A" new --title "Plan link outside project" --plan "$OUTSIDE/private.md" 2>"$OUTSIDE/err")"
if [ -f "$f6" ] && ! grep -q 'private.md' "$f6" && grep -q 'outside the project' "$OUTSIDE/err"; then ok "adr: --plan outside the project is not linked, with a warning"; else fail "adr: --plan outside the project is not linked, with a warning" "$(tail -n2 "$f6"; cat "$OUTSIDE/err")"; fi
rm -rf "${OUTSIDE:?}"
bash "$A" index >/dev/null && grep -q 'Redis for cache' "$P/docs/decisions/README.md" && ok "adr: index" || fail "adr: index" "missing"
expect "adr: logger.model defaults to null" '.logger.model == null' "$(bash "$A" config)"
printf '{"judge":{"mode":"audit"}}' > "$P/.chronicle.json"
expect "adr: user config deep-merged over defaults" '.judge.mode == "audit" and .judge.timeoutSec == 20 and .decisionsDir == "docs/decisions"' "$(bash "$A" config)"
printf '{}' > "$P/package.json"; git -C "$P" add package.json
bash "$A" guard --staged 2>/dev/null && ok "guard: warn mode exits 0" || fail "guard: warn mode exits 0" "non-zero"
printf '{"guard":{"mode":"block"}}' > "$P/.chronicle.json"
bash "$A" guard --staged 2>/dev/null && fail "guard: block mode exits non-zero" "zero" || ok "guard: block mode exits non-zero"
bash "$A" sign-off 8 --by Tester >/dev/null
git -C "$P" add docs/decisions/0008-redis-for-cache.md
bash "$A" guard --staged 2>/dev/null && ok "guard: passes when an ADR is added" || fail "guard: passes when an ADR is added" "non-zero"
unset CHRONICLE_PROJECT_DIR

echo "== chronicle: decided by and sign-off"
# No global or system git config, so user.name is only what this test sets.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
new_project; export CHRONICLE_PROJECT_DIR="$P"
A="$P/.claude/skills/chronicle-adr/scripts/chronicle"
TODAY="$(date -u +%Y-%m-%d)"
f1="$(bash "$A" new --title "Agent pick" --status Accepted)"
grep -q '^Decided by: agent · Signed off: no$' "$f1" && ok "decided: default is agent, not signed off" || fail "decided: default is agent, not signed off" "$(cat "$f1")"
f2="$(bash "$A" new --title "User pick" --status Accepted --decided-by user)"
grep -q '^Decided by: user · Signed off: user, ' "$f2" && ok "decided: user without git user.name -> 'user', signed off" || fail "decided: user without git user.name -> 'user', signed off" "$(cat "$f2")"
git -C "$P" config user.name 'Ada & \Co'
f3="$(bash "$A" new --title "Named & \\pick" --decided-by user)"
grep -qF "Decided by: Ada & \Co · Signed off: Ada & \Co, $TODAY" "$f3" && ok "decided: git user.name written literally, signed off today" || fail "decided: git user.name written literally, signed off today" "$(cat "$f3")"
grep -qF '# 0003. Named & \pick' "$f3" && ok "adr: & and \ in a title written literally" || fail "adr: & and \ in a title written literally" "$(head -1 "$f3")"
bash "$A" new --title "Bad" --decided-by someone >/dev/null 2>&1 && fail "decided: invalid value refused" "accepted" || ok "decided: invalid value refused"
printf '{"template":"adr-extended"}' > "$P/.chronicle.json"
f4="$(bash "$A" new --title "Extended pick")"
grep -q '^decided-by: agent$' "$f4" && grep -q '^signed-off: no$' "$f4" && ok "decided: extended template frontmatter" || fail "decided: extended template frontmatter" "$(head -8 "$f4")"
printf '{"template":"adr-lightweight"}' > "$P/.chronicle.json"
f5="$(bash "$A" new --title "Light pick" --status Accepted)"
grep -q '^Decided by: agent · Signed off: no$' "$f5" && ok "decided: lightweight template" || fail "decided: lightweight template" "$(head -5 "$f5")"
rm -f "$P/.chronicle.json"
printf '# 0006. Old\n\nDate: 2025-01-01\n\n## Status\n\nAccepted\n' > "$P/docs/decisions/0006-old.md"
out="$(bash "$A" list)"
[ "$(printf '%s\n' "$out" | awk -F'\t' '$1=="0001"{print $2"|"$4}')" = "Accepted|no" ] && ok "list: 4th column is the sign-off" || fail "list: 4th column is the sign-off" "$out"
[ "$(printf '%s\n' "$out" | awk -F'\t' '$1=="0005"{print $2}')" = "Accepted" ] && ok "list: lightweight status unchanged" || fail "list: lightweight status unchanged" "$out"
[ "$(printf '%s\n' "$out" | awk -F'\t' '$1=="0006"{print $4}')" = "-" ] && ok "list: older ADR without the field -> -" || fail "list: older ADR without the field -> -" "$out"
bash "$A" index >/dev/null
grep -q '| Signed off |' "$P/docs/decisions/README.md" && grep -q '| 0001 .* | no |$' "$P/docs/decisions/README.md" && ok "index: Signed off column" || fail "index: Signed off column" "$(cat "$P/docs/decisions/README.md")"
# guard: an added, unsigned agent ADR warns; signing it off silences it
git -C "$P" add "$f1"
err="$(bash "$A" guard --staged 2>&1)" && printf '%s' "$err" | grep -q 'nobody has signed them off' && printf '%s' "$err" | grep -q 'the commit goes ahead' && ok "guard: unsigned agent ADR warns" || fail "guard: unsigned agent ADR warns" "$err"
printf '{"guard":{"mode":"block"}}' > "$P/.chronicle.json"
err="$(bash "$A" guard --staged 2>&1)" && fail "guard: unsigned agent ADR blocks in block mode" "zero" || { printf '%s' "$err" | grep -q 'commit blocked' && ok "guard: unsigned agent ADR blocks in block mode" || fail "guard: unsigned agent ADR blocks in block mode" "$err"; }
bash "$A" sign-off 1 >/dev/null
grep -qF "Signed off: Ada & \Co, $TODAY" "$f1" && ok "sign-off: git user.name and date" || fail "sign-off: git user.name and date" "$(head -5 "$f1")"
bash "$A" guard --staged 2>/dev/null && fail "guard: checks the staged version" "zero" || ok "guard: checks the staged version"
git -C "$P" add "$f1"
bash "$A" guard --staged 2>/dev/null && ok "guard: signed-off ADR passes" || fail "guard: signed-off ADR passes" "non-zero"
rm -f "$P/.chronicle.json"
before="$(cat "$f1")"
out="$(bash "$A" sign-off 1 --by Other)"
[ "$(cat "$f1")" = "$before" ] && printf '%s' "$out" | grep -q 'already signed off' && ok "sign-off: already signed off -> unchanged" || fail "sign-off: already signed off -> unchanged" "$out"
bash "$A" sign-off 4 5 --by 'Bo' >/dev/null
grep -qF "signed-off: Bo, $TODAY" "$f4" && grep -qF "Signed off: Bo, $TODAY" "$f5" && ok "sign-off: several ADRs, --by, extended + lightweight" || fail "sign-off: several ADRs, --by, extended + lightweight" "$(head -6 "$f4" "$f5")"
bash "$A" sign-off 6 --by Bo >/dev/null
[ "$(sed -n 3,5p "$P/docs/decisions/0006-old.md")" = $'Date: 2025-01-01\n\nSigned off: Bo, '"$TODAY" ] && ok "sign-off: older ADR gets the line after its date" || fail "sign-off: older ADR gets the line after its date" "$(cat "$P/docs/decisions/0006-old.md")"
bash "$A" supersede 1 --by 2 >/dev/null
grep -q '^Superseded by ADR-0002$' "$f1" && grep -qF "Signed off: Ada & \Co" "$f1" && ok "supersede: keeps the sign-off" || fail "supersede: keeps the sign-off" "$(cat "$f1")"
bash "$A" sign-off 99 >/dev/null 2>&1 && fail "sign-off: unknown ADR refused" "accepted" || ok "sign-off: unknown ADR refused"
git -C "$P" config --unset user.name
bash "$A" sign-off 3 >/dev/null 2>&1 && fail "sign-off: no name -> refused" "accepted" || ok "sign-off: no name -> refused"
unset CHRONICLE_PROJECT_DIR

echo "== chronicle: guard on changed ADRs and open TODOs"
new_project; export CHRONICLE_PROJECT_DIR="$P"
A="$P/.claude/skills/chronicle-adr/scripts/chronicle"
git -C "$P" config user.name Tester; git -C "$P" config user.email t@example.com
g1="$(bash "$A" new --title "Signed pick" --decided-by user)"
bash "$A" new --title "Old agent pick" >/dev/null   # ADR 2, superseded below
git -C "$P" add -A; git -C "$P" commit -q --no-verify -m base
# a committed, signed-off ADR set back to "no" (an edit, not an addition)
sed -i.bak 's/Signed off: Tester, .*/Signed off: no/' "$g1"; rm -f "$g1.bak"; git -C "$P" add "$g1"
err="$(bash "$A" guard --staged 2>&1)"
printf '%s' "$err" | grep -q "0001-signed-pick.md" && ok "guard: changed ADR without sign-off warns" || fail "guard: changed ADR without sign-off warns" "$err"
git -C "$P" reset -q --hard
# superseding the old unsigned agent ADR changes it, but it is replaced: no nagging
g3="$(bash "$A" new --title "New pick" --decided-by user --supersedes 2)"
bash "$A" supersede 2 --by 3 >/dev/null; git -C "$P" add -A
err="$(bash "$A" guard --staged 2>&1)"
[ -z "$err" ] && ok "guard: superseded ADR is skipped" || fail "guard: superseded ADR is skipped" "$err"
git -C "$P" commit -q --no-verify -m supersede
# a reason still marked TODO
printf 'TODO: reason not stated\n' >> "$g3"; git -C "$P" add "$g3"
err="$(bash "$A" guard --staged 2>&1)" && printf '%s' "$err" | grep -q 'TODO: reason not stated' && printf '%s' "$err" | grep -q '0003-new-pick.md' \
  && ok "guard: open TODO warns" || fail "guard: open TODO warns" "$err"
printf '{"guard":{"mode":"block"}}' > "$P/.chronicle.json"
bash "$A" guard --staged 2>/dev/null && fail "guard: open TODO blocks in block mode" "zero" || ok "guard: open TODO blocks in block mode"
git -C "$P" reset -q --hard
sed -i.bak 's/Signed off: Tester, .*/Signed off: no/' "$g1"; rm -f "$g1.bak"
git -C "$P" commit -q --no-verify -am unsign
bash "$A" guard --range HEAD~1..HEAD 2>/dev/null && fail "guard --range: reads the ADR at the end of the range" "zero" || ok "guard --range: reads the ADR at the end of the range"
rm -f "$P/.chronicle.json"
unset CHRONICLE_PROJECT_DIR GIT_CONFIG_GLOBAL GIT_CONFIG_NOSYSTEM

echo "== chronicle: init"
new_project; export CHRONICLE_PROJECT_DIR="$P"
A="$P/.claude/skills/chronicle-adr/scripts/chronicle"
bash "$A" init --template adr-extended >/dev/null
expect "init: writes only the chosen setting" '. == {"template":"adr-extended"}' "$(cat "$P/.chronicle.json")"
expect "init: other settings keep their defaults" '.decisionsDir == "docs/decisions" and (.guard.paths | length) > 0' "$(bash "$A" config)"
[ -d "$P/docs/decisions" ] && [ -f "$P/.chronicle/.gitignore" ] && ok "init: creates the decisions dir and .chronicle/" || fail "init: creates the decisions dir and .chronicle/" "missing"
printf '{"logger":{"model":"haiku"}}' > "$P/.chronicle.json"
bash "$A" init --dir docs/adr >/dev/null
expect "init: keeps the user's own settings" '. == {"logger":{"model":"haiku"},"decisionsDir":"docs/adr"}' "$(cat "$P/.chronicle.json")"
[ -d "$P/docs/adr" ] && ok "init: creates the chosen dir" || fail "init: creates the chosen dir" "missing"
bash "$A" init --template nope >/dev/null 2>&1 && fail "init: unknown template refused" "accepted" || ok "init: unknown template refused"
unset CHRONICLE_PROJECT_DIR

echo "== chronicle: agent-config (OpenCode)"
new_project; export CHRONICLE_PROJECT_DIR="$P"
printf '{"logger":{"model":"anthropic/claude-haiku-4-5"}}' > "$P/.chronicle.json"
bash "$A" agent-config | grep -q "nothing to do" && [ ! -e "$P/opencode.json" ] && ok "agent-config: no OpenCode agent -> nothing to do" || fail "agent-config: no OpenCode agent -> nothing to do" "changed something"
mkdir -p "$P/.opencode/agents"; touch "$P/.opencode/agents/decision-logger.md"
bash "$A" agent-config >/dev/null
# shellcheck disable=SC2016  # "$schema" is a JSON key
expect "agent-config: creates opencode.json with the model" '."$schema" == "https://opencode.ai/config.json" and .agent["decision-logger"].model == "anthropic/claude-haiku-4-5"' "$(cat "$P/opencode.json")"
printf '{"theme":"x","agent":{"build":{"model":"a/b"}}}' > "$P/opencode.json"
printf '{"logger":{"model":{"claude":"haiku","opencode":"openai/gpt-5-mini"}}}' > "$P/.chronicle.json"
bash "$A" agent-config >/dev/null
expect "agent-config: keeps other keys, uses the opencode entry" '.theme == "x" and .agent.build.model == "a/b" and .agent["decision-logger"].model == "openai/gpt-5-mini"' "$(cat "$P/opencode.json")"
printf '{"agents":{"build":{}}}' > "$P/opencode.json"
bash "$A" agent-config >/dev/null
expect "agent-config: writes under an existing agents object" '.agents["decision-logger"].model == "openai/gpt-5-mini" and (has("agent") | not)' "$(cat "$P/opencode.json")"
rm "$P/opencode.json"; printf '// mine\n{}\n' > "$P/opencode.jsonc"
out="$(bash "$A" agent-config)"
[ ! -e "$P/opencode.json" ] && grep -q '^// mine' "$P/opencode.jsonc" && printf '%s' "$out" | grep -q 'openai/gpt-5-mini' \
  && ok "agent-config: opencode.jsonc untouched, line to add printed" || fail "agent-config: opencode.jsonc untouched, line to add printed" "$out"
rm "$P/opencode.jsonc"; printf '{"logger":{"model":{"claude":"haiku"}}}' > "$P/.chronicle.json"
bash "$A" agent-config | grep -q "nothing to do" && [ ! -e "$P/opencode.json" ] && ok "agent-config: no model for opencode -> no change" || fail "agent-config: no model for opencode -> no change" "changed something"
unset CHRONICLE_PROJECT_DIR

echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
