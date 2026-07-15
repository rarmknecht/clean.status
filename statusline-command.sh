#!/bin/bash
# Claude Code statusline — two lines: identity/location, usage/context.
set -o pipefail

WEATHER_LAT="${WEATHER_LAT:-}"
WEATHER_LON="${WEATHER_LON:-}"
WEATHER_UNIT="${WEATHER_UNIT:-fahrenheit}"
WEATHER_CACHE="/tmp/claude-statusline-weather-${USER:-anon}.json"
WEATHER_TTL=900

RESET='\033[0m'
SLATE='\033[38;2;148;163;184m'
EMERALD='\033[38;2;74;222;128m'
ROSE='\033[38;2;251;113;133m'

input=$(cat)

eval "$(jq -r '
  "current_dir=" + (.workspace.current_dir // .cwd // "." | @sh) + "\n" +
  "model_name=" + (.model.display_name // "unknown" | @sh) + "\n" +
  "context_pct=" + (.context_window.used_percentage // 0 | tonumber? // 0 | tostring) + "\n" +
  "has_rate_limits=" + ((.rate_limits != null) | tostring) + "\n" +
  "usage_5h=" + (.rate_limits.five_hour.used_percentage // 0 | tonumber? // 0 | tostring) + "\n" +
  "usage_5h_reset=" + (.rate_limits.five_hour.resets_at // "" | @sh) + "\n" +
  "usage_7d=" + (.rate_limits.seven_day.used_percentage // 0 | tonumber? // 0 | tostring)
' 2>/dev/null <<< "$input")"

current_dir="${current_dir:-.}"
model_name="${model_name:-unknown}"
context_pct="${context_pct:-0}"
has_rate_limits="${has_rate_limits:-false}"
usage_5h="${usage_5h:-0}"
usage_7d="${usage_7d:-0}"

dir_name=$(basename "$current_dir" 2>/dev/null || echo ".")

# ── git segment ──────────────────────────────────────────────────────────
git_segment=""
if git -C "$current_dir" rev-parse --git-dir > /dev/null 2>&1; then
    branch=$(git -C "$current_dir" branch --show-current 2>/dev/null)
    [ -z "$branch" ] && branch="detached"

    dirty_count=$(git -C "$current_dir" status --porcelain 2>/dev/null | wc -l | tr -d ' ')
    [ -z "$dirty_count" ] && dirty_count=0
    if [ "$dirty_count" -gt 0 ]; then
        dirty_marker="✚${dirty_count}"
    else
        dirty_marker="✓"
    fi

    sync_info=$(git -C "$current_dir" rev-list --left-right --count HEAD...@{u} 2>/dev/null)
    ahead_behind=""
    if [ -n "$sync_info" ]; then
        read -r ahead behind <<< "$sync_info"
        if [ "$ahead" != "0" ] || [ "$behind" != "0" ]; then
            ahead_behind=" ↑${ahead}↓${behind}"
        fi
    fi

    git_segment="🌿 ${branch} ${dirty_marker}${ahead_behind}"
fi

# ── weather segment ─────────────────────────────────────────────────────
weather_segment=""
if [ -n "$WEATHER_LAT" ] && [ -n "$WEATHER_LON" ]; then
    get_mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || echo 0; }

    now_epoch=$(date +%s)
    cache_age=999999
    [ -f "$WEATHER_CACHE" ] && cache_age=$((now_epoch - $(get_mtime "$WEATHER_CACHE")))

    if [ "$cache_age" -gt "$WEATHER_TTL" ]; then
        weather_json=$(curl -s --max-time 3 \
            "https://api.open-meteo.com/v1/forecast?latitude=${WEATHER_LAT}&longitude=${WEATHER_LON}&current=temperature_2m,weather_code,is_day&temperature_unit=${WEATHER_UNIT}" \
            2>/dev/null)
        if [ -n "$weather_json" ] && echo "$weather_json" | jq -e '.current' >/dev/null 2>&1; then
            echo "$weather_json" > "$WEATHER_CACHE"
        fi
    fi

    if [ -f "$WEATHER_CACHE" ]; then
        eval "$(jq -r '.current | "w_temp=" + (.temperature_2m // 0 | tostring | @sh) + "\nw_code=" + (.weather_code // 0 | tostring | @sh) + "\nw_is_day=" + (.is_day // 1 | tostring | @sh)' "$WEATHER_CACHE" 2>/dev/null)"
        if [ -n "$w_temp" ]; then
            case "$w_code" in
                0)                  [ "${w_is_day:-1}" = "0" ] && icon="🌙" || icon="☀️" ;;
                1)                  [ "${w_is_day:-1}" = "0" ] && icon="🌙" || icon="🌤️" ;;
                2)                  icon="⛅" ;;
                3)                  icon="☁️" ;;
                45|48)              icon="🌫️" ;;
                51|53|55|56|57)     icon="🌦️" ;;
                61|63|65|66|67)     icon="🌧️" ;;
                80|81|82)           icon="🌧️" ;;
                71|73|75|77|85|86)  icon="🌨️" ;;
                95|96|99)           icon="⛈️" ;;
                *)                  icon="🌡️" ;;
            esac
            temp_int=$(printf '%.0f' "$w_temp")
            unit_suffix="F"
            [ "$WEATHER_UNIT" = "celsius" ] && unit_suffix="C"
            weather_segment="${icon} ${temp_int}°${unit_suffix}"
        fi
    fi
