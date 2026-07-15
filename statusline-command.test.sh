#!/bin/bash
# Manual test harness for statusline-command.sh — run directly: bash statusline-command.test.sh
set -uo pipefail

SCRIPT="$(dirname "$0")/statusline-command.sh"
FAILS=0

strip_ansi() {
    sed -E 's/\x1b\[[0-9;]*m//g'
}

# Pre-seed weather cache so tests don't trigger live fetches
WEATHER_CACHE="/tmp/claude-statusline-weather-${USER:-anon}.json"
cat > "$WEATHER_CACHE" << 'EOF'
{"current":{"temperature_2m":72.4,"weather_code":1,"is_day":1}}
EOF

run_case() {
    local desc="$1" json="$2" pattern="$3"
    local out
    out=$(printf '%s' "$json" | "$SCRIPT" | strip_ansi)
    if echo "$out" | grep -qE "$pattern"; then
        echo "PASS: $desc"
    else
        echo "FAIL: $desc"
        echo "  expected pattern: $pattern"
        echo "  got:"
        echo "$out" | sed 's/^/    /'
        FAILS=$((FAILS + 1))
    fi
}

# --- Task 1 cases ---
run_case "shows model name" \
    '{"workspace":{"current_dir":"/tmp"},"model":{"display_name":"sonnet-4.5"},"context_window":{"used_percentage":42}}' \
    'sonnet-4\.5'

run_case "shows dir basename" \
    '{"workspace":{"current_dir":"/tmp"},"model":{"display_name":"sonnet-4.5"},"context_window":{"used_percentage":42}}' \
    '📁 tmp'

run_case "shows context percentage" \
    '{"workspace":{"current_dir":"/tmp"},"model":{"display_name":"sonnet-4.5"},"context_window":{"used_percentage":42}}' \
    '42% ctx'

# --- Weather configuration cases ---
unset WEATHER_LAT WEATHER_LON
out=$(printf '%s' '{"workspace":{"current_dir":"/tmp"},"model":{"display_name":"sonnet-4.5"},"context_window":{"used_percentage":10}}' | "$SCRIPT" | strip_ansi)
if echo "$out" | grep -qE '°[FC]'; then
    echo "FAIL: weather segment omitted when WEATHER_LAT/WEATHER_LON unset"
    echo "  weather unexpectedly present in output:"
    echo "$out" | sed 's/^/    /'
    FAILS=$((FAILS + 1))
else
    echo "PASS: weather segment omitted when WEATHER_LAT/WEATHER_LON unset"
fi

# --- Task 2 cases ---
TESTREPO="/tmp/claude-statusline-test-repo-$$"
rm -rf "$TESTREPO" && mkdir -p "$TESTREPO"
git -C "$TESTREPO" init -q
git -C "$TESTREPO" config user.email a@a.com
git -C "$TESTREPO" config user.name a
echo hi > "$TESTREPO/file.txt"
git -C "$TESTREPO" add .
git -C "$TESTREPO" commit -qm init
BRANCH=$(git -C "$TESTREPO" branch --show-current)

run_case "clean repo shows branch and clean marker" \
    "{\"workspace\":{\"current_dir\":\"$TESTREPO\"},\"model\":{\"display_name\":\"sonnet-4.5\"},\"context_window\":{\"used_percentage\":10}}" \
    "🌿 ${BRANCH} ✓"

echo dirty >> "$TESTREPO/file.txt"
run_case "dirty repo shows dirty marker" \
    "{\"workspace\":{\"current_dir\":\"$TESTREPO\"},\"model\":{\"display_name\":\"sonnet-4.5\"},\"context_window\":{\"used_percentage\":10}}" \
    "🌿 ${BRANCH} ✚1"

out=$(printf '%s' '{"workspace":{"current_dir":"/tmp"},"model":{"display_name":"sonnet-4.5"},"context_window":{"used_percentage":10}}' | "$SCRIPT" | strip_ansi)
if echo "$out" | grep -q '🌿'; then
    echo "FAIL: non-git dir shows no git segment"
    echo "  git glyph unexpectedly present in output:"
    echo "$out" | sed 's/^/    /'
    FAILS=$((FAILS + 1))
else
    echo "PASS: non-git dir shows no git segment"
fi

rm -rf "$TESTREPO"

# --- Task 3 cases ---
FAKE_WEATHER_CACHE="/tmp/claude-statusline-weather-${USER:-anon}.json"
rm -f "$FAKE_WEATHER_CACHE"
cat > "$FAKE_WEATHER_CACHE" << 'EOF'
{"current":{"temperature_2m":72.4,"weather_code":1,"is_day":1}}
EOF

export WEATHER_LAT="42.0" WEATHER_LON="-88.0"
run_case "warm cache renders weather glyph and temp" \
    '{"workspace":{"current_dir":"/tmp"},"model":{"display_name":"sonnet-4.5"},"context_window":{"used_percentage":10}}' \
    '72°F'
unset WEATHER_LAT WEATHER_LON

rm -f "$FAKE_WEATHER_CACHE"

