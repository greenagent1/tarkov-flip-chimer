# Data flow

```mermaid
flowchart TD
    A[Menu and INI] --> B[Select mode and providers]
    B --> C[tarkov.dev JSON and ETag cache]
    B --> D[Optional Tarkov Market bulk request]
    C --> E[Local name lookup and BSG ID join]
    D --> E
    E --> F[Freshest valid quote and variant]
    F --> G[Reference and target per section]
    H[Prior changes by label] --> G
    G --> I[Table and active alerts]
    G --> J[Per-section entry state]
    J --> K[One WAV per cycle with new audible hits]
    G --> L[After all rows, append changed prices]
    L --> H
    L --> M[Optional JSONL snapshots]
    M -. startup seed .-> H
```

One PowerShell process owns the console, requests and rolling state. Small embedded C# types handle typed parsing, adaptive quantiles, console mode and PCM sample scaling. Bulk downloads trade transfer size for request counts independent of watchlist length. The key stays on a dedicated HTTP client with redirects disabled. There is no database or background service.

The free catalog and the ID-only join both preserve the market-specific `lastScan` timestamp. `Get-QuoteTime` resolves it before comparing sources or formatting age. Missing or malformed scan dates fall back to `updated`. This uses the existing response and adds no requests.

Each iteration starts eligible requests before waiting for results. The dual path can skip translations because the paid catalog supplies names. A failed paid catalog blocks that cycle. Current rows share a consistent history because updates happen after evaluation. Labels identify history, section names identify alert state. Reusing a label for unrelated items mixes samples.

For development, load functions with `. ./Check-TarkovPrices.ps1 -LibraryOnly` in a fresh shell. `-Mode pvp -Once` performs a real cycle without table or sound and still honors configured logging and retention. Use a clean extracted directory for smoke tests. The assistant calls the same pricing functions offline. Change-only logs cannot reconstruct every poll.

In a checkout, install Pester 5.7.1 and PSScriptAnalyzer 1.24.0 for development only. Run `./build/Verify.ps1` in each supported shell. Build from a clean checkout with `./build/Package.ps1` in PowerShell 7. The package uses a fixed allowlist and compares each entry with its source. Verify a download beside its checksum with `./build/Package.ps1 -VerifyZip <path>` from a matching Windows checkout.
