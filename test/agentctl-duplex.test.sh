#!/usr/bin/env bash
# agentctl duplex lane — frame shapes, typed projection, lane routing, and the
# 2026-07-19 field-report regressions (relative deliverable glob / bounded watch
# tail / dispatch verb whitelist / guard motive wording).
#
# Harness: a PROCESS-RUNNING fake tmux (unlike lib-testkit's captured-command fake):
# new-session actually runs the pane command in the background, has-session reflects
# wrapper liveness, kill-session kills wrapper+engine. That exercises the REAL
# fifo/flock/events pipeline end to end with scriptable fake engines — no real tmux,
# no real engines, no tokens. NOTE: this fake's display-message prints nothing, so
# PANE_PID stays empty and the stop process-tree reap is NOT exercised here — that
# coverage (real setsid trees) lives in agentctl-reap.test.sh.
set -u
cd "$(dirname "$0")"
. ./lib-testkit.sh

AGENTCTL="$AW_DIR/agentctl"
GUARD="$AW_DIR/cto-guard-agent.py"
FIX="$(pwd)/duplex-fixtures"

install_running_tmux() { # replaces the sandbox fake tmux with a process-running one
  export FAKE_TMUX_STATE="$SANDBOX/tmux-state"
  mkdir -p "$FAKE_TMUX_STATE"
  cat > "$BIN/tmux" <<'EOF'
#!/usr/bin/env bash
sub="$1"; shift || true
name=""; cwd=""; cmd=""
while [ "$#" -gt 0 ]; do case "$1" in
  -s|-t) name="$2"; shift 2;;
  -c) cwd="$2"; shift 2;;
  -d|-p) shift;;
  *) cmd="$1"; shift;;
esac; done
# agentctl targets sessions with tmux exact-match syntax ("=name" / "=name:"); state
# files are keyed by the bare name, so normalize like real tmux resolves it.
name="${name#=}"; name="${name%:}"
case "$sub" in
  new-session)
    ( cd "${cwd:-/}" && exec bash -c "$cmd" ) >/dev/null 2>&1 &
    echo $! > "$FAKE_TMUX_STATE/$name.pid"; exit 0 ;;
  has-session)
    pid="$(cat "$FAKE_TMUX_STATE/$name.pid" 2>/dev/null)" || exit 1
    [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null ;;
  kill-session)
    pid="$(cat "$FAKE_TMUX_STATE/$name.pid" 2>/dev/null)"
    if [ -n "$pid" ]; then pkill -P "$pid" 2>/dev/null; kill "$pid" 2>/dev/null; fi
    rm -f "$FAKE_TMUX_STATE/$name.pid"; exit 0 ;;
  *) exit 0 ;;
esac
EOF
  chmod +x "$BIN/tmux"
}

