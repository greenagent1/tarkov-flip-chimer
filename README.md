# tarkov-flip-chimer

A PowerShell price-alert tool for Escape from Tarkov's flea market.
It polls prices on a configurable interval and plays a **chime** sound the moment a tracked item hits your buy or sell threshold — so you can flip deals without staring at the screen.

## Features

- **Buy alerts** — chime when a price drops below your target (fixed value or % below average)
- **Sell alerts** — chime when a price spikes above your target
- **Live dashboard** — scrolling console table with current price, target, Diff%, 24h average, and time since last update
- **Duplicate suppression** — the chime fires again only when the price actually changes, not every poll cycle
- **Free mode** — works out of the box via [tarkov.dev](https://tarkov.dev) with no account required
- **Game modes** — separate watchlists and alert thresholds for PvP, PvE and PvP Season

## How prices are collected

The script requests prices from APIs and displays them in a separate console. It does not read game memory or control the game client.

## Requirements

- Windows 10 / 11
- PowerShell 5.1 or later (ships with Windows)
- *(Optional)* A paid API key from [tarkov-market.com/dev/api](https://tarkov-market.com/dev/api) for faster, more reliable data and 7-day averages. PvP Season requires a key if season data is unavailable on tarkov.dev at startup.

## Quick start

1. **Create your config** — copy `config.example.ini` to `config.ini`.

2. *(Optional)* **Add an API key** — subscribe to tarkov-market.com, open the API section, and paste your key into `config.ini`.
   Without a key the tool uses [tarkov.dev](https://tarkov.dev) for free (could be slower and less reliable).
   See [`how-to-get-api-key.png`](how-to-get-api-key.png) for a screenshot.

   ![How to get API key](how-to-get-api-key.png)

3. **Add items to watch** — one `[Item.<Label>]` section per item.
   Search for the item on [tarkov-market.com](https://tarkov-market.com) and use its name as the `query` value (see [`where-to-get-item-name.png`](where-to-get-item-name.png)):

   ![Where to get item name](where-to-get-item-name.png)

   ```ini
   [Item.PACA]
   query = PACA Soft Armor
   alert = 29000          ; buy when price < 29 000 ₽

   [Item.Bitcoin]
   query     = physical bitcoin
   avgSource = avg24h
   alert     = S7%        ; sell when price > 7% above 24h average
   ```

4. **Run** — double-click `run.bat` (or open a terminal and run `.\Check-TarkovPrices.ps1`).

## Choosing a mode

`run.bat` opens the mode selector. Press a number within **2 seconds**. The selection takes effect immediately. Press Enter or wait to start PvP.

| Key | Mode | Config | Skip the prompt |
|---|---|---|---|
| 1 | PvP | `config.pvp.ini` | `.\run.bat pvp` |
| 2 | PvE | `config.pve.ini` | `.\run.bat pve` |
| 3 | PvP Season | `config.pvps.ini` | `.\run.bat pvps` |

To use a separate watchlist, copy `config.ini` to the corresponding filename. The monitor reads one complete file. If the mode file is missing, it tries `config.pvp.ini`, then `config.ini`. The selected mode takes precedence over any old `gameMode` setting.

You can also skip the prompt in PowerShell with `.\Check-TarkovPrices.ps1 -Mode pve`, for example.

## Configuration reference

### `[General]`

The table shows defaults for omitted keys. The sample config sets the polling interval to 61 seconds and the volume to 5.

| Key | Default | Description |
|---|---|---|
| `apiKey` | — | tarkov-market.com API key. Leave blank or as placeholder to use tarkov.dev for free |
| `checkIntervalSecs` | `300` | Seconds between API polls |
| `tarkovDevMode` | (auto) | Override the free feed path at `json.tarkov.dev/<mode>/` for the mode named in the filename. In a shared `config.ini`, the legacy `gameMode` field identifies which mode the override applies to (default `pvp`). |
| `soundFile` | `tarkov-prices.ico` | Icon for a `run.bat` shortcut. In the shortcut properties, select **Change Icon** and choose this file. |
| `chime.wav` | Path to the chime sound (relative to the script folder) |
| `volume` | `80` | Playback volume 0–100. Only active alerts play a sound on startup. Zero mutes all sounds. Use 8/16-bit PCM WAV. |
| `paidOnly` | `no` | With an API key, use only tarkov-market.app and skip free quotes in the log. |
| `windowHeight` | auto | Set the console height in rows at startup, e.g. `windowHeight = 80`. A positive integer overrides `windowHeightOffset` and is limited to 5 rows minimum and the console maximum. Leave blank or set to `0` for automatic sizing. |
| `windowHeightOffset` | `0` | Adjust auto-computed console window height in rows. Negative shrinks (e.g. `-7`), positive grows (e.g. `+3`). |
| `debug` | `no` | `yes` mirrors every rendered frame (table + alerts, no colors) to `debugFile` — useful for diagnosing bad data or misaligned columns without needing to screenshot the console |
| `debugFile` | `analytics/debug-console.txt` | Path for the debug mirror log (relative to the script folder) |
| `alertWrapAfter` | off | Wrap alerts within each column in two- or three-column mode. |
| `splitTriggers` | `no` | Two-column mode only. Applies symmetrically to both sides — see below |

### `[Item.<Label>]`

| Key | Default | Description |
|---|---|---|
| `query` | — | Search string sent to the API (**required**) |
| `alert` | — | Alert threshold (**required**) — see format below |
| `label` | section name | Display name in the table. Set this to give two sections the same on-screen label (e.g. one buy + one sell tracker for the same item) |
| `avgSource` | `avg7d` | Reference average: `avg7d`, `avg24h`, a decimal weight (e.g. `0.7`, `1.3`) blending the two, or an integer fixed price. See [Weighted `avgSource`](#weighted-avgsource) |
| `used` | `no` | `yes` = track the cheapest (worn) variant; `no` = most expensive (new) |

**Alert format**

| Example | Meaning |
|---|---|
| `15000` | Buy when price < 15 000 ₽ |
| `B15000` | Same as above (explicit buy) |
| `S45000` | Sell when price > 45 000 ₽ |
| `B15%` | Buy when price is more than 15% below `avgSource` |
| `S7%` | Sell when price is more than 7% above `avgSource` |
| `Bp10` | Buy when the price lands in the cheapest 10% relative to `avgSource` over the recent window |
| `Sp90` | Sell when the price lands in the priciest 10% |

**Rolling thresholds (`p` form)**

A fixed percentage is pinned to whatever the item looked like when you calibrated it. Once the
price starts drifting — fresh wipe, an item bleeding down for weeks or ramping up — the threshold
goes stale: the alert either never clears or never fires.

`Bp10` takes the 10th percentile of the price's deviation from `avgSource` over the item's own
recent history and recomputes it every cycle. Actual alert frequency depends on the market.

History is seeded from the log (`[Logging] path`) at startup and kept in memory afterwards. The
window is configured in `[General]`:

| Key | Default | Meaning |
|---|---|---|
| `adaptivePrices` | `no` | Use price levels and adjust the percentile using the last 20–32 baseline checks. Until enough observations accumulate, Target shows the count and alerts stay off. Set `minPremiumPct = 3` on a sell item to require at least 3% above the reference. |
| `historyPoints` | `60` | how many recent **price changes** to keep per item |
| `historyMaxDays` | `7` | and no older than this many days |
| `historyMinObs` | `20` | Minimum observations. `— 14/20` means 14 valid changes so far, with no active threshold yet. |

In Target, `50,000*` marks a calculated price (percentile or percentage). Fixed prices have no star.

Only price changes count: an offer that sits unchanged for an hour would otherwise dominate the
whole distribution.

#### Same item, two directions

Section headers must be unique, but two sections can share the same display label via `label`. Useful for tracking buy and sell triggers on the same item without arrow-suffixed names:

```ini
[Item.BitcoinBuy]
query     = physical bitcoin
label     = Bitcoin
avgSource = avg24h
alert     = B5%

[Item.BitcoinSell]
query     = physical bitcoin
label     = Bitcoin
avgSource = avg24h
alert     = S7%
```

Both rows render as `Bitcoin` in the table — the buy and sell trackers stay independent (separate alert state, separate triggers), but the labels match.

#### Weighted `avgSource`

`avgSource` accepts a decimal **weight** that blends the two API averages:

```
refAvg = avg7d + w * (avg24h - avg7d)
       = avg7d * (1 − w) + avg24h * w
```

A decimal point in the value is the marker — `1.0` is a weight, `1` is a fixed price.

| `avgSource` | Meaning |
|---|---|
| `0.0` | pure `avg7d` (most stable, slowest to react) |
| `0.5` | midpoint between the two |
| `1.0` | pure `avg24h` (most responsive, noisier) |
| `0.7` | mostly 24h, slightly anchored to 7d |
| `1.3` | extrapolates **past** `avg24h`, amplifying the recent trend (the gap between 7d and 24h) |
| `2.0` | doubles the trend signal — aggressive |

**The point.** The current price wiggles minute-to-minute around its average. When `avg24h ≈ avg7d`, the market is calm and `refAvg` barely moves regardless of `w` — so minor wiggles don't push you across the trigger. When `avg24h` drifts away from `avg7d`, that's a real recent shift, and `w > 1` makes `refAvg` lean into it harder so the alert reacts faster.

**Worked numbers** (with `avg7d = 100 000 ₽`):

| Market | `avg24h` | `w=0.0` | `w=0.5` | `w=0.7` | `w=1.0` | `w=1.3` | `w=2.0` |
|---|---:|---:|---:|---:|---:|---:|---:|
| Calm | 100 500 | 100 000 | 100 250 | 100 350 | 100 500 | 100 650 | 101 000 |
| Up trend +5% | 105 000 | 100 000 | 102 500 | 103 500 | 105 000 | 106 500 | 110 000 |
| Down trend −3% | 97 000 | 100 000 |  98 500 |  97 900 |  97 000 |  96 100 |  94 000 |

In a calm market the choice of `w` barely matters (the row stays close to 100k either way). In a trending market `w` decides how aggressively `refAvg` follows the trend.

**Free mode.** `avg7d` is unavailable through the free API, so a decimal weight automatically falls back to `avg24h` when no key is configured.

**Examples:**

```ini
; Stable reference — buy if price drops 15% below the 7-day average,
; ignore short-term spikes.
[Item.WaterFilter]
query     = water filter
avgSource = avg7d         ; same as 0.0
alert     = B15%

; Smoothed midpoint — react to recent shifts but don't chase 24h noise.
[Item.LedX]
query     = LEDX
avgSource = 0.5
alert     = B10%

; Mostly 24h with a slight anchor to 7d — fast, but resists single-spike noise.
[Item.GpuBuy]
query     = Graphics card
label     = GPU
avgSource = 0.7
alert     = B12%

; Trend-amplified — refAvg pushes past 24h in the direction the 7d→24h
; gap points to. Useful for sell triggers when prices are climbing.
[Item.GpuSell]
query     = Graphics card
label     = GPU
avgSource = 1.3
alert     = S10%
```

### `[Separator.<Label>]`

Inserts a labeled divider line between item rows. Position in the file determines where it appears. The label is taken from the section name.

| Key | Default | Description |
|---|---|---|
| `color` | `DarkGray` | Line color — any PowerShell ConsoleColor name or `#RRGGBB` hex |

**Named colors** (PowerShell ConsoleColor):

| Color | | Color | |
|---|---|---|---|
| `Black` | | `DarkBlue` | |
| `DarkGreen` | subdued green | `DarkCyan` | subdued cyan |
| `DarkRed` | subdued red | `DarkMagenta` | purple-ish |
| `DarkYellow` | brown / olive | `DarkGray` | dim *(default)* |
| `Gray` | neutral | `Blue` | |
| `Green` | buy / positive | `Cyan` | info |
| `Red` | sell / negative | `Magenta` | bright purple |
| `Yellow` | alert | `White` | bright |

**Hex colors** — any RGB value via `#RRGGBB`, e.g. `#8B4513` (brown), `#6A0DAD` (purple), `#4B8BBE` (Python blue).

```ini
[Separator.Armor & Gear]
color = DarkCyan

[Separator.Valuables]
color = #8B6914
```

### `[Column.Break]`

Add `[Column.Loot]` after `[Column.Break]` to put the remaining sections and their alerts in a third column.

Optional. If present, splits the output into two side-by-side columns separated by a vertical bar (`│`) — sections above this line render in the left column, sections below render in the right. Useful when the item list is long: window becomes ~2× wider and ~2× shorter. Without `[Column.Break]`, single-column layout is used. This section holds no keys of its own — its presence (and position in the file) is what triggers two-column mode.

The bottom alert list's layout is controlled by `alertWrapAfter` and `splitTriggers` in **`[General]`**, not here — they describe the alert list as a whole and apply symmetrically to both the buy and sell side, so they don't belong to "the right column". They only take effect once `[Column.Break]` is present. Checked in this order:

| Key | Default | Notes |
|---|---|---|
| `alertWrapAfter` | off | Buy alerts always render in the left half, sell alerts always in the right half — never mixed. Once either half exceeds this many rows, it wraps into its own extra sub-column(s), so a lopsided burst (e.g. 20 buy alerts, 1 sell) never grows one side past the console window. Takes priority over `splitTriggers` when both are set (`splitTriggers` still applies below the threshold). |
| `splitTriggers` | `no` | If `yes` (and `alertWrapAfter` didn't kick in), triggers from left-column items appear bottom-left, from right-column items bottom-right. Handy when left is your buy list and right is your sell list — but with no count cap, a lopsided burst still grows that side as tall as an unsplit list would; prefer `alertWrapAfter` to bound that. |

If neither is set, alerts render as one plain vertical list.

```ini
[General]
apiKey         = YOUR_API_KEY_HERE
alertWrapAfter = 10    ; buy alerts left, sell alerts right; each side wraps
                       ; into its own sub-column(s) past 10 rows
splitTriggers  = yes   ; fallback while alert counts are under alertWrapAfter

[Item.PACA]
query = PACA Soft Armor
alert = 29000

[Column.Break]

[Item.Hawk]
query = Gunpowder "Hawk"
alert = S25000
```

### `[Logging]`

Optional. When enabled, appends a JSON Lines entry per cycle to a log file. A new line is written only when at least one item's current price changed since the previous cycle (the very first cycle is always written so the starting state is captured). Each entry mirrors the data shown on screen.

| Key | Default | Description |
|---|---|---|
| `enabled` | `no` | `yes` to turn the JSON log on |
| `path` | `analytics/prices.log.jsonl` | Path relative to the script folder. In names like `prices.pvp.log.jsonl`, the selected mode replaces `pvp`, `pve` or `pvps`. When loading history from a shared log, the monitor skips entries tagged with another mode. |
| `maxEntries` | — | On startup, keep at most N most recent lines (empty = no limit) |
| `maxSizeKB` | — | On startup, trim oldest lines so the file fits in N KB (empty = no limit). Both can be set; whichever is more strict wins |

```ini
[Logging]
enabled    = yes
maxEntries = 5000
maxSizeKB  = 1024
```

## Files

| File | Description |
|---|---|
| `Check-TarkovPrices.ps1` | Main monitoring script |
| `run.bat` | Launches the monitor |
| `config.example.ini` | Config template — copy to `config.ini` and edit |
| `tarkov-prices.ico` | Icon for a `run.bat` shortcut. In the shortcut properties, select **Change Icon** and choose this file. |
| `chime.wav` | Default alert sound |

## License

MIT
