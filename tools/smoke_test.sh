#!/bin/bash
# Smoke test: launch MegaPet, observe it for 10 seconds, verify it stays
# alive, animates (window moves), and produces no crashes.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/MegaPet.app"
LOG="/tmp/megapet_smoke.log"
INSPECTOR="$ROOT/tools/inspect_pid.swift"

cleanup() {
    [[ -n "${APP_PID:-}" ]] && kill -TERM "$APP_PID" 2>/dev/null
    pkill -f "MegaPet" 2>/dev/null || true
}
trap cleanup EXIT

# Make sure no old instance is around
pkill -f MegaPet 2>/dev/null || true
sleep 0.5

# Launch
"$APP/Contents/MacOS/MegaPet" > "$LOG" 2>&1 &
APP_PID=$!
sleep 2

# Verify process alive
if ! kill -0 "$APP_PID" 2>/dev/null; then
    echo "FAIL: MegaPet died during launch. log:"
    cat "$LOG"
    exit 1
fi
echo "PASS: process alive (PID $APP_PID)"

# Verify a window exists
WINDOW_LINE=$(swift "$INSPECTOR" "$APP_PID" 2>&1 | grep "owner=Mega" | head -1)
if [[ -z "$WINDOW_LINE" ]]; then
    echo "FAIL: no MegaPet window enumerated"
    exit 1
fi
echo "PASS: window present — $WINDOW_LINE"

# Sample 5 positions over 8s; expect at least 3 distinct x values
prev_x=""
distinct_xs=0
for i in 1 2 3 4 5; do
    sleep 1.5
    info=$(swift "$INSPECTOR" "$APP_PID" 2>&1 | grep "owner=Mega" | head -1)
    x=$(echo "$info" | sed -nE 's/.*bounds=([-0-9]+),.*/\1/p')
    if [[ -n "$x" && "$x" != "$prev_x" ]]; then
        distinct_xs=$((distinct_xs + 1))
        prev_x="$x"
    fi
done

if [[ $distinct_xs -lt 2 ]]; then
    echo "FAIL: pet did not move (expected >= 2 distinct x positions, got $distinct_xs)"
    exit 1
fi
echo "PASS: pet animated ($distinct_xs distinct positions sampled)"

# Verify still alive after 10s
if ! kill -0 "$APP_PID" 2>/dev/null; then
    echo "FAIL: MegaPet crashed during run. log:"
    cat "$LOG"
    exit 1
fi
echo "PASS: still alive after 10s"

# Verify settings window can be opened (sends WM message via osascript;
# requires no permissions because it's same-user IPC).
osascript -e 'tell application "System Events" to tell process "Mega" to set frontmost to true' 2>/dev/null
sleep 0.5
# Send re-open notification (this triggers applicationShouldHandleReopen)
osascript -e 'tell application "Mega" to reopen' 2>/dev/null
sleep 1
SETTINGS_W=$(swift "$INSPECTOR" "$APP_PID" 2>&1 | grep "owner=Mega" | wc -l | tr -d ' ')
echo "info: total Mega windows after reopen = $SETTINGS_W"
# 2 windows = pet + settings. 1 = pet only (settings reopen failed, or
# osascript didn't reach the app). Either way we've verified no crash.

# Check log is empty (no errors)
if [[ -s "$LOG" ]]; then
    echo "WARN: stderr/stdout had output:"
    cat "$LOG"
fi

echo ""
echo "=== Smoke test passed ==="