sweep_fakes() { # kill any engine/wrapper the fake tmux started (orphans hold the fifo)
  local pidfile pid
  for pidfile in "$FAKE_TMUX_STATE"/*.pid; do
    [ -f "$pidfile" ] || continue
    pid="$(cat "$pidfile")"
    pkill -P "$pid" 2>/dev/null; kill -9 "$pid" 2>/dev/null
  done
  # THIS SANDBOX ONLY. The blanket `pkill -f duplex-fixtures/fake_*_duplex` this replaced
  # matched that name ON THE WHOLE BOX, so two copies of this suite (or a concurrent runner)
  # shot each other's live engines mid-assertion. The fake engine's own argv carries no
  # sandbox path, but the pane WRAPPER's does — fifo, events and rc all live under $SANDBOX —
  # and the engine is its child, so the sandbox is the selector and every other run is safe.
  for pid in $(pgrep -f "$SANDBOX" 2>/dev/null); do
    [ "$pid" = "$$" ] && continue
    pkill -P "$pid" 2>/dev/null
    kill -9 "$pid" 2>/dev/null
  done
  return 0
}

echo "== duplex: omp lifecycle (frames + projection) =="
sandbox_new; install_running_tmux
WT="$SANDBOX/wt"; mkdir -p "$WT"
# goals carry a resolved Preflight declaration: the gate is ON by default since
# 1.6.0, so every start below exercises the default path (not an exempted one).
printf 'investigate the thing\nPreflight: ls duplex-fixtures => 5 fake engines on disk\n' > "$SANDBOX/goal.md"

# an EXISTING but EMPTY goal is an empty contract — refused at the parameter surface,
# before the lane owns anything (/dev/null is the field spelling: exists, 0 bytes)
out="$(bash "$AGENTCTL" start omp dxE0 "$WT" --goal /dev/null 2>&1)"; rc=$?
chk_eq "empty goal (/dev/null) refused rc1" 1 "$rc"
chk_contains "the refusal names the empty contract" "goal file is empty" "$out"
chk_eq "and it owns no lane state" "" \
  "$(ls "$WATCH_RUN_DIR" 2>/dev/null | grep '^dxE0\.' | tr '\n' ' ')"
# an ORDINARY zero-byte file too — a /dev/null special-case would pass the trio above
: > "$SANDBOX/empty-goal.md"
out="$(bash "$AGENTCTL" start omp dxE1 "$WT" --goal "$SANDBOX/empty-goal.md" 2>&1)"; rc=$?
chk_eq "empty goal (ordinary 0-byte file) refused rc1" 1 "$rc"
chk_contains "same refusal for the ordinary specimen" "goal file is empty" "$out"

export AGENTCTL_BIN_OMP="$FIX/fake_omp_duplex.py"
export FAKE_PROVIDER_LOG="$SANDBOX/omp.log"
export FAKE_OMP_STALL_IDLE_FOLLOW_UP=1 FAKE_OMP_DELIVERABLE="$WT/steer-fresh.md"
out="$(bash "$AGENTCTL" start omp dxA "$WT" --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
unset FAKE_OMP_STALL_IDLE_FOLLOW_UP FAKE_OMP_DELIVERABLE
chk_eq "omp start rc0" 0 "$rc"
chk_contains "omp start announces duplex" "duplex session 'dxA'" "$out"
chk_contains "omp ready handshake observed" "ready: omp rpc handshake" "$out"
chk_contains "prompt frame carries goal text" "investigate the thing" "$(cat "$SANDBOX/omp.log")"
chk_contains "prompt frame carries BLOCKED footer" "BLOCKED.md" "$(cat "$SANDBOX/omp.log")"
# the footer must reach the ENGINE with the contract-gate half intact — source-level wording is
# checked by cto-docs-contract; this asserts it survives into the delivered frame.
chk_contains "prompt frame carries contract-gate clause" "stop and wait for the orchestrator" "$(cat "$SANDBOX/omp.log")"
chk_contains "prompt frame carries promised-review branch" "Unless the goal contract promises to review" "$(cat "$SANDBOX/omp.log")"
chk_eq "prompt frame is omp type=prompt" 1 "$(grep -c '"type":"prompt"' "$SANDBOX/omp.log")"
chk_not_contains "start prompt omits streamingBehavior" '"streamingBehavior"' "$(cat "$SANDBOX/omp.log")"

# no-deliverable start must NOT carry the file-delivery contract (review R2 M1: the helper
# test alone let the production call-point wiring regress unseen — this pins the REAL frame)
chk_not_contains "no-deliverable prompt frame has no file contract" "chat output is not delivery" "$(cat "$SANDBOX/omp.log")"

out="$(bash "$AGENTCTL" status dxA 2>&1)"; rc=$?
chk_eq "omp idle no-gate → DONE rc0" 0 "$rc"
chk_contains "omp DONE message" "DONE: engine idle" "$out"
chk_not_contains "setWidget chrome does not read as WAITING" "WAITING-INPUT" "$out"

# damage: idle follow_up is acknowledged but never runs; only the steer may create this output.
rm -f "$WT/steer-fresh.md"
out="$(bash "$AGENTCTL" steer dxA -m "adjust course" -d "steer-fresh.md" 2>&1)"; rc=$?
chk_eq "steer default rc0" 0 "$rc"
chk_contains "idle steer → next-turn frame" \
  '"type":"prompt","message":"adjust course","streamingBehavior":"followUp"' "$(cat "$SANDBOX/omp.log")"
out="$(bash "$AGENTCTL" status dxA 2>&1)"; rc=$?
chk_eq "idle steer starts a turn and produces a fresh deliverable" 0 "$rc"
chk_contains "DONE names the steer deliverable" "steer-fresh.md" "$out"
out="$(bash "$AGENTCTL" steer dxA -m "start over" --interrupt 2>&1)"
chk_contains "steer --interrupt → abort_and_prompt frame" '"type":"abort_and_prompt"' "$(cat "$SANDBOX/omp.log")"

# deliverable gate: RELATIVE glob resolves against the session cwd (2026-07-19 regression)
out="$(bash "$AGENTCTL" steer dxA -m "produce the file" -d "out-*.md" 2>&1)"; rc=$?
chk_eq "steer with -d rc0" 0 "$rc"
out="$(bash "$AGENTCTL" status dxA 2>&1)"; rc=$?
chk_eq "gate armed, file missing → 6" 6 "$rc"
chk_contains "no-deliverable message says steer, not stop" "do not stop" "$out"
printf 'result\n' > "$WT/out-final.md"
out="$(bash "$AGENTCTL" status dxA 2>&1)"; rc=$?
chk_eq "relative glob matches in session cwd → DONE" 0 "$rc"
chk_contains "DONE names the fresh deliverable" "out-final.md" "$out"

# BLOCKED.md protocol → WAITING-INPUT
sleep 0.01; printf 'need a decision\n' > "$WT/BLOCKED.md"
out="$(bash "$AGENTCTL" status dxA 2>&1)"; rc=$?
chk_eq "fresh BLOCKED.md → 4" 4 "$rc"
rm -f "$WT/BLOCKED.md"

out="$(bash "$AGENTCTL" stop dxA 2>&1)"; rc=$?
chk_eq "stop rc0" 0 "$rc"
chk_eq "stop removes meta" 0 "$([ -f "$WATCH_RUN_DIR/dxA.duplex.meta" ] && echo 1 || echo 0)"
chk_eq "stop keeps events for post-mortem" 1 "$([ -f "$WATCH_RUN_DIR/dxA.duplex.events.jsonl" ] && echo 1 || echo 0)"
unset FAKE_PROVIDER_LOG

echo "== duplex: omp pending question → WAITING =="
export FAKE_OMP_ASK=1 FAKE_PROVIDER_LOG="$SANDBOX/omp-ask.log"
out="$(bash "$AGENTCTL" start omp dxQ "$WT" --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
chk_eq "ask-session start rc0" 0 "$rc"
out="$(bash "$AGENTCTL" status dxQ 2>&1)"; rc=$?
chk_eq "real confirm request → 4" 4 "$rc"
chk_contains "WAITING surfaces the question" "confirm" "$out"
bash "$AGENTCTL" stop dxQ >/dev/null 2>&1
unset FAKE_OMP_ASK FAKE_PROVIDER_LOG

echo "== duplex: omp queued work cannot hide this round's error =="
# damage: an idle queue used to return RUNNING before the existing round-error scan, so a
# failed turn waited for the progress timeout. These are synthetic protocol inputs, not a
# real provider failure or proof of queue consumption; the no-queue case proves visibility.
OMP_ERROR_FRAME='{"type":"message_end","message":{"role":"assistant","content":[],"stopReason":"error","errorMessage":"ECONNRESET synthetic probe"}}'
bash "$AGENTCTL" start omp dxErr "$WT" --goal "$SANDBOX/goal.md" >/dev/null 2>&1
printf '%s\n' "$OMP_ERROR_FRAME" >> "$WATCH_RUN_DIR/dxErr.duplex.events.jsonl"
out="$(bash "$AGENTCTL" status dxErr 2>&1)"; rc=$?
chk_eq "error control: no-queue current error is FAILED 2" 2 "$rc"
chk_contains "error control: the scanner sees the synthetic evidence" \
  "FAILED: engine reported an error result" "$out"
chk_contains "error control: failure carries the selected evidence" "ECONNRESET synthetic probe" "$out"
bash "$AGENTCTL" stop dxErr >/dev/null 2>&1
export FAKE_OMP_QUEUED=1
bash "$AGENTCTL" start omp dxErrQ "$WT" --goal "$SANDBOX/goal.md" >/dev/null 2>&1
out="$(bash "$AGENTCTL" status dxErrQ 2>&1)"; rc=$?
chk_eq "queue control: without a current error stays RUNNING 10" 10 "$rc"
chk_contains "queue control: idle queue detail is unchanged" "idle but queued=1" "$out"
printf '%s\n' "$OMP_ERROR_FRAME" >> "$WATCH_RUN_DIR/dxErrQ.duplex.events.jsonl"
out="$(bash "$AGENTCTL" status dxErrQ 2>&1)"; rc=$?
chk_eq "queued error: the same current error is FAILED 2, not RUNNING 10" 2 "$rc"
chk_contains "queued error: failure carries the same evidence" "FAILED: engine reported an error result" "$out"
out="$(bash "$AGENTCTL" steer dxErrQ -m "synthetic next round" 2>&1)"; rc=$?
chk_eq "queued error: ordinary steer still accepts a new round" 0 "$rc"
out="$(bash "$AGENTCTL" status dxErrQ 2>&1)"; rc=$?
# damage: scanning the whole history would resurrect the previous round's error after steer.
chk_eq "queue control: old error after ordinary steer stays RUNNING 10" 10 "$rc"
chk_contains "queue control: the new round still has queued work" "idle but queued=1" "$out"
printf '%s\n' "$OMP_ERROR_FRAME" >> "$WATCH_RUN_DIR/dxErrQ.duplex.events.jsonl"
out="$(bash "$AGENTCTL" status dxErrQ 2>&1)"; rc=$?
chk_eq "queued error: an error in the new round is FAILED 2" 2 "$rc"
chk_contains "queued error: the new round's evidence is published" "ECONNRESET synthetic probe" "$out"
bash "$AGENTCTL" stop dxErrQ >/dev/null 2>&1
unset FAKE_OMP_QUEUED OMP_ERROR_FRAME

echo "== duplex: claude lifecycle =="
export AGENTCTL_BIN_CLAUDE="$FIX/fake_claude_duplex.py"
export FAKE_PROVIDER_LOG="$SANDBOX/claude.log"
out="$(bash "$AGENTCTL" start claude dxC "$WT" --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
chk_eq "claude start rc0" 0 "$rc"
for _ in 1 2 3 4 5 6 7 8 9 10; do
  grep -q '"type":"result"' "$WATCH_RUN_DIR/dxC.duplex.events.jsonl" 2>/dev/null && break
  /bin/sleep 0.2
done
# assert AFTER the result poll: claude prompt delivery is fire-and-forget, so the
# provider log only exists once the engine has consumed the frame.
chk_contains "claude goal delivered as stream-json user frame" '"type":"user"' "$(cat "$SANDBOX/claude.log")"
out="$(bash "$AGENTCTL" status dxC 2>&1)"; rc=$?
chk_eq "claude result frame → DONE" 0 "$rc"
chk_contains "DONE carries bounded last summary" "turn 1 complete" "$out"
# ④ of the dirty-count cells below, and the only one whose sandbox is NOT a git repo: the
# field is OMITTED when nothing could be judged, never printed as a fabricated 0. Read on the
# RAW status line (`^DONE:`) — watch's `=== [dxC] DONE` wrapper is a different line shape.
chk_not_contains "dirty ④: a non-git session cwd publishes NO dirty= field at all" \
  "dirty=" "$(printf '%s\n' "$out" | grep '^DONE:')"
out="$(AGENT_WATCH_MAX_POLLS=6 bash "$AGENTCTL" watch dxC 2>&1)"; rc=$?
chk_eq "duplex watch confirms stable DONE" 0 "$rc"
chk_eq "watch DONE ends with a machine-readable tail" "EXIT=0" "$(printf '%s\n' "$out" | tail -1)"
chk_contains "typed DONE line survives beside the tail" "=== [dxC] DONE" "$out"
# dxC is IDLE (its result frame landed): the steer opens the next turn at once, so there is
# no degradation to announce. The mid-turn half is proven on a gated session further down.
out="$(bash "$AGENTCTL" steer dxC -m "one more thing" 2>&1)"
chk_not_contains "idle claude steer announces no degradation" "QUEUED message" "$out"
bash "$AGENTCTL" stop dxC >/dev/null 2>&1
unset FAKE_PROVIDER_LOG

echo "== duplex: silent engine → ENGINE-SILENT 8 =="
export FAKE_CLAUDE_MUTE=1
out="$(bash "$AGENTCTL" start claude dxM "$WT" --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
chk_eq "mute start rc0" 0 "$rc"
out="$(AGENT_WATCH_SILENT_POLLS=2 AGENT_WATCH_MAX_POLLS=6 bash "$AGENTCTL" watch dxM 2>&1)"; rc=$?
chk_eq "no output after steer → exit 8" 8 "$rc"
chk_contains "silent verdict names stderr log" "stderr.log" "$out"
chk_eq "watch ENGINE-SILENT ends with a machine-readable tail" "EXIT=8" "$(printf '%s\n' "$out" | tail -1)"
chk_contains "typed ENGINE-SILENT line survives beside the tail" "=== [dxM] ENGINE-SILENT" "$out"
bash "$AGENTCTL" stop dxM >/dev/null 2>&1
unset FAKE_CLAUDE_MUTE

echo "== duplex: engine death paths =="
export FAKE_CLAUDE_DIE_RC=3
bash "$AGENTCTL" start claude dxD "$WT" --goal "$SANDBOX/goal.md" >/dev/null 2>&1
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -f "$WATCH_RUN_DIR/dxD.duplex.rc" ] && break; /bin/sleep 0.2; done
out="$(bash "$AGENTCTL" status dxD 2>&1)"; rc=$?
chk_eq "engine rc=3 → FAILED 2" 2 "$rc"
printf 'error: insufficient_quota for model\n' >> "$WATCH_RUN_DIR/dxD.duplex.stderr.log"
out="$(bash "$AGENTCTL" status dxD 2>&1)"; rc=$?
chk_eq "rc!=0 + quota chrome → STALLED-EXTERNAL 5" 5 "$rc"
bash "$AGENTCTL" stop dxD >/dev/null 2>&1
unset FAKE_CLAUDE_DIE_RC

bash "$AGENTCTL" start claude dxK "$WT" --goal "$SANDBOX/goal.md" --marker-dxK >/dev/null 2>&1
wpid="$(cat "$FAKE_TMUX_STATE/dxK.pid" 2>/dev/null)"
kill -9 "$wpid" 2>/dev/null; pkill -f "marker-dxK" 2>/dev/null; /bin/sleep 0.3
out="$(bash "$AGENTCTL" status dxK 2>&1)"; rc=$?
chk_eq "no rc + wrapper dead → AGENT-DEAD 2" 2 "$rc"
bash "$AGENTCTL" stop dxK >/dev/null 2>&1

sweep_fakes; sandbox_clean

echo "== review-fix regressions (2026-07-19 cold review) =="
sandbox_new; install_running_tmux
WT="$SANDBOX/wtr"; mkdir -p "$WT"
printf 'do the thing\nPreflight: ls duplex-fixtures => 5 fake engines on disk\n' > "$SANDBOX/goal.md"
export AGENTCTL_BIN_CLAUDE="$FIX/fake_claude_duplex.py"
export AGENTCTL_BIN_OMP="$FIX/fake_omp_duplex.py"

# S1: an is_error result is a FAILED turn, never DONE (false-success killer)
export FAKE_CLAUDE_ERROR_RESULT=1
bash "$AGENTCTL" start claude rxE "$WT" --goal "$SANDBOX/goal.md" >/dev/null 2>&1
for _ in 1 2 3 4 5 6 7 8 9 10; do
  grep -q '"is_error":true' "$WATCH_RUN_DIR/rxE.duplex.events.jsonl" 2>/dev/null && break
  /bin/sleep 0.2
done
out="$(bash "$AGENTCTL" status rxE 2>&1)"; rc=$?
chk_eq "claude error result → FAILED 2, not DONE" 2 "$rc"
chk_contains "error verdict names the failed turn" "error result" "$out"
bash "$AGENTCTL" stop rxE >/dev/null 2>&1
unset FAKE_CLAUDE_ERROR_RESULT

# sent-offset window: old result must NOT read as DONE while the gated engine
# has produced nothing for the new steer; delivery must be provably received
export FAKE_PROVIDER_LOG="$SANDBOX/gate.log"
bash "$AGENTCTL" start claude rxG "$WT" --goal "$SANDBOX/goal.md" >/dev/null 2>&1
for _ in 1 2 3 4 5 6 7 8 9 10; do
  grep -q '"type":"result"' "$WATCH_RUN_DIR/rxG.duplex.events.jsonl" 2>/dev/null && break
  /bin/sleep 0.2
done
out="$(bash "$AGENTCTL" status rxG 2>&1)"; rc=$?
chk_eq "turn 1 DONE before gated steer" 0 "$rc"
export FAKE_CLAUDE_GATE="$SANDBOX/gate-open"   # takes effect via engine env? no — engine started earlier
# engine was started WITHOUT the gate env, so gate the next turn differently:
# use a big frame to prove >PIPE_BUF delivery instead, and assert the old result
# does not leak through the sent-offset guard while the engine is still working.
python3 -c "print('x' * 100000)" > "$SANDBOX/bigsteer.txt"
out="$(bash "$AGENTCTL" steer rxG -f "$SANDBOX/bigsteer.txt" 2>&1)"; rc=$?
chk_eq "big (>PIPE_BUF) steer rc0" 0 "$rc"
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  [ "$(grep -c '"type":"user"' "$SANDBOX/gate.log" 2>/dev/null)" -ge 2 ] && break
  /bin/sleep 0.2
done
chk_eq "second user frame provably received" 2 "$(grep -c '"type":"user"' "$SANDBOX/gate.log")"
chk_eq "big frame arrived complete (no tear)" 1 "$(awk 'length($0) > 100000' "$SANDBOX/gate.log" | grep -c '"type":"user"')"
for _ in 1 2 3 4 5 6 7 8 9 10; do
  [ "$(grep -c '"type":"result"' "$WATCH_RUN_DIR/rxG.duplex.events.jsonl" 2>/dev/null)" -ge 2 ] && break
  /bin/sleep 0.2
done
out="$(bash "$AGENTCTL" status rxG 2>&1)"; rc=$?
chk_eq "post-steer turn 2 DONE" 0 "$rc"
# every round-state commit journals its offset (replay-corpus sidecar): goal + steer = 2
chk_eq "sent-journal has one entry per rotation" 2 "$(wc -l < "$WATCH_RUN_DIR/rxG.duplex.sent-journal" | tr -d ' ')"
chk_contains "journal entries carry offsets, no frame bodies" '"offset"' "$(cat "$WATCH_RUN_DIR/rxG.duplex.sent-journal")"

# `--replace` is the retired spelling of --interrupt and stays a SILENT alias: claude has no
# such frame, so it is refused with the honest path, never silently degraded —
# and a refused steer must NOT touch the deliverable gate (R2 regression)
out="$(bash "$AGENTCTL" steer rxG -m "start over" --replace -d "never-*.md" 2>&1)"; rc=$?
chk_eq "claude replace refused" 1 "$rc"
chk_contains "refusal routes to stop+resume" "resume" "$out"
chk_eq "refused steer leaves the gate untouched" 0 "$(grep -c '^deliverable=never' "$WATCH_RUN_DIR/rxG.duplex.meta")"
# torn-frame taint marker fails everything closed until stop (R2 regression)
: > "$WATCH_RUN_DIR/rxG.duplex.write-intent"
out="$(bash "$AGENTCTL" status rxG 2>&1)"; rc=$?
chk_eq "write-intent residue → FAILED 2" 2 "$rc"
chk_contains "taint verdict names the recovery" "stop" "$out"
out="$(bash "$AGENTCTL" steer rxG -m "more" 2>&1)"; rc=$?
chk_eq "steer refused on tainted stream" 2 "$rc"
bash "$AGENTCTL" stop rxG >/dev/null 2>&1
chk_eq "stop clears the taint marker" 0 "$([ -e "$WATCH_RUN_DIR/rxG.duplex.write-intent" ] && echo 1 || echo 0)"
unset FAKE_PROVIDER_LOG FAKE_CLAUDE_GATE

# gated engine: steer delivered but zero output → RUNNING (silent), NOT stale DONE
export FAKE_CLAUDE_GATE="$SANDBOX/gate2-open"
export FAKE_PROVIDER_LOG="$SANDBOX/gate2.log"
: > "$FAKE_CLAUDE_GATE"   # gate open for turn 1
bash "$AGENTCTL" start claude rxW "$WT" --goal "$SANDBOX/goal.md" >/dev/null 2>&1
for _ in 1 2 3 4 5 6 7 8 9 10; do
  grep -q '"type":"result"' "$WATCH_RUN_DIR/rxW.duplex.events.jsonl" 2>/dev/null && break
  /bin/sleep 0.2
done
rm -f "$FAKE_CLAUDE_GATE"   # close the gate: turn 2 will hang before ANY output
out="$(bash "$AGENTCTL" steer rxW -m "turn two" 2>&1)"; rc=$?
chk_eq "gated steer rc0" 0 "$rc"
/bin/sleep 0.5
out="$(bash "$AGENTCTL" status rxW 2>&1)"; rc=$?
chk_eq "old result does not leak past sent-offset → RUNNING 10" 10 "$rc"
chk_contains "silent detail names the guard" "no output since last steer" "$out"
: > "$FAKE_CLAUDE_GATE"     # reopen: turn 2 completes
for _ in 1 2 3 4 5 6 7 8 9 10; do
  [ "$(grep -c '"type":"result"' "$WATCH_RUN_DIR/rxW.duplex.events.jsonl" 2>/dev/null)" -ge 2 ] && break
  /bin/sleep 0.2
done
out="$(bash "$AGENTCTL" status rxW 2>&1)"; rc=$?
chk_eq "gate reopened → DONE" 0 "$rc"
bash "$AGENTCTL" stop rxW >/dev/null 2>&1
unset FAKE_CLAUDE_GATE FAKE_PROVIDER_LOG

# omp anomalous get_state response stays NON-terminal
export FAKE_OMP_BAD_STATE=1
bash "$AGENTCTL" start omp rxB "$WT" --goal "$SANDBOX/goal.md" >/dev/null 2>&1
out="$(bash "$AGENTCTL" status rxB 2>&1)"; rc=$?
chk_eq "rejected get_state → RUNNING 10, not DONE" 10 "$rc"
chk_contains "anomalous response surfaced" "anomalous" "$out"
bash "$AGENTCTL" stop rxB >/dev/null 2>&1
unset FAKE_OMP_BAD_STATE

# crash-residue fifo blocks a new same-name start (mkfifo IS the claim), and the
# ADVERTISED recovery path — agentctl stop — must actually clear it (R2 regression)
mkfifo "$WATCH_RUN_DIR/rxF.duplex.in"
out="$(bash "$AGENTCTL" start claude rxF "$WT" --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
chk_eq "stray fifo → start refused" 1 "$rc"
chk_contains "refusal names the recovery path" "agentctl stop" "$out"
out="$(bash "$AGENTCTL" stop rxF 2>&1)"; rc=$?
chk_eq "stop cleans orphan residue rc0" 0 "$rc"
chk_eq "orphan fifo actually removed" 0 "$([ -e "$WATCH_RUN_DIR/rxF.duplex.in" ] && echo 1 || echo 0)"
sweep_fakes; sandbox_clean

echo "== agentctl verb surface (unknown verbs die clean — 2026-07-19 field report) =="
sandbox_new
out="$(bash "$AGENTCTL" teardown someSess 2>&1)"; rc=$?
chk_eq "unknown verb → clean rc1" 1 "$rc"
chk_contains "usage names the real verbs" "start <omp|codex|claude>" "$out"
chk_not_contains "no bare parameter-expansion error" "3: cwd" "$out"
out="$(bash "$AGENTCTL" stop ghost-session 2>&1)"; rc=$?
chk_eq "stop on unknown session → clean rc1" 1 "$rc"
sandbox_clean

echo "== codex duplex: handshake + steer semantics (unified lane) =="
sandbox_new; install_running_tmux
WT="$SANDBOX/wtc"; mkdir -p "$WT"
printf 'do the codex thing\nPreflight: ls duplex-fixtures => 5 fake engines on disk\n' > "$SANDBOX/goal.md"
export AGENTCTL_BIN_CODEX="$FIX/fake_codex_duplex.py"
export FAKE_PROVIDER_LOG="$SANDBOX/codex.log"
out="$(bash "$AGENTCTL" start codex cxA "$WT" --goal "$SANDBOX/goal.md" --model gpt-fake 2>&1)"; rc=$?
chk_eq "codex start rc0" 0 "$rc"
chk_contains "codex handshake announces thread" "thread thread-1" "$out"
chk_eq "threadId persisted in meta" thread-1 "$(sed -n 's/^thread=//p' "$WATCH_RUN_DIR/cxA.duplex.meta")"
chk_contains "thread/start carries pinned model" '"model":"gpt-fake"' "$(cat "$SANDBOX/codex.log")"
chk_contains "goal delivered as turn/start" '"method":"turn/start"' "$(cat "$SANDBOX/codex.log")"
for _ in 1 2 3 4 5 6 7 8 9 10; do
  grep -q 'turn/completed' "$WATCH_RUN_DIR/cxA.duplex.events.jsonl" 2>/dev/null && break
  /bin/sleep 0.2
done
out="$(bash "$AGENTCTL" status cxA 2>&1)"; rc=$?
chk_eq "codex turn completed → DONE" 0 "$rc"
chk_contains "DONE carries final answer summary" "turn-1 complete" "$out"
# idle: one steer verb, and it opens the next turn immediately (no queue anywhere in codex)
out="$(bash "$AGENTCTL" steer cxA -m "again" 2>&1)"; rc=$?
chk_eq "idle steer starts next turn rc0" 0 "$rc"
chk_contains "idle steer used the next-turn method" '"method":"turn/start"' "$(cat "$SANDBOX/codex.log")"
for _ in 1 2 3 4 5 6 7 8 9 10; do
  [ "$(grep -c 'turn/completed' "$WATCH_RUN_DIR/cxA.duplex.events.jsonl" 2>/dev/null)" -ge 2 ] && break
  /bin/sleep 0.2
done
# the retired opt-in flag is a typed refusal that teaches the new default, never a no-op
out="$(bash "$AGENTCTL" steer cxA -m "mid" --now 2>&1)"; rc=$?
chk_eq "--now refused (the flag is gone)" 1 "$rc"
chk_contains "the refusal teaches the new default" "delivers as soon as the engine allows" "$out"
chk_contains "and names the escalation instead" "--interrupt" "$out"
bash "$AGENTCTL" stop cxA >/dev/null 2>&1
# resume leg: handshake uses thread/resume with the given id
out="$(bash "$AGENTCTL" start codex cxV "$WT" --goal "$SANDBOX/goal.md" --resume-thread old-thread-9 2>&1)"; rc=$?
chk_eq "resume-thread start rc0" 0 "$rc"
chk_eq "resumed threadId persisted" old-thread-9 "$(sed -n 's/^thread=//p' "$WATCH_RUN_DIR/cxV.duplex.meta")"
chk_contains "handshake used thread/resume" '"method":"thread/resume"' "$(cat "$SANDBOX/codex.log")"
bash "$AGENTCTL" stop cxV >/dev/null 2>&1
# --resume-thread is codex-only
out="$(bash "$AGENTCTL" start omp cxW "$WT" --goal "$SANDBOX/goal.md" --resume-thread x 2>&1)"; rc=$?
chk_eq "resume-thread on omp refused" 1 "$rc"
# --model with --resume-thread: the resume handshake sends the threadId alone, so the model
# used to be written to meta and consumed by nobody. Refused before the start owns anything.
out="$(bash "$AGENTCTL" start codex cxM "$WT" --goal "$SANDBOX/goal.md" \
       --resume-thread old-thread-9 --model gpt-fake 2>&1)"; rc=$?
refused=0
case "$out" in *"ERR: --model cannot be combined"*"drop --resume-thread"*) [ "$rc" = 1 ] && refused=1;; esac
chk_eq "model + resume-thread is refused rc1, naming both ways forward" 1 "$refused"
chk_eq "the refusal owns nothing: no meta, no fifo, no lane state for that session" "" \
  "$(ls "$WATCH_RUN_DIR" 2>/dev/null | grep '^cxM\.' | tr '\n' ' ')"

# active-turn window: the SAME steer verb now reaches INSIDE the running turn
export FAKE_CODEX_GATE="$SANDBOX/cx-gate"
out="$(bash "$AGENTCTL" start codex cxB "$WT" --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
chk_eq "gated codex start rc0" 0 "$rc"
/bin/sleep 0.3
out="$(bash "$AGENTCTL" status cxB 2>&1)"; rc=$?
chk_eq "gated turn → RUNNING 10" 10 "$rc"
out="$(bash "$AGENTCTL" steer cxB -m "supersede that" 2>&1)"; rc=$?
chk_eq "busy default steer rc0 (native mid-turn steer, no queue involved)" 0 "$rc"
chk_not_contains "no queue-era refusal survives" "has no queue" "$out"
chk_contains "turn/steer frame with expectedTurnId" '"expectedTurnId":"turn-1"' "$(cat "$SANDBOX/codex.log")"
# --interrupt on the ACTIVE turn: interrupt (single terminal) + fresh turn
out="$(bash "$AGENTCTL" steer cxB -m "start over" --interrupt 2>&1)"; rc=$?
chk_eq "active interrupt rc0 (interrupt+start)" 0 "$rc"
chk_contains "interrupt frame sent" '"method":"turn/interrupt"' "$(cat "$SANDBOX/codex.log")"
chk_eq "interrupted turn has exactly one terminal" 1 "$(grep -c '"id":"turn-1","status":"interrupted"' "$WATCH_RUN_DIR/cxB.duplex.events.jsonl")"
: > "$FAKE_CODEX_GATE"
# count>=2: turn-1's interrupted terminal must not satisfy the wait for turn-2
for _ in 1 2 3 4 5 6 7 8 9 10; do
  [ "$(grep -c 'turn/completed' "$WATCH_RUN_DIR/cxB.duplex.events.jsonl" 2>/dev/null)" -ge 2 ] && break
  /bin/sleep 0.2
done
out="$(bash "$AGENTCTL" status cxB 2>&1)"; rc=$?
chk_eq "gate released → DONE" 0 "$rc"
bash "$AGENTCTL" stop cxB >/dev/null 2>&1
unset FAKE_CODEX_GATE

# sub-thread noise must not read as OUR turn boundary (live dogfood catch 2026-07-19:
# the first codex review session spawned sub-threads whose turn/completed projected as
# a false idle — deliverable gate held, but watch bailed early)
export FAKE_CODEX_GATE="$SANDBOX/cx-noise-gate" FAKE_CODEX_SUBTHREAD_NOISE=1
bash "$AGENTCTL" start codex cxN "$WT" --goal "$SANDBOX/goal.md" >/dev/null 2>&1
/bin/sleep 0.5
out="$(bash "$AGENTCTL" status cxN 2>&1)"; rc=$?
chk_eq "sub-thread completion does not fake our idle → 10" 10 "$rc"
: > "$FAKE_CODEX_GATE"
for _ in 1 2 3 4 5 6 7 8 9 10; do
  grep -q '"threadId":"thread-1","turn":{"id":"turn-1","status":"completed"' "$WATCH_RUN_DIR/cxN.duplex.events.jsonl" 2>/dev/null && break
  /bin/sleep 0.2
done
out="$(bash "$AGENTCTL" status cxN 2>&1)"; rc=$?
chk_eq "our own completion still reads DONE" 0 "$rc"
bash "$AGENTCTL" stop cxN >/dev/null 2>&1
unset FAKE_CODEX_GATE FAKE_CODEX_SUBTHREAD_NOISE

# failed turn is FAILED, never DONE (uniform S1 semantics)
export FAKE_CODEX_ERROR_TURN=1
bash "$AGENTCTL" start codex cxE "$WT" --goal "$SANDBOX/goal.md" >/dev/null 2>&1
for _ in 1 2 3 4 5 6 7 8 9 10; do
  grep -q 'turn/completed' "$WATCH_RUN_DIR/cxE.duplex.events.jsonl" 2>/dev/null && break
  /bin/sleep 0.2
done
out="$(bash "$AGENTCTL" status cxE 2>&1)"; rc=$?
chk_eq "failed turn → FAILED 2" 2 "$rc"
bash "$AGENTCTL" stop cxE >/dev/null 2>&1
unset FAKE_CODEX_ERROR_TURN

echo "== codex review seat: the sandbox tier is a lane flag, never a hand-rolled exec =="
# The FRAME is the whole contract, so both tiers are asserted byte-exact with only the volatile
# correlation id normalized away. A "contains sandbox=X" assertion would have let approvalPolicy
# or cwd drift under it unseen — and the default tier's frame must not move AT ALL.
start_frame() { # $1 log — the thread/start frame with the correlation id normalized
  # `[0-9a-f][0-9a-f]*`, never `*`: a zero-width match would normalize a malformed empty
  # `"id":"ctl-"` into `"id":"ID"` and the byte-exact comparison would stop covering the
  # generator's non-empty-id promise (review R1 m1). BRE, so no `\+` — portable spelling.
  grep '"method":"thread/start"' "$1" | sed 's/"id":"ctl-[0-9a-f][0-9a-f]*"/"id":"ID"/'
}
# meta records the cwd as `pwd -P`, and on darwin $TMPDIR resolves through /private — so the
# expectation must be built from the SAME normalization the runtime used, never from $WT.
WTP="$(cd "$WT" && pwd -P)"
export FAKE_PROVIDER_LOG="$SANDBOX/rv-default.log"
out="$(bash "$AGENTCTL" start codex rvD "$WT" --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
chk_eq "default-tier start rc0" 0 "$rc"
chk_eq "default tier frame is byte-for-byte unchanged" \
  "{\"jsonrpc\":\"2.0\",\"method\":\"thread/start\",\"id\":\"ID\",\"params\":{\"cwd\":\"$WTP\",\"approvalPolicy\":\"never\",\"sandbox\":\"danger-full-access\"}}" \
  "$(start_frame "$SANDBOX/rv-default.log")"
chk_eq "a default session carries no review marker in meta" "" \
  "$(sed -n 's/^review=//p' "$WATCH_RUN_DIR/rvD.duplex.meta")"
bash "$AGENTCTL" stop rvD >/dev/null 2>&1
export FAKE_PROVIDER_LOG="$SANDBOX/rv-review.log"
out="$(bash "$AGENTCTL" start codex rvR "$WT" --goal "$SANDBOX/goal.md" --review 2>&1)"; rc=$?
chk_eq "review-tier start rc0" 0 "$rc"
chk_eq "--review moves sandbox and NOTHING else (approvalPolicy stays never)" \
  "{\"jsonrpc\":\"2.0\",\"method\":\"thread/start\",\"id\":\"ID\",\"params\":{\"cwd\":\"$WTP\",\"approvalPolicy\":\"never\",\"sandbox\":\"danger-full-access\"}}" \
  "$(start_frame "$SANDBOX/rv-review.log")"
chk_eq "the tier is recorded in session meta" 1 "$(sed -n 's/^review=//p' "$WATCH_RUN_DIR/rvR.duplex.meta")"
chk_contains "the start banner names the tier it requested" "review sandbox=danger-full-access" "$out"
bash "$AGENTCTL" stop rvR >/dev/null 2>&1

# With both tiers unified the wire frame cannot show WHICH key the handshake selected —
# always-default (or a call site hardwired to review=False) would pass the exact-frame
# checks above. Proven through the REAL entry instead: a fixture COPY of the lane with
# divergent tiers must put tier-R on a --review frame and tier-D on a default frame.
DIV="$SANDBOX/divergent-aw"; mkdir -p "$DIV"
cp "$AW_DIR/agentctl" "$AW_DIR/duplexctl.py" "$AW_DIR/watchctl.py" "$AW_DIR/identity.py" "$DIV/"
# portable in-place edit (BSD sed needs `-i ''`, GNU sed rejects it): suffix + rm
sed -i.bak 's/^CODEX_SANDBOX = .*/CODEX_SANDBOX = {"default": "tier-D", "review": "tier-R"}/' "$DIV/duplexctl.py" && rm -f "$DIV/duplexctl.py.bak"
# the fixture edit itself must be PROVEN (a silent no-op turned this suite red only in CI)
grep -q 'tier-R' "$DIV/duplexctl.py" || { echo "FATAL: divergent fixture edit did not apply"; exit 1; }
export FAKE_PROVIDER_LOG="$SANDBOX/rv-div-r.log"
out="$(bash "$DIV/agentctl" start codex rvWr "$WT" --goal "$SANDBOX/goal.md" --review --no-preflight 2>&1)"; rc=$?
chk_eq "divergent fixture: review start rc0" 0 "$rc"
chk_contains "divergent fixture: review flag reaches the wire frame" '"sandbox":"tier-R"' \
  "$(start_frame "$SANDBOX/rv-div-r.log")"
bash "$DIV/agentctl" stop rvWr >/dev/null 2>&1
export FAKE_PROVIDER_LOG="$SANDBOX/rv-div-d.log"
out="$(bash "$DIV/agentctl" start codex rvWd "$WT" --goal "$SANDBOX/goal.md" --no-preflight 2>&1)"; rc=$?
chk_eq "divergent fixture: default start rc0" 0 "$rc"
chk_contains "divergent fixture: default frame stays on the default tier" '"sandbox":"tier-D"' \
  "$(start_frame "$SANDBOX/rv-div-d.log")"
bash "$DIV/agentctl" stop rvWd >/dev/null 2>&1

# Both refusals are PARAMETER-surface refusals, so they own nothing. The self-proving check is
# that the same session name starts clean immediately afterwards: a leftover fifo or meta file
# would refuse it (the mkfifo claim is the collision detector).
out="$(bash "$AGENTCTL" start codex rvX "$WT" --goal "$SANDBOX/goal.md" --review \
       --resume-thread old-thread-9 2>&1)"; rc=$?
chk_eq "--review with --resume-thread refused rc1" 1 "$rc"
chk_contains "the refusal says resume carries no sandbox" "thread/resume carries only the threadId" "$out"
chk_eq "that refusal owns no lane state" "" \
  "$(ls "$WATCH_RUN_DIR" 2>/dev/null | grep '^rvX\.' | tr '\n' ' ')"
out="$(bash "$AGENTCTL" start codex rvX "$WT" --goal "$SANDBOX/goal.md" --review 2>&1)"; rc=$?
chk_eq "the same name starts clean right after the refusal" 0 "$rc"
bash "$AGENTCTL" stop rvX >/dev/null 2>&1
# omp/claude forward unrecognized start args to the engine binary VERBATIM, so a non-codex
# --review has to be refused here — "the engine will reject it" is not a refusal.
out="$(bash "$AGENTCTL" start omp rvO "$WT" --goal "$SANDBOX/goal.md" --review 2>&1)"; rc=$?
chk_eq "--review on a provider with no sandbox tier refused rc1" 1 "$rc"
chk_contains "the refusal names the missing tier" "declares none" "$out"
chk_eq "and it owns no lane state either" "" \
  "$(ls "$WATCH_RUN_DIR" 2>/dev/null | grep '^rvO\.' | tr '\n' ' ')"

# The deliverable fence: review artifacts written into unrelated trees outlive worktree
# cleanup as orphans, and the exit-6 near-miss scan walks cwd only — refused before the
# lane owns anything.
out="$(bash "$AGENTCTL" start codex rvG1 "$WT" --goal "$SANDBOX/goal.md" --review \
       --deliverable "$SANDBOX/outside.md" 2>&1)"; rc=$?
chk_eq "review + absolute glob OUTSIDE cwd refused" 1 "$rc"
chk_contains "the refusal names the boundary" "must live INSIDE its session cwd" "$out"
chk_eq "the deliverable refusal owns no lane state" "" \
  "$(ls "$WATCH_RUN_DIR" 2>/dev/null | grep '^rvG1\.' | tr '\n' ' ')"
out="$(bash "$AGENTCTL" start codex rvG2 "$WT" --goal "$SANDBOX/goal.md" --review \
       --deliverable "$WTP/REVIEW.md" 2>&1)"; rc=$?
chk_eq "review + absolute glob INSIDE cwd accepted" 0 "$rc"
bash "$AGENTCTL" stop rvG2 >/dev/null 2>&1
out="$(bash "$AGENTCTL" start codex rvG3 "$WT" --goal "$SANDBOX/goal.md" --review \
       --deliverable 'REVIEW-*.md' 2>&1)"; rc=$?
chk_eq "review + relative glob accepted (resolved against cwd by construction)" 0 "$rc"
bash "$AGENTCTL" stop rvG3 >/dev/null 2>&1
# path COMPONENT, not string prefix: a sibling spelled like the cwd must not read as inside it
mkdir -p "${WTP}-2"
out="$(bash "$AGENTCTL" start codex rvG4 "$WT" --goal "$SANDBOX/goal.md" --review \
       --deliverable "${WTP}-2/x.md" 2>&1)"; rc=$?
chk_eq "sibling sharing the cwd's string prefix refused" 1 "$rc"
# a `..` component is refused outright — nothing is resolved, because nothing exists yet
out="$(bash "$AGENTCTL" start codex rvG5 "$WT" --goal "$SANDBOX/goal.md" --review \
       --deliverable "$WTP/../escape.md" 2>&1)"; rc=$?
chk_eq "'..' component refused without resolving it" 1 "$rc"
# R1 B1: the ORIGINAL contract assumed a relative glob "cannot escape because it is resolved
# against cwd". False for `..` — duplexctl joins it onto the cwd and it lands one level up. Both
# of these were rc=0 (accepted, lane state created) before the fix.
out="$(bash "$AGENTCTL" start codex rvE1 "$WT" --goal "$SANDBOX/goal.md" --review \
       --deliverable "../outside-review.md" 2>&1)"; rc=$?
chk_eq "RELATIVE '..' glob refused (a relative glob is not automatically safe)" 1 "$rc"
chk_eq "the relative-escape refusal owns no lane state" "" \
  "$(ls "$WATCH_RUN_DIR" 2>/dev/null | grep '^rvE1\.' | tr '\n' ' ')"
# R1 B1 second half: a symlink INSIDE cwd whose target is outside it. Lexical comparison called
# this inside the cwd; the write would have landed outside the workspace. The deepest EXISTING
# ancestor is resolved physically (`cd … && pwd -P`, no realpath(1) — macOS has no `-m`).
mkdir -p "$SANDBOX/rv-escape"
ln -s ../rv-escape "$WT/rvlink"
out="$(bash "$AGENTCTL" start codex rvE2 "$WT" --goal "$SANDBOX/goal.md" --review \
       --deliverable "$WTP/rvlink/result.md" 2>&1)"; rc=$?
chk_eq "absolute path through a cwd-internal symlink pointing OUT refused" 1 "$rc"
out="$(bash "$AGENTCTL" start codex rvE3 "$WT" --goal "$SANDBOX/goal.md" --review \
       --deliverable "rvlink/result.md" 2>&1)"; rc=$?
chk_eq "and the same escape spelled relatively refused too" 1 "$rc"
# PAIRED GREEN: a symlink that stays inside the cwd is still a legal target — the gate resolves
# links, it does not ban them.
mkdir -p "$WT/rvinside"
ln -s rvinside "$WT/rvin"
out="$(bash "$AGENTCTL" start codex rvE4 "$WT" --goal "$SANDBOX/goal.md" --review \
       --deliverable "$WTP/rvin/result.md" 2>&1)"; rc=$?
chk_eq "a symlink resolving INSIDE cwd is accepted" 0 "$rc"
bash "$AGENTCTL" stop rvE4 >/dev/null 2>&1
# a deep glob whose intermediate dirs do not exist yet resolves to the deepest EXISTING
# ancestor — the cwd itself — so it passes; the target need not exist
out="$(bash "$AGENTCTL" start codex rvE5 "$WT" --goal "$SANDBOX/goal.md" --review \
       --deliverable "docs/orchestration/REVIEW.md" 2>&1)"; rc=$?
chk_eq "a not-yet-existing subpath inside cwd is accepted" 0 "$rc"
bash "$AGENTCTL" stop rvE5 >/dev/null 2>&1

# R1 M2: meta is one key=value per line, so a newline in a param-plane value injects meta KEYS.
# `artifact-*.md\nreview=1` minted a review seat on a session that never asked for one.
# Refused, not encoded.
out="$(bash "$AGENTCTL" start codex rvI1 "$WT" --goal "$SANDBOX/goal.md" \
       --deliverable "$(printf 'artifact-*.md\nreview=1')" 2>&1)"; rc=$?
chk_eq "newline in --deliverable refused" 1 "$rc"
chk_contains "the refusal names the injection" "would inject meta KEYS" "$out"
chk_eq "the injection attempt owns no lane state" "" \
  "$(ls "$WATCH_RUN_DIR" 2>/dev/null | grep '^rvI1\.' | tr '\n' ' ')"
# the same file format, the same hole: every param-plane value that reaches meta is checked
out="$(bash "$AGENTCTL" start codex rvI2 "$WT" --goal "$SANDBOX/goal.md" \
       --model "$(printf 'gpt-fake\nreview=1')" 2>&1)"; rc=$?
chk_eq "newline in --model refused too" 1 "$rc"
# and on the steer surface, where duplexctl's meta_update writes the same file
out="$(bash "$AGENTCTL" start codex rvI3 "$WT" --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
chk_eq "clean session for the steer injection probe started" 0 "$rc"
out="$(bash "$AGENTCTL" steer rvI3 -m "x" -d "$(printf 'a.md\nreview=1')" 2>&1)"; rc=$?
chk_eq "newline in steer -d refused" 1 "$rc"
chk_eq "and no review marker reached the meta" "" \
  "$(sed -n 's/^review=//p' "$WATCH_RUN_DIR/rvI3.duplex.meta")"
bash "$AGENTCTL" stop rvI3 >/dev/null 2>&1
# R2 F3: `--cwd` reaches the SAME line-oriented meta (`printf 'engine=%s\ncwd=%s\n'`) and was
# missing from the checked enumeration, so a directory whose name legitimately contains a
# newline injected `review=1` and re-pinned the codex sandbox tier without `--review`.
BADCWD="$SANDBOX/$(printf 'wtx\nreview=1')"
mkdir -p "$BADCWD" "$SANDBOX/wtx"
out="$(bash "$AGENTCTL" start codex rvC1 "$BADCWD" --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
chk_eq "newline in the session cwd refused" 1 "$rc"
chk_contains "the cwd refusal names the injection" "would inject meta KEYS" "$out"
chk_eq "the cwd injection owns no lane state" "" \
  "$(ls "$WATCH_RUN_DIR" 2>/dev/null | grep '^rvC1\.' | tr '\n' ' ')"
# and the same directory is fine once it has no newline: the gate judges the VALUE, not the dir
out="$(bash "$AGENTCTL" start codex rvC2 "$SANDBOX/wtx" --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
chk_eq "the newline-free sibling directory still starts" 0 "$rc"
bash "$AGENTCTL" stop rvC2 >/dev/null 2>&1
# the ENGINE-controlled route into meta: thread/start's threadId never passes the parameter
# surface at all, so meta_update itself is the backstop. A newline there must fail the handshake
# closed rather than write extra keys.
export FAKE_CODEX_THREAD_ID="$(printf 'thread-9\nreview=1')"
out="$(bash "$AGENTCTL" start codex rvC3 "$WT" --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
chk_eq "an engine-supplied threadId with a newline fails the start" 1 "$rc"
chk_eq "and no meta survives it" 0 \
  "$([ -e "$WATCH_RUN_DIR/rvC3.duplex.meta" ] && echo 1 || echo 0)"
unset FAKE_CODEX_THREAD_ID
# PAIRED GREEN: the same knob with a legal id still completes the handshake
export FAKE_CODEX_THREAD_ID=thread-legal
out="$(bash "$AGENTCTL" start codex rvC4 "$WT" --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
chk_eq "a legal engine-supplied threadId still starts" 0 "$rc"
chk_eq "and lands in meta" thread-legal "$(sed -n 's/^thread=//p' "$WATCH_RUN_DIR/rvC4.duplex.meta")"
bash "$AGENTCTL" stop rvC4 >/dev/null 2>&1
unset FAKE_CODEX_THREAD_ID

# R2 F4: the root-directory edge of the containment comparison. `cwd + "/"` is `//` at the root,
# which no real path starts with, so cwd=/ refused its own descendants. Driven through the
# `check-params` verb because no lane session can be rooted at `/`.
cp_rc() { python3 "$AW_DIR/duplexctl.py" --run-dir "$WATCH_RUN_DIR" check-params "$@" \
            >/dev/null 2>&1; echo $?; }
chk_eq "F4 cwd=/ accepts a descendant" 0 \
  "$(cp_rc --gate start --cwd / --review --deliverable /tmp/result.md)"
chk_eq "F4 '--deliverable /' is a directory, not a deliverable: refused" 1 \
  "$(cp_rc --gate start --cwd / --review --deliverable /)"
chk_eq "F4 a trailing slash is refused for the same reason" 1 \
  "$(cp_rc --gate start --cwd "$WTP" --review --deliverable "$WTP/")"
chk_eq "F4 cwd=/ still refuses a '..' escape" 1 \
  "$(cp_rc --gate start --cwd / --review --deliverable ../x.md)"


# R1 B3: an older SIX-field provider row must not hand the resume flag over AS the review tier.
# `${var#*|}` returns the string unchanged when no delimiter is left, so `--review` used to be
# ACCEPTED against a producer that never promised a tier. The AGENTCTL_PYTHON seam (a documented
# knob) intercepts only `providers --shell` and drops the 7th field; everything else is real.
cat > "$BIN/py-6field" <<'SIXEOF'
#!/usr/bin/env bash
for a in "$@"; do [ "$a" = providers ] && { python3 "$@" | sed 's/|[^|]*$//'; exit $?; }; done
exec python3 "$@"
SIXEOF
chmod +x "$BIN/py-6field"
chk_eq "the seam really produces a six-field codex row" 6 \
  "$("$BIN/py-6field" "$AW_DIR/duplexctl.py" providers --shell \
     | grep '^codex|' | awk -F'|' '{print NF}')"
out="$(AGENTCTL_PYTHON="$BIN/py-6field" bash "$AGENTCTL" start codex rvB3 "$WT" \
       --goal "$SANDBOX/goal.md" --review 2>&1)"; rc=$?
chk_eq "--review against a six-field row refused rc1" 1 "$rc"
chk_contains "the refusal names the missing tier, not the resume flag" "declares none" "$out"
chk_not_contains "and never echoes the resume flag as a sandbox tier" "sandbox=--resume-thread" "$out"
chk_eq "the degraded-row refusal owns no lane state" "" \
  "$(ls "$WATCH_RUN_DIR" 2>/dev/null | grep '^rvB3\.' | tr '\n' ' ')"
# PAIRED GREEN: the same start against the REAL seven-field row still succeeds
out="$(bash "$AGENTCTL" start codex rvB3 "$WT" --goal "$SANDBOX/goal.md" --review 2>&1)"; rc=$?
chk_eq "the real seven-field row still accepts --review" 0 "$rc"
bash "$AGENTCTL" stop rvB3 >/dev/null 2>&1

# NEGATIVE CONTROL: the fence belongs to the review SEAT alone. The execution seat
# legitimately delivers outside cwd (build outputs) — this goes red if the gate leaks.
out="$(bash "$AGENTCTL" start codex rvG6 "$WT" --goal "$SANDBOX/goal.md" \
       --deliverable "$SANDBOX/outside.md" 2>&1)"; rc=$?
chk_eq "default tier + cwd-external glob still allowed" 0 "$rc"
bash "$AGENTCTL" stop rvG6 >/dev/null 2>&1

# `steer -d` moves the freshness target, so it must clear the SAME fence: otherwise a session
# that opened compliant is walked out of its fence by one steer.
out="$(bash "$AGENTCTL" start codex rvS "$WT" --goal "$SANDBOX/goal.md" --review \
       --deliverable REVIEW.md 2>&1)"; rc=$?
chk_eq "review session for the steer gate started" 0 "$rc"
out="$(bash "$AGENTCTL" steer rvS -m "move it out" -d "$SANDBOX/outside.md" 2>&1)"; rc=$?
chk_eq "review steer -d outside cwd refused" 1 "$rc"
chk_eq "and the deliverable did NOT move" "REVIEW.md" \
  "$(sed -n 's/^deliverable=//p' "$WATCH_RUN_DIR/rvS.duplex.meta")"
# the paired green: the same steer with an in-cwd target lands (idle turn required — codex has
# no queue, so wait for the goal turn's terminal first)
for _ in 1 2 3 4 5 6 7 8 9 10; do
  grep -q 'turn/completed' "$WATCH_RUN_DIR/rvS.duplex.events.jsonl" 2>/dev/null && break
  /bin/sleep 0.2
done
out="$(bash "$AGENTCTL" steer rvS -m "move it in" -d "$WTP/REVIEW2.md" 2>&1)"; rc=$?
chk_eq "review steer -d inside cwd accepted" 0 "$rc"
chk_eq "and the deliverable moved" "$WTP/REVIEW2.md" \
  "$(sed -n 's/^deliverable=//p' "$WATCH_RUN_DIR/rvS.duplex.meta")"
bash "$AGENTCTL" stop rvS >/dev/null 2>&1

echo "== review-loop budget rides the duplex lane (all engines) =="
export FAKE_PROVIDER_LOG="$SANDBOX/budget.log"
out="$(bash "$AGENTCTL" start codex cxR "$WT" --goal "$SANDBOX/goal.md" --workflow review-loop --max-rounds 2 2>&1)"; rc=$?
chk_eq "review-loop start rc0 (round 1)" 0 "$rc"
chk_eq "budget persisted in duplex meta" 2 "$(sed -n 's/^max_rounds=//p' "$WATCH_RUN_DIR/cxR.duplex.meta")"
for _ in 1 2 3 4 5 6 7 8 9 10; do
  grep -q 'turn/completed' "$WATCH_RUN_DIR/cxR.duplex.events.jsonl" 2>/dev/null && break
  /bin/sleep 0.2
done
out="$(bash "$AGENTCTL" steer cxR -m "round two please" 2>&1)"; rc=$?
chk_eq "round 2 steer rc0" 0 "$rc"
for _ in 1 2 3 4 5 6 7 8 9 10; do
  [ "$(grep -c 'turn/completed' "$WATCH_RUN_DIR/cxR.duplex.events.jsonl" 2>/dev/null)" -ge 2 ] && break
  /bin/sleep 0.2
done
out="$(bash "$AGENTCTL" steer cxR -m "SHIP-BLOCKING: real issue remains" 2>&1)"; rc=$?
chk_eq "round 3 beyond budget → BUDGET-EXHAUSTED 9" 9 "$rc"
chk_contains "budget verdict names max-rounds" "max-rounds=2" "$out"
bash "$AGENTCTL" stop cxR >/dev/null 2>&1
# lease: with budget 3, round 3 continuation demands SHIP-BLOCKING
out="$(bash "$AGENTCTL" start codex cxL "$WT" --goal "$SANDBOX/goal.md" --workflow review-loop --max-rounds 3 2>&1)"
for _ in 1 2 3 4 5 6 7 8 9 10; do
  grep -q 'turn/completed' "$WATCH_RUN_DIR/cxL.duplex.events.jsonl" 2>/dev/null && break
  /bin/sleep 0.2
done
bash "$AGENTCTL" steer cxL -m "round two" >/dev/null 2>&1
for _ in 1 2 3 4 5 6 7 8 9 10; do
  [ "$(grep -c 'turn/completed' "$WATCH_RUN_DIR/cxL.duplex.events.jsonl" 2>/dev/null)" -ge 2 ] && break
  /bin/sleep 0.2
done
out="$(bash "$AGENTCTL" steer cxL -m "no lease here" 2>&1)"; rc=$?
chk_eq "round 3 without lease refused" 1 "$rc"
chk_contains "lease error names SHIP-BLOCKING" "SHIP-BLOCKING" "$out"
out="$(bash "$AGENTCTL" steer cxL -m "SHIP-BLOCKING: verified regression" 2>&1)"; rc=$?
chk_eq "round 3 with lease rc0" 0 "$rc"
bash "$AGENTCTL" stop cxL >/dev/null 2>&1

# damage: renaming the codex session after BUDGET-EXHAUSTED used to reset the review-loop counter
# on the same branch and let a review ratchet run unbounded R3/R4 sessions without SHIP-BLOCKING.
BR_REPO="$SANDBOX/br-cap-repo"
mkdir -p "$BR_REPO"
git -C "$BR_REPO" init -q -b feat/cap-one
git -C "$BR_REPO" config user.email "t@example.invalid"
git -C "$BR_REPO" config user.name "t"
echo "hi" > "$BR_REPO/f.txt"
git -C "$BR_REPO" add f.txt && git -C "$BR_REPO" commit -q -m "init"
cat > "$SANDBOX/br-goal-plain.md" <<'EOF'
# Review brief without lease
Review this branch.
EOF
cat > "$SANDBOX/br-goal-lease.md" <<'EOF'
# Review brief with lease
SHIP-BLOCKING: verified regression on main path
EOF
out="$(bash "$AGENTCTL" start codex brR1 "$BR_REPO" --goal "$SANDBOX/br-goal-plain.md" --no-preflight --workflow review-loop --max-rounds 2 2>&1)"; rc=$?
chk_eq "branch-cap: 1st review-loop session on branch rc0" 0 "$rc"
bash "$AGENTCTL" stop brR1 >/dev/null 2>&1
out="$(bash "$AGENTCTL" start codex brR2 "$BR_REPO" --goal "$SANDBOX/br-goal-plain.md" --no-preflight --workflow review-loop --max-rounds 2 2>&1)"; rc=$?
chk_eq "branch-cap: 2nd session under new name on same branch without lease refused rc1" 1 "$rc"
chk_contains "branch-cap: refusal names branch-review-cap" "branch-review-cap" "$out"
chk_contains "branch-cap: refusal names SHIP-BLOCKING" "SHIP-BLOCKING" "$out"
chk_eq "branch-cap: refused start leaves no meta residue" 0 "$([ -e "$WATCH_RUN_DIR/brR2.duplex.meta" ] && echo 1 || echo 0)"
out="$(bash "$AGENTCTL" start codex brR2 "$BR_REPO" --goal "$SANDBOX/br-goal-lease.md" --no-preflight --workflow review-loop --max-rounds 2 2>&1)"; rc=$?
chk_eq "branch-cap: 2nd session on same branch WITH SHIP-BLOCKING lease rc0" 0 "$rc"
bash "$AGENTCTL" stop brR2 >/dev/null 2>&1
git -C "$BR_REPO" checkout -q -b feat/cap-two
out="$(bash "$AGENTCTL" start codex brR3 "$BR_REPO" --goal "$SANDBOX/br-goal-plain.md" --no-preflight --workflow review-loop --max-rounds 2 2>&1)"; rc=$?
chk_eq "branch-cap: fresh branch resets cap (rc0 without lease)" 0 "$rc"
bash "$AGENTCTL" stop brR3 >/dev/null 2>&1

unset FAKE_PROVIDER_LOG
sweep_fakes; sandbox_clean

echo "== 1.6.0 runtime: preflight default / EXIT tail / watcher-absence note =="
sandbox_new; install_running_tmux
WT="$SANDBOX/wtn"; mkdir -p "$WT"
export AGENTCTL_BIN_CLAUDE="$FIX/fake_claude_duplex.py"
export AGENTCTL_BIN_CODEX="$FIX/fake_codex_duplex.py"
bare="$SANDBOX/bare.md"; printf 'mechanical rename, nothing to falsify\n' > "$bare"
declared="$SANDBOX/declared.md"
printf 'risky direction\nPreflight: ls duplex-fixtures => 5 fake engines on disk\n' > "$declared"

# preflight is ON by default (1.6.0 flip): opt-in-by-memory is what kept failing
out="$(bash "$AGENTCTL" start claude pfA "$WT" --goal "$bare" 2>&1)"; rc=$?
chk_eq "undeclared goal refused by default" 1 "$rc"
chk_contains "refusal names the preflight contract" "preflight gate" "$out"
chk_contains "refusal points at the explicit exemption" "--no-preflight" "$out"
chk_eq "refused start launched no engine" 0 "$([ -e "$FAKE_TMUX_STATE/pfA.pid" ] && echo 1 || echo 0)"
chk_eq "refused start left no lane state" 0 "$([ -e "$WATCH_RUN_DIR/pfA.duplex.meta" ] && echo 1 || echo 0)"
out="$(bash "$AGENTCTL" start claude pfB "$WT" --goal "$bare" --no-preflight 2>&1)"; rc=$?
chk_eq "--no-preflight exempts the same goal" 0 "$rc"
bash "$AGENTCTL" stop pfB >/dev/null 2>&1
out="$(bash "$AGENTCTL" start claude pfC "$WT" --goal "$declared" 2>&1)"; rc=$?
chk_eq "resolved declaration passes the default gate" 0 "$rc"
bash "$AGENTCTL" stop pfC >/dev/null 2>&1
# legacy spelling stays accepted as a no-op — codex REFUSES unrecognized argv, so rc0
# proves the parser consumed the flag instead of leaking it into engine args
out="$(bash "$AGENTCTL" start codex pfL "$WT" --goal "$declared" --require-preflight 2>&1)"; rc=$?
chk_eq "legacy --require-preflight accepted, never leaked to engine argv" 0 "$rc"
bash "$AGENTCTL" stop pfL >/dev/null 2>&1

# gate never opens: turn 1 hangs before ANY output → a durably RUNNING session
export FAKE_CLAUDE_GATE="$SANDBOX/nw-gate"
bash "$AGENTCTL" start claude nwR "$WT" --goal "$declared" >/dev/null 2>&1
/bin/sleep 0.3
out="$(bash "$AGENTCTL" status nwR 2>&1)"; rc=$?
chk_eq "gated engine → RUNNING 10" 10 "$rc"
chk_eq "RUNNING leaves no terminal marker" 0 "$([ -e "$WATCH_RUN_DIR/nwR.terminal.json" ] && echo 1 || echo 0)"
out="$(AGENT_WATCH_MAX_POLLS=2 AGENT_WATCH_SILENT_POLLS=99 bash "$AGENTCTL" watch nwR 2>&1)"; rc=$?
chk_eq "bounded poll exhausted → exit 7" 7 "$rc"
chk_eq "watch TIMEOUT ends with a machine-readable tail" "EXIT=7" "$(printf '%s\n' "$out" | tail -1)"
chk_contains "typed TIMEOUT line survives beside the tail" "=== [nwR] WATCH TIMEOUT" "$out"
chk_eq "watch removes its own pid file on exit" 0 "$([ -e "$WATCH_RUN_DIR/nwR.duplex.watch.pid" ] && echo 1 || echo 0)"

# RUNNING + nobody watching = the omission a guard reminder caught 4x in one day
out="$(bash "$AGENTCTL" status nwR 2>&1)"; rc=$?
chk_eq "no-watcher note leaves the verdict at RUNNING 10" 10 "$rc"
chk_contains "typed RUNNING line still printed" "RUNNING:" "$out"
chk_contains "absent watcher → note prompts to arm one" "no watcher armed" "$out"
chk_contains "note carries the ready-to-run command" "agentctl watch nwR" "$out"
printf '%s\n' "$$" > "$WATCH_RUN_DIR/nwR.duplex.watch.pid"   # live pid = this test shell
out="$(bash "$AGENTCTL" status nwR 2>&1)"; rc=$?
chk_eq "live watcher: verdict still RUNNING 10" 10 "$rc"
chk_not_contains "live watcher silences the note" "no watcher armed" "$out"
/bin/sleep 5 & dead=$!; kill -9 "$dead" 2>/dev/null; wait "$dead" 2>/dev/null
printf '%s\n' "$dead" > "$WATCH_RUN_DIR/nwR.duplex.watch.pid"   # stale: file in, process gone
out="$(bash "$AGENTCTL" status nwR 2>&1)"; rc=$?
chk_eq "stale watcher pid: verdict still RUNNING 10" 10 "$rc"
chk_contains "stale watcher pid still warns (noisy beats missed)" "no watcher armed" "$out"
: > "$FAKE_CLAUDE_GATE"   # release the turn: terminal states carry no note
for _ in 1 2 3 4 5 6 7 8 9 10; do
  grep -q '"type":"result"' "$WATCH_RUN_DIR/nwR.duplex.events.jsonl" 2>/dev/null && break
  /bin/sleep 0.2
done
out="$(bash "$AGENTCTL" status nwR 2>&1)"; rc=$?
chk_eq "released gate → DONE 0" 0 "$rc"
chk_not_contains "terminal verdict carries no watcher note" "no watcher armed" "$out"
chk_eq "undeclared deliverable: one-shot status leaves no durable marker (F6)" 0 "$([ -e "$WATCH_RUN_DIR/nwR.terminal.json" ] && echo 1 || echo 0)"
out="$(AGENT_WATCH_POLL_SECS=1 AGENT_WATCH_MAX_POLLS=6 bash "$AGENTCTL" watch nwR 2>&1)"; rc=$?
chk_eq "watch reaches stable DONE" 0 "$rc"
chk_eq "watch 2-stable read drops the marker even undeclared" 1 "$([ -s "$WATCH_RUN_DIR/nwR.terminal.json" ] && echo 1 || echo 0)"
chk_contains "marker records rc0" '"rc": 0' "$(cat "$WATCH_RUN_DIR/nwR.terminal.json" 2>/dev/null)"
bash "$AGENTCTL" stop nwR >/dev/null 2>&1
chk_eq "stop removes the watcher pid file" 0 "$([ -e "$WATCH_RUN_DIR/nwR.duplex.watch.pid" ] && echo 1 || echo 0)"
chk_eq "stop removes the terminal marker" 0 "$([ -e "$WATCH_RUN_DIR/nwR.terminal.json" ] && echo 1 || echo 0)"

# marker lifecycle (review F1/F3): declared deliverable + quoted glob → durable, parseable, round-scoped
FAKE_PROVIDER_LOG="$SANDBOX/dmS.log" \
bash "$AGENTCTL" start claude dmS "$WT" --goal "$declared" --deliverable 'dm-"q"-*.md' >/dev/null 2>&1
for _ in 1 2 3 4 5 6 7 8 9 10; do grep -q '"type":"result"' "$WATCH_RUN_DIR/dmS.duplex.events.jsonl" 2>/dev/null && break; /bin/sleep 0.2; done
# with-deliverable start: the file-delivery sentence must survive into the ENGINE-received
# frame through the PRODUCTION call point (review R2 M1 — helper-only tests missed the wire)
chk_contains "declared-deliverable prompt frame carries file contract" "chat output is not delivery" "$(cat "$SANDBOX/dmS.log")"
: > "$WT/dm-\"q\"-1.md"
out="$(bash "$AGENTCTL" status dmS 2>&1)"; rc=$?
chk_eq "declared+fresh deliverable → DONE 0" 0 "$rc"
chk_eq "declared deliverable: status persists the marker" 1 "$([ -s "$WATCH_RUN_DIR/dmS.terminal.json" ] && echo 1 || echo 0)"
chk_eq "quoted glob still yields valid marker JSON (F3)" 0 "$(python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$WATCH_RUN_DIR/dmS.terminal.json" >/dev/null 2>&1; echo $?)"
bash "$AGENTCTL" steer dmS -m "round two" >/dev/null 2>&1
chk_eq "steer opens a new round and clears the marker (F1)" 0 "$([ -e "$WATCH_RUN_DIR/dmS.terminal.json" ] && echo 1 || echo 0)"
# steer -d moves the freshness target WITHOUT re-sending the footer — the runtime must say
# so to the operator at the decision point (review R3: the boundary lived in a helper
# comment no CLI operator ever meets)
sderr="$(bash "$AGENTCTL" steer dmS -m "write into the new file" -d 'moved-*.md' 2>&1 >/dev/null)"
chk_contains "steer -d surfaces the no-refooter boundary to the operator" "does NOT re-send the footer" "$sderr"
chk_contains "steer -d note names the new target" "moved-*.md" "$sderr"
chk_eq "steer -d really moved the meta target" "moved-*.md" "$(sed -n 's/^deliverable=//p' "$WATCH_RUN_DIR/dmS.duplex.meta" | tail -1)"
bash "$AGENTCTL" stop dmS >/dev/null 2>&1

