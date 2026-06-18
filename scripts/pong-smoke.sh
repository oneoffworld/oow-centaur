#!/usr/bin/env bash
# Centaur "PONG" smoke test for the api-rs build at commit f1de2c9.
# Real API (differs from the public docs): session-based with an SSE event stream.
#   POST /api/session/{thread_key}            create_or_get_session
#   POST /api/session/{thread_key}/messages   append_messages
#   POST /api/session/{thread_key}/execute    execute_session -> execution_id
#   GET  /api/session/{thread_key}/events     SSE stream (terminal: execution_completed/failed)
# Uses a local port-forward (api-rs runtime image has no curl); loopback bypasses
# external API-key auth.
#
# Optional env: NAMESPACE, DEPLOY, PORT, LPORT, TIMEOUT, HARNESS (codex|amp|claudecode)
set -euo pipefail

NAMESPACE="${NAMESPACE:-centaur}"
DEPLOY="${DEPLOY:-centaur-centaur-api-rs}"
PORT="${PORT:-8080}"
LPORT="${LPORT:-18080}"
TIMEOUT="${TIMEOUT:-240}"
HARNESS="${HARNESS:-codex}"
BASE="http://localhost:${LPORT}"
TK="dev:pong-$(date +%s)"
SSE=/tmp/centaur-sse.$$

kubectl port-forward -n "$NAMESPACE" "deploy/$DEPLOY" "${LPORT}:${PORT}" >/tmp/pf.log 2>&1 &
PF_PID=$!
trap 'kill $PF_PID 2>/dev/null || true; rm -f "$SSE"' EXIT
for _ in $(seq 1 20); do curl -fsS "$BASE/healthz" >/dev/null 2>&1 && break; sleep 0.5; done

echo "== create session ($TK, harness=$HARNESS) =="
curl -fsS -X POST "$BASE/api/session/$TK" -H 'Content-Type: application/json' \
  -d "{\"harness_type\":\"${HARNESS}\"}" | jq -c '{thread_key: (.thread_key // .key // empty), status, harness_switched}' || true

# Prompt avoids the literal success token so the user-turn echo in the event
# stream can't be mistaken for the model's reply.
PROMPT='If you can read this, reply with the single all-caps four-letter token that is the standard table-tennis response to "ping". Output only that token, nothing else.'

# The turn that actually drives codex rides in execute's input_lines as a
# JSON-encoded app-server user turn (see slackbotv2 toCodexInputLines). The
# /messages endpoint only persists context and does NOT trigger a turn.
echo "== execute (codex turn via input_lines) =="
TURN="$(jq -nc --arg tk "$TK" --arg text "$PROMPT" \
  '{type:"user", thread_key:$tk, message:{role:"user", content:[{type:"text", text:$text}]}}')"
BODY="$(jq -nc --arg line "$TURN" '{input_lines:[$line]}')"
EXEC="$(curl -fsS -X POST "$BASE/api/session/$TK/execute" -H 'Content-Type: application/json' -d "$BODY")"
echo "$EXEC" | jq -c '{ok, execution_id, status}'
EID="$(printf '%s' "$EXEC" | jq -r '.execution_id')"

echo "== stream events (execution_id=$EID, timeout ${TIMEOUT}s) =="
curl -nNs "$BASE/api/session/$TK/events?execution_id=$EID" >"$SSE" 2>/dev/null &
CURL_PID=$!
deadline=$(( $(date +%s) + TIMEOUT ))
result=2
while :; do
  if grep -q "session.execution_completed" "$SSE" 2>/dev/null \
     || grep -qE '"type":"turn\.(completed|done)"|"method":"turn/completed"' "$SSE" 2>/dev/null; then
    echo "--- turn completed ---"; result=0; break
  fi
  if grep -q "session.execution_failed\|session.stream_error" "$SSE" 2>/dev/null; then
    echo "--- execution_failed ---"; result=1; break
  fi
  [[ $(date +%s) -ge $deadline ]] && { echo "--- timed out ---"; result=1; break; }
  sleep 3
done
kill $CURL_PID 2>/dev/null || true

echo "== output lines (tail) =="
grep -E '^data:' "$SSE" | tail -20 | sed 's/^data: //' \
  | while read -r line; do printf '%s\n' "$line" | jq -rc '.text // .message // .error // .' 2>/dev/null || printf '%s\n' "$line"; done

# Success = a real terminal completion AND the model emitted PONG. The prompt no
# longer contains the literal token, so any PONG in the stream is the reply.
if [[ $result -eq 0 ]] && grep -qi PONG "$SSE"; then
  echo "PONG ✅"; exit 0
fi
echo "❌ no verified PONG (result=$result)."
exit 1
