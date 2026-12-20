# Changelog

## 2.2.1

- Use tarkov.dev `lastScan` for quote age and source selection, falling back to `updated` if the scan timestamp is unavailable.
- Copy any profile from `examples/` beside `run.bat` without renaming. The launcher recognizes mode labels in filenames and offers a choice when several profiles match.
- Gave each mode a distinct watchlist and aligned the two-column examples by buy and sell direction.
- Fixed free PvP Season lookup, added single-key profile selection and an optional Windows shortcut.
- Added screenshots of free PvP and dual-source PvE, plus tests for profile selection and timestamp handling.
- Kept the crafting example on daily targets when a Tarkov Market key is added.

## 2.2.0

- Added a keyless first run, mode-specific examples and a silent display demo.
- Added offline tests, a portable assistant skill, bilingual guides and a verified ZIP with a SHA-256 checksum.
- Fixed missing-average sell alerts, free feed retries, missing source labels and expired history.
- Included the work prepared for 2.1 in `72653d3` through `09871f1`. Rolling and adaptive percentiles, per-mode profiles, live clock, optional third column, local WAV scaling and parallel requests ship together here.

## 2.0 · 2026-08-09 UTC

- Combined Tarkov Market and tarkov.dev quotes, added market modes, weighted averages, item labels, sound controls and a two-column alert layout (PR #1).
- Versioned ZIP names and release notes from merged pull requests (PR #2).

## Earlier history

- `14f0172` switched paid polling to bulk requests and added console resizing.
- `3e8dcc1` introduced release automation.
- `dbef7fd` introduced the PowerShell monitor on 2026-04-27.