# stale same-name marker: start claims the name and clears prior-life residue (F1)
printf '{"rc":0,"stale":true}\n' > "$WATCH_RUN_DIR/stM.terminal.json"
bash "$AGENTCTL" start claude stM "$WT" --goal "$declared" >/dev/null 2>&1
chk_eq "start clears a stale same-name marker (F1)" 0 "$([ -e "$WATCH_RUN_DIR/stM.terminal.json" ] && echo 1 || echo 0)"
bash "$AGENTCTL" stop stM >/dev/null 2>&1
printf '{"rc":0}\n' > "$WATCH_RUN_DIR/orx.terminal.json"
: > "$WATCH_RUN_DIR/orx.duplex.prompt"
out="$(bash "$AGENTCTL" stop orx 2>&1)"
chk_contains "none-branch stop sweeps residue" "orphan session residue" "$out"
chk_eq "none-branch stop clears the marker too (F1)" 0 "$([ -e "$WATCH_RUN_DIR/orx.terminal.json" ] && echo 1 || echo 0)"

# tombstone rotation must never destroy forensics on a failed append (F4)
printf 'engine=claude\ncwd=%s\n' "$WT" > "$WATCH_RUN_DIR/fbT.duplex.meta"
printf '{"event":"watcher-killed"}\n' > "$WATCH_RUN_DIR/fbT.watch.tombstone.jsonl"
mkdir -p "$WATCH_RUN_DIR/fbT.watch.tombstone.jsonl.consumed"
bash "$AGENTCTL" stop fbT >/dev/null 2>&1
chk_eq "failed rotation keeps the tombstone (F4)" 1 "$([ -f "$WATCH_RUN_DIR/fbT.watch.tombstone.jsonl" ] && echo 1 || echo 0)"
rm -rf "$WATCH_RUN_DIR/fbT.watch.tombstone.jsonl.consumed" "$WATCH_RUN_DIR/fbT.watch.tombstone.jsonl"
unset FAKE_CLAUDE_GATE
sweep_fakes; sandbox_clean

