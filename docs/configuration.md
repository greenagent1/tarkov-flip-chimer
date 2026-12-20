# Configuration and troubleshooting

[Русский](configuration.ru.md) · [Architecture](architecture.md) · [Examples](../examples)

## Start and select a profile

Extract everything to a writable Windows folder. Run `run.bat` (prefers pwsh, otherwise powershell). Press 1 for PvP, 2 for PvE, 3 for PvP Season. Enter or two seconds selects PvP. Direct shortcuts accept `run.bat pvp`, `run.bat pve`, `run.bat pvps` or `run.bat default` (PvP). Run `run.bat shortcut` once to create `Tarkov Flip Chimer.lnk` beside the launcher. Recreate it after moving the folder. Classic console windows can also show the icon. Windows Terminal controls its own tab icons.

Copy files from `examples` beside `run.bat`. Only INIs in that folder are searched. Include exactly one mode token, `pvp`, `pve` or `pvps`, separated by dots, spaces, hyphens or underscores. For example, `pve.ini`, `gear-pvp.ini` and `config.pvps.early-raids.ini` all work. Matching ignores case. The tokens bak, backup, disabled, old and tmp exclude files.

If several profiles match, the menu lists `config.<mode>.ini` first, then others alphabetically. Press a digit for immediate selection or Enter for the first profile. With ten or more profiles, type the number and press Enter. Direct mode arguments and noninteractive launches select the first automatically. With no match, the fallback order is `config.pvp.ini`, `config.ini`, `config.example.ini`. The monitor reads one complete file.

Keep private files outside version control. INI is UTF-8. Sections and keys ignore case. Repeated sections merge and the last value wins. Semicolon or # starts a comment except in a hex color. Use a dot for decimals. True values are yes, true, on, 1 unless specified.

## [General]

