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

![PvE watchlist with buy alerts for Water filter and Meds](docs/images/pve.png)

## Quick start

1. Under **Assets**, pick `tarkov-flip-chimer-v….zip` and extract all files together.
2. Launch `run.bat`. Press **1** for PvP, **2** for PvE or **3** for PvP Season. After two seconds PvP starts automatically. Season needs a key if the free feed is unavailable.
3. Look for `!!` beside active prices. A chime sounds on entry. Check the listing in-game before acting. Press Ctrl+C to stop.

## Choose a watchlist

Copy a profile from `examples` next to `run.bat` **without renaming it**. Back up any same-name file first. Restart and select the matching mode.

| Goal | Example | Filename |
|---|---|---|
| Restock armor, headsets and meds near recent lows. Track a scope in both directions for flips. | [Adaptive PvP](examples/config.pvp.ini) | `config.pvp.ini` |
| Buy hideout and crafting supplies, then watch output prices and choose which loot to sell with limited slots. | [PvE](examples/config.pve.ini) | `config.pve.ini` |
| Follow seasonal gear and supplies with independent targets. | [Season](examples/config.pvps.ini) | `config.pvps.ini` |
| Preview two columns with intentionally easy visual alerts and muted audio. | [Display demo](examples/demo/config.pvp.ini) | `config.pvp.ini` in a fresh copy |

The [starter list](config.example.ini) works across modes. Mix fixed prices, percentages and rolling percentiles. Set per-item sound, group rows into up to three panels and optionally keep local history. For example, this rule watches for a drop of more than 10% from the daily average.

```ini
[Item.Meldonin]
query = Meldonin injector
avgSource = avg24h
alert = B10%
```

## FAQ

**Why is the in-game price different?** Public feeds are snapshots. Polling, provider delays, variants and disappearing listings all matter. An alert cannot guarantee a fill or profit.

**What does the app access?** It downloads external market data and matches names locally. An optional Tarkov Market key adds a second source and weekly averages. No game credentials, game memory access, client automation or transactions. This independent project has no official endorsement or ban guarantee.

**Why does Target show 0/20?** A rolling rule needs more price changes. Enable logging to carry recent observations across restarts. Fixed and percentage rules can work immediately.

## AI Agent Integration

The [Agent Skills](https://agentskills.io/specification) assistant is optional. The monitor runs without AI. Keep the bundled [skill](skills/tarkov-flip-chimer/SKILL.md) in place. From the extracted folder, copy the entire `skills/tarkov-flip-chimer` directory into `.agents/skills/` for [Codex](https://developers.openai.com/codex/skills/) or `.claude/skills/` for [Claude Code](https://code.claude.com/docs/en/skills). Create the parent folder if needed. Reopen the project and invoke `$tarkov-flip-chimer` or `/tarkov-flip-chimer` respectively. Refresh your copy on upgrade. Review agent permissions before allowing access to private data.

- “Compare Bp10 and Bp15 for Razor HD over the last two weeks. Leave my INI unchanged.”
- “Which three items should I list first if I have three slots?”
- “Добавь ComTac VI, ANA M1 и мельдонин в покупки по P10. Уточни варианты.”

## Documentation and credits

[Configuration and troubleshooting](docs/configuration.md) · [Architecture and tests](docs/architecture.md) · [Changelog](CHANGELOG.md) · [MIT license](LICENSE)

Market data provided by [tarkov.dev](https://tarkov.dev) · [Tarkov Market](https://tarkov-market.com).