echo "== watcher tombstone: external TERM is attributable, trap is prompt =="
sandbox_new; install_running_tmux
WT="$SANDBOX/wtt"; mkdir -p "$WT"
export AGENTCTL_BIN_CLAUDE="$FIX/fake_claude_duplex.py"
tgoal="$SANDBOX/tg.md"; printf 'g\nPreflight: ls duplex-fixtures => 5 fake engines on disk\n' > "$tgoal"
export FAKE_CLAUDE_GATE="$SANDBOX/tw-gate"     # never released: durably RUNNING session
bash "$AGENTCTL" start claude twR "$WT" --goal "$tgoal" >/dev/null 2>&1
AGENT_WATCH_POLL_SECS=15 bash "$AGENTCTL" watch twR > "$SANDBOX/tw.log" 2>&1 &
WP=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -e "$WATCH_RUN_DIR/twR.duplex.watch.pid" ] && break; /bin/sleep 0.2; done
kill -TERM "$WP"
# promptness IS the contract: bare foreground sleep defers the trap up to POLL seconds
# (probed 14s) and the tombstone loses the race against a TERM→KILL grace window
tries=0
while kill -0 "$WP" 2>/dev/null; do
  tries=$((tries+1)); [ "$tries" -ge 30 ] && break; /bin/sleep 0.1
done
chk_eq "TERM'd watcher exits within ~3s (interruptible wait)" 0 "$(kill -0 "$WP" 2>/dev/null && echo 1 || echo 0)"
wait "$WP" 2>/dev/null; rc=$?
chk_eq "TERM'd watcher exit code 143" 143 "$rc"
TS="$WATCH_RUN_DIR/twR.watch.tombstone.jsonl"
chk_eq "tombstone file written" 1 "$([ -s "$TS" ] && echo 1 || echo 0)"
chk_contains "tombstone records the signal" '"signal":"TERM"' "$(cat "$TS" 2>/dev/null)"
chk_contains "tombstone records the arming parent" '"ppid":' "$(cat "$TS" 2>/dev/null)"
chk_eq "pid file cleaned on TERM (no stale window)" 0 "$([ -e "$WATCH_RUN_DIR/twR.duplex.watch.pid" ] && echo 1 || echo 0)"

# the killed-notification can die with the host: status must surface the unresolved death
out="$(bash "$AGENTCTL" status twR 2>&1)"; rc=$?
chk_eq "dead-watcher status verdict stays RUNNING 10" 10 "$rc"
chk_contains "status surfaces the unresolved death" "previous watcher killed externally" "$out"
chk_contains "attribution carries the tombstone record" '"signal":"TERM"' "$out"
chk_contains "death note keeps the semantic warning" "killed ≠ worker dead" "$out"

# arming supersedes the prior death: watch rotates the tombstone into .consumed
AGENT_WATCH_POLL_SECS=15 bash "$AGENTCTL" watch twR > "$SANDBOX/tw2.log" 2>&1 &
WP3=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -e "$WATCH_RUN_DIR/twR.duplex.watch.pid" ] && break; /bin/sleep 0.2; done
chk_eq "arming rotates the tombstone away" 0 "$([ -e "$WATCH_RUN_DIR/twR.watch.tombstone.jsonl" ] && echo 1 || echo 0)"
chk_eq "consumed forensics preserved" 1 "$([ -s "$WATCH_RUN_DIR/twR.watch.tombstone.jsonl.consumed" ] && echo 1 || echo 0)"
kill -9 "$WP3" 2>/dev/null; wait "$WP3" 2>/dev/null   # KILL: untrappable — no fresh tombstone
rm -f "$WATCH_RUN_DIR/twR.duplex.watch.pid"           # KILL also skips the EXIT trap
out="$(bash "$AGENTCTL" status twR 2>&1)"
chk_contains "no active tombstone → plain no-watcher note" "no watcher armed" "$out"
chk_not_contains "consumed death is never re-reported" "previous watcher killed externally" "$out"

bash "$AGENTCTL" start claude twS "$WT" --goal "$tgoal" >/dev/null 2>&1
AGENT_WATCH_POLL_SECS=15 bash "$AGENTCTL" watch twS > "$SANDBOX/tws.log" 2>&1 &
WP2=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -e "$WATCH_RUN_DIR/twS.duplex.watch.pid" ] && break; /bin/sleep 0.2; done
kill -TERM "$WP2"; wait "$WP2" 2>/dev/null
bash "$AGENTCTL" stop twS >/dev/null 2>&1
chk_eq "stop consumes the tombstone (same-name restart safe)" 0 "$([ -e "$WATCH_RUN_DIR/twS.watch.tombstone.jsonl" ] && echo 1 || echo 0)"
bash "$AGENTCTL" stop twR >/dev/null 2>&1
unset FAKE_CLAUDE_GATE
sweep_fakes; sandbox_clean

echo "== watch vs classify timeout: single 8 does not fell the watcher =="
sandbox_new; install_running_tmux
WT8="$SANDBOX/wt8"; mkdir -p "$WT8" "$SANDBOX/bin8"
ln -s /usr/bin/true "$SANDBOX/bin8/tmux"   # hand-built session: liveness probe must pass so classify reaches the lock
printf 'engine=omp\ncwd=%s\n' "$WT8" > "$WATCH_RUN_DIR/tmoS.duplex.meta"
: > "$WATCH_RUN_DIR/tmoS.duplex.events.jsonl"; : > "$WATCH_RUN_DIR/tmoS.duplex.stderr.log"
# classify refuses a session with no established identity the same way it refuses a corrupt
# one (WS1), so a hand-built session has to arm a record before the lock contention matters
python3 "$AW_DIR/duplexctl.py" --run-dir "$WATCH_RUN_DIR" identity start tmoS >/dev/null 2>&1
python3 - "$WATCH_RUN_DIR/tmoS.duplex.wlock" "$SANDBOX/held8" <<'EOF' &
import fcntl, sys, time
with open(sys.argv[1], "a") as fh:
    fcntl.flock(fh, fcntl.LOCK_EX)
    open(sys.argv[2], "w").close()
    time.sleep(30)
EOF
H8=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -e "$SANDBOX/held8" ] && break; /bin/sleep 0.2; done
t0=$(date +%s)
out="$(PATH="$SANDBOX/bin8:$PATH" AGENT_WATCH_STATUS_TIMEOUT=1 AGENT_WATCH_POLL_SECS=1 AGENT_WATCH_MAX_POLLS=5 bash "$AGENTCTL" watch tmoS 2>&1)"; rc=$?
el=$(( $(date +%s) - t0 ))
chk_eq "two consecutive classify timeouts → watch exits 8" 8 "$rc"
chk_eq "machine tail is EXIT=8" "EXIT=8" "$(printf '%s\n' "$out" | tail -1)"
chk_eq "did not fall on the first 8 (>=2 polls elapsed)" 1 "$([ "$el" -ge 2 ] && echo 1 || echo 0)"
kill "$H8" 2>/dev/null; wait "$H8" 2>/dev/null
bash "$AGENTCTL" stop tmoS >/dev/null 2>&1
sweep_fakes; sandbox_clean

echo "== guard: TaskStop deny covers wrong-premise motive =="
TID="agdx$$"
TDIR="/tmp/claude-agdxtest/$$/x/tasks"; mkdir -p "$TDIR"; printf 'alive\n' > "$TDIR/$TID.output"
out="$(printf '{"hook_event_name":"PreToolUse","tool_name":"TaskStop","tool_input":{"task_id":"%s"}}' "$TID" \
      | python3 "$GUARD" 2>&1)"; rc=$?
chk_eq "fresh transcript → deny rc2" 2 "$rc"
chk_contains "deny names the wrong-premise motive" "premise is wrong" "$out"
chk_contains "deny keeps the doc pointer" "Read: cto-orchestration" "$out"
rm -rf "/tmp/claude-agdxtest/$$" "/tmp/cto-allow-kill-$TID"

echo "== idle-marks: episode = steer count; DONE resets; stop cleans (helper white-box) =="
# White-box by SANCTION (cto-docs-contract allowlist, 2026-08-17): the helpers are pure file
# arithmetic; their CLI-black-box path needs an engine emulator answering get_state — negative
# leverage for a hint line. Live two-idle fire is e2e-tier. Only these two helpers may be
# consumed here; anything else from duplexctl is still the manifest gate's business.
sandbox_new
imk_py(){ AW_DIR="$AW_DIR" WATCH_RUN_DIR="$WATCH_RUN_DIR" python3 - "$1" <<'EOF'
import importlib.util, os, sys, types
spec = importlib.util.spec_from_file_location(
    "duplexctl", os.environ["AW_DIR"] + "/duplexctl.py")
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
sess = types.SimpleNamespace(run=os.environ["WATCH_RUN_DIR"], name="imk")
if sys.argv[1] == "count":
    print(m._idle_mark_and_count(sess))
else:
    m._idle_marks_reset(sess); print("ok")
EOF
}
chk_eq "first idle episode counts 1" 1 "$(imk_py count)"
chk_eq "re-poll of the same episode still 1" 1 "$(imk_py count)"
printf '{"ts":1,"offset":10}\n' >> "$WATCH_RUN_DIR/imk.duplex.sent-journal"
chk_eq "after a steer the next idle is episode 2" 2 "$(imk_py count)"
chk_eq "reset clears" "ok" "$(imk_py reset)"
chk_eq "post-DONE idle starts over at 1" 1 "$(imk_py count)"
# review repros (2026-08-17 B1) as standing assertions:
printf '\xff\n' >> "$WATCH_RUN_DIR/imk.duplex.sent-journal"   # undecodable journal byte
chk_eq "undecodable journal byte never crashes the counter" 2 "$(imk_py count)"
# read-only dir: reset's R-sentinel append still works on the existing writable file, and a
# fresh idle after that DONE reads 1 — a stale pre-reset mark must never fabricate episode 2
chmod 0555 "$WATCH_RUN_DIR"
chk_eq "reset survives an unlink-denied dir (sentinel append)" "ok" "$(imk_py reset)"
chk_eq "post-reset idle in read-only dir is episode 1 again" 1 "$(imk_py count)"
chmod 0755 "$WATCH_RUN_DIR"
# unpersistable marks (missing dir) → fail-closed to 1, never a memory-fabricated 2
IMGONE="$SANDBOX/gone-run"; WATCH_RUN_DIR_SAVE="$WATCH_RUN_DIR"
WATCH_RUN_DIR="$IMGONE"
chk_eq "unpersistable episode reads fail-closed 1" 1 "$(imk_py count)"
WATCH_RUN_DIR="$WATCH_RUN_DIR_SAVE"
# stop teardown removes the sidecar so a reclaimed session name cannot inherit stale marks
chk_contains "idle-marks is in the stop removal set" "duplex.idle-marks" "$(grep -A2 '_STOP_KEPT = ' "$AW_DIR/watchctl.py")"
# hint carries the path-first guidance (review M2: prefix pin alone let the new half vanish)
chk_contains "idle hint keeps path-first guidance" "check the path first" "$(grep -B2 -A4 '2nd+ idle episode this session' "$AW_DIR/duplexctl.py")"