# --- Task 4 cases ---
run_case "low context pct renders emerald-colored filled cell" \
    '{"workspace":{"current_dir":"/tmp"},"model":{"display_name":"sonnet-4.5"},"context_window":{"used_percentage":5}}' \
    '█'

run_case "context bar is bracketed" \
    '{"workspace":{"current_dir":"/tmp"},"model":{"display_name":"sonnet-4.5"},"context_window":{"used_percentage":50}}' \
    '🧠 \[.*\] 50% ctx'

RAW_HIGH=$(printf '%s' '{"workspace":{"current_dir":"/tmp"},"model":{"display_name":"sonnet-4.5"},"context_window":{"used_percentage":90}}' | "$SCRIPT")
if echo "$RAW_HIGH" | grep -qE '38;2;2[4-9][0-9];'; then
    echo "PASS: 90% context shows warm/red gradient color"
else
    echo "FAIL: 90% context shows warm/red gradient color"
    FAILS=$((FAILS + 1))
fi

# --- Task 5 cases ---
# resets_at arrives from Claude Code as Unix epoch seconds
run_case "rate limits present: shows 5h and 7d usage" \
    '{"workspace":{"current_dir":"/tmp"},"model":{"display_name":"sonnet-4.5"},"context_window":{"used_percentage":10},"rate_limits":{"five_hour":{"used_percentage":18,"resets_at":1784091000},"seven_day":{"used_percentage":61}}}' \
    '⏱ 5h 18%.*📅 7d 61%'

run_case "epoch resets_at renders local reset time" \
    '{"workspace":{"current_dir":"/tmp"},"model":{"display_name":"sonnet-4.5"},"context_window":{"used_percentage":10},"rate_limits":{"five_hour":{"used_percentage":18,"resets_at":1784091000},"seven_day":{"used_percentage":61}}}' \
    '\(resets [0-9]{1,2}:[0-9]{2}[ap]m\)'

out=$(printf '%s' '{"workspace":{"current_dir":"/tmp"},"model":{"display_name":"sonnet-4.5"},"context_window":{"used_percentage":10},"rate_limits":{"five_hour":{"used_percentage":18,"resets_at":"not-a-timestamp"},"seven_day":{"used_percentage":61}}}' | "$SCRIPT" | strip_ansi)
if echo "$out" | grep -q '(resets'; then
    echo "FAIL: unparseable resets_at omits the reset suffix entirely"
    echo "  got:"
    echo "$out" | sed 's/^/    /'
    FAILS=$((FAILS + 1))
else
    echo "PASS: unparseable resets_at omits the reset suffix entirely"
fi

run_case "rate limits absent: no 5h/7d segment at all" \
    '{"workspace":{"current_dir":"/tmp"},"model":{"display_name":"sonnet-4.5"},"context_window":{"used_percentage":10}}' \
    '^🧠 \[.*\] 10% ctx$'

RAW_HIGH_USAGE=$(printf '%s' '{"workspace":{"current_dir":"/tmp"},"model":{"display_name":"sonnet-4.5"},"context_window":{"used_percentage":10},"rate_limits":{"five_hour":{"used_percentage":92},"seven_day":{"used_percentage":10}}}' | "$SCRIPT")
if echo "$RAW_HIGH_USAGE" | grep -q '251;113;133'; then
    echo "PASS: 92% 5h usage shows rose color"
else
    echo "FAIL: 92% 5h usage shows rose color"
    FAILS=$((FAILS + 1))
fi

# --- Task 6 cases: ahead/behind (↑A↓B) render path ---
REMOTE="/tmp/claude-statusline-test-remote-$$"
AHEAD_REPO="/tmp/claude-statusline-test-ahead-repo-$$"
rm -rf "$REMOTE" "$AHEAD_REPO"
git init -q --bare "$REMOTE"
mkdir -p "$AHEAD_REPO"
git -C "$AHEAD_REPO" init -q
git -C "$AHEAD_REPO" config user.email a@a.com
git -C "$AHEAD_REPO" config user.name a
echo hi > "$AHEAD_REPO/file.txt"
git -C "$AHEAD_REPO" add .
git -C "$AHEAD_REPO" commit -qm init
AHEAD_BRANCH=$(git -C "$AHEAD_REPO" branch --show-current)
git -C "$AHEAD_REPO" remote add origin "$REMOTE"
git -C "$AHEAD_REPO" push -q -u origin "$AHEAD_BRANCH"
echo more >> "$AHEAD_REPO/file.txt"
git -C "$AHEAD_REPO" add .
git -C "$AHEAD_REPO" commit -qm "local only, not pushed"

run_case "ahead repo shows ahead/behind marker" \
    "{\"workspace\":{\"current_dir\":\"$AHEAD_REPO\"},\"model\":{\"display_name\":\"sonnet-4.5\"},\"context_window\":{\"used_percentage\":10}}" \
    "🌿 ${AHEAD_BRANCH} ✓ ↑1↓0"

rm -rf "$REMOTE" "$AHEAD_REPO"

if [ "$FAILS" -gt 0 ]; then
    echo "--- $FAILS test(s) failed ---"
    exit 1
fi
echo "--- all tests passed ---"
