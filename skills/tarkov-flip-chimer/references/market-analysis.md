# Market evidence

Use the scripts directory in SKILL.md as `$tools`. `& "$tools/Get-Quotes.ps1" -Query 'Salewa' -Game pvp` fetches public catalog data. Supply `-Config ./config.pvp.ini` only for the selected mode's personal settings and configured market access. Keys stay inside the process. Compare `free.lastScan` with `paid.updated` in UTC for the same market and ID. Use `free.updated` only if the scan is missing or invalid. It may reflect an item edit. Report `selected.updated` as the monitor’s effective time and distinguish it from `fetchedUtc`. Treat absent times as unknown. If unavailable, identify the failing provider. Never use a provider average as a price series.

```powershell
& "$tools/Measure-History.ps1" -Path ./analytics/prices.pvp.log.jsonl -Game pvp -Label 'XPS3-0' -Since ([datetimeoffset]::Now.AddDays(-14)) -Alerts B30000,'B10%',Bp10,Bp15 -Average avg24h -Adaptive -Points 40 -GapSeconds 183
```

Use the actual display label, mode, path, history limits (`-MaxDays`, `-MinObs`, `-Points`), `-Premium`, `-Free` for keyless fallback or `-PaidOnly` for paid filtering. Use `-IncludeLegacy` only after establishing the mode of untagged frames. For residual percentiles omit `-Adaptive`. Run identical time bounds with `-Since` and `-Until` per strategy. Optional local analysis scripts may exist. Inspect their code and semantics before using them, prefer the bundled helpers.

Report UTC range, sample count, sources, last log time (distinct from quote update), gaps, coverage, invalid frames, and observations versus changes. Each row samples one label per saved frame, including unchanged prices when other items moved. Show raw min/max/mean, median and percentiles, population standard deviation in rubles, endpoint change and potential 1.5 IQR outliers. Compare subperiods before inferring a trend. Hour and weekday buckets use the computer's local time, at least ten samples and three dates per bucket. Flag sparse coverage and sampling bias.

Time estimates carry a quote only to the next valid frame within GapSeconds (default 180, start around three polling intervals). Missing rows, malformed frames and long gaps interrupt coverage. Never extrapolate beyond the last row. Show sensitivity to this cap. Time percentiles use cumulative seconds. Both distributions may miss market moves.

Replay uses earlier changes only, including available pre-period warmup. It cannot reconstruct unsaved cycles, restarts, or prior config changes. Compare current and proposed rules in a table of eligible observations, hits/eligible, range entries, active/eligible seconds, last target and savings relative to the specified baseline. The first active row after a break counts as an entry. Report zero eligibility separately. Tune on earlier data and reserve a later period to check recommendations.