echo "== footer deliverable sentence: injected ONLY when a deliverable was declared =="
FGATE="$SANDBOX/fgate"; mkdir -p "$FGATE"
sed -n '/^append_footer()/,/^}/p' "$AGENTCTL" > "$FGATE/fn.sh"
printf ': > "$1"\nappend_footer "$1" "/abs/wt" "/abs/stamp.txt" "%s"\n' 'out-*.md' >> "$FGATE/fn.sh"
bash "$FGATE/fn.sh" "$FGATE/with.txt"
# generic sentence, no glob (R2: a start-time glob lies once `steer -d` moves the target)
chk_contains "with-deliverable footer states chat is not delivery" "chat output is not delivery" "$(cat "$FGATE/with.txt")"
chk_not_contains "footer never embeds the mutable glob" "out-*.md" "$(cat "$FGATE/with.txt")"
sed -n '/^append_footer()/,/^}/p' "$AGENTCTL" > "$FGATE/fn2.sh"
printf ': > "$1"\nappend_footer "$1" "/abs/wt" "/abs/stamp.txt" ""\n' >> "$FGATE/fn2.sh"
bash "$FGATE/fn2.sh" "$FGATE/without.txt"
chk_not_contains "no-deliverable footer carries NO false file contract" "deliverable file" "$(cat "$FGATE/without.txt")"
chk_contains "no-deliverable footer keeps the base second line" "further instructions may arrive" "$(cat "$FGATE/without.txt")"
# the hint text must live in the LIVE-idle verdict block (source pin; anchored BEFORE the
# verdict print where the hint is assembled)
chk_contains "hint wired on live-idle verdict" "2nd+ idle episode this session" "$(grep -B14 "IDLE-NO-DELIVERABLE: engine idle but" "$AW_DIR/duplexctl.py")"

echo "== steer semantics: ONE verb that delivers ASAP, ONE escalation that interrupts =="
# The field disease this section defends against (2026-08-28, downstream seat): with a
# three-verb steer (queue / --now / --replace) a 35-60min turn swallowed the operator's
# newest ruling — the flag that would have made it land mid-turn was forgotten twice in one
# night, so the engine executed a decision the batch had already overtaken. Contract now:
# the DEFAULT delivers as soon as the engine allows and nobody opts into that.
sweep_fakes; sandbox_new; install_running_tmux
WT="$SANDBOX/wts"; mkdir -p "$WT"
printf 'do the steer thing\nPreflight: ls duplex-fixtures => 5 fake engines on disk\n' > "$SANDBOX/goal.md"
export AGENTCTL_BIN_OMP="$FIX/fake_omp_duplex.py"
export AGENTCTL_BIN_CLAUDE="$FIX/fake_claude_duplex.py"
# the live turn state the selector reads, as a FILE: the engine is already up by then
export FAKE_OMP_STATE_FILE="$SANDBOX/omp.state"
export FAKE_PROVIDER_LOG="$SANDBOX/sv-omp.log"
rm -f "$FAKE_OMP_STATE_FILE"
bash "$AGENTCTL" start omp svA "$WT" --goal "$SANDBOX/goal.md" >/dev/null 2>&1

# ① IDLE session: default steer delivers the next-turn frame, without waiting for execution.
: > "$SANDBOX/sv-omp.log"
out="$(bash "$AGENTCTL" steer svA -m "first ruling" 2>&1)"; rc=$?
chk_eq "① idle default steer rc0 — next-turn delivery while idle is not a degradation" 0 "$rc"
chk_not_contains "① and no typed boundary verdict is published" "DELIVERED-NEXT-TURN" "$out"
chk_contains "① it used the next-turn route" '"type":"prompt"' "$(cat "$SANDBOX/sv-omp.log")"
chk_eq "① and never the mid-turn route" 0 "$(grep -c '"type":"steer"' "$SANDBOX/sv-omp.log")"

# ② RUNNING turn: the SAME verb now reaches INSIDE it (this is the whole point of the batch)
printf 'streaming' > "$FAKE_OMP_STATE_FILE"
: > "$SANDBOX/sv-omp.log"
out="$(bash "$AGENTCTL" steer svA -m "supersede the first ruling" 2>&1)"; rc=$?
chk_eq "② mid-turn default steer rc0" 0 "$rc"
chk_not_contains "② a steer that REACHED the turn publishes no boundary verdict" \
  "DELIVERED-NEXT-TURN" "$out"
chk_contains "② the same verb reached inside the running turn" '"type":"steer"' \
  "$(cat "$SANDBOX/sv-omp.log")"
chk_eq "② and did NOT fall back to the queue route" 0 \
  "$(grep -c '"type":"prompt"' "$SANDBOX/sv-omp.log")"

# ④ the retired opt-in flag: a typed refusal that teaches the default and delivers NOTHING
: > "$SANDBOX/sv-omp.log"
out="$(bash "$AGENTCTL" steer svA -m "urgent" --now 2>&1)"; rc=$?
chk_eq "④ --now refused rc1" 1 "$rc"
chk_contains "④ the refusal names the new default" "delivers as soon as the engine allows" "$out"
chk_contains "④ and points at the escalation" "--interrupt" "$out"
chk_eq "④ nothing reached the engine" 0 "$(grep -c '"message"' "$SANDBOX/sv-omp.log")"

# ⑤ `--replace` is the retired SPELLING of --interrupt: same frame, same rc, no chatter
: > "$SANDBOX/sv-omp.log"
bash "$AGENTCTL" steer svA -m "start over, new spelling" --interrupt >/dev/null 2>&1
newf="$(grep -c '"type":"abort_and_prompt"' "$SANDBOX/sv-omp.log")"
: > "$SANDBOX/sv-omp.log"
out="$(bash "$AGENTCTL" steer svA -m "start over, old spelling" --replace 2>&1)"; rc=$?
oldf="$(grep -c '"type":"abort_and_prompt"' "$SANDBOX/sv-omp.log")"
chk_eq "⑤ --replace ≡ --interrupt: the same frame on the wire" "$newf" "$oldf"
chk_eq "⑤ the alias really is one frame, not zero" 1 "$oldf"
chk_eq "⑤ and it succeeds like the new spelling" 0 "$rc"
chk_not_contains "⑤ the alias stays silent (no deprecation noise)" "deprecat" "$out"

# ⑥ 量具坏 (the router's gauge): when the live turn state cannot be READ at all, the steer
# must still be DELIVERED by the next-turn route and say so — a lost instruction is the one
# failure worse than a late one. FAKE_OMP_BAD_STATE makes get_state answer unsuccessfully.
# svA stays up: FAKE_OMP_BAD_STATE only reaches an engine started AFTER the export
export FAKE_OMP_BAD_STATE=1 FAKE_PROVIDER_LOG="$SANDBOX/sv-blind.log"
printf 'streaming' > "$FAKE_OMP_STATE_FILE"     # would be MID-TURN if the gauge worked
bash "$AGENTCTL" start omp svB "$WT" --goal "$SANDBOX/goal.md" >/dev/null 2>&1
: > "$SANDBOX/sv-blind.log"
out="$(bash "$AGENTCTL" steer svB -m "ruling the operator must not lose" 2>&1)"; rc=$?
chk_eq "⑥ 量具坏: DELIVERED-NEXT-TURN 15 — delivered, not refused" 15 "$rc"
chk_contains "⑥ 量具坏: by the next-turn route, which always lands" '"type":"prompt"' \
  "$(cat "$SANDBOX/sv-blind.log")"
chk_eq "⑥ 量具坏: and never by the mid-turn route it could not justify" 0 \
  "$(grep -c '"type":"steer"' "$SANDBOX/sv-blind.log")"
chk_contains "⑥ 量具坏: the typed class is on stdout" "DELIVERED-NEXT-TURN" "$out"
chk_contains "⑥ 量具坏: reason says the state was undecidable" "reason=undecidable" "$out"
chk_contains "⑥ 量具坏: and the detail names the measurement that failed" "get_state" "$out"
bash "$AGENTCTL" stop svB >/dev/null 2>&1
unset FAKE_OMP_BAD_STATE

# ⑥b 量具坏, second kind (SHIP-BLOCKING, cold review R1 §1): get_state ANSWERS, and publishes
# a NON-boolean isStreaming. Python truthiness is wrong in BOTH directions — the JSON string
# `"false"` is truthy (a dead turn read as live, so a mid-turn frame is aimed at a turn that
# already ended) and `0` is falsy (a live turn read as idle). Only `true`/`false` may decide.
for raw in '"false"' '0'; do
  s="svS$(printf '%s' "$raw" | tr -cd 'a-z0-9')"
  export FAKE_OMP_STREAM_RAW="$raw" FAKE_PROVIDER_LOG="$SANDBOX/sv-$s.log"
  printf 'streaming' > "$FAKE_OMP_STATE_FILE"   # would be MID-TURN if the gauge were readable
  bash "$AGENTCTL" start omp "$s" "$WT" --goal "$SANDBOX/goal.md" >/dev/null 2>&1
  : > "$SANDBOX/sv-$s.log"
  out="$(bash "$AGENTCTL" steer "$s" -m "ruling that must not go mid-turn" 2>&1)"; rc=$?
  chk_eq "⑥b 量具坏 isStreaming=$raw: DELIVERED-NEXT-TURN 15 — delivered, not refused" 15 "$rc"
  chk_contains "⑥b 量具坏 isStreaming=$raw: by the next-turn route, which always lands" \
    '"type":"prompt"' "$(cat "$SANDBOX/sv-$s.log")"
  chk_eq "⑥b DAMAGE ORACLE isStreaming=$raw: a non-boolean never buys the mid-turn route" 0 \
    "$(grep -c '"type":"steer"' "$SANDBOX/sv-$s.log")"
  chk_contains "⑥b 量具坏 isStreaming=$raw: the typed class is on stdout" \
    "DELIVERED-NEXT-TURN" "$out"
  chk_contains "⑥b 量具坏 isStreaming=$raw: reason says the state was undecidable" \
    "reason=undecidable" "$out"
  chk_not_contains "⑥b 量具坏 isStreaming=$raw: NOT a missing-capability degradation" \
    "reason=capability" "$out"
  chk_contains "⑥b 量具坏 isStreaming=$raw: and WHICH flag broke the gauge" "isStreaming" "$out"
  chk_contains "⑥b 量具坏 isStreaming=$raw: named as broken, never as idle" "gauge broken" "$out"
  # the PROJECTOR takes the same road: a reading it does not have keeps the session
  # non-terminal, exactly like an unanswered get_state — it must never fall through to IDLE
  rc="$(bash "$AGENTCTL" status "$s" >/dev/null 2>&1; echo $?)"
  chk_eq "⑥b 量具坏 isStreaming=$raw: status stays RUNNING 10, never DONE" 10 "$rc"
  bash "$AGENTCTL" stop "$s" >/dev/null 2>&1
done
unset FAKE_OMP_STREAM_RAW
# PAIRED GREEN: the knob is not what makes it undecidable — a REAL JSON boolean decides, and
# `false` decides IDLE (so the queue half is chosen on a MEASUREMENT, not on a refusal)
export FAKE_OMP_STREAM_RAW='false' FAKE_PROVIDER_LOG="$SANDBOX/sv-bool.log"
printf 'streaming' > "$FAKE_OMP_STATE_FILE"
bash "$AGENTCTL" start omp svBool "$WT" --goal "$SANDBOX/goal.md" >/dev/null 2>&1
: > "$SANDBOX/sv-bool.log"
out="$(bash "$AGENTCTL" steer svBool -m "decided idle" 2>&1)"; rc=$?
chk_eq "⑥b PAIRED GREEN: a real JSON false steers rc0 — a MEASUREMENT, not a refusal" 0 "$rc"
chk_contains "⑥b PAIRED GREEN: by the next-turn route" '"type":"prompt"' \
  "$(cat "$SANDBOX/sv-bool.log")"
chk_not_contains "⑥b PAIRED GREEN: and publishes no typed boundary verdict at all" \
  "DELIVERED-NEXT-TURN" "$out"
bash "$AGENTCTL" stop svBool >/dev/null 2>&1
unset FAKE_OMP_STREAM_RAW

# ⑦ 量具坏 (codex's gauge, cold review R1 §1 NON-BLOCKING): the events stream IS codex's
# turn-state protocol truth. An unparseable stream was folded into an empty frame list and
# read as a KNOWN-IDLE engine: the same safe route, but a gauge failure published as a
# measurement. It must now say undecidable out loud and name the stream that failed.
export AGENTCTL_BIN_CODEX="$FIX/fake_codex_duplex.py"
export FAKE_PROVIDER_LOG="$SANDBOX/sv-cx.log"
bash "$AGENTCTL" start codex svC "$WT" --goal "$SANDBOX/goal.md" >/dev/null 2>&1
chk_eq "⑦ the codex goal turn reached its boundary before the stream is damaged" 1 \
  "$(seen "$WATCH_RUN_DIR/svC.duplex.events.jsonl" '"method":"turn/completed"')"
printf 'THIS IS NOT JSON AT ALL\n' >> "$WATCH_RUN_DIR/svC.duplex.events.jsonl"
: > "$SANDBOX/sv-cx.log"
out="$(bash "$AGENTCTL" steer svC -m "ruling the operator must not lose" 2>&1)"; rc=$?
chk_eq "⑦ 量具坏: DELIVERED-NEXT-TURN 15 — delivered, not refused" 15 "$rc"
chk_contains "⑦ 量具坏: by the next-turn route, which always lands" '"method":"turn/start"' \
  "$(cat "$SANDBOX/sv-cx.log")"
chk_contains "⑦ 量具坏: the typed class is on stdout" "DELIVERED-NEXT-TURN" "$out"
chk_contains "⑦ 量具坏: reason says the state was undecidable" "reason=undecidable" "$out"
chk_contains "⑦ 量具坏: and WHICH gauge failed — never a bare 'idle'" \
  "events stream unparseable" "$out"
bash "$AGENTCTL" stop svC >/dev/null 2>&1

# ⑧ 量具坏 + --interrupt — SHIP-BLOCKING through R3, semantics REVERSED in R4. An
# UNJUDGEABLE turn state licenses NO interrupt frame at all: codex `turn/interrupt`
# REQUIRES turnId (TurnInterruptParams, app-server v0.144.5/v0.147.0), so R3's
# threadId-only handshake was a frame the real engine rejects — it passed only because the
# fixture auto-filled the id. The honest answer is a typed refusal BEFORE the wire: no
# frame, no rotation, and a sentence carrying 病名 + 正路 + Read 指针.
cx_attempt() { # $1 session — the active attemptId, "" when there is no record
  python3 -c '
import json, sys
try:
    v = json.load(open(sys.argv[1])).get("attemptId")
except Exception:
    v = None
print("" if v is None else v)' "$WATCH_RUN_DIR/$1.identity.d/active.json"
}
export FAKE_CODEX_GATE="$SANDBOX/cx-intr-gate"
export FAKE_PROVIDER_LOG="$SANDBOX/sv-cxi.log"
bash "$AGENTCTL" start codex svI "$WT" --goal "$SANDBOX/goal.md" >/dev/null 2>&1
/bin/sleep 0.3
rc="$(bash "$AGENTCTL" status svI >/dev/null 2>&1; echo $?)"
chk_eq "⑧ the gated goal turn really is still RUNNING when the gauge breaks" 10 "$rc"
printf 'THIS IS NOT JSON AT ALL\n' >> "$WATCH_RUN_DIR/svI.duplex.events.jsonl"
: > "$SANDBOX/sv-cxi.log"
A_BEFORE="$(cx_attempt svI)"
chk_eq "⑧ PAIRED GREEN: there IS an attempt record to lose" 1 \
  "$([ -n "$A_BEFORE" ] && echo 1 || echo 0)"
out="$(bash "$AGENTCTL" steer svI -m "start over" --interrupt 2>&1)"; rc=$?
chk_eq "⑧ 量具坏 over an ACTIVE turn: the undecidable state is a typed refusal (rc2)" 2 "$rc"
chk_eq "⑧ DAMAGE ORACLE: NO interrupt frame — the engine can only reject a turnId-less one" 0 \
  "$(grep -c '"method":"turn/interrupt"' "$SANDBOX/sv-cxi.log")"
chk_eq "⑧ DAMAGE ORACLE: and no replacement turn either" 0 \
  "$(grep -c '"method":"turn/start"' "$SANDBOX/sv-cxi.log")"
chk_eq "⑧ DAMAGE ORACLE: the attempt did NOT rotate — supervision of the live attempt survives" \
  "$A_BEFORE" "$(cx_attempt svI)"
chk_contains "⑧ 病名: the refusal names the id it cannot get" "needs the running turn's id" "$out"
chk_contains "⑧ 病名: and WHICH gauge failed — never a bare 'idle'" \
  "events stream unparseable" "$out"
chk_contains "⑧ 正路 a: repair or clear the stream, then re-run" "re-run --interrupt" "$out"
chk_contains "⑧ 正路 b: or stop and resume" "restart with resume args" "$out"
chk_contains "⑧ Read 指针: the operator is pointed at the damaged stream" \
  "svI.duplex.events.jsonl" "$out"
chk_contains "⑧ and it says outright that nothing was sent" "nothing was sent" "$out"
: > "$FAKE_CODEX_GATE"
bash "$AGENTCTL" stop svI >/dev/null 2>&1
unset FAKE_CODEX_GATE

# ⑧b INPUT-COLLAPSE ORACLE: the SAME broken gauge on a genuinely IDLE engine. Since R4 the
# refusal happens BEFORE the wire, so agentctl no longer has the engine's answer to tell
# these two apart — with the gauge broken, "turn still running" (⑧) and "engine idle" (⑧b)
# are literally the same input, and the two cases must therefore be the same shape. That is
# the point of keeping ⑧b: it proves the refusal is NOT conditional on liveness, and that
# the idle side rotates nothing either. R3 sent a threadId-only handshake here and read the
# engine's rejection as the verdict; that frame is malformed under TurnInterruptParams, so
# the operator was shown an engine-voiced error for what is really their own broken gauge.
export FAKE_PROVIDER_LOG="$SANDBOX/sv-cxj.log"
bash "$AGENTCTL" start codex svJ "$WT" --goal "$SANDBOX/goal.md" >/dev/null 2>&1
chk_eq "⑧b the goal turn reached its boundary — the engine really is idle" 1 \
  "$(seen "$WATCH_RUN_DIR/svJ.duplex.events.jsonl" '"method":"turn/completed"')"
printf 'THIS IS NOT JSON AT ALL\n' >> "$WATCH_RUN_DIR/svJ.duplex.events.jsonl"
: > "$SANDBOX/sv-cxj.log"
B_BEFORE="$(cx_attempt svJ)"
chk_eq "⑧b PAIRED GREEN: there IS an attempt record to lose" 1 \
  "$([ -n "$B_BEFORE" ] && echo 1 || echo 0)"
out="$(bash "$AGENTCTL" steer svJ -m "start over" --interrupt 2>&1)"; rc=$?
chk_eq "⑧b an undecidable state over a REAL idle engine is the same typed refusal (rc2)" 2 "$rc"
chk_eq "⑧b INPUT-COLLAPSE: no interrupt frame here either — liveness cannot be a condition" 0 \
  "$(grep -c '"method":"turn/interrupt"' "$SANDBOX/sv-cxj.log")"
chk_eq "⑧b DAMAGE ORACLE: no replacement turn was ever sent" 0 \
  "$(grep -c '"method":"turn/start"' "$SANDBOX/sv-cxj.log")"
chk_eq "⑧b and the attempt did NOT rotate under a refusal" "$B_BEFORE" "$(cx_attempt svJ)"
chk_contains "⑧b the sentence blames the GAUGE, never the engine" \
  "the events gauge cannot supply it" "$out"
chk_not_contains "⑧b DAMAGE ORACLE: never an engine-voiced verdict for our own broken gauge" \
  "not accepted" "$out"
bash "$AGENTCTL" stop svJ >/dev/null 2>&1
# PAIRED GREEN: an intact stream is a real reading, so nothing is announced as undecidable
export FAKE_PROVIDER_LOG="$SANDBOX/sv-cx2.log"
bash "$AGENTCTL" start codex svD "$WT" --goal "$SANDBOX/goal.md" >/dev/null 2>&1
chk_eq "⑦ PAIRED GREEN: the goal turn completed on the clean lane too" 1 \
  "$(seen "$WATCH_RUN_DIR/svD.duplex.events.jsonl" '"method":"turn/completed"')"
out="$(bash "$AGENTCTL" steer svD -m "clean-stream ruling" 2>&1)"; rc=$?
chk_eq "⑦ PAIRED GREEN: a readable stream steers rc0" 0 "$rc"
chk_not_contains "⑦ PAIRED GREEN: and publishes no typed boundary verdict" \
  "DELIVERED-NEXT-TURN" "$out"
bash "$AGENTCTL" stop svD >/dev/null 2>&1
export FAKE_PROVIDER_LOG="$SANDBOX/sv-omp.log"

# ③ QUEUE VISIBILITY: the engine reports only a DEPTH (`queued=6` was a black box), so the
# lane keeps the record and status lists exactly that many entries, newest last.
printf 'streaming' > "$FAKE_OMP_STATE_FILE"
out="$(bash "$AGENTCTL" status svA 2>&1)"; rc=$?
chk_eq "③ PAIRED GREEN: streaming with an empty queue is still RUNNING 10" 10 "$rc"
chk_eq "③ PAIRED GREEN: a depth of 0 lists nothing at all" 0 \
  "$(printf '%s\n' "$out" | grep -c '^queued: ')"
