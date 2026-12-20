<img src="docs/images/icon.png" alt="" width="76" align="left">

# Tarkov Flip Chimer

**Play Tarkov, not the flea market.**

[![Release](https://img.shields.io/github/v/release/greenagent1/tarkov-flip-chimer)](https://github.com/greenagent1/tarkov-flip-chimer/releases/latest)
[![CI](https://github.com/greenagent1/tarkov-flip-chimer/actions/workflows/release.yml/badge.svg?branch=main)](https://github.com/greenagent1/tarkov-flip-chimer/actions/workflows/release.yml)
[![License](https://img.shields.io/github/license/greenagent1/tarkov-flip-chimer)](LICENSE)
![Windows](https://img.shields.io/badge/Windows-PowerShell%205.1%20%7C%207-0078D4)

[English](README.md) · [Русский](README.ru.md)

Leave this Windows console running while you raid or step away. It checks Escape from Tarkov flea prices and chimes when a watched item drops below your buy target or rises above your sell target.

**[Download the latest ZIP](https://github.com/greenagent1/tarkov-flip-chimer/releases/latest)** · Extract it, open `run.bat` and choose a mode. No key or INI edits needed for the free PvP and PvE feeds.

## When to use it

- **Restock near market lows.** Take ComTac VI and Meldonin into most raids? Use `Bp10` in the adaptive profile to catch prices near the bottom of their recent range.
- **Make each flea slot count.** You have GPUs, moonshine and filters in your stash but only one free slot. If GPUs are 12% above average while the rest are at typical prices, check the proceeds after fees before deciding what to list first.
- **Plan crafts.** Watch for discounts on sugar and water filters, then set a separate sell alert for the moonshine you produce.
- **Watch both sides of a flip.** Set two targets for the same Razor HD, for example a buy below ₽180,000 and a sale above ₽220,000. Check fees and available listings before trading.

![PvE watchlist with buy alerts for Water filter and Meds](docs/images/pve.png)

[How the monitor works and what to know about bans](#can-i-get-banned-for-using-it)

## Quick start

1. Under **Assets**, pick `tarkov-flip-chimer-v….zip` and extract all files together.
2. Launch `run.bat`. Press **1** for PvP, **2** for PvE or **3** for PvP Season. After two seconds PvP starts automatically. Season needs a key if the free feed is unavailable.
3. Look for `!!` beside active prices. A chime sounds on entry. Check the listing in-game before acting. Press Ctrl+C to stop.

## Choose a watchlist

Copy a profile from `examples` next to `run.bat` **without renaming it**. Back up any same-name file first. Restart and select the matching mode.

| Goal | Example | Filename |
|---|---|---|
| Rolling buy and sell targets for gear, meds and loot. | [Adaptive PvP](examples/config.pvp.ini) | `config.pvp.ini` |
| Percentage targets for hideout supplies, crafts and loot. | [PvE](examples/config.pve.ini) | `config.pve.ini` |
| Follow seasonal gear and supplies with independent targets. | [Season](examples/config.pvps.ini) | `config.pvps.ini` |
| Preview two columns with intentionally easy visual alerts and muted audio. | [Display demo](examples/demo/config.pvp.ini) | `config.pvp.ini` in a fresh copy |

The [starter list](config.example.ini) works across modes. Mix fixed prices, percentages and rolling percentiles. Set per-item sound, group rows into up to three panels and optionally keep local history. For example, this rule watches for a drop of more than 10% from the daily average.

```ini
[Item.Meldonin]
query = Meldonin injector
avgSource = avg24h
alert = B10%
```

## Can I get banned for using it?

The monitor runs independently, even with Tarkov closed. It fetches prices from [tarkov.dev](https://tarkov.dev) and optionally [Tarkov Market](https://tarkov-market.com) with a provider key. Your watchlist and thresholds are processed locally.

It never asks for game credentials, attaches to the Tarkov process, reads or modifies game memory, or simulates keystrokes or clicks. It displays prices in its own console and plays a chime. You make every purchase and sale yourself.

This is an independent project. We have no confirmation of official approval from Battlestate Games and cannot guarantee that you won’t be banned.

## FAQ

**Why is the in-game price different?** Public feeds are snapshots. Polling, provider delays, variants and disappearing listings all matter. An alert cannot guarantee a fill or profit.

**Why does Target show 0/20?** A rolling rule needs more price changes. Enable logging to carry recent observations across restarts. Fixed and percentage rules can work immediately.

## AI Agent Integration

The [Agent Skills](https://agentskills.io/specification) assistant is optional. The monitor runs without AI. Keep the bundled [skill](skills/tarkov-flip-chimer/SKILL.md) in place. From the extracted folder, copy the entire `skills/tarkov-flip-chimer` directory into `.agents/skills/` for [Codex](https://developers.openai.com/codex/skills/) or `.claude/skills/` for [Claude Code](https://code.claude.com/docs/en/skills). Create the parent folder if needed. Reopen the project and invoke `$tarkov-flip-chimer` or `/tarkov-flip-chimer` respectively. Refresh your copy on upgrade. Review agent permissions before allowing access to private data.

- “Compare Bp10 and Bp15 for Razor HD over the last two weeks. Leave my INI unchanged.”
- “Which three items should I list first if I have three slots?”
- “Добавь ComTac VI, ANA M1 и мельдонин в покупки по P10. Уточни варианты.”

## Documentation and credits

[Configuration and troubleshooting](docs/configuration.md) · [Architecture and tests](docs/architecture.md) · [Changelog](CHANGELOG.md) · [MIT license](LICENSE)

Market data provided by [tarkov.dev](https://tarkov.dev) · [Tarkov Market](https://tarkov-market.com).