fi

# ── assemble line 1 ─────────────────────────────────────────────────────
line1_parts=("🤖 ${model_name}" "📁 ${dir_name}")
[ -n "$git_segment" ] && line1_parts+=("$git_segment")
[ -n "$weather_segment" ] && line1_parts+=("$weather_segment")

line1=""
for part in "${line1_parts[@]}"; do
    if [ -z "$line1" ]; then
        line1="$part"
    else
        line1="${line1} ${SLATE}·${RESET} ${part}"
    fi
done

# ── context bar gradient (green→yellow→orange→red by fill position) ────
BAR_WIDTH=20

get_bucket_color() {
    local pos=$1 max=$2
    local pct=$((pos * 100 / max))
    local r g b
    if [ "$pct" -le 33 ]; then
        r=$((74 + (250 - 74) * pct / 33))
        g=$((222 + (204 - 222) * pct / 33))
        b=$((128 + (21 - 128) * pct / 33))
    elif [ "$pct" -le 66 ]; then
        local t=$((pct - 33))
        r=$((250 + (251 - 250) * t / 33))
        g=$((204 + (146 - 204) * t / 33))
        b=$((21 + (60 - 21) * t / 33))
    else
        local t=$((pct - 66))
        r=$((251 + (239 - 251) * t / 34))
        g=$((146 + (68 - 146) * t / 34))
        b=$((60 + (68 - 60) * t / 34))
    fi
    printf '\033[38;2;%d;%d;%dm' "$r" "$g" "$b"
}

render_context_bar() {
    local width=$1 pct=$2
    local filled=$((pct * width / 100))
    [ "$filled" -lt 0 ] && filled=0
    [ "$filled" -gt "$width" ] && filled=$width

    local output=""
    local i
    for ((i = 0; i < width; i++)); do
        if [ "$i" -lt "$filled" ]; then
            output="${output}$(get_bucket_color "$i" "$width")█"
        else
            output="${output}${SLATE}░"
        fi
    done
    printf '%s%s' "$output" "$RESET"
}

context_pct_int=${context_pct%%.*}
[ -z "$context_pct_int" ] && context_pct_int=0
context_bar=$(render_context_bar "$BAR_WIDTH" "$context_pct_int")

# ── usage percentage coloring (green/amber/orange/red thresholds) ──────
get_usage_color() {
    local pct_int="$1"
    if   [ "$pct_int" -ge 80 ]; then echo "$ROSE"
    elif [ "$pct_int" -ge 60 ]; then echo '\033[38;2;251;146;60m'
    elif [ "$pct_int" -ge 40 ]; then echo '\033[38;2;251;191;36m'
    else echo "$EMERALD"
    fi
}

# resets_at arrives as Unix epoch seconds; GNU date wants -d @epoch, BSD wants -r epoch
reset_time_str() {
    local ts="$1"
    case "$ts" in
        ''|*[!0-9]*) echo ""; return ;;
    esac
    { date -d "@$ts" "+%-I:%M%p" 2>/dev/null || date -r "$ts" "+%-I:%M%p" 2>/dev/null; } \
        | tr '[:upper:]' '[:lower:]'
}

# ── assemble line 2 ──────────────────────────────────────────────────────
line2="🧠 [${context_bar}] ${context_pct_int}% ctx"

if [ "$has_rate_limits" = "true" ]; then
    usage_5h_int=${usage_5h%%.*}
    [ -z "$usage_5h_int" ] && usage_5h_int=0
    usage_7d_int=${usage_7d%%.*}
    [ -z "$usage_7d_int" ] && usage_7d_int=0

    color_5h=$(get_usage_color "$usage_5h_int")
    color_7d=$(get_usage_color "$usage_7d_int")

    reset_str=""
    if [ -n "$usage_5h_reset" ]; then
        reset_time=$(reset_time_str "$usage_5h_reset")
        [ -n "$reset_time" ] && reset_str=" (resets ${reset_time})"
    fi

    line2="${line2} ${SLATE}·${RESET} ⏱ 5h ${color_5h}${usage_5h_int}%${RESET}${reset_str}"
    line2="${line2} ${SLATE}·${RESET} 📅 7d ${color_7d}${usage_7d_int}%${RESET}"
fi

printf '%b\n%b\n' "$line1" "$line2"