# C17 (2026-09-28): this cell used to assert `progress=unknown` + no `last_progress_at`, which
# held ONLY because the omp lane had no tool-frame vocabulary — $WT is not a git repo and this
# fake tmux exports no PANE_PID, so with `tools` [n/a] the union had ZERO judged sources. omp
# counts its own tool frames now, so this session HAS a judged source and owes a reading, not
# an admission. The blind-union contract itself is unchanged and is asserted for omp on a
# genuinely blind union (non-repo cwd AND an unreadable stream) in prog-omp-broken-gauge below,
# and for claude in agentctl-supervised-watch.test.sh M16 NB3.3.
chk_contains "③ the omp union has a judged source, so it publishes a reading" \
  "last_progress_at=" "$out"
chk_not_contains "③ and no longer admits an unmeasured union" "progress=unknown" "$out"
bash "$AGENTCTL" stop svA >/dev/null 2>&1
export FAKE_OMP_QUEUED=2 FAKE_PROVIDER_LOG="$SANDBOX/sv-q.log"
# Synthetic depth: idle probes select `prompt`, the route that can queue if the engine is busy.
rm -f "$FAKE_OMP_STATE_FILE"
bash "$AGENTCTL" start omp svQ "$WT" --goal "$SANDBOX/goal.md" >/dev/null 2>&1
# a long MULTI-LINE steer first (it ages out of the listing): the log must keep a bounded
# single-line head, never the body — the events stream is where full frames live
printf 'ancient ruling with a very long first line %s\nsecond line of the same steer\n' \
  "$(python3 -c 'print("x" * 200)')" > "$SANDBOX/long-steer.txt"
bash "$AGENTCTL" steer svQ -f "$SANDBOX/long-steer.txt" >/dev/null 2>&1
bash "$AGENTCTL" steer svQ -m "older ruling: use plan A" >/dev/null 2>&1
bash "$AGENTCTL" steer svQ -m "newer ruling: plan A is dead, do B" >/dev/null 2>&1
out="$(bash "$AGENTCTL" status svQ 2>&1)"; rc=$?
chk_eq "③ queued messages keep the session non-terminal (RUNNING 10)" 10 "$rc"
chk_contains "③ status still reports the engine's own depth" "queued=2" "$out"
chk_eq "③ exactly queue-depth entries are listed (the older ones age out)" 2 \
  "$(printf '%s\n' "$out" | grep -c '^queued: ')"
chk_contains "③ the OLDER of the two is visible by its first line" "older ruling: use plan A" "$out"
chk_contains "③ and the NEWER one too" "newer ruling: plan A is dead" "$out"
chk_contains "③ each entry names the QUEUE route it was delivered by" "steer:prompt" "$out"
chk_eq "③ every logged line has one bounded head, never a body" "ok" \
  "$(python3 -c '
import json, sys
recs = [json.loads(l) for l in open(sys.argv[1], encoding="utf-8") if l.strip()]
bad = [r for r in recs
       if len(r["head"].encode("utf-8")) > 80 or "\n" in r["head"] or not r["mode"]]
print("ok" if recs and not bad else "BAD:%s/%s" % (len(bad), len(recs)))' \
    "$WATCH_RUN_DIR/svQ.steer-log.jsonl")"
chk_eq "③ one line per delivered steer, and the goal delivery is not one" 3 \
  "$(grep -c . "$WATCH_RUN_DIR/svQ.steer-log.jsonl")"

# ③b MIXED ROUTE (SHIP-BLOCKING, cold review R1 §4): steer-log records EVERY delivery on the
# lane, but a MID-TURN steer never entered the queue. Tailing the raw log by the engine's
# depth therefore listed that mid-turn frame AS a queued item and pushed the real queued
# ruling out of the window — `queued=2` showed one message the engine was not holding and hid
# one it was. The listing filters on the DECLARED queue route now, not on the verb.
printf 'streaming' > "$FAKE_OMP_STATE_FILE"       # the next steer goes MID-TURN
out="$(bash "$AGENTCTL" steer svQ -m "mid-turn A never entered the queue" 2>&1)"; rc=$?
chk_eq "③b the mid-turn steer itself succeeded (rc0)" 0 "$rc"
chk_contains "③b and really used the mid-turn route" '"type":"steer"' "$(cat "$SANDBOX/sv-q.log")"
chk_contains "③b the lane still RECORDS it — every delivery is logged, queued or not" \
  '"mode":"steer:steer"' "$(cat "$WATCH_RUN_DIR/svQ.steer-log.jsonl")"
chk_eq "③b one line per delivered steer, the mid-turn one included" 4 \
  "$(grep -c . "$WATCH_RUN_DIR/svQ.steer-log.jsonl")"
out="$(bash "$AGENTCTL" status svQ 2>&1)"; rc=$?
chk_eq "③b the session is still RUNNING 10" 10 "$rc"
chk_contains "③b and still reports the engine's own depth" "queued=2" "$out"
chk_eq "③b DAMAGE ORACLE: a mid-turn delivery is NOT a queued item" 0 \
  "$(printf '%s\n' "$out" | grep -c 'mid-turn A never entered the queue')"
chk_contains "③b PAIRED GREEN: the real queued ruling it used to hide is listed again" \
  "older ruling: use plan A" "$out"
chk_contains "③b together with the newest queued one" "newer ruling: plan A is dead" "$out"
chk_eq "③b still exactly queue-depth entries" 2 \
  "$(printf '%s\n' "$out" | grep -c '^queued: ')"
chk_eq "③b and EVERY listed entry names the queue route" 2 \
  "$(printf '%s\n' "$out" | grep -c '^queued: .*steer:prompt')"
rm -f "$FAKE_OMP_STATE_FILE"
# 量具坏 (the listing's gauge): with the record gone the depth is still real, so the listing
# must say it cannot answer and point at the raw stream — silence would read as "queue empty"
rm -f "$WATCH_RUN_DIR/svQ.steer-log.jsonl"
out="$(bash "$AGENTCTL" status svQ 2>&1)"; rc=$?
chk_eq "③ 量具坏: a missing delivery record does not change the typed state" 10 "$rc"
chk_contains "③ 量具坏: the listing admits it has no record" "no delivery record" "$out"
chk_contains "③ 量具坏: and still reports the depth it could not explain" "queued=2" "$out"
chk_eq "③ 量具坏: and lists nothing it cannot substantiate" 0 \
  "$(printf '%s\n' "$out" | grep -c '^queued: ')"
bash "$AGENTCTL" stop svQ >/dev/null 2>&1
chk_eq "③ stop removes the delivery log with the rest of the control state" 0 \
  "$([ -e "$WATCH_RUN_DIR/svQ.steer-log.jsonl" ] && echo 1 || echo 0)"
unset FAKE_OMP_QUEUED FAKE_OMP_STATE_FILE FAKE_PROVIDER_LOG
sweep_fakes; sandbox_clean

# ── prog-omp-tool-frames: the omp lane counts its OWN tool frames ─────────────────────────
# Field motive (2026-09-28, downstream seat): an omp seat wrote its deliverable OUTSIDE its
# cwd and called tools for 30+ minutes. The repo source was silent, the pane source cannot see
# subprocesses that live between two sampling points, and `tools` was not read at ALL — the
# counter returned None on the claim that an omp stream carries lane protocol only. The lane
# published four false 14s that day, one of them after the receipt already said DONE, and the
# reason word said `tools-silent` about a source nobody had looked at. A live stream carries
# `tool_execution_start` / `tool_execution_end` pairs, so the source is real and is now judged.
#
# C17 — assertions RETIRED here, each encoding the behaviour this batch changes:
#   old "prog-doc-omp-unchanged: [$s] the tools source never voted" (tools_j == false)
#     → new "prog-pos-omp-tool-frames-count: the tools source really VOTED" (tools_j == true)
#     it pinned `omp_tool_events` returning None, which is exactly the defect.
#   old "both streams reach the SAME typed exit" / "the SAME sub-reason word"
#     → new: the self-observing stream and the working stream now reach DIFFERENT verdicts
#     (14 vs withheld) — the old pair asserted indistinguishability, i.e. blindness.
#   old "the shared verdict really is the frozen one (14)" for the WORKING stream
#     → new "prog-pos-omp-tool-frames-count": a working omp seat is NOT frozen.
#   old "and tools is never named as a broken gauge" — KEPT in spirit and re-asserted below:
#     a readable stream with no countable frame is tools-silent, never unknown-source.
# A live engine is required throughout: classify's omp projector asks the ENGINE for its turn
# state, so these cases cannot be hand-seeded the way the claude/codex ones in
# agentctl-supervised-watch.test.sh are.
sandbox_new; install_running_tmux
WT="$SANDBOX/wt"; mkdir -p "$WT"
printf 'investigate the thing\nPreflight: ls duplex-fixtures => 5 fake engines on disk\n' \
  > "$SANDBOX/goal.md"
export AGENTCTL_BIN_OMP="$FIX/fake_omp_duplex.py"
export FAKE_OMP_STATE_FILE="$SANDBOX/omp-state"
printf 'streaming' > "$FAKE_OMP_STATE_FILE"       # RUNNING, so the progress union is consulted
OMPREPO="$SANDBOX/omprepo"; mkdir -p "$OMPREPO"   # a repo, so the REPO source can be judged
git -C "$OMPREPO" init -q 2>/dev/null
git -C "$OMPREPO" -c user.email=t@t -c user.name=t commit -q --allow-empty -m base 2>/dev/null
omp_progress() { AGENT_WATCH_PROGRESS_MINS=0.01 bash "$AGENTCTL" status "$1" 2>&1; }
omp_start() { bash "$AGENTCTL" start omp "$1" "${2:-$OMPREPO}" --goal "$SANDBOX/goal.md" \
                >/dev/null 2>&1; }
omp_tool_j() { python3 -c '
import json, sys
try:
    print(json.dumps(json.load(open(sys.argv[1])).get("tools_j")))
except Exception:
    print("")' "$WATCH_RUN_DIR/$1.duplex.progress"; }
omp_starts() { grep -c '"type":"tool_execution_start"' \
                 "$WATCH_RUN_DIR/$1.duplex.events.jsonl" 2>/dev/null || echo 0; }

# ── ① prog-pos-omp-tool-frames-count (KNOWN POSITIVE): repo silent + tools moving ──────────
# The switch file makes the fake engine emit one synthetic start/end pair per get_state; the
# damage oracle is deleting it, which is a seat that stopped running tools.
export FAKE_OMP_TOOL_FRAMES="$SANDBOX/omp-tool-switch"
printf 'pytest -q tests/unit -k progress\n' > "$FAKE_OMP_TOOL_FRAMES"
omp_start pgOMPWORK
rc="$(omp_progress pgOMPWORK >/dev/null 2>&1; echo $?)"
# damage: a first read that already concluded would make every later assertion meaningless
chk_eq "prog-pos-omp-tool-frames-count: the first read only OPENS the window (RUNNING)" \
  10 "$rc"
/bin/sleep 1
out="$(omp_progress pgOMPWORK)"; rc=$?
# damage: the counter is blind again (None) ⇒ tools cannot vote ⇒ a working seat reads frozen
chk_eq "prog-pos-omp-tool-frames-count: a working omp seat with a frozen repo is WITHHELD" \
  10 "$rc"
# damage: the omp lane counts frames but the withheld observation is not published by name
chk_contains "prog-pos-omp-tool-frames-count: and the observation is published by name" \
  "progress_reason=repo-silent+tools-active" "$out"
# damage: `tools` recorded as unjudged ⇒ this passed on the repo/pane sources, not on tools
chk_eq "prog-pos-omp-tool-frames-count: the tools source really VOTED (was: never voted)" \
  "true" "$(omp_tool_j pgOMPWORK)"
# damage: the fixture emitted nothing and the case proved a property of an empty stream
chk_eq "prog-pos-omp-tool-frames-count: the stream really carried tool frames" 1 \
  "$([ "$(omp_starts pgOMPWORK)" -ge 2 ] && echo 1 || echo 0)"
rm -f "$FAKE_OMP_TOOL_FRAMES"                     # the seat stops running tools
/bin/sleep 1
out="$(omp_progress pgOMPWORK)"; rc=$?
# damage: tools counted something that is not a tool (a response frame, an update frame) ⇒ the
# clock would never freeze and STALLED-PROGRESS would be dead for omp
chk_eq "prog-pos-omp-tool-frames-count DAMAGE ORACLE: stop the tools and the window fires 14" \
  14 "$rc"
# damage: a judged-and-still tools source mislabelled as a broken gauge
chk_contains "prog-pos-omp-tool-frames-count: with both judged sources named still" \
  "reason=repo-silent+tools-silent" "$out"
bash "$AGENTCTL" stop pgOMPWORK >/dev/null 2>&1

# ── ② prog-neg-omp-self-observe-silent (NEGATIVE CONTROL): watching is not working ─────────
# The same frames, the same volume, the ONE difference being that the command is this lane's
# own read-only verb. Without the filter an omp seat could hold its own progress clock open
# forever by polling itself — the exact 2h03m failure the filter was built for.
printf 'agentctl status pgOMPSELF\n' > "$FAKE_OMP_TOOL_FRAMES"
omp_start pgOMPSELF
rc="$(omp_progress pgOMPSELF >/dev/null 2>&1; echo $?)"
# damage: the window never opened ⇒ the 14 below is a stale-window artefact, not the filter's verdict
chk_eq "prog-neg-omp-self-observe-silent: first read RUNNING" 10 "$rc"
/bin/sleep 1
out="$(omp_progress pgOMPSELF)"; rc=$?
# damage: the filter does not reach omp's frame shape ⇒ self-polling reads as work
chk_eq "prog-neg-omp-self-observe-silent: self-observation frames still fire 14" 14 "$rc"
# damage: an excluded frame counted as UNREADABLE instead of as nothing
chk_contains "prog-neg-omp-self-observe-silent: as tools-silent, never a broken gauge" \
  "reason=repo-silent+tools-silent" "$out"
# damage: the engine emitted no frames at all and this 14 proves nothing about the filter
chk_eq "prog-neg-omp-self-observe-silent: the excluded frames really were emitted" 1 \
  "$([ "$(omp_starts pgOMPSELF)" -ge 2 ] && echo 1 || echo 0)"
bash "$AGENTCTL" stop pgOMPSELF >/dev/null 2>&1
rm -f "$FAKE_OMP_TOOL_FRAMES"

# ── ③ prog-omp-broken-gauge: an unreadable stream is UNKNOWN, never zero and never silent ──
# Same rule the claude/codex sources already obey (M17 tools 量具坏 / 半行帧 in
# agentctl-supervised-watch.test.sh): a counter that could not read may not vote. 14 is then
# decided by the sources that COULD be judged, under the unchanged PROGRESS_QUORUM, and the
# published word says a gauge called the operator — not that the seat stood still.
omp_start pgOMPJUNK
rc="$(omp_progress pgOMPJUNK >/dev/null 2>&1; echo $?)"
# damage: the window never opened ⇒ the 14 below is a stale-window artefact, not the gauge's verdict
chk_eq "prog-omp-broken-gauge: first read RUNNING" 10 "$rc"
printf '{not json at all\n' >> "$WATCH_RUN_DIR/pgOMPJUNK.duplex.events.jsonl"
/bin/sleep 1
out="$(omp_progress pgOMPJUNK)"; rc=$?
# damage: an undecodable omp stream folded into a silent vote ⇒ the operator is told the seat
# froze when the truth is that the gauge broke
chk_eq "prog-omp-broken-gauge: one judged source + one broken gauge still concludes" 14 "$rc"
# damage: the word says tools-silent ⇒ the operator runs the stall disposition instead of fixing the gauge
chk_contains "prog-omp-broken-gauge: as unknown-source, never tools-silent" \
  "reason=unknown-source" "$out"
# damage: the reason names no cause ⇒ a junk line and an unreadable file look the same to the operator
chk_contains "prog-omp-broken-gauge: and the undecodable stream is named" "undecodable" "$out"
bash "$AGENTCTL" stop pgOMPJUNK >/dev/null 2>&1

# THE QUORUM FLOOR for omp, relocated here from the ③ queue cell (C17 above): a blind repo
# source is no longer enough to leave the union unmeasured — the stream has to be unreadable
# too. With BOTH blind and no pane_pid the union has nothing to publish, and its honest output
# is an admission with NO timestamp: the gauge's own failure moment is not when the work moved.
omp_start pgOMPBLIND "$WT"                        # $WT is not a git repo: the repo source is blind
printf '{not json at all\n' >> "$WATCH_RUN_DIR/pgOMPBLIND.duplex.events.jsonl"
out="$(omp_progress pgOMPBLIND)"; rc=$?
# damage: a fully blind union concludes 14 ⇒ a verdict with zero measurements behind it
chk_eq "prog-omp-broken-gauge: a union with nothing judged never concludes" 10 "$rc"
# damage: an unreadable omp stream folded into a judged zero ⇒ the union claims a measurement
# nobody took, and PROGRESS_QUORUM's floor stops meaning anything
chk_contains "prog-omp-broken-gauge: it ADMITS the union was unmeasured" "progress=unknown" \
  "$out"
# damage: the gauge's own failure instant published as when the work moved (cold review R1 §3)
chk_not_contains "prog-omp-broken-gauge: and fabricates no last_progress_at out of it" \
  "last_progress_at=" "$out"
bash "$AGENTCTL" stop pgOMPBLIND >/dev/null 2>&1

# The remaining shapes are read straight off the source, because an omp stream cannot hold a
# half-written line across a `status`: classify's live get_state lands a complete frame behind
# the fragment and joins it into an undecodable line, which is case ③ above. The vote itself
# is what matters, so it is asserted where it is produced.
: > "$WATCH_RUN_DIR/pgOMPPROBE.duplex.events.jsonl"
printf 'engine=omp\ncwd=%s\nround=1\n' "$OMPREPO" > "$WATCH_RUN_DIR/pgOMPPROBE.duplex.meta"
omp_source() { python3 - "$AW_DIR" "$WATCH_RUN_DIR" <<'OMPPY'
import json, sys
sys.path.insert(0, sys.argv[1])
import duplexctl as d
value, why, structural = d.tools_activity(d.Session(sys.argv[2], "pgOMPPROBE"), "omp")
print(json.dumps([value, structural, "incomplete line" in why]))
OMPPY
}
# damage: an empty-but-READABLE stream read as [n/a] or as unknown — a source that answers
# "no tool ran" must say so as a judged zero, or the window can never fire for a quiet seat
chk_eq "prog-omp-broken-gauge: a readable stream with no countable frame is a judged ZERO" \
  '["tools=0", false, false]' "$(omp_source)"
printf '{"type":"tool_execution_start","toolCallId":"t1","toolName":"read"' \
  >> "$WATCH_RUN_DIR/pgOMPPROBE.duplex.events.jsonl"
# damage: the bytes before a landing frame read as a settled total ⇒ a tool that is arriving
# right now votes silent (cold review R1 T1, now for omp too)
chk_eq "prog-omp-broken-gauge: a frame caught MID-WRITE is UNKNOWN, not zero and not [n/a]" \
  '[null, false, true]' "$(omp_source)"
printf ',"args":{}}\n' >> "$WATCH_RUN_DIR/pgOMPPROBE.duplex.events.jsonl"
# damage: a non-bash tool silently filtered ⇒ every read/grep/eval a seat runs would vanish
chk_eq "prog-omp-broken-gauge: the landed non-bash frame counts (the filter cannot judge it)" \
  '["tools=1", false, false]' "$(omp_source)"
# damage: tool_execution_update counted ⇒ ONE long tool's output stream holds the progress
# clock open forever, which is STALLED-STREAM's question, not this source's
chk_eq "prog-omp-broken-gauge: tool_execution_update is output, not a tool event" 0 \
  "$(python3 - "$AW_DIR" <<'UPPY'
import sys
sys.path.insert(0, sys.argv[1])
import duplexctl as d
print(d.omp_tool_events(None, [{"type": "tool_execution_update", "toolCallId": "t1",
                                "toolName": "bash", "delta": {}}] * 3))
UPPY
)"
unset FAKE_OMP_STATE_FILE FAKE_OMP_TOOL_FRAMES
sweep_fakes; sandbox_clean

echo "== self: a seat may not watch / steer / stop / start ITSELF =="
# Field 2026-09-02: a review seat ran `agentctl watch <itself>` inside its own turn and waited
# 2h03m for a deliverable only that turn could write. Nothing in the typed face can see it —
# status was RUNNING with live tool frames throughout — so the refusal has to be at the
# PARAMETER SURFACE, where the seat's own pane-exported session name makes the request
# recognizable. Every probe below drives a LIVE session, so a refusal cannot be confused with
# "unknown session", and the mutating verbs are checked for having changed nothing.
sandbox_new; install_running_tmux
WT="$SANDBOX/wt"; mkdir -p "$WT"
printf 'investigate the thing\nPreflight: ls duplex-fixtures => 5 fake engines on disk\n' \
  > "$SANDBOX/goal.md"