| Key | Default and effect |
|---|---|
| `apiKey` | Empty or YOUR_API_KEY_HERE uses free quotes. Optional [Tarkov Market key](https://tarkov-market.com/dev/api) enables combined data. |
| `paidOnly` | no. With a key, skips free requests and free history rows. |
| `checkIntervalSecs` | 300 seconds of waiting between cycles. Fetch and rendering add time. |
| `gameMode` | pvp. In the generic INI identifies the market for the feed override. The launch selection controls play mode. |
| `tarkovDevMode` | Optional feed path segment for a matching profile. Defaults to regular, pve or probing pvp-season, season and pvps in order. |
| `soundFile`, `volume` | chime.wav relative to app, 80 out of 100. Use 8/16-bit PCM WAV. Zero mutes. Scaling leaves system volume unchanged. |
| `windowHeight`, `windowHeightOffset` | 0 means auto. Positive fixed rows override signed auto offset (0). Terminal limits apply. |
| `splitTriggers`, `alertWrapAfter` | no and 0. In two columns split alerts by panel or wrap by direction (buy left, sell right) above N rows. Wrapping takes precedence. In three panels alerts stay with their panel. |
| `adaptivePrices` | no. Enables price-level percentiles with frequency adjustment. |
| `historyPoints`, `historyMaxDays`, `historyMinObs` | 60 price changes, 7 days, at least 20 observations. Use positive integers. |
| `debug`, `debugFile` | no. Plain frames in analytics/debug-console.txt. Above 2 MiB keeps the latest 20 frames when possible. |

## Rows

```ini
[Item.XPS3 buy]
query = EOTech XPS3-0 holographic sight
label = XPS3-0
avgSource = avg24h
alert = Bp10
sound = yes
```

Every `[Item.unique name]` needs `query` and `alert`. Exact English name or short name wins over substring matches. `used=yes` chooses the cheapest match, otherwise the most expensive. This cannot verify durability. In combined mode `bsgId` can supply a free quote if the paid catalog lacks an exact name. It does not force a variant in normal lookup. `label` defaults to the section suffix. Share a label only across directions of the same item. `sound=no` keeps visual alerts. `target` is a legacy display-only integer override. It does not change the trigger.

Insert `[Separator.Title]` with optional `color=DarkGray`, another ConsoleColor or `#RRGGBB` (ANSI terminal). `[Column.Break]` starts a second panel and `[Column.Loot]` after it starts a third. Use a wide window or smaller font. Remove panel markers for one column.

## Targets in rubles

- Buy below `B90000`, sell above `S120000`. Omitted prefix means buy. Equality is silent. The first active cycle can chime. A new price inside the same range stays silent until the condition clears and returns.
- `avgSource` defaults to `avg7d`. Choose `avg24h`, an integer anchor or a decimal weight. Weekly 100,000 and daily 120,000 with weight 0.75 give 115,000 by adding 75% of the difference to weekly. Weights outside 0–1 extrapolate. Free mode substitutes daily for weekly and weights. `B10%` gives 103,500 and `S10%` gives 126,500. Missing required averages suppress percentage alerts. Diff shows deviation from the anchor.
- `Bp10` and `Sp90` interpolate sorted values at index (N−1) × percentile / 100. The default uses past percentage deviations from each observation's anchor. A P10 deviation of −8% applied to 100,000 gives 92,000. Only prior price changes count. Minimum sample size is the larger of historyMinObs and ceil(200 / min(q,100−q)). P10 needs 20 and P5 needs 40 with defaults. Size the window accordingly.
- Adaptive mode uses raw prices. With 20 sorted values 100 through 119, P10 lies at index 1.9 and rounds to 102. Up to 32 extra changes test the base threshold on prior windows. With at least 20 such checks and a desired tail below 49%, half the difference between desired and observed hit rates adjusts the tail, bounded between half the requested tail and the smaller of twice that tail and 49%. Zero hits at Bp10 moves the calculation to P15. `minPremiumPct=3` floors an adaptive sell at 103,000 for a valid 100,000 anchor. Targets round to whole rubles, ties to even.
- `*` marks calculated values. `n/N` shows warmup, `!!` an active condition, yellow Updated a changed quote. The clock advances between requests.

## Sources and history

The free client downloads json.tarkov.dev items and English names, keeps ETags in memory and reuses parsed responses on 304. Paid requests use api.tarkov-market.app with an x-api-key header. In combined mode paid names join free prices by BSG ID.

The `Updated` column and source selection use the same timestamp. For tarkov.dev the monitor uses the selected market’s `lastScan`. Only a missing, blank or unparseable scan falls back to `updated`. That field can reflect an item edit, so the fallback age is approximate. Tarkov Market uses `updated`.

Times are compared in UTC. For example, a 10:00 scan with an 11:00 item update loses to a 10:30 TM quote. A valid free timestamp wins price and daily average when strictly newer or when TM has no valid time. TM wins ties and cases where both dates are unknown. It supplies the weekly average. An unknown quote age displays as a blank cell.

Free failure can leave paid quotes usable. A combined feed 404 disables the free leg for the session. Paid failure skips the cycle. Free-only failures retry, except Season exits at startup if no feed is found. With a key it can continue paid-only.

Under `[Logging]`, `enabled=yes` (default no) appends a JSONL snapshot on the first successful cycle and when any tracked price changes. `path` defaults to `analytics/prices.log.jsonl`. Use `analytics/prices.pvp.log.jsonl` to substitute the selected mode automatically. Optional `maxEntries` and `maxSizeKB` trim oldest lines at startup, stricter limit wins. Blank or zero disables that limit. Percentile profiles can seed from the last 1,200 lines within 32 MiB. Untagged legacy frames are accepted. Avoid mixing modes in old files. Logs are private and cannot prove trades or continuous coverage.

## Troubleshooting

- Missing item or unexpected price? Check mode, exact variant, updated time and feed availability. Restart after changing a profile. Verify offers in-game.
- No sound? Check volume, WAV format, per-row sound, strict direction, available history and whether the alert is already active.
- No data? Check connectivity and provider access. For a clean free test extract a fresh copy. Never share a key or full debug log.
- Invalid layout? Widen the terminal, shorten labels to 20 characters or remove column markers. Validate with `./skills/tarkov-flip-chimer/scripts/Test-Config.ps1 -Path config.ini`.
