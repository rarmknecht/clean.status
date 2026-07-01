# clean.status

A two-line Claude Code statusline: model, working directory, and git branch
status (plus optional weather) on line one; a color-gradient context-usage
bar and 5-hour/7-day rate-limit usage on line two.

Example output (colors omitted here since GitHub markdown can't render
truecolor ANSI — in a real terminal the context bar and usage percentages
render in a green→yellow→orange→red gradient based on how full/high they are):

```
🤖 sonnet-4.5 · 📁 my-project · 🌿 main ✓ · ☀️ 72°F
🧠 [████████████░░░░░░░░] 58% ctx · ⏱ 5h 22% (resets 3pm) · 📅 7d 61%
```

Segments that have no data are simply omitted — a non-git directory drops
the branch segment, a session before rate-limit data is available drops the
5h/7d segment, and weather is skipped entirely unless configured (see below).

## Requirements

- bash
- [jq](https://jqlang.org/)
- curl
- git

All four are commonly preinstalled on Linux/macOS, or a one-line
package-manager install away.

## Install

1. Download `statusline-command.sh` somewhere permanent, e.g.
   `~/.claude/statusline-command.sh`.
2. Make it executable:
   ```bash
   chmod +x ~/.claude/statusline-command.sh
   ```
3. Add it to `~/.claude/settings.json`:
   ```json
   {
     "statusLine": {
       "type": "command",
       "command": "~/.claude/statusline-command.sh"
     }
   }
   ```
   Merge this into your existing `settings.json` — don't overwrite the file.
   If you already have a `statusLine` key, replace its value with the block
   above.
4. Start a new Claude Code session. The two-line status should appear.

## Configuration

| Variable | Default | Description |
|---|---|---|
| `WEATHER_LAT` | unset | Latitude for the weather segment. If unset (along with `WEATHER_LON`), weather is omitted entirely. |
| `WEATHER_LON` | unset | Longitude for the weather segment. |
| `WEATHER_UNIT` | `fahrenheit` | `fahrenheit` or `celsius`. |

These must be set in the shell environment Claude Code itself launches from
(e.g. exported in your `.bashrc`/`.zshrc`), since the statusline script runs
as a subprocess of Claude Code, not of your interactive shell.

Weather data comes from the free [Open-Meteo](https://open-meteo.com/) API,
cached locally for 15 minutes at `/tmp/claude-statusline-weather-<user>.json`.

## Testing

```bash
bash statusline-command.test.sh
```

Runs a self-contained suite (it creates and cleans up throwaway git repos
under `/tmp` for the git-segment tests) and prints `--- all tests passed ---`
on success.

## License

MIT — see [LICENSE](LICENSE)