# the engine wrapper publishes the ONE variable the refusal reads, then becomes the real fake
cat > "$SANDBOX/env-dump-omp" <<EOF
#!/usr/bin/env bash
printenv AGENTCTL_SESSION > "$SANDBOX/pane-env.txt" || : > "$SANDBOX/pane-env.txt"
exec python3 "$FIX/fake_omp_duplex.py"
EOF
chmod +x "$SANDBOX/env-dump-omp"
export AGENTCTL_BIN_OMP="$SANDBOX/env-dump-omp"
export FAKE_PROVIDER_LOG="$SANDBOX/self-omp.log"
out="$(bash "$AGENTCTL" start omp slfA "$WT" --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
chk_eq "self-env-visible-in-pane: the session started" 0 "$rc"
chk_eq "self-env-visible-in-pane: the pane exports the seat's OWN session name" 1 \
  "$(seen "$SANDBOX/pane-env.txt" "slfA")"
chk_eq "self-env-visible-in-pane: and nothing else — the value IS the session name" "slfA" \
  "$(cat "$SANDBOX/pane-env.txt" 2>/dev/null)"

# ── the five refusals, each with the DENY three-piece (why / the way out / doc pointer) ─────
self_refusal() { # $1 assertion name  $2 rc  $3 output
  chk_eq "$1: refused at the parameter surface (rc 1)" 1 "$2"
  chk_contains "$1: why — the seat would wait on itself" "waits on itself deadlocks" "$3"
  chk_contains "$1: the way out — BLOCKED.md, or write the deliverable" \
    "write <cwd>/BLOCKED.md" "$3"
  chk_contains "$1: and the doc pointer" "README.md §Launch" "$3"
  chk_not_contains "$1: NOT a verdict — no EXIT= tail line" "EXIT=" "$3"
  chk_not_contains "$1: and not confused with an unknown session" "unknown session" "$3"
}
out="$(AGENTCTL_SESSION=slfA bash "$AGENTCTL" watch slfA 2>&1)"; rc=$?
self_refusal "self-pos-equal-refused-watch" "$rc" "$out"
chk_eq "self-pos-equal-refused-watch: it armed no waiter" 0 \
  "$([ -e "$WATCH_RUN_DIR/slfA.duplex.watch.pid" ] && echo 1 || echo 0)"
out="$(AGENTCTL_SESSION=slfA bash "$AGENTCTL" status slfA 2>&1)"; rc=$?
self_refusal "self-pos-equal-refused-status" "$rc" "$out"
before="$(grep -c . "$SANDBOX/self-omp.log" 2>/dev/null || echo 0)"
out="$(AGENTCTL_SESSION=slfA bash "$AGENTCTL" steer slfA -m "answer yourself" 2>&1)"; rc=$?
self_refusal "self-pos-equal-refused-steer" "$rc" "$out"
chk_eq "self-pos-equal-refused-steer: and no frame reached the engine" "$before" \
  "$(grep -c . "$SANDBOX/self-omp.log" 2>/dev/null || echo 0)"
out="$(AGENTCTL_SESSION=slfA bash "$AGENTCTL" stop slfA 2>&1)"; rc=$?
self_refusal "self-pos-equal-refused-stop" "$rc" "$out"
chk_eq "self-pos-equal-refused-stop: the session it tried to kill is untouched" 1 \
  "$([ -e "$WATCH_RUN_DIR/slfA.duplex.meta" ] && echo 1 || echo 0)"
out="$(AGENTCTL_SESSION=slfA bash "$AGENTCTL" start omp slfA "$WT" \
        --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
self_refusal "self-pos-equal-refused-start" "$rc" "$out"
chk_not_contains "self-pos-equal-refused-start: refused as SELF, before the collision check" \
  "already exists" "$out"

# ── the negatives: the refusal reads ONE variable and compares it to ONE target ──────────────
out="$(bash "$AGENTCTL" status slfA 2>&1)"; rc=$?
chk_eq "self-neg-unset-normal: with no AGENTCTL_SESSION the same command runs" 0 "$rc"
chk_not_contains "self-neg-unset-normal: and never mentions the refusal" "own session" "$out"
out="$(AGENTCTL_SESSION=some-other-seat bash "$AGENTCTL" status slfA 2>&1)"; rc=$?
chk_eq "self-neg-different-normal: another seat may observe this session" 0 "$rc"
chk_not_contains "self-neg-different-normal: no refusal for a different name" \
  "own session" "$out"
# ACCEPTED BOUNDARY, pinned so it cannot be mistaken for a security control: a seat that
# unsets the variable gets through. The refusal exists for the seat that does this BY MISTAKE.
out="$(AGENTCTL_SESSION=slfA env -u AGENTCTL_SESSION bash "$AGENTCTL" status slfA 2>&1)"; rc=$?
chk_eq "self-doc-unset-in-pane-bypasses: unsetting the variable bypasses it (accepted)" 0 "$rc"
chk_not_contains "self-doc-unset-in-pane-bypasses: no refusal once the seat hides its name" \
  "own session" "$out"
# an unparsable target is a USAGE error: nothing may be judged self on a target that was
# never read (a `[ "$S" = "$AGENTCTL_SESSION" ]` on an empty S would refuse an empty target)
out="$(AGENTCTL_SESSION=slfA bash "$AGENTCTL" watch --inline 2>&1)"; rc=$?
chk_eq "self-neg-unparseable-target-not-self: no session at all is usage (rc 1)" 1 "$rc"
chk_contains "self-neg-unparseable-target-not-self: and it says usage" "usage: agentctl" "$out"
chk_not_contains "self-neg-unparseable-target-not-self: never the self refusal" \
  "own session" "$out"
out="$(AGENTCTL_SESSION= bash "$AGENTCTL" status slfA 2>&1)"; rc=$?
chk_eq "self-neg-unparseable-target-not-self: an EMPTY variable refuses nothing" 0 "$rc"

# ── the other EIGHT cells of the 5x3 matrix, per verb, on this same live session ───────────
# Review R1 B4: `status` alone cannot show that watch/steer/stop/start keep THEIR OWN rc and
# side effects when the guard does not fire — the success faces differ (watch concludes off a
# terminal read, steer delivers a frame, stop reaps, start refuses a duplicate name). Each
# cell below asserts that verb's own behaviour, not merely the absence of the refusal text.
# steer: DELIVERY is the side effect, so the PAYLOAD in the engine's own frame log is the
# oracle (a frame count would also count the live turn-state probe this route takes first)
out="$(bash "$AGENTCTL" steer slfA -m "unset-cell ruling" 2>&1)"; rc=$?
chk_eq "self-neg-unset-steer: the steer really delivered (rc 0)" 0 "$rc"
chk_eq "self-neg-unset-steer: and its text reached the engine exactly once" 1 \
  "$(grep -c 'unset-cell ruling' "$SANDBOX/self-omp.log")"
chk_not_contains "self-neg-unset-steer: no refusal text" "own session" "$out"
out="$(AGENTCTL_SESSION=some-other-seat bash "$AGENTCTL" steer slfA -m "different-cell ruling" 2>&1)"
rc=$?
chk_eq "self-neg-different-steer: a different seat may steer this session (rc 0)" 0 "$rc"
chk_eq "self-neg-different-steer: and its text reached the engine too" 1 \
  "$(grep -c 'different-cell ruling' "$SANDBOX/self-omp.log")"
chk_not_contains "self-neg-different-steer: no refusal text" "own session" "$out"
# start: the verb's own collision semantics must be what answers, not the guard
out="$(bash "$AGENTCTL" start omp slfA "$WT" --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
chk_eq "self-neg-unset-start: a duplicate start is refused by the COLLISION check (rc 1)" 1 "$rc"
chk_contains "self-neg-unset-start: and says so in its own words" "already exists" "$out"
chk_not_contains "self-neg-unset-start: never the self refusal" "own session" "$out"
out="$(AGENTCTL_SESSION=some-other-seat bash "$AGENTCTL" start omp slfA "$WT" \
        --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
chk_eq "self-neg-different-start: same collision refusal for a different seat (rc 1)" 1 "$rc"
chk_contains "self-neg-different-start: still the collision, not the guard" "already exists" "$out"
# watch: its success face is a REAL conclusion read off the fenced record (this fake engine is
# idle with no deliverable declared, so the terminal class is DONE 0)
out="$(AGENT_WATCH_MAX_POLLS=4 AGENT_WATCH_FOLLOW_MAX=0 bash "$AGENTCTL" watch slfA 2>&1)"; rc=$?
chk_eq "self-neg-unset-watch: the waiter really waited and concluded (rc 0)" 0 "$rc"
chk_contains "self-neg-unset-watch: on a typed verdict line" "DONE" "$out"
chk_eq "self-neg-unset-watch: and the machine tail is that verdict" "EXIT=0" \
  "$(printf '%s\n' "$out" | tail -1)"
chk_not_contains "self-neg-unset-watch: no refusal text" "own session" "$out"
out="$(AGENT_WATCH_MAX_POLLS=4 AGENT_WATCH_FOLLOW_MAX=0 AGENTCTL_SESSION=some-other-seat \
        bash "$AGENTCTL" watch slfA 2>&1)"; rc=$?
chk_eq "self-neg-different-watch: another seat's waiter concludes the same way (rc 0)" 0 "$rc"
chk_eq "self-neg-different-watch: same machine tail" "EXIT=0" "$(printf '%s\n' "$out" | tail -1)"
# stop: the side effect IS the teardown, so each cell needs its own session
out="$(bash "$AGENTCTL" stop slfA 2>&1)"; rc=$?
chk_eq "self-neg-unset-stop: stop really reaped the session (rc 0)" 0 "$rc"
chk_eq "self-neg-unset-stop: and its control state is gone" 0 \
  "$([ -e "$WATCH_RUN_DIR/slfA.duplex.meta" ] && echo 1 || echo 0)"
chk_not_contains "self-neg-unset-stop: no refusal text" "own session" "$out"
bash "$AGENTCTL" start omp slfC "$WT" --goal "$SANDBOX/goal.md" >/dev/null 2>&1
chk_eq "self-neg-different-stop: (fixture) the second session is up" 1 \
  "$([ -e "$WATCH_RUN_DIR/slfC.duplex.meta" ] && echo 1 || echo 0)"
out="$(AGENTCTL_SESSION=some-other-seat bash "$AGENTCTL" stop slfC 2>&1)"; rc=$?
chk_eq "self-neg-different-stop: a different seat may stop it (rc 0)" 0 "$rc"
chk_eq "self-neg-different-stop: and its control state is gone too" 0 \
  "$([ -e "$WATCH_RUN_DIR/slfC.duplex.meta" ] && echo 1 || echo 0)"
chk_not_contains "self-neg-different-stop: no refusal text" "own session" "$out"
unset AGENTCTL_BIN_OMP FAKE_PROVIDER_LOG
sweep_fakes; sandbox_clean

echo "== start: AGENTCTL_MODEL_<ENGINE> — the default model nobody typed (2026-09-10) =="
# A dispatched seat with no --model lands on the ENGINE's own default, which on an
# orchestrator's box is the orchestrator's (expensive) model. The variable is a per-engine
# stand-in for a --model the operator would otherwise type on every start; it must take the
# SAME route as the flag, and it must never outrank one that was actually typed.
sandbox_new; install_running_tmux
WT="$SANDBOX/wtm"; mkdir -p "$WT"
printf 'pick a model\nPreflight: ls duplex-fixtures => 5 fake engines on disk\n' > "$SANDBOX/goal.md"
export AGENTCTL_BIN_CLAUDE="$FIX/fake_claude_duplex.py"
export AGENTCTL_BIN_CODEX="$FIX/fake_codex_duplex.py"
export FAKE_PROVIDER_LOG="$SANDBOX/model.log"

# ① no --model, variable set: the value travels the flag's whole route (meta + requested line)
out="$(AGENTCTL_MODEL_CLAUDE=fake-eco bash "$AGENTCTL" start claude mdA "$WT" \
       --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
chk_eq "model-default ①: start rc0" 0 "$rc"
chk_eq "model-default ①: the variable reached meta as the requested model" fake-eco \
  "$(sed -n 's/^model=//p' "$WATCH_RUN_DIR/mdA.duplex.meta")"
chk_contains "model-default ①: the requested line names the variable as the source" \
  "requested: model=fake-eco (from AGENTCTL_MODEL_CLAUDE)" "$out"
bash "$AGENTCTL" stop mdA >/dev/null 2>&1

# ② a TYPED --model always wins, and the source note must not claim otherwise
out="$(AGENTCTL_MODEL_CLAUDE=fake-eco bash "$AGENTCTL" start claude mdB "$WT" \
       --goal "$SANDBOX/goal.md" --model gpt-x 2>&1)"; rc=$?
chk_eq "model-default ②: start rc0" 0 "$rc"
chk_eq "model-default ②: the typed model wins over the variable" gpt-x \
  "$(sed -n 's/^model=//p' "$WATCH_RUN_DIR/mdB.duplex.meta")"
chk_contains "model-default ②: requested line still reports the typed model" \
  "requested: model=gpt-x" "$out"
chk_not_contains "model-default ②: and claims no env source for it" \
  "(from AGENTCTL_MODEL_CLAUDE)" "$out"
bash "$AGENTCTL" stop mdB >/dev/null 2>&1

# ③ extra_argv=0 (codex): the variable rides the PROTOCOL, argv stays pinned. The proof that
# nothing reached argv is the start's own rc: this fake exits 2 on ANY arg but `app-server`,
# so a forwarded --model kills the handshake and the start rc1s.
: > "$SANDBOX/model.log"
out="$(AGENTCTL_MODEL_CODEX=eco-codex bash "$AGENTCTL" start codex mdC "$WT" \
       --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
chk_eq "model-default ③: codex start rc0 — argv stayed pinned (this fake dies on any extra arg)" 0 "$rc"
chk_eq "model-default ③: the variable rode thread/start, the protocol path" 1 \
  "$(seen "$SANDBOX/model.log" '"model":"eco-codex"')"
chk_contains "model-default ③: source annotated on the pinned-argv engine too" \
  "(from AGENTCTL_MODEL_CODEX)" "$out"
bash "$AGENTCTL" stop mdC >/dev/null 2>&1

# ④ --resume-thread: a thread keeps the model it was created with, so the variable is IGNORED
# out loud — never refused. Refusing here would make a shell-profile default break every resume.
out="$(AGENTCTL_MODEL_CODEX=eco-codex bash "$AGENTCTL" start codex mdD "$WT" \
       --goal "$SANDBOX/goal.md" --resume-thread old-thread-9 2>&1)"; rc=$?
chk_eq "model-default ④: resume + variable is NOT refused" 0 "$rc"
chk_eq "model-default ④: the resumed thread keeps its own model (no model= in meta)" "" \
  "$(sed -n 's/^model=//p' "$WATCH_RUN_DIR/mdD.duplex.meta")"
chk_contains "model-default ④: the skip names the variable" "AGENTCTL_MODEL_CODEX" "$out"
chk_contains "model-default ④: and says it was ignored" "ignored" "$out"
bash "$AGENTCTL" stop mdD >/dev/null 2>&1

# ⑤ an empty variable is not a setting (an exported-but-blank profile line is the field case)
out="$(AGENTCTL_MODEL_CLAUDE= bash "$AGENTCTL" start claude mdE "$WT" \
       --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
chk_eq "model-default ⑤: start rc0" 0 "$rc"
chk_eq "model-default ⑤: an empty variable writes no model= to meta" "" \
  "$(sed -n 's/^model=//p' "$WATCH_RUN_DIR/mdE.duplex.meta")"
chk_contains "model-default ⑤: and the requested line falls back to the engine default" \
  "nothing (engine defaults apply)" "$out"
bash "$AGENTCTL" stop mdE >/dev/null 2>&1

# ⑥ same value plane, same refusal: meta is one key=value per line, so a newline in the
# variable would inject meta KEYS exactly as it does through the flag (see rvI2 above)
BADMODEL="$(printf 'fake-eco\nreview=1')"
out="$(AGENTCTL_MODEL_CLAUDE="$BADMODEL" bash "$AGENTCTL" start claude mdF "$WT" \
       --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
chk_eq "model-default ⑥: a newline in the variable is refused, exactly like the flag" 1 "$rc"
chk_contains "model-default ⑥: the refusal names the injection" "would inject meta KEYS" "$out"
chk_eq "model-default ⑥: the refusal owns no lane state" "" \
  "$(ls "$WATCH_RUN_DIR" 2>/dev/null | grep '^mdF\.' | tr '\n' ' ')"

# ⑦ the resume path judges the VALUE too. A default that cannot be injected can still be
# NAMED on stderr, and this gate is the only judge of a value's line shape — so a CR/LF in
# the variable is refused with the typed flag's own wording whether or not this start
# resumes, and no NOTE claims anything before that refusal lands. (An unjudged value on the
# resume path is also a value that survives to the operator's NEXT, non-resume start.)
BADRESUME="$(printf 'eco\nFORGED: start ok')"
out="$(AGENTCTL_MODEL_CODEX="$BADRESUME" bash "$AGENTCTL" start codex mdG "$WT" \
       --goal "$SANDBOX/goal.md" --resume-thread old-thread-8 2>&1)"; rc=$?
chk_eq "model-default ⑦: a newline in the variable is refused on the resume path too" 1 "$rc"
chk_contains "model-default ⑦: by the same gate as ⑥ and as the flag" "would inject meta KEYS" "$out"
chk_not_contains "model-default ⑦: and no NOTE was printed before the refusal" "NOTE" "$out"
chk_eq "model-default ⑦: the refusal owns no lane state" "" \
  "$(ls "$WATCH_RUN_DIR" 2>/dev/null | grep '^mdG\.' | tr '\n' ' ')"

# ⑧ a provider whose resume capability declares nothing keeps its EXISTING refusal and gets
# nothing added: a NOTE about a thread keeping its creation-time model would describe a
# resume that never happens on this engine.
out="$(AGENTCTL_MODEL_CLAUDE=fake-eco bash "$AGENTCTL" start claude mdH "$WT" \
       --goal "$SANDBOX/goal.md" --resume-thread old-thread-8 2>&1)"; rc=$?
chk_eq "model-default ⑧: --resume-thread on a provider without it is still refused" 1 "$rc"
chk_contains "model-default ⑧: by the capability refusal, unchanged" "does not" "$out"
chk_not_contains "model-default ⑧: no NOTE precedes that refusal" "NOTE" "$out"
chk_not_contains "model-default ⑧: nothing claims a default was ignored" "ignored" "$out"

# ⑨ the legal resume: EXACTLY one line of NOTE (a NOTE built from unjudged input is how a
# forged second line gets onto a line-consuming host's screen), and it interpolates no value
out="$(AGENTCTL_MODEL_CODEX=eco-codex bash "$AGENTCTL" start codex mdI "$WT" \
       --goal "$SANDBOX/goal.md" --resume-thread old-thread-9 2>&1)"; rc=$?
chk_eq "model-default ⑨: a single-line default still does not refuse a legal resume" 0 "$rc"
chk_eq "model-default ⑨: the NOTE is exactly one line" 1 \
  "$(printf '%s\n' "$out" | grep -c '^NOTE:')"
chk_not_contains "model-default ⑨: and that line interpolates no value" "eco-codex" \
  "$(printf '%s\n' "$out" | grep '^NOTE:' || true)"
bash "$AGENTCTL" stop mdI >/dev/null 2>&1
unset AGENTCTL_BIN_CLAUDE AGENTCTL_BIN_CODEX FAKE_PROVIDER_LOG
sweep_fakes; sandbox_clean

echo "== start: AGENTCTL_MODEL_<ENGINE>_REVIEW — the review seat's own default (2026-09-11) =="
# The review seat reads a diff; the execution seat writes the code. One variable for both means
# the operator who wants a different model on `--review` retypes --model every time. The second
# spelling is consulted ONLY on a review dispatch, outranks the base variable there, and is
# otherwise the SAME setting travelling the SAME route — so these five cells assert the
# precedence, the fall-through, the non-review blindness, and that no gate was cloned.
# (Numbering continues the model-default cells above; the prefix differs because those labels
# already run ①–⑨ and an assertion label is how a failure is read.)
sandbox_new; install_running_tmux
WT="$SANDBOX/wtr"; mkdir -p "$WT"
printf 'pick a review model\nPreflight: ls duplex-fixtures => 5 fake engines on disk\n' > "$SANDBOX/goal.md"
export AGENTCTL_BIN_CODEX="$FIX/fake_codex_duplex.py"

# ⑦ both spellings set, review dispatch: the _REVIEW value wins and is named as the source.
# codex is extra_argv=0, so this also proves the review default took the PROTOCOL route: the
# fake exits 2 on any arg but `app-server`, so a forwarded --model would rc1 the start.
export FAKE_PROVIDER_LOG="$SANDBOX/mr-a.log"
out="$(AGENTCTL_MODEL_CODEX_REVIEW=fake-rev AGENTCTL_MODEL_CODEX=fake-eco \
       bash "$AGENTCTL" start codex mrA "$WT" --goal "$SANDBOX/goal.md" --review 2>&1)"; rc=$?
chk_eq "model-review ⑦: review start rc0 — argv stayed pinned (this fake dies on any extra arg)" 0 "$rc"
chk_eq "model-review ⑦: the review variable outranks the base one in meta" fake-rev \
  "$(sed -n 's/^model=//p' "$WATCH_RUN_DIR/mrA.duplex.meta")"
chk_contains "model-review ⑦: the requested line names the review variable as the source" \
  "requested: model=fake-rev (from AGENTCTL_MODEL_CODEX_REVIEW)" "$out"
chk_eq "model-review ⑦: and it rode thread/start, the protocol path" 1 \
  "$(seen "$SANDBOX/mr-a.log" '"model":"fake-rev"')"
chk_eq "model-review ⑦: the execution-seat default never reached the wire" 0 \
  "$(seen "$SANDBOX/mr-a.log" '"model":"fake-eco"' 5)"
bash "$AGENTCTL" stop mrA >/dev/null 2>&1

# ⑧ no _REVIEW: a review dispatch falls through to the base variable — the new spelling is an
# override, not a precondition, so an operator who set only the base one keeps what they had.
export FAKE_PROVIDER_LOG="$SANDBOX/mr-b.log"
out="$(AGENTCTL_MODEL_CODEX=fake-eco bash "$AGENTCTL" start codex mrB "$WT" \
       --goal "$SANDBOX/goal.md" --review 2>&1)"; rc=$?
chk_eq "model-review ⑧: review start rc0" 0 "$rc"
chk_eq "model-review ⑧: the base variable still supplies the review seat" fake-eco \
  "$(sed -n 's/^model=//p' "$WATCH_RUN_DIR/mrB.duplex.meta")"
chk_contains "model-review ⑧: and the source named is the base variable" \
  "requested: model=fake-eco (from AGENTCTL_MODEL_CODEX)" "$out"
bash "$AGENTCTL" stop mrB >/dev/null 2>&1

# ⑨ the blindness that makes the split worth having: an execution dispatch does not read the
# review spelling at all. A leaked review model on every ordinary seat is the exact cost the
# operator was trying to avoid.
export FAKE_PROVIDER_LOG="$SANDBOX/mr-c.log"
out="$(AGENTCTL_MODEL_CODEX_REVIEW=fake-rev bash "$AGENTCTL" start codex mrC "$WT" \
       --goal "$SANDBOX/goal.md" 2>&1)"; rc=$?
chk_eq "model-review ⑨: non-review start rc0" 0 "$rc"
chk_eq "model-review ⑨: a non-review dispatch writes no model= to meta" "" \
  "$(sed -n 's/^model=//p' "$WATCH_RUN_DIR/mrC.duplex.meta")"
chk_contains "model-review ⑨: it falls back to the engine default, naming nothing" \
  "nothing (engine defaults apply)" "$out"
bash "$AGENTCTL" stop mrC >/dev/null 2>&1

# ⑩ a TYPED --model still wins over BOTH variables, and claims no env source
export FAKE_PROVIDER_LOG="$SANDBOX/mr-d.log"
out="$(AGENTCTL_MODEL_CODEX_REVIEW=fake-rev AGENTCTL_MODEL_CODEX=fake-eco \
       bash "$AGENTCTL" start codex mrD "$WT" --goal "$SANDBOX/goal.md" --review \
       --model gpt-x 2>&1)"; rc=$?
chk_eq "model-review ⑩: review start rc0" 0 "$rc"
chk_eq "model-review ⑩: the typed model outranks both variables" gpt-x \
  "$(sed -n 's/^model=//p' "$WATCH_RUN_DIR/mrD.duplex.meta")"
chk_contains "model-review ⑩: requested line reports the typed model" "requested: model=gpt-x" "$out"
chk_not_contains "model-review ⑩: and annotates no env source at all" "(from AGENTCTL_MODEL" "$out"
bash "$AGENTCTL" stop mrD >/dev/null 2>&1

# ⑪ same value plane, same single gate: meta is one key=value per line, so a newline in the
# review variable injects meta KEYS exactly as the base variable and the flag do (⑥ above).
# A cloned branch that skipped check-params would show up here and nowhere else.
export FAKE_PROVIDER_LOG="$SANDBOX/mr-e.log"
BADREVIEW="$(printf 'fake-rev\nreview=1')"
out="$(AGENTCTL_MODEL_CODEX_REVIEW="$BADREVIEW" bash "$AGENTCTL" start codex mrE "$WT" \
       --goal "$SANDBOX/goal.md" --review 2>&1)"; rc=$?
chk_eq "model-review ⑪: a newline in the review variable is refused, exactly like the flag" 1 "$rc"
chk_contains "model-review ⑪: the refusal names the injection, word for word" \
  "would inject meta KEYS" "$out"
chk_not_contains "model-review ⑪: and no NOTE was printed before it" "NOTE" "$out"
chk_eq "model-review ⑪: the refusal owns no lane state" "" \
  "$(ls "$WATCH_RUN_DIR" 2>/dev/null | grep '^mrE\.' | tr '\n' ' ')"
unset AGENTCTL_BIN_CODEX FAKE_PROVIDER_LOG
sweep_fakes; sandbox_clean

echo "== start: AGENTCTL_MODEL_<ENGINE>_DEEP — the deep-tier seat's own default (2026-09-30) =="
# A deep goal is the one that adds a 判断面; a light one has a reference implementation to
# follow. The operator was retyping --model on exactly the deep dispatches. The third spelling
# is consulted ONLY when the goal's own `Tier:` line says deep (goal-preflight's `TIER_LINE`,
# imported rather than re-spelled), only on a non-review start with no typed --model, and is
# otherwise the SAME setting travelling the SAME route — so these cells assert the precedence,
# every fall-through, and the blindness that makes the split worth having.
sandbox_new; install_running_tmux
WT="$SANDBOX/wtd"; mkdir -p "$WT"
printf 'deep work\nTier: deep\nPreflight: ls duplex-fixtures => 5 fake engines on disk\n' \
  > "$SANDBOX/goal-deep.md"
printf 'light work\nTier: light\nPreflight: ls duplex-fixtures => 5 fake engines on disk\n' \
  > "$SANDBOX/goal-light.md"
printf 'undeclared tier\nPreflight: ls duplex-fixtures => 5 fake engines on disk\n' \
  > "$SANDBOX/goal-none.md"
export AGENTCTL_BIN_CODEX="$FIX/fake_codex_duplex.py"

# ⑫ deep goal, both spellings set: the _DEEP value wins and is named as the source. codex is
# extra_argv=0, so this also proves the deep default took the PROTOCOL route: the fake exits 2
# on any arg but `app-server`, so a forwarded --model would rc1 the start.
export FAKE_PROVIDER_LOG="$SANDBOX/md-a.log"
out="$(AGENTCTL_MODEL_CODEX_DEEP=fake-deep AGENTCTL_MODEL_CODEX=fake-eco \
       bash "$AGENTCTL" start codex mdpA "$WT" --goal "$SANDBOX/goal-deep.md" 2>&1)"; rc=$?
# damage: a deep dispatch landing on the cheap default is the retype this variable removes.
chk_eq "model-deep ⑫: deep start rc0 — argv stayed pinned (this fake dies on any extra arg)" 0 "$rc"
# damage: meta recording the base value would make status/resume act on the wrong tier.
chk_eq "model-deep ⑫: the deep variable outranks the base one in meta" fake-deep \
  "$(sed -n 's/^model=//p' "$WATCH_RUN_DIR/mdpA.duplex.meta")"
# damage: an unnamed source leaves the operator unable to tell which variable paid for the seat.
chk_contains "model-deep ⑫: the requested line names the deep variable as the source" \
  "requested: model=fake-deep (from AGENTCTL_MODEL_CODEX_DEEP)" "$out"
# damage: a value reaching argv instead of the protocol kills the handshake on pinned engines.
chk_eq "model-deep ⑫: and it rode thread/start, the protocol path" 1 \
  "$(seen "$SANDBOX/md-a.log" '"model":"fake-deep"')"
# damage: leaking the light-lane default onto the wire would make the meta line a lie.
chk_eq "model-deep ⑫: the base default never reached the wire" 0 \
  "$(seen "$SANDBOX/md-a.log" '"model":"fake-eco"' 5)"
bash "$AGENTCTL" stop mdpA >/dev/null 2>&1

# ⑬ a LIGHT goal is not a deep one: the base variable supplies the seat, untouched
export FAKE_PROVIDER_LOG="$SANDBOX/md-b.log"
out="$(AGENTCTL_MODEL_CODEX_DEEP=fake-deep AGENTCTL_MODEL_CODEX=fake-eco \
       bash "$AGENTCTL" start codex mdpB "$WT" --goal "$SANDBOX/goal-light.md" 2>&1)"; rc=$?
# damage: a light goal refused at start is the tier split breaking an ordinary dispatch.
chk_eq "model-deep ⑬: light start rc0" 0 "$rc"
# damage: reading the strong default on every light dispatch is the cost the tier split avoids.
chk_eq "model-deep ⑬: a light goal keeps the base variable in meta" fake-eco \
  "$(sed -n 's/^model=//p' "$WATCH_RUN_DIR/mdpB.duplex.meta")"
# damage: naming _DEEP on a light seat sends the operator to a variable that never fired.
chk_contains "model-deep ⑬: and the source named is the base variable" \
  "requested: model=fake-eco (from AGENTCTL_MODEL_CODEX)" "$out"
bash "$AGENTCTL" stop mdpB >/dev/null 2>&1

# ⑭ NO `Tier:` line at all — the layer is opt-in by absence, exactly as goal-preflight reads it,
# so every goal written before this batch keeps its model
export FAKE_PROVIDER_LOG="$SANDBOX/md-c.log"
out="$(AGENTCTL_MODEL_CODEX_DEEP=fake-deep AGENTCTL_MODEL_CODEX=fake-eco \
       bash "$AGENTCTL" start codex mdpC "$WT" --goal "$SANDBOX/goal-none.md" 2>&1)"; rc=$?
# damage: a goal with no Tier line refused at start would break every goal written before this batch.
chk_eq "model-deep ⑭: undeclared-tier start rc0" 0 "$rc"
# damage: treating "no declaration" as deep would silently re-price every existing goal.
chk_eq "model-deep ⑭: an undeclared tier keeps the base variable" fake-eco \
  "$(sed -n 's/^model=//p' "$WATCH_RUN_DIR/mdpC.duplex.meta")"
bash "$AGENTCTL" stop mdpC >/dev/null 2>&1

# ⑮ an exported-but-blank _DEEP is not a setting: it falls through to the base variable instead
# of erasing it (the field shape of every profile line somebody commented out)
export FAKE_PROVIDER_LOG="$SANDBOX/md-d.log"
out="$(AGENTCTL_MODEL_CODEX_DEEP= AGENTCTL_MODEL_CODEX=fake-eco \
       bash "$AGENTCTL" start codex mdpD "$WT" --goal "$SANDBOX/goal-deep.md" 2>&1)"; rc=$?
# damage: a blank _DEEP refusing the start turns a commented-out profile line into an outage.
chk_eq "model-deep ⑮: blank _DEEP start rc0" 0 "$rc"
# damage: an empty variable read as a setting would dispatch a seat with no model at all.
chk_eq "model-deep ⑮: a blank _DEEP falls through to the base variable" fake-eco \
  "$(sed -n 's/^model=//p' "$WATCH_RUN_DIR/mdpD.duplex.meta")"
# damage: naming the blank variable as the source points the operator at an empty setting.
chk_contains "model-deep ⑮: and names the base variable as the source" \
  "(from AGENTCTL_MODEL_CODEX)" "$out"
bash "$AGENTCTL" stop mdpD >/dev/null 2>&1

# ⑯ A REVIEW DISPATCH NEVER READS _DEEP, deep goal or not: the review seat has its own spelling
# and two tiers on one dispatch would need a precedence nobody asked for.
export FAKE_PROVIDER_LOG="$SANDBOX/md-e.log"
out="$(AGENTCTL_MODEL_CODEX_DEEP=fake-deep AGENTCTL_MODEL_CODEX_REVIEW=fake-rev \
       AGENTCTL_MODEL_CODEX=fake-eco bash "$AGENTCTL" start codex mdpE "$WT" \
       --goal "$SANDBOX/goal-deep.md" --review 2>&1)"; rc=$?
# damage: a review dispatch refused on a deep goal is the review lane lost to the tier split.
chk_eq "model-deep ⑯: review start rc0" 0 "$rc"
# damage: a deep goal reviewed on the execution-tier default is the review seat losing its own.
chk_eq "model-deep ⑯: the review spelling still wins on a deep goal" fake-rev \
  "$(sed -n 's/^model=//p' "$WATCH_RUN_DIR/mdpE.duplex.meta")"
# damage: a review echo naming _DEEP would claim a tier the handshake never selected.
chk_not_contains "model-deep ⑯: and _DEEP is named nowhere" "AGENTCTL_MODEL_CODEX_DEEP" "$out"
bash "$AGENTCTL" stop mdpE >/dev/null 2>&1
# …and with NO _REVIEW set, a review dispatch falls to the BASE variable, never to _DEEP
export FAKE_PROVIDER_LOG="$SANDBOX/md-f.log"
out="$(AGENTCTL_MODEL_CODEX_DEEP=fake-deep AGENTCTL_MODEL_CODEX=fake-eco \
       bash "$AGENTCTL" start codex mdpF "$WT" --goal "$SANDBOX/goal-deep.md" --review 2>&1)"; rc=$?
# damage: falling to _DEEP here would make --review silently pick the execution-seat tier.
chk_eq "model-deep ⑯: a review with no _REVIEW lands on the base variable, not _DEEP" fake-eco \
  "$(sed -n 's/^model=//p' "$WATCH_RUN_DIR/mdpF.duplex.meta")"
bash "$AGENTCTL" stop mdpF >/dev/null 2>&1

# ⑰ a TYPED --model still outranks all three variables, and claims no env source
export FAKE_PROVIDER_LOG="$SANDBOX/md-g.log"
out="$(AGENTCTL_MODEL_CODEX_DEEP=fake-deep AGENTCTL_MODEL_CODEX=fake-eco \
       bash "$AGENTCTL" start codex mdpG "$WT" --goal "$SANDBOX/goal-deep.md" \
       --model gpt-x 2>&1)"; rc=$?
# damage: a typed --model refused because a deep variable exists is the flag breaking.
chk_eq "model-deep ⑰: typed-model start rc0" 0 "$rc"
# damage: a variable outranking a flag the operator typed is the tool ignoring the request.
chk_eq "model-deep ⑰: the typed model outranks the deep variable" gpt-x \
  "$(sed -n 's/^model=//p' "$WATCH_RUN_DIR/mdpG.duplex.meta")"
# damage: an env annotation on a typed model would misreport who chose the seat.
chk_not_contains "model-deep ⑰: and annotates no env source at all" "(from AGENTCTL_MODEL" "$out"
bash "$AGENTCTL" stop mdpG >/dev/null 2>&1

# ⑱ --resume-thread: a thread keeps the model it was created with, so nothing is swapped and the
# ignore-NOTE must blame the variable that was actually consulted — the BASE one.
export FAKE_PROVIDER_LOG="$SANDBOX/md-h.log"
out="$(AGENTCTL_MODEL_CODEX_DEEP=fake-deep AGENTCTL_MODEL_CODEX=fake-eco \
       bash "$AGENTCTL" start codex mdpH "$WT" --goal "$SANDBOX/goal-deep.md" \
       --resume-thread old-thread-9 2>&1)"; rc=$?
# damage: a deep goal that cannot be resumed loses its thread to the tier split.
chk_eq "model-deep ⑱: resume + deep goal is not refused" 0 "$rc"
# damage: a NOTE naming a variable this start never read sends the operator to the wrong line.
chk_contains "model-deep ⑱: the ignore-NOTE names the base variable" \
  "NOTE: AGENTCTL_MODEL_CODEX is set" "$out"
# damage: a model= line on a resumed thread would claim a model the resume never sent.
chk_eq "model-deep ⑱: the resumed thread still carries no model= in meta" "" \
  "$(sed -n 's/^model=//p' "$WATCH_RUN_DIR/mdpH.duplex.meta")"
bash "$AGENTCTL" stop mdpH >/dev/null 2>&1
unset AGENTCTL_BIN_CODEX FAKE_PROVIDER_LOG
sweep_fakes; sandbox_clean

echo "== duplex: the DONE line's dirty=<N> (uncommitted paths the seat would leave) =="
# Field 2026-09-21 (n=2): a seat published DONE and wrote "Commits: LOCAL only" over a 37-file
# dirty worktree; the orchestrator found it by hand because the dispatch baseline's
# `git status -s` clause is prose and fires nothing. The DONE line now carries the COUNT — no
# new state, no exit code, no DENY. Two paths are excluded because the protocol asks the seat
# to leave them there (the declared deliverable, BLOCKED.md), and an ABSENT field means
# UNJUDGED, never a clean tree (cell ④ lives in the dxC block above, the only non-git sandbox).
sandbox_new; install_running_tmux
export AGENTCTL_BIN_CLAUDE="$FIX/fake_claude_duplex.py"
printf 'count what is uncommitted\nPreflight: ls duplex-fixtures => 5 fake engines on disk\n' \
  > "$SANDBOX/goal.md"

dd_repo() { # $1 dir → a real one-commit git repo (commit identity comes from lib-testkit's env)
  mkdir -p "$1"
  git -C "$1" init -q >/dev/null 2>&1
  printf 'seed\n' > "$1/seed.txt"
  git -C "$1" add seed.txt >/dev/null 2>&1
  git -C "$1" commit -qm seed >/dev/null 2>&1
}
dd_start() { # $1 session  $2 cwd  [extra start args] — start, then wait for the result frame
  local name="$1" cwd="$2"; shift 2
  bash "$AGENTCTL" start claude "$name" "$cwd" --goal "$SANDBOX/goal.md" "$@" >/dev/null 2>&1
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    grep -q '"type":"result"' "$WATCH_RUN_DIR/$name.duplex.events.jsonl" 2>/dev/null && break
    /bin/sleep 0.2
  done
}
dd_status() { # $1 session → DD_RC, and DD_FIELD = the ` dirty=<N>` SUFFIX of the DONE line
  local out
  out="$(bash "$AGENTCTL" status "$1" 2>&1)"; DD_RC=$?
  # line-anchored on purpose: only the verdict line may carry the field, and only at its end
  DD_FIELD="$(printf '%s\n' "$out" | grep '^DONE:' | sed -n 's/.*\( dirty=[^ ]*\)$/\1/p')"
}

# ① the zero, which is also ②'s negative control: the SAME fixture, before anything is dirtied
R1="$SANDBOX/clean"; dd_repo "$R1"
dd_start dd1 "$R1"
dd_status dd1
chk_eq "dirty ①: a clean git sandbox still reads DONE rc0" 0 "$DD_RC"
chk_eq "dirty ①: and the DONE line ENDS with the count, zero" " dirty=0" "$DD_FIELD"

# ② the head assertion: the shape of the field incident, counted
printf 'a\n' > "$R1/untracked-a.txt"
printf 'b\n' > "$R1/untracked-b.txt"
printf 'edit\n' >> "$R1/seed.txt"
dd_status dd1
chk_eq "dirty ②: 2 untracked files + 1 modified tracked file → dirty=3 (same fixture as ①)" \
  " dirty=3" "$DD_FIELD"
chk_eq "dirty ②: and the count changes no verdict — still DONE rc0" 0 "$DD_RC"
bash "$AGENTCTL" stop dd1 >/dev/null 2>&1

# (a)/(b) the two ways a naive counter gets the arithmetic wrong (goal-review bad samples)
R2="$SANDBOX/staged"; dd_repo "$R2"
dd_start dd2 "$R2"
printf '1\n' > "$R2/staged-1.txt"; printf '2\n' > "$R2/staged-2.txt"
git -C "$R2" add staged-1.txt staged-2.txt >/dev/null 2>&1
dd_status dd2
chk_eq "dirty (a): two files STAGED with a clean worktree → dirty=2, index work is uncommitted work" \
  " dirty=2" "$DD_FIELD"
git -C "$R2" commit -qm staged >/dev/null 2>&1
printf 'more\n' >> "$R2/staged-1.txt"; git -C "$R2" add staged-1.txt >/dev/null 2>&1
printf 'even more\n' >> "$R2/staged-1.txt"
dd_status dd2
chk_eq "dirty (b): one file staged AND re-modified is ONE path, not one per status column" \
  " dirty=1" "$DD_FIELD"
bash "$AGENTCTL" stop dd2 >/dev/null 2>&1

# ③ the two exclusions, both live at once
R3="$SANDBOX/deliv"; dd_repo "$R3"; mkdir -p "$R3/out"
export FAKE_CLAUDE_DELIVERABLE="$R3/out/REPORT.md"
dd_start dd3 "$R3" --deliverable out/REPORT.md
unset FAKE_CLAUDE_DELIVERABLE
# BLOCKED.md is placed AFTER start (a pre-existing one is the start guard's business) and with
# an mtime BEFORE the session epoch: fresh + unstamped projects WAITING-INPUT, which never
# reaches a DONE line at all. The exclusion is about the PATH, not about this round's freshness.
printf 'an old note\n' > "$R3/BLOCKED.md"; touch -t 200001010000 "$R3/BLOCKED.md"
printf 'x\n' > "$R3/extra.txt"
dd_status dd3
chk_eq "dirty ③: it is DONE, not IDLE-NO-DELIVERABLE (the gate still matched this round)" 0 "$DD_RC"
chk_eq "dirty ③: the declared deliverable and BLOCKED.md are excluded — only the extra path counts" \
  " dirty=1" "$DD_FIELD"

# (c) the exclusion is by RESOLVED PATH, never by prefix (goal-review bad sample)
rm -f "$R3/extra.txt"; printf 'bak\n' > "$R3/out/REPORT.md.bak"
dd_status dd3
chk_eq "dirty (c): a sibling that merely starts with the declared path is still counted" \
  " dirty=1" "$DD_FIELD"
bash "$AGENTCTL" stop dd3 >/dev/null 2>&1
unset AGENTCTL_BIN_CLAUDE
sweep_fakes; sandbox_clean

summary
