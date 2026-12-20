#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('pvp','pve','pvps','default')]
    [string]$Mode = 'pvp',
    [switch]$ChooseMode,
    [switch]$LibraryOnly,
    [switch]$CreateShortcut,
    [switch]$Once
)

if (-not ('PriceWindow' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public class MarketQuote {
    public string name { get; set; }
    public string shortName { get; set; }
    public string bsgId { get; set; }
    public string updated { get; set; }
    public long? price { get; set; }
    public long? avg24hPrice { get; set; }
    public long? avg7daysPrice { get; set; }
}
public class DevQuote {
    public string lastScan { get; set; }
    public long? lastLowPrice { get; set; }
    public long? avg24hPrice { get; set; }
    public string updated { get; set; }
}
public class DevCatalog {
    public System.Collections.Generic.Dictionary<string,DevQuote> items { get; set; }
}
public class DevFeed {
    public DevCatalog data { get; set; }
}
public class PriceFrame {
    public string time { get; set; }
    public string gameMode { get; set; }
    public PriceSample[] items { get; set; }
}
public class PriceSample {
    public string label { get; set; }
    public string source { get; set; }
    public long? currentPrice { get; set; }
    public long? avg24h { get; set; }
    public long? avg7d { get; set; }
}
public static class PriceWindow {
    static double Quantile(long[] prices, int end, int size, double p) {
        int n = Math.Min(size, end);
        var sorted = new long[n];
        Array.Copy(prices, end-n, sorted, 0, n);
        Array.Sort(sorted);
        double k = (n-1)*p;
        int i = (int)k;
        return sorted[i] + (sorted[Math.Min(n-1,i+1)]-sorted[i])*(k-i);
    }
    // Evaluate each previous quote against only the prices known before it.
    public static long Target(long[] prices, int size, double percentile, bool buy) {
        double p = percentile / 100;
        double tail = buy ? p : 1-p;
        int start = Math.Max(size, prices.Length-32);
        int count = prices.Length-start;
        if (count >= 20 && tail < .49) {
            int hits = 0;
            for (int i=start; i<prices.Length; i++) {
                long threshold = (long)Math.Round(Quantile(prices,i,size,p));
                if (buy ? prices[i]<threshold : prices[i]>threshold) hits++;
            }
            double delta = .5*(tail - (double)hits/count);
            delta = Math.Max(-tail/2, Math.Min(Math.Min(.49-tail,tail),delta));
            p += buy ? delta : -delta;
        }
        return (long)Math.Round(Quantile(prices,prices.Length,size,p));
    }
}
public static class WinAudio {
    // Scale the WAV samples locally. Never change the Windows mixer volume.
    public static byte[] ReadWave(string path, int volume) {
        byte[] bytes = System.IO.File.ReadAllBytes(path);
        int bits = 0;
        for (int i=12; i<=bytes.Length-8;) {
            string id = System.Text.Encoding.ASCII.GetString(bytes,i,4);
            int length = BitConverter.ToInt32(bytes,i+4);
            i += 8;
            if (length<0 || length>bytes.Length-i) break;
            if (id=="fmt " && length>=16 && BitConverter.ToInt16(bytes,i)==1)
                bits = BitConverter.ToInt16(bytes,i+14);
            if (id=="data" && (bits==16 || bits==8)) {
                int end = i+length;
                if (bits==8) {
                    for (;i<end;i++) bytes[i]=(byte)(128+(bytes[i]-128)*volume/100);
                } else {
                    for (;i+1<end;i+=2) {
                        int sample = BitConverter.ToInt16(bytes,i)*volume/100;
                        bytes[i]=(byte)sample;
                        bytes[i+1]=(byte)(sample>>8);
                    }
                }
                return bytes;
            }
            i += length+(length&1);
        }
        throw new System.IO.InvalidDataException("Expected an 8- or 16-bit PCM WAV file.");
    }
}
public class WinConsole {
    [DllImport("kernel32.dll")] static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll", CharSet=CharSet.Unicode)]
    static extern IntPtr LoadImage(IntPtr module, string path, uint type, int cx, int cy, uint flags);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)]
    static extern IntPtr SendMessage(IntPtr window, uint message, IntPtr param, IntPtr data);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);
    public static void SetIcon(string path) {
        IntPtr window = GetConsoleWindow();
        if (window == IntPtr.Zero || !IsWindowVisible(window)) return;
        // Classic console only. Windows Terminal manages its own tab icons.
        for (int size=0; size<=1; size++) {
            int pixels = size == 0 ? 16 : 32;
            IntPtr icon = LoadImage(IntPtr.Zero, path, 1, pixels, pixels, 0x10); // IMAGE_ICON, LR_LOADFROMFILE
            if (icon != IntPtr.Zero) SendMessage(window, 0x80, new IntPtr(size), icon); // WM_SETICON
        }
    }
    [DllImport("kernel32.dll")] public static extern IntPtr GetStdHandle(int nStdHandle);
    [DllImport("kernel32.dll")] public static extern bool GetConsoleMode(IntPtr hConsoleHandle, out uint lpMode);
    [DllImport("kernel32.dll")] public static extern bool SetConsoleMode(IntPtr hConsoleHandle, uint dwMode);
}
'@
}

function Disable-ConsoleQuickEdit {
    try {
        $STD_INPUT_HANDLE      = -10
        $ENABLE_QUICK_EDIT     = 0x0040
        $ENABLE_EXTENDED_FLAGS = 0x0080
        $h = [WinConsole]::GetStdHandle($STD_INPUT_HANDLE)
        if ($h -eq [IntPtr]::Zero -or $h -eq [IntPtr]-1) { return }
        $mode = 0
        if ([WinConsole]::GetConsoleMode($h, [ref]$mode)) {
            $newMode = ($mode -band -bnot $ENABLE_QUICK_EDIT) -bor $ENABLE_EXTENDED_FLAGS
            [WinConsole]::SetConsoleMode($h, $newMode) | Out-Null
        }
    } catch {}
}

function Play-SoundWithVolume {
    param([string]$FilePath, [int]$Volume)
    if ($Volume -le 0) { return }
    if (-not $script:player) {
        $stream = [IO.MemoryStream]::new([WinAudio]::ReadWave($FilePath, $Volume))
        $script:player = [System.Media.SoundPlayer]::new($stream)
        $script:player.Load()
    }
    $script:player.Play()
}

function Read-GameMode {
    if ([Console]::IsInputRedirected) { return 'pvp' }

    Write-Host '1 = PvP    2 = PvE    3 = PvP Season    (Enter or 2s = PvP)'
    $timer = [Diagnostics.Stopwatch]::StartNew()
    while ($timer.ElapsedMilliseconds -lt 2000) {
        if ([Console]::KeyAvailable) {
            switch ([Console]::ReadKey($true).KeyChar) {
                '1'  { return 'pvp' }
                '2'  { return 'pve' }
                '3'  { return 'pvps' }
                "`r" { return 'pvp' }
            }
        }
        Start-Sleep -Milliseconds 25
    }
    return 'pvp'
}

function Read-IniFile {
    param([string]$Path)
    $result  = [ordered]@{}
    $section = '__global__'
    $result[$section] = [ordered]@{}
    foreach ($line in [System.IO.File]::ReadAllLines($Path)) {
        $line = $line.Trim()
        if ($line -eq '' -or $line -match '^[;#]') { continue }
        if ($line -match '^\[(.+)\]$') {
            $section = $Matches[1].Trim()
            if (-not $result.Contains($section)) { $result[$section] = [ordered]@{} }
            continue
        }
        if ($line -match '^([^=]+)=(.*)$') {
            $key   = $Matches[1].Trim()
            $value = $Matches[2].Trim()
            if ($key -eq 'color' -and $value -match '^(#[0-9a-f]{6})(?:\s*[;#].*)?$') {
                $value = $Matches[1]
            } else {
                $value = $value -replace '\s*[;#].*$', ''
            }
            $result[$section][$key] = $value
        }
    }
    return $result
}

function Get-SharedHttpClient {
    if (-not $script:http) {
        if ($PSVersionTable.PSVersion.Major -lt 6) {
            try {
                [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            } catch {}
            Add-Type -AssemblyName System.Net.Http
        }
        $handler = New-Object System.Net.Http.HttpClientHandler
        $handler.AutomaticDecompression = [System.Net.DecompressionMethods]::GZip -bor [System.Net.DecompressionMethods]::Deflate
        $script:http = New-Object System.Net.Http.HttpClient($handler)
        $script:http.Timeout = [TimeSpan]::FromSeconds(30)
        $script:http.DefaultRequestHeaders.Add('Accept', 'application/json')
        $script:http.DefaultRequestHeaders.Add('User-Agent', 'tarkov-flip-chimer')
    }
    return $script:http
}

function ConvertFrom-JsonCompat {
    param([string]$Json)
    if ($PSVersionTable.PSVersion.Major -ge 6) {
        return ($Json | ConvertFrom-Json -AsHashtable -Depth 100)
    }
    # Windows PowerShell 5.1: ConvertFrom-Json throws on keys that differ only by
    # case (the tarkov.dev translations file has some). JavaScriptSerializer's
    # Dictionary<string,object> is case-sensitive and tolerates them.
    if (-not $script:jsSerializer) {
        Add-Type -AssemblyName System.Web.Extensions
        $script:jsSerializer = New-Object System.Web.Script.Serialization.JavaScriptSerializer
        $script:jsSerializer.MaxJsonLength  = [int]::MaxValue
        $script:jsSerializer.RecursionLimit = 1000
    }
    return $script:jsSerializer.DeserializeObject($Json)
}

$script:httpCache = @{}
$script:pendingGets = @{}

function Start-CachedJsonGet {
    param([string]$Uri)
    $client = Get-SharedHttpClient
    $cached = $script:httpCache[$Uri]
    $req = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get, $Uri)
    if ($cached.ETag) {
        $null = $req.Headers.TryAddWithoutValidation('If-None-Match', $cached.ETag)
    }
    try { $script:pendingGets[$Uri] = @{ Request = $req; Task = $client.SendAsync($req) } }
    catch { $req.Dispose(); throw }
}

function Invoke-CachedJsonGet {
    # Conditional GET with ETag caching. Returns @{ Status; Data }, Status one of:
    #   ok           - fresh 200, Data is freshly parsed
    #   notmodified  - 304, Data is the previously cached parse
    #   notfound     - 404 (drives game-mode fallback)
    #   error        - network/parse failure or unusable state; caller retries next cycle
    param([string]$Uri, [switch]$QuotesOnly)
    $cached = $script:httpCache[$Uri]
    $pending = $resp = $null
    try {
        if (-not $script:pendingGets.ContainsKey($Uri)) { Start-CachedJsonGet $Uri }
        $pending = $script:pendingGets[$Uri]
        $script:pendingGets.Remove($Uri)
        $resp = $pending.Task.GetAwaiter().GetResult()
        if ([int]$resp.StatusCode -eq 304) {
            if ($cached) { return @{ Status = 'notmodified'; Data = $cached.Data } }
            return @{ Status = 'error'; Data = $null }
        }
        if ([int]$resp.StatusCode -eq 404) { return @{ Status = 'notfound'; Data = $null } }
        if (-not $resp.IsSuccessStatusCode) { return @{ Status = 'error'; Data = $null } }
        $text = $resp.Content.ReadAsStringAsync().GetAwaiter().GetResult()
        if ($QuotesOnly -and $PSVersionTable.PSVersion.Major -ge 7) {
            $data = [System.Text.Json.JsonSerializer]::Deserialize($text, [DevFeed], [System.Text.Json.JsonSerializerOptions]$null)
        } else { $data = ConvertFrom-JsonCompat -Json $text }
        $etag = if ($resp.Headers.ETag) { $resp.Headers.ETag.ToString() } else { $null }
        $script:httpCache[$Uri] = @{ ETag = $etag; Data = $data }
        return @{ Status = 'ok'; Data = $data }
    }
    catch {
        Write-Warning "  HTTP error for ${Uri}: $_"
        return @{ Status = 'error'; Data = $null }
    }
    finally {
        if ($resp) { $resp.Dispose() }
        if ($pending) { $pending.Request.Dispose() }
    }
}

function Initialize-PriceLog {
    param(
        [string]$Path,
        [Nullable[int]]$MaxEntries,
        [Nullable[long]]$MaxSizeBytes
    )
    if (-not (Test-Path -LiteralPath $Path)) { return }
    if (-not $MaxEntries -and -not $MaxSizeBytes) { return }
    $lines = [System.IO.File]::ReadAllLines($Path)
    if (-not $lines -or $lines.Count -eq 0) { return }
    if ($MaxEntries -and $lines.Count -gt $MaxEntries) {
        $start = $lines.Count - $MaxEntries
        $lines = $lines[$start..($lines.Count - 1)]
    }
    if ($MaxSizeBytes) {
        $kept    = New-Object 'System.Collections.Generic.List[string]'
        $size    = 0
        $nlBytes = [System.Text.Encoding]::UTF8.GetByteCount([Environment]::NewLine)
        for ($i = $lines.Count - 1; $i -ge 0; $i--) {
            $b = [System.Text.Encoding]::UTF8.GetByteCount($lines[$i]) + $nlBytes
            if ($size + $b -gt $MaxSizeBytes) { break }
            $kept.Insert(0, $lines[$i])
            $size += $b
        }
        $lines = $kept.ToArray()
    }
    $enc = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllLines($Path, $lines, $enc)
}

function Write-PriceLogEntry {
    param(
        [string]$Path,
        [string]$Clock,
        [hashtable]$Rows,
        [object[]]$Sections,
        [object[]]$Alerts,
        [string]$GameMode
    )
    $items = New-Object 'System.Collections.Generic.List[object]'
    foreach ($s in $Sections) {
        if ($s -notmatch '^Item\.') { continue }
        if (-not $Rows.Contains($s)) { continue }
        $r = $Rows[$s]
        $items.Add([ordered]@{
            label        = $r.label
            direction    = $r.direction
            currentPrice = $r.currentPrice
            targetPrice  = $r.targetPrice
            diff         = $r.diffLabel
            avg24h       = $r.avg24h
            avg7d        = $r.avg7d
            updated      = $r.updatedAgo
            source       = $r.source
            triggered    = $r.triggered
        })
    }
    $alertList = New-Object 'System.Collections.Generic.List[object]'
    foreach ($a in $Alerts) {
        $alertList.Add([ordered]@{ label = $a.Label; direction = $a.Direction })
    }
    $entry = [ordered]@{
        time     = (Get-Date).ToString('o')
        clock    = $Clock
        gameMode = $GameMode
        items    = $items
        alerts   = $alertList
    }
    $json = $entry | ConvertTo-Json -Depth 6 -Compress
    $enc  = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::AppendAllText($Path, $json + [Environment]::NewLine, $enc)
}

function Format-Price {
    param([long]$Value)
    return '{0:N0}' -f $Value
}

function Resolve-AverageSource {
    param([string]$Source, [bool]$Free)
    if (!$Source) { $Source = 'avg7d' }
    if ($Free -and ($Source -eq 'avg7d' -or $Source -match '^-?\d+\.\d+$')) { return 'avg24h' }
    return $Source
}

function Get-RefAvg {
    # Якорь, от которого считается diff и порог: avg24h | avg7d | вес 0..1
    # между ними | фиксированная цена числом.
    param([string]$AvgSource, [long]$Avg24h, [long]$Avg7d)
    if ($AvgSource -match '^-?\d+\.\d+$' -and
        (($Avg24h -le 0 -and [double]$AvgSource -ne 0) -or
         ($Avg7d -le 0 -and [double]$AvgSource -ne 1))) { return $null }
    if     ($AvgSource -eq 'avg24h') { return [long]$Avg24h }
    elseif ($AvgSource -eq 'avg7d')  { return [long]$Avg7d  }
    elseif ($AvgSource -match '^-?\d+\.\d+$') {
        $w = [double]::Parse($AvgSource, [System.Globalization.CultureInfo]::InvariantCulture)
        return [long]($Avg7d + $w * ($Avg24h - $Avg7d))
    }
    elseif ($AvgSource -match '^\d+$') { return [long]$AvgSource }
    return $null
}

# ── скользящая история цен: основа для перцентильных порогов ──────────────
$script:priceHistory = @{}      # label -> List[{ price; avg24h; avg7d; t }]
$script:histPoints   = 60       # сколько последних СМЕН цены держим
$script:histMaxDays  = 7        # и не старше стольких суток
$script:histMinObs   = 20       # меньше — перцентилю верить нельзя

function Add-PriceObservation {
    param([string]$Label, [long]$Price, [long]$Avg24h, [long]$Avg7d, [datetime]$Time)
    if (-not $Label -or $Price -le 0) { return }
    $h = $script:priceHistory[$Label]
    if (-not $h) {
        $h = New-Object 'System.Collections.Generic.List[object]'
        $script:priceHistory[$Label] = $h
    }
    $cutoff = $Time.AddDays(-$script:histMaxDays)
    while ($h.Count -gt 0 -and $h[0].t -lt $cutoff) { $h.RemoveAt(0) }
    # только смены цены: залипший на час оффер иначе перевесит весь перцентиль
    if ($h.Count -gt 0 -and $h[$h.Count - 1].price -eq $Price) { return }
    $h.Add([PSCustomObject]@{ price = $Price; avg24h = $Avg24h; avg7d = $Avg7d; t = $Time })
    $limit = $script:histPoints
    if ($script:adaptivePrices) { $limit += 32 }
    while ($h.Count -gt $limit) { $h.RemoveAt(0) }
}

function Get-PercentileMinObs {
    # Сколько точек нужно, чтобы перцентиль вообще что-то значил: требуем не
    # меньше двух наблюдений в самом хвосте. Для p10 это 20 точек, для p5 — 40.
    # Иначе «порог» — это просто минимум окна, и он скачет от каждой сделки.
    param([double]$Percentile)
    $tail = [Math]::Min($Percentile, 100.0 - $Percentile)
    if ($tail -le 0) { return [int]::MaxValue }
    return [Math]::Max($script:histMinObs, [int][Math]::Ceiling(200.0 / $tail))
}

function Get-ResidualPercentile {
    # p-й перцентиль отклонения цены от якоря по истории самого предмета.
    # Отклонение, а не цена: сырая цена в тренде даёт «дешевле всего за неделю»
    # каждый день подряд, отклонение от avg24h тренд снимает.
    param([string]$Label, [double]$Percentile, [string]$AvgSource, [ref]$ValidCount)
    $need = Get-PercentileMinObs -Percentile $Percentile
    $h = $script:priceHistory[$Label]
    $vals = New-Object 'System.Collections.Generic.List[double]'
    foreach ($o in $h) {
        $ref = Get-RefAvg -AvgSource $AvgSource -Avg24h $o.avg24h -Avg7d $o.avg7d
        if ($ref -and $ref -gt 0) { $vals.Add((($o.price - $ref) / $ref) * 100.0) }
    }
    $ValidCount.Value = $vals.Count
    if ($vals.Count -lt $need) { return $null }
    $sorted = @($vals | Sort-Object)
    $k = ($sorted.Count - 1) * $Percentile / 100.0
    $f = [int][Math]::Floor($k)
    $c = [Math]::Min($f + 1, $sorted.Count - 1)
    return $sorted[$f] + ($sorted[$c] - $sorted[$f]) * ($k - $f)
}

function Initialize-PriceHistory {
    # Засев истории из лога, чтобы перцентили работали сразу после старта,
    # а не через час набора. Читаем только хвост: старше histMaxDays всё
    # равно отбрасывается, а лог легко вырастает до десятков мегабайт.
    param([string]$Path, [string]$GameMode, [int]$TailLines = 1200)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return 0 }
    $cutoff = [datetime]::Now.AddDays(-$script:histMaxDays)
    # Read a bounded suffix in one operation, skipping a partial first line.
    try { $file = [IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite') }
    catch { Write-Warning "History unavailable: $_"; return 0 }
    try {
        $file.Position = [Math]::Max(0L, $file.Length - 32MB)
        $reader = [IO.StreamReader]::new($file)
        if ($file.Position) { $null = $reader.ReadLine() }
        $lines = $reader.ReadToEnd().Split([char]10)
    } catch {
        Write-Warning "History unavailable: $_"
        return 0
    } finally { $file.Dispose() }
    $modern = $PSVersionTable.PSVersion.Major -ge 7
    if (-not $modern) {
        Add-Type -AssemblyName System.Web.Extensions
        $serializer = [System.Web.Script.Serialization.JavaScriptSerializer]::new()
    }
    $n = 0
    $previous = @{}
    $end = $lines.Length
    if ($end -and -not $lines[$end-1]) { $end-- }
    for ($i = [Math]::Max(0, $end-$TailLines); $i -lt $end; $i++) {
        $line = $lines[$i]
        if (-not $line) { continue }
        try {
            if ($modern) { $e = [System.Text.Json.JsonSerializer]::Deserialize($line, [PriceFrame], [System.Text.Json.JsonSerializerOptions]$null) }
            else { $e = $serializer.Deserialize($line, [PriceFrame]) }
            if ($e.gameMode -and $e.gameMode -ne $GameMode) { continue }
            $t = [datetimeoffset]::Parse($e.time, [cultureinfo]::InvariantCulture).LocalDateTime
            if ($t -lt $cutoff -or $t -gt [datetime]::Now) { continue }
        } catch { continue }
        foreach ($it in $e.items) {
            if ($script:paidOnly -and $it.source -eq 'free') { continue }
            if (-not $it.label -or $it.currentPrice -le 0 -or $previous[$it.label] -eq $it.currentPrice) { continue }
            $previous[$it.label] = $it.currentPrice
            Add-PriceObservation $it.label $it.currentPrice $it.avg24h $it.avg7d $t
        }
        $n++
    }
    return $n
}

function Format-UpdatedAgo {
    param($UpdatedField, [datetime]$NowUtc = [datetime]::UtcNow)
    $dt = ConvertTo-UpdatedDateTime $UpdatedField
    if ($null -eq $dt) { return '' }
    try {
        $elapsed = $NowUtc - $dt
        if ($elapsed.TotalSeconds -lt 0) { return '' }
        if     ($elapsed.TotalMinutes -lt 1)  { return 'just now' }
        elseif ($elapsed.TotalHours   -lt 1)  { return "$([int]$elapsed.TotalMinutes)m ago" }
        elseif ($elapsed.TotalHours   -lt 24) {
            $h = [Math]::Floor($elapsed.TotalHours)
            return "${h}h $([Math]::Floor($elapsed.TotalMinutes - $h*60))m ago"
        }
        else { return "$([int]$elapsed.TotalDays)d ago" }
    }
    catch { return '' }
}

$script:lastBulkError = $null

function Start-MarketRequest {
    param([string]$ApiKey, [string]$GameMode, [int]$TimeoutSec = 30)
    $prefix = switch ($GameMode) {
        'pve'  { 'pve/' }
        'pvps' { 'season/' }
        default { '' }
    }
    $uri = "https://api.tarkov-market.app/api/v1/${prefix}items/all"
    if (-not $script:marketClient) {
        # Dedicated client so the key is never sent to the free feed.
        if ($PSVersionTable.PSVersion.Major -lt 6) { Add-Type -AssemblyName System.Net.Http }
        $handler = [Net.Http.HttpClientHandler]::new()
        $handler.AllowAutoRedirect = $false
        $handler.AutomaticDecompression = [Net.DecompressionMethods]::GZip -bor [Net.DecompressionMethods]::Deflate
        $script:marketClient = [Net.Http.HttpClient]::new($handler)
        $script:marketClient.Timeout = [timespan]::FromSeconds($TimeoutSec)
        $script:marketClient.DefaultRequestHeaders.Add('x-api-key', $ApiKey)
    }
    return $script:marketClient.GetStringAsync($uri)
}

function Get-TarkovItemsAll {
    param([string]$ApiKey, [string]$GameMode, [int]$TimeoutSec = 30)
    $script:lastBulkError = $null
    try {
        $request = $script:marketRequest
        $script:marketRequest = $null
        if (-not $request) { $request = Start-MarketRequest $ApiKey $GameMode $TimeoutSec }
        $json = $request.GetAwaiter().GetResult()
        if ($PSVersionTable.PSVersion.Major -ge 7) {
            return ,([System.Text.Json.JsonSerializer]::Deserialize($json, [MarketQuote[]], [System.Text.Json.JsonSerializerOptions]$null))
        }
        return ConvertFrom-JsonCompat $json
    }
    catch {
        $script:lastBulkError = 'Check connectivity, API access and response format'
        Write-Warning $script:lastBulkError
        return $null
    }
}

$script:freeBuilt = $null

function Get-TarkovItemsAllFree {
    # tarkov.dev's GraphQL API is dead (422 "GraphQL server unavailable"); the
    # site itself now reads from json.tarkov.dev. Item names/shortNames in the
    # main items file are untranslated placeholders ("<id> Name") -- real
    # strings live in a separate, rarely-changing items_<lang> file.
    # Returns: item list (possibly $script:freeBuilt reused via 304), or
    # @{ Status = 'notfound' } if the game mode doesn't exist there yet, or
    # $null on a transient failure (caller retries next cycle).
    param([string]$TarkovDevMode)

    $itemsResult = Invoke-CachedJsonGet -Uri "https://json.tarkov.dev/$TarkovDevMode/items"
    if ($itemsResult.Status -eq 'notfound') { return @{ Status = 'notfound' } }
    if ($itemsResult.Status -eq 'error')    { return $null }

    $namesResult = Invoke-CachedJsonGet -Uri "https://json.tarkov.dev/$TarkovDevMode/items_en"
    if ($namesResult.Status -eq 'notfound') { return @{ Status = 'notfound' } }
    if ($namesResult.Status -eq 'error')    { return $null }

    if ($itemsResult.Status -eq 'notmodified' -and $namesResult.Status -eq 'notmodified' -and $script:freeBuilt) {
        return $script:freeBuilt
    }

    try {
        $items = $itemsResult.Data['data']['items']
        $names = $namesResult.Data['data']
        $built = New-Object 'System.Collections.Generic.List[object]'
        foreach ($kv in $items.GetEnumerator()) {
            $id  = $kv.Key
            $it  = $kv.Value
            $low = $it['lastLowPrice']
            if ($low -notmatch '^[1-9]\d*$') { continue }   # not tradeable on flea
            $name = $names["$id Name"]
            if (-not $name) { $name = $it['normalizedName'] }
            $built.Add([PSCustomObject]@{
                source        = 'free'
                id            = $id
                name          = $name
                shortName     = $names["$id ShortName"]
                price         = [long]$low
                avg24hPrice   = [long]$it['avg24hPrice']
                avg7daysPrice = 0L
                lastScan      = $it['lastScan']
                updated       = $it['updated']
            })
        }
        $script:freeBuilt = $built
        return $built
    }
    catch {
        Write-Warning "  Free bulk parse error: $_"
        return $null
    }
}

function ConvertTo-UpdatedDateTime {
    param($UpdatedField)
    if (-not $UpdatedField) { return $null }
    if ($UpdatedField -is [datetime]) { return $UpdatedField.ToUniversalTime() }
    $dt = [datetime]::MinValue
    $styles = [System.Globalization.DateTimeStyles]::AssumeUniversal -bor `
              [System.Globalization.DateTimeStyles]::AdjustToUniversal
    if ([datetime]::TryParse([string]$UpdatedField,
            [System.Globalization.CultureInfo]::InvariantCulture, $styles, [ref]$dt)) {
        return $dt
    }
    return $null
}

function ConvertTo-FreeQuote {
    param($Quote, [string]$Name)
    if ($Quote.lastLowPrice -le 0) { return $null }
    return @{
        name = $Name
        price = $Quote.lastLowPrice
        avg24hPrice = $Quote.avg24hPrice
        lastScan = $Quote.lastScan
        updated = $Quote.updated
    }
}

function Get-QuoteTime {
    param($Quote)
    # The item update can be newer than the price scan for this market.
    if ($Quote.lastScan) {
        $scan = ConvertTo-UpdatedDateTime $Quote.lastScan
        if ($null -ne $scan) { return $scan }
    }
    return ConvertTo-UpdatedDateTime $Quote.updated
}

function Merge-PriceSources {
    param($PaidItem, $FreeItem)
    foreach ($item in $PaidItem, $FreeItem) {
        $valid = 0L
        if (-not [long]::TryParse([string]$item.price, [ref]$valid) -or $valid -le 0) {
            if ($item -eq $PaidItem) { $PaidItem = $null }
            else { $FreeItem = $null }
        }
    }
    if ($null -eq $PaidItem -and $null -eq $FreeItem) { return $null }
    if ($null -eq $FreeItem) {
        return [PSCustomObject]@{
            name          = $PaidItem.name
            price         = [long]$PaidItem.price
            avg24hPrice   = [long]$PaidItem.avg24hPrice
            avg7daysPrice = [long]$PaidItem.avg7daysPrice
            updated       = $PaidItem.updated
            source        = 'paid'
        }
    }
    $freeUpd = Get-QuoteTime $FreeItem
    if ($null -eq $PaidItem) {
        return [PSCustomObject]@{
            name          = $FreeItem.name
            price         = [long]$FreeItem.price
            avg24hPrice   = [long]$FreeItem.avg24hPrice
            avg7daysPrice = 0L
            updated       = $freeUpd
            source        = 'free'
        }
    }
    $paidUpd = ConvertTo-UpdatedDateTime $PaidItem.updated
    $freeIsFresher = ($null -ne $freeUpd) -and (($null -eq $paidUpd) -or ($freeUpd -gt $paidUpd))
    if ($freeIsFresher) {
        return [PSCustomObject]@{
            name          = $PaidItem.name
            price         = [long]$FreeItem.price
            avg24hPrice   = [long]$FreeItem.avg24hPrice
            avg7daysPrice = [long]$PaidItem.avg7daysPrice
            updated       = $freeUpd
            source        = 'free'
        }
    }
    return [PSCustomObject]@{
        name          = $PaidItem.name
        price         = [long]$PaidItem.price
        avg24hPrice   = [long]$PaidItem.avg24hPrice
        avg7daysPrice = [long]$PaidItem.avg7daysPrice
        updated       = $PaidItem.updated
        source        = 'paid'
    }
}

function Find-TarkovItemLocal {
    param($AllItems, [string]$Query)
    if ($script:nameIndex -and $script:nameIndex.ContainsKey($Query)) { return $script:nameIndex[$Query] }
    $q     = $Query.ToLower()
    $found = @($AllItems | Where-Object {
        ($_.name      -and $_.name.ToLower().Contains($q)) -or
        ($_.shortName -and $_.shortName.ToLower().Contains($q))
    })
    if ($found.Count -eq 0) {
        Write-Warning "  No results for: $Query"
        return $null
    }
    # An exact name/shortName hit beats the longer names it is a substring of:
    # "Rye croutons" must not silently resolve to "Emelya rye croutons" just
    # because that one happens to be pricier this hour (the caller tie-breaks
    # by price). Same for ComTac VI vs "TW EXFIL Peltor ComTac VI headset".
    $exact = @($found | Where-Object {
        ($_.name      -and $_.name.ToLower()      -eq $q) -or
        ($_.shortName -and $_.shortName.ToLower() -eq $q)
    })
    if ($exact.Count -gt 0) { return $exact }
    return $found
}

$script:debugEnabled = $false
$script:debugFile    = $null
$script:debugFrame   = New-Object System.Text.StringBuilder
$script:debugLine    = New-Object System.Text.StringBuilder

function Write-DebugRaw {
    param([string]$Text, [switch]$NoNewline)
    if (-not $script:debugEnabled) { return }
    [void]$script:debugLine.Append($Text)
    if (-not $NoNewline) {
        [void]$script:debugFrame.Append($script:debugLine.ToString()).Append([Environment]::NewLine)
        [void]$script:debugLine.Clear()
    }
}

function Set-DebugCursorLeft {
    param([int]$Col)
    if (-not $script:debugEnabled) { return }
    if ($script:debugLine.Length -lt $Col) {
        [void]$script:debugLine.Append(' ', ($Col - $script:debugLine.Length))
    }
}

function Reset-DebugFrame {
    if (-not $script:debugEnabled) { return }
    [void]$script:debugFrame.Clear()
    [void]$script:debugLine.Clear()
}

function Complete-DebugFrame {
    param([string]$Timestamp)
    if (-not $script:debugEnabled) { return }
    if ($script:debugLine.Length -gt 0) {
        [void]$script:debugFrame.Append($script:debugLine.ToString()).Append([Environment]::NewLine)
        [void]$script:debugLine.Clear()
    }
    $enc    = New-Object System.Text.UTF8Encoding $false
    $header = "=== cycle @ $Timestamp ===" + [Environment]::NewLine
    try {
        [System.IO.File]::AppendAllText($script:debugFile, $header + $script:debugFrame.ToString(), $enc)
        $fi = Get-Item -LiteralPath $script:debugFile -ErrorAction Stop
        if ($fi.Length -gt 2MB) {
            $lines        = [System.IO.File]::ReadAllLines($script:debugFile)
            $frameStarts  = New-Object 'System.Collections.Generic.List[int]'
            for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -like '=== cycle @ *') { $frameStarts.Add($i) } }
            if ($frameStarts.Count -gt 20) {
                $cutIdx = $frameStarts[$frameStarts.Count - 20]
                [System.IO.File]::WriteAllLines($script:debugFile, $lines[$cutIdx..($lines.Count - 1)], $enc)
            }
        }
    }
    catch { Write-Warning "  Debug log write error: $_" }
    [void]$script:debugFrame.Clear()
}

function wh {
    param([string]$Text, [string]$Color = 'Gray', [switch]$NoNewline)
    if ($NoNewline) { Write-Host $Text -ForegroundColor $Color -NoNewline }
    else            { Write-Host $Text -ForegroundColor $Color }
    Write-DebugRaw -Text $Text -NoNewline:$NoNewline
}

function Write-SepLine {
    param([string]$Text, [string]$Color = 'DarkGray')
    if ($Color -match '^#([0-9A-Fa-f]{6})$') {
        $r = [Convert]::ToInt32($Matches[1].Substring(0,2), 16)
        $g = [Convert]::ToInt32($Matches[1].Substring(2,2), 16)
        $b = [Convert]::ToInt32($Matches[1].Substring(4,2), 16)
        Write-Host "`e[38;2;${r};${g};${b}m${Text}`e[0m"
    } else {
        Write-Host $Text -ForegroundColor $Color
    }
}

function Write-ColumnHeader {
    param([switch]$NoNewline)
    if ($useFree) {
        $text = "     {0,-$wLabel}  {1,$wPrice}     {2,$wTarget}     {3,$wDiff}    {4,$wAvg}     {5,-$wUpd}" -f `
            'Item', 'Price', 'Target', 'Diff', 'avg24h', 'Updated'
    } else {
        $text = "     {0,-$wLabel}  {1,$wPrice}     {2,$wTarget}     {3,$wDiff}    {4,$wAvg}     {5,$wAvg}     {6,-$wUpd}" -f `
            'Item', 'Price', 'Target', 'Diff', 'avg24h', 'avg7d', 'Updated'
    }
    if ($NoNewline) { Write-Host $text -ForegroundColor DarkGray -NoNewline }
    else            { Write-Host $text -ForegroundColor DarkGray }
    Write-DebugRaw -Text $text -NoNewline:$NoNewline
}

function Write-ItemRow {
    param($r)
    wh "  " -NoNewline
    wh $r.direction $r.bsColor -NoNewline
    wh "  " -NoNewline
    wh ("{0,-$wLabel}" -f $r.label) $r.labelColor -NoNewline
    wh "  " -NoNewline
    wh ("{0,$wPrice}" -f (Format-Price $r.currentPrice)) $r.priceColor -NoNewline
    wh " $rub   " DarkGray -NoNewline
    if ($null -ne $r.targetPrice) {
        wh ("{0,$wTarget}" -f (Format-Price $r.targetPrice)) $r.targetColor -NoNewline
        $suffix = if ($r.targetCalculated) { "*$rub   " } else { " $rub   " }
        wh $suffix DarkGray -NoNewline
    } else {
        wh ("{0,$wTarget}" -f [string]$r.targetNote) DarkGray -NoNewline
        wh "     " -NoNewline          # ровно как " $rub   " в ветке выше, иначе колонка съедет
    }
    wh ("{0,$wDiff}" -f $r.diffLabel) $r.diffColor -NoNewline
    wh "    " -NoNewline
    wh ("{0,$wAvg}" -f (Format-Price $r.avg24h)) DarkGray -NoNewline
    wh " $rub   " DarkGray -NoNewline
    if (-not $useFree) {
        wh ("{0,$wAvg}" -f (Format-Price $r.avg7d)) DarkGray -NoNewline
        wh " $rub   " DarkGray -NoNewline
    }
    wh ("{0,-$wUpd}" -f $r.updatedAgo) $r.updatedColor -NoNewline
    if ($r.triggered) { wh "  !!" $r.bsColor -NoNewline }
}

function Write-PricePanels {
    for ($i = -1; $i -lt $rowsPerSide; $i++) {
        for ($j = 0; $j -lt $panels.Count; $j++) {
            if ($j) { wh $gutterText DarkGray -NoNewline }
            if ($i -lt 0) {
                Write-ColumnHeader -NoNewline
                wh '    ' -NoNewline  # reserved for the alert mark
                continue
            }
            $section = $panels[$j][$i]
            if ($section -match '^Separator\.') {
                Write-SeparatorRow $section $colWidth -NoNewline
            } elseif ($section -and $rowsBySection.ContainsKey($section)) {
                $row = $rowsBySection[$section]
                Write-ItemRow $row
                if (-not $row.triggered) { wh '    ' -NoNewline }
            } else { wh (' ' * $colWidth) -NoNewline }
        }
        wh ''
    }
}

function Write-PanelAlerts {
    $layouts = foreach ($panel in $panels) {
        $entries = @($alerts | Where-Object { $panel.Contains($_.Section) })
        Get-AlertColumnLayout -Alerts $entries -WrapAfter $alertWrapAfter -MaxWidth $colWidth
    }
    $height = 1
    foreach ($layout in $layouts) {
        foreach ($chunk in $layout.Columns) { $height = [Math]::Max($height, $chunk.Count) }
    }
    for ($i = 0; $i -lt $height; $i++) {
        for ($j = 0; $j -lt $layouts.Count; $j++) {
            if ($j) { wh $gutterText DarkGray -NoNewline }
            $layout = $layouts[$j]
            $space = $colWidth
            if (-not $i -and -not $layout.Columns.Count) {
                wh '  no good deals :(' DarkGray -NoNewline
                $space -= 18
            }
            foreach ($chunk in $layout.Columns) {
                $text = ''
                $color = 'DarkGray'
                if ($i -lt $chunk.Count) {
                    $a = $chunk[$i]
                    $text = Get-AlertText $a
                    if ($text.Length -gt $layout.ColWidth) { $text = "!! $($a.Label)" }
                    $color = if ($a.Direction -eq 'B') { 'Green' } else { 'Red' }
                }
                wh $text.PadRight($layout.ColWidth) $color -NoNewline
                $space -= $layout.ColWidth
            }
            wh (' ' * $space) -NoNewline
        }
        wh ''
    }
}

function Get-AlertText {
    param($a)
    if ($a.Direction -eq 'B') { return "  !! good time to buy $($a.Label) !!" }
    return "  !! good time to sell $($a.Label) !!"
}

function Write-Alert {
    param($a, [switch]$NoNewline)
    $text  = Get-AlertText $a
    $color = if ($a.Direction -eq 'B') { 'Green' } else { 'Red' }
    if ($NoNewline) { Write-Host $text -ForegroundColor $color -NoNewline }
    else            { Write-Host $text -ForegroundColor $color }
    Write-DebugRaw -Text $text -NoNewline:$NoNewline
}

function Get-AlertColumnLayout {
    # Chunks a same-direction alert list into sub-columns of up to $WrapAfter
    # rows each, capped to however many actually fit in $MaxWidth -- if more
    # chunks would be needed than fit, the overflow is merged into the last
    # column (it grows taller rather than colliding with the other side).
    param([object[]]$Alerts, [int]$WrapAfter, [int]$MaxWidth)
    if (-not $Alerts -or $Alerts.Count -eq 0) { return @{ Columns = @(); ColWidth = 0 } }
    if ($WrapAfter -le 0 -or $Alerts.Count -le $WrapAfter) {
        return @{ Columns = @(,$Alerts); ColWidth = $MaxWidth }
    }
    $textWidth = ($Alerts | ForEach-Object { (Get-AlertText $_).Length } | Measure-Object -Maximum).Maximum
    $colWidth  = [Math]::Min([int]$textWidth + 2, $MaxWidth)
    $maxCols   = [Math]::Max(1, [Math]::Floor($MaxWidth / $colWidth))

    $chunks = New-Object 'System.Collections.Generic.List[object]'
    for ($i = 0; $i -lt $Alerts.Count; $i += $WrapAfter) {
        $end = [Math]::Min($i + $WrapAfter, $Alerts.Count) - 1
        $chunks.Add(@($Alerts[$i..$end]))
    }
    if ($chunks.Count -gt $maxCols) {
        $kept = New-Object 'System.Collections.Generic.List[object]'
        for ($i = 0; $i -lt $maxCols - 1; $i++) { $kept.Add($chunks[$i]) }
        $overflow = New-Object 'System.Collections.Generic.List[object]'
        for ($i = $maxCols - 1; $i -lt $chunks.Count; $i++) { $overflow.AddRange([object[]]$chunks[$i]) }
        $kept.Add(@($overflow.ToArray()))
        $chunks = $kept
    }
    return @{ Columns = @($chunks.ToArray()); ColWidth = $colWidth }
}

function Write-SeparatorRow {
    param([string]$Section, [int]$Width, [switch]$NoNewline)
    $sepLabel = $Section -replace '^Separator\.', ''
    $sepColor = if ($ini[$Section]['color']) { $ini[$Section]['color'] } else { 'DarkGray' }
    $mid      = if ($sepLabel) { " $sepLabel " } else { $dash * 4 }
    $sides    = [Math]::Max(2, [Math]::Floor(($Width - $mid.Length) / 2))
    $text     = ($dash * $sides) + $mid + ($dash * $sides)
    if     ($text.Length -lt $Width) { $text += ($dash * ($Width - $text.Length)) }
    elseif ($text.Length -gt $Width) { $text  = $text.Substring(0, $Width) }

    if ($sepColor -match '^#([0-9A-Fa-f]{6})$') {
        $rr = [Convert]::ToInt32($Matches[1].Substring(0,2), 16)
        $gg = [Convert]::ToInt32($Matches[1].Substring(2,2), 16)
        $bb = [Convert]::ToInt32($Matches[1].Substring(4,2), 16)
        $esc = [char]27
        $line = "${esc}[38;2;${rr};${gg};${bb}m${text}${esc}[0m"
        if ($NoNewline) { Write-Host $line -NoNewline } else { Write-Host $line }
    } else {
        if ($NoNewline) { Write-Host $text -ForegroundColor $sepColor -NoNewline }
        else            { Write-Host $text -ForegroundColor $sepColor }
    }
    Write-DebugRaw -Text $text -NoNewline:$NoNewline
}

function Get-ProfileMode {
    param([string]$Name)
    $parts = @([IO.Path]::GetFileNameWithoutExtension($Name) -split '[. _-]+' )
    if ($parts -match '^(bak|backup|old|disabled|tmp)$') { return }
    $modes = @($parts -match '^(pvp|pve|pvps)$')
    if ($modes.Count -eq 1) { return $modes[0].ToLowerInvariant() }
}

function Read-ProfileKey {
    return [Console]::ReadKey($true).KeyChar
}

function Read-ProfileNumber {
    param([int]$Count)
    if ($Count -le 9) {
        Write-Host "Press 1-$Count to select a profile, or Enter for the first."
        while ($true) {
            $key = Read-ProfileKey
            if ($key -eq [char]13) { return 1 }
            if ($key -match '^[1-9]$' -and [int][string]$key -le $Count) { return [int][string]$key }
        }
    }
    # Multi-digit selections need an explicit terminator.
    do {
        $answer = Read-Host "Profile number (1-$Count, Enter for first)"
        if (!$answer) { return 1 }
        $number = 0
    } until ([int]::TryParse($answer, [ref]$number) -and $number -ge 1 -and $number -le $Count)
    return $number
}

function Get-FreeFeedNames {
    param([string]$GameMode)
    switch ($GameMode) {
        'pvp'  { 'regular' }
        'pve'  { 'pve' }
        'pvps' { 'pvp-season'; 'season'; 'pvps' }
    }
}

function New-ChimerShortcut {
    param([string]$Folder)
    $path = Join-Path $Folder 'Tarkov Flip Chimer.lnk'
    if (Test-Path -LiteralPath $path) { throw 'Shortcut already exists. Move it first to recreate it.' }
    $shell = New-Object -ComObject WScript.Shell
    $link = $shell.CreateShortcut($path)
    $link.TargetPath = Join-Path $Folder 'run.bat'
    $link.WorkingDirectory = $Folder
    $link.IconLocation = (Join-Path $Folder 'tarkov-prices.ico') + ',0'
    $link.Save()
}

function Resolve-ConfigName {
    param([string]$ScriptDir, [string]$GameMode, [switch]$ChooseProfile)
    $files = @(Get-ChildItem -LiteralPath $ScriptDir -File -Filter '*.ini' |
        Where-Object { $_.Extension -eq '.ini' } | Select-Object -ExpandProperty Name)
    $primary = "config.$GameMode.ini"
    $options = @(
        if ($primary -in $files) { $primary }
        $files | Where-Object { $_ -ne $primary -and (Get-ProfileMode $_) -eq $GameMode } | Sort-Object
    )
    if (!$options.Count) {
        foreach ($fallback in 'config.pvp.ini','config.ini','config.example.ini') {
            if ($fallback -in $files) { return $fallback }
        }
        return
    }
    if ($ChooseProfile -and $options.Count -gt 1) {
        Write-Host "Profiles for $GameMode" -ForegroundColor Cyan
        for ($i = 0; $i -lt $options.Count; $i++) {
            $suffix = if ($i -eq 0) { ' (default)' } else { '' }
            Write-Host "  [$($i + 1)] $($options[$i])$suffix"
        }
        $number = Read-ProfileNumber $options.Count
        return $options[$number - 1]
    }
    return $options[0]
}

function Update-AlertState {
    param([hashtable]$State, [string]$Section, [bool]$Triggered)
    $entered = $Triggered -and -not $State.ContainsKey($Section)
    if ($Triggered) { $State[$Section] = $true }
    else { $State.Remove($Section) }
    return $entered
}

function Get-AlertDecision {
    param([string]$Value, [string]$Direction, [long]$Price, $Anchor, [string]$Label,
          [string]$AvgSource, [string]$Premium, [datetime]$At = [datetime]::Now)
    $buy = $Direction -eq 'B'
    $target = $null
    $note = ''
    $fixed = 0L
    $calculated = $true
    if ($Value -match '^p(\d+(?:\.\d+)?)$' -and [double]$Matches[1] -gt 0 -and [double]$Matches[1] -lt 100) {
        $q = [double]$Matches[1]
        $history = $script:priceHistory[$Label]
        $cutoff = $At.AddDays(-$script:histMaxDays)
        while ($history.Count -gt 0 -and $history[0].t -lt $cutoff) { $history.RemoveAt(0) }
        $need = Get-PercentileMinObs $q
        $have = [int]$history.Count
        if ($script:adaptivePrices) {
            if ($have -ge $need) {
                $target = [PriceWindow]::Target($history.price, $script:histPoints, $q, $buy)
                if (-not $buy -and $Anchor -gt 0 -and $Premium -match '^\d+(?:\.\d+)?$') {
                    $target = [Math]::Max($target, [long]($Anchor * (1 + [double]$Premium / 100)))
                }
            }
        } elseif ($Anchor -gt 0) {
            $pv = Get-ResidualPercentile $Label $q $AvgSource ([ref]$have)
            if ($null -ne $pv) { $target = [long]($Anchor * (1 + $pv / 100)) }
        } else { $note = 'no avg' }
        if (!$target -and !$note) { $note = "$have/$need" }
    } elseif ($Value -match '^(\d+(?:\.\d+)?)%$') {
        $pct = [double]$Matches[1]
        if ($buy) { $pct = -$pct }
        if ($Anchor -gt 0) { $target = [long]($Anchor * (1 + $pct / 100)) }
        else { $note = 'no avg' }
    } elseif ($Value -match '^\d+$' -and [long]::TryParse($Value, [ref]$fixed) -and $fixed -gt 0) {
        $target = $fixed
        $calculated = $false
    } else { $note = 'bad alert' }
    $hit = $Price -gt 0 -and $target -gt 0 -and $(if ($buy) { $Price -lt $target } else { $Price -gt $target })
    return @{ Target = $target; Triggered = $hit; Note = $note; Calculated = $calculated }
}

if ($LibraryOnly) { return }

# ─── startup ──────────────────────────────────────────────────────────────────

$scriptDir  = $PSScriptRoot
if ($CreateShortcut) {
    New-ChimerShortcut $scriptDir
    return
}
if (!$Once -and ![Console]::IsOutputRedirected) {
    try { [WinConsole]::SetIcon((Join-Path $scriptDir 'tarkov-prices.ico')) } catch {}
}
$gameMode = if ($ChooseMode -or -not $PSBoundParameters.ContainsKey('Mode')) {
    Read-GameMode
} elseif ($Mode -eq 'default') {
    'pvp'
} else {
    $Mode.ToLowerInvariant()
}

$promptForProfile = ($ChooseMode -or !$PSBoundParameters.ContainsKey('Mode')) -and ![Console]::IsInputRedirected
$configName = Resolve-ConfigName $scriptDir $gameMode -ChooseProfile:$promptForProfile
if (-not $configName) {
    Write-Error "Missing configuration in $scriptDir"; exit 1
}
$configPath = Join-Path $scriptDir $configName
Write-Host "Mode: $gameMode    Config: $configName"

$ini = Read-IniFile -Path $configPath
$rub  = [char]0x20BD
$dash = ([string][char]0x2500)

$general = $ini['General']
if (-not $general) { Write-Error "Missing [General] section in $configName"; exit 1 }
$apiKey  = $general['apiKey']
if ($general['checkIntervalSecs'] -match '^[1-9]\d*$') { $checkIntervalSec = [int]$general['checkIntervalSecs'] } else { $checkIntervalSec = 300 }
# Cap one fetch well below the cycle so a stalled request can't eat the interval;
# a failed cycle renders the error and retries on the next tick.
$fetchTimeoutSec = [Math]::Max(10, [Math]::Min(45, $checkIntervalSec - 5))
$soundFileRel = if ($general['soundFile']) { $general['soundFile'] } else { 'chime.wav' }
$soundFile    = Join-Path $scriptDir $soundFileRel
$volumeRaw    = $general['volume']
if ($volumeRaw -ne $null -and $volumeRaw -ne '') { $v = [int]$volumeRaw } else { $v = 80 }
$volume = [Math]::Max(0, [Math]::Min(100, $v))

$script:player = $null
$script:adaptivePrices = $general['adaptivePrices'] -in @('yes','true','1','on')
$windowHeight = 0
[void][int]::TryParse($general['windowHeight'], [ref]$windowHeight)
$windowHeightOffset = 0
if ($general['windowHeightOffset'] -match '^-?\d+$') { $windowHeightOffset = [int]$general['windowHeightOffset'] }

# окно скользящих (перцентильных) порогов
if ($general['historyPoints'] -match '^[1-9]\d*$') { $script:histPoints = [int]$general['historyPoints'] }
if ($general['historyMaxDays'] -match '^\d+$') { $script:histMaxDays = [int]$general['historyMaxDays'] }
if ($general['historyMinObs']  -match '^\d+$') { $script:histMinObs  = [int]$general['historyMinObs'] }

$debugVal = $general['debug']
$script:debugEnabled = ($debugVal -and ($debugVal.ToString().ToLower() -in @('yes','true','1','on')))
if ($script:debugEnabled) {
    $debugFileRel     = if ($general['debugFile']) { $general['debugFile'] } else { 'analytics/debug-console.txt' }
    $script:debugFile = Join-Path $scriptDir $debugFileRel
    $debugDir         = Split-Path -Parent $script:debugFile
    if ($debugDir -and -not (Test-Path -LiteralPath $debugDir)) {
        New-Item -ItemType Directory -Force -Path $debugDir | Out-Null
    }
}

$useFree = ($apiKey -eq 'YOUR_API_KEY_HERE' -or -not $apiKey)

# A fallback config may override the free feed for a different market.
$configMode = if ($configName -in 'config.ini','config.example.ini') {
    if ($general['gameMode']) { $general['gameMode'] } else { 'pvp' }
} else {
    Get-ProfileMode $configName
}
$script:paidOnly = -not $useFree -and $general['paidOnly'] -in @('yes','true','1','on')
$freeSourceEnabled = -not $script:paidOnly
$tarkovDevMode      = $null
if ($configMode -eq $gameMode -and $general['tarkovDevMode']) {
    $tarkovDevMode = $general['tarkovDevMode'].ToString()
}
else {
    switch ($gameMode) {
        'pvp' { $tarkovDevMode = 'regular' }
        'pve' { $tarkovDevMode = 'pve' }
        'pvps' {
            if ($script:paidOnly) { break }
            foreach ($candidate in (Get-FreeFeedNames $gameMode)) {
                $probe = Invoke-CachedJsonGet -Uri "https://json.tarkov.dev/$candidate/items_en"
                if ($probe.Status -in 'ok','notmodified') { $tarkovDevMode = $candidate; break }
            }
            if (-not $tarkovDevMode) {
                if ($useFree) {
                    Write-Error "PvP Season feed unavailable. Check your connection or retry later. An optional Tarkov Market key can be set in $configName."
                    exit 1
                }
                $freeSourceEnabled = $false
                Write-Warning "  No free PvP Season data found -- running paid-only via tarkov-market.app."
            }
        }
    }
}

$itemSections      = $ini.Keys | Where-Object { $_ -match '^Item\.' }
$displaySections   = $ini.Keys | Where-Object { $_ -match '^(Item|Separator)\.' }
$separatorSections = @($ini.Keys | Where-Object { $_ -match '^Separator\.' })
if (-not $itemSections) { Write-Error "No [Item.*] sections in $configName"; exit 1 }

# two-column mode: presence of [Column.Break] both enables it and marks split point
$leftSections  = New-Object System.Collections.Generic.List[string]
$rightSections = New-Object System.Collections.Generic.List[string]
$lootSections = [Collections.Generic.List[string]]::new()
$inLoot = $false
$seenBreak     = $false
foreach ($k in $ini.Keys) {
    if ($seenBreak -and $k -eq 'Column.Loot') { $inLoot = $true; continue }
    if ($k -eq 'Column.Break') { $seenBreak = $true; continue }
    if ($k -match '^(Item|Separator)\.') {
        if ($inLoot) { $lootSections.Add($k) }
        elseif ($seenBreak) { $rightSections.Add($k) | Out-Null }
        else            { $leftSections.Add($k)  | Out-Null }
    }
}
$twoColumn      = $seenBreak
$threeColumn    = $lootSections.Count -gt 0
$panels = @($leftSections, $rightSections, $lootSections)
# Alert layout applies symmetrically to both the buy and sell side -- it
# lives in [General], not [Column.Break], so it doesn't read as "settings
# for the right column". Only meaningful (and only takes effect) once
# [Column.Break] enables two-column mode.
$splitTriggers  = $false
$alertWrapAfter = 0
if ($twoColumn) {
    $val = $general['splitTriggers']
    if ($val) { $splitTriggers = ($val.ToString().ToLower() -in @('yes','true','1','on')) }
    $wrapVal = $general['alertWrapAfter']
    if ($wrapVal -match '^\d+$') { $alertWrapAfter = [int]$wrapVal }
}

# logging
$logEnabled      = $false
$logPath         = $null
$logMaxEntries   = $null
$logMaxSizeBytes = $null
if ($ini.Contains('Logging')) {
    $logging = $ini['Logging']
    $en      = $logging['enabled']
    $logEnabled = ($en -and ($en.ToString().ToLower() -in @('yes','true','1','on')))
    if ($logEnabled) {
        $rel     = if ($logging['path']) { $logging['path'] } else { 'analytics/prices.log.jsonl' }
        # Keep mode-specific logs separate even when reusing another mode's config.
        $rel = $rel -replace '\.(pvp|pve|pvps)\.log\.jsonl$', ".$gameMode.log.jsonl"
        $logPath = Join-Path $scriptDir $rel
        $logDir  = Split-Path -Parent $logPath
        if ($logDir -and -not (Test-Path -LiteralPath $logDir)) {
            New-Item -ItemType Directory -Force -Path $logDir | Out-Null
        }
        if ($logging['maxEntries'] -match '^\d+$') { $logMaxEntries   = [int]$logging['maxEntries'] }
        if ($logging['maxSizeKB']  -match '^\d+$') { $logMaxSizeBytes = [long]$logging['maxSizeKB'] * 1024 }
        Initialize-PriceLog -Path $logPath -MaxEntries $logMaxEntries -MaxSizeBytes $logMaxSizeBytes
    }
}

function Start-PriceRequests {
    $script:marketRequest = $null
    if (-not $useFree) {
        try { $script:marketRequest = Start-MarketRequest $apiKey $gameMode $fetchTimeoutSec }
        catch { Write-Warning "Could not start market request" }
    }
    if ($freeSourceEnabled) {
        try { Start-CachedJsonGet "https://json.tarkov.dev/$tarkovDevMode/items" }
        catch { Write-Warning "Could not start tarkov.dev request: $_" }
    }
}
Start-PriceRequests

# Засев скользящих порогов историей из лога — иначе после каждого рестарта
# перцентили молчали бы, пока не наберётся histMinObs смен цены.
if ($logEnabled -and ($ini.Keys | Where-Object { $_ -match '^Item\.' } |
        ForEach-Object { $ini[$_]['alert'] } | Where-Object { $_ -match '^[BSbs]?[pP]\d' })) {
    $null = Initialize-PriceHistory -Path $logPath -GameMode $gameMode
}

# column widths
$wLabel  = 20
$wPrice  = 12
$wAvg    = 12
$wDiff   = 7
$wUpd    = 12
$wTarget = 12

$contentWidth = 5 + $wLabel + 2 + $wPrice + 5 + $wTarget + 5 + $wDiff + 4 + $wAvg + 5
if (-not $useFree) { $contentWidth += $wAvg + 5 }
$contentWidth += $wUpd + 4   # +4 for "  !!" trigger mark

$colWidth   = $contentWidth
$gutterText = ' ' + ([char]0x2502) + ' '

# lineWidth = window width; slightly wider than content so "  !!" never wraps
if ($twoColumn) {
    $desiredWidth = if ($threeColumn) { 3 * $colWidth + 2 * $gutterText.Length + 4 } else { $colWidth * 2 + $gutterText.Length + 4 }
    $lineWidth = [Math]::Min($desiredWidth, [Console]::LargestWindowWidth)
} else {
    $lineWidth = [Math]::Min($contentWidth + 4, [Console]::LargestWindowWidth)
}

try {
    if ($twoColumn) {
        $rowsPerSide = [Math]::Max($leftSections.Count, $rightSections.Count)
        $rowsPerSide = [Math]::Max($rowsPerSide, $lootSections.Count)
        # Reserve extra rows for the alert block below the table -- it can grow
        # well past a couple of lines when many items trigger at once (worse
        # yet when splitTriggers puts them all on one lopsided side). With
        # alertWrapAfter set, sub-columns are capped to what fits width-wise,
        # so an extreme burst can still exceed one column's worth of rows --
        # budget roughly double as headroom; otherwise reserve a generous
        # flat amount so a burst doesn't scroll the header out of view.
        $alertBudget = if ($alertWrapAfter -gt 0) { $alertWrapAfter * 2 } else { 15 }
        $h = [Math]::Min([Math]::Ceiling(1.4 * $rowsPerSide) + 8 + $alertBudget, [Console]::LargestWindowHeight)
    } else {
        $h = [Math]::Min([Math]::Ceiling(1.3 * $itemSections.Count) + $separatorSections.Count + 16, [Console]::LargestWindowHeight)
    }
    $requestedHeight = if ($windowHeight -gt 0) { $windowHeight } else { $h + $windowHeightOffset }
    $h = [Math]::Max(5, [Math]::Min($requestedHeight, [Console]::LargestWindowHeight))
    # A classic console can scroll a buffer wider than the physical screen.
    $bufW = if ($threeColumn) { $desiredWidth } else { [Math]::Min($lineWidth + 40, [Console]::LargestWindowWidth) }
    if ([Console]::BufferWidth  -lt $bufW) { [Console]::BufferWidth  = $bufW }
} catch {}
try {
    [Console]::WindowWidth = $lineWidth
} catch {}
try {
    # Keep the entire single-column frame available for vertical scrolling.
    $bufferHeight = $h
    if (-not $twoColumn) { $bufferHeight = [Math]::Max([int]$h, 2 * $itemSections.Count + $separatorSections.Count + 8) }
    if ([Console]::BufferHeight -lt $bufferHeight) { [Console]::BufferHeight = $bufferHeight }
    [Console]::WindowHeight = $h
} catch {}

Disable-ConsoleQuickEdit

function Write-HeaderClock {
    # Живые часы в шапке: перерисовываются раз в секунду всё время ожидания.
    # Это и есть индикатор «не завис»: если цикл встанет где угодно — на сети,
    # на звуке, на заблокированном выводе консоли — часы замрут вместе с ним,
    # и это видно сразу, а не через восемь часов по дыре в логе.
    param([string]$Base, [int]$SecondsLeft, [int]$CycleNo, [string]$Suffix = '')
    try {
        $w = [Console]::WindowWidth
        if ($w -lt 20) { return }
        $line = "$Base | " + (Get-Date -Format 'HH:mm:ss') + " · next ${SecondsLeft}s · cycle $CycleNo"
        if ($Suffix) { $line += " · $Suffix" }
        $line += ' | Ctrl+C'
        if ($line.Length -gt $w - 1) { $line = $line.Substring(0, $w - 1) }
        $l0 = [Console]::CursorLeft
        $t0 = [Console]::CursorTop
        $top = [Console]::WindowTop
        [Console]::SetCursorPosition(0, 0)
        Write-Host $line.PadRight($w - 1) -ForegroundColor DarkGray -NoNewline
        [Console]::SetCursorPosition($l0, $t0)
        if (-not $twoColumn -and [Console]::WindowTop -ne $top) { [Console]::WindowTop = $top }
    }
    catch { }
}

function Wait-Cycle {
    param([int]$Seconds, [string]$Base, [int]$CycleNo, [string]$Suffix = '')
    $end = (Get-Date).AddSeconds($Seconds)
    while ($true) {
        $left = [int][Math]::Ceiling(($end - (Get-Date)).TotalSeconds)
        if ($left -lt 0) { $left = 0 }
        Write-HeaderClock -Base $Base -SecondsLeft $left -CycleNo $CycleNo -Suffix $Suffix
        if ($left -le 0) { break }
        Start-Sleep -Milliseconds 1000
    }
}

$alertState = @{}
$lastPrices       = @{}
$cycleNo          = 0
$lastDataStamp    = '--:--:--'

# ─── main loop ────────────────────────────────────────────────────────────────
try {
    while ($true) {
        $timestamp   = Get-Date -Format 'HH:mm:ss'
        $alerts        = @()   # array of @{Label;Direction}
        $freshAlerts   = @()
        $rowsBySection = @{}
        $fetchError    = $null
        $firstCycle    = ($lastPrices.Count -eq 0)
        $anyChanged    = $false
        $cycleObs      = @{}
        $cycleNo++

        # ── compute phase: fetch + per-section work, no console output ────
        $allItems  = $null
        $freeItems = $null
        $freeById  = @{}

        if ($cycleNo -gt 1) { Start-PriceRequests }
        if ($freeSourceEnabled -and -not $useFree) {
            # Paid names already identify items. Join by BSG ID without fetching items_en.
            $feed = Invoke-CachedJsonGet "https://json.tarkov.dev/$tarkovDevMode/items" -QuotesOnly
            if ($feed.Status -eq 'notfound') { $freeSourceEnabled = $false }
            elseif ($feed.Data.data.items) { $freeById = $feed.Data.data.items }
        }
        elseif ($freeSourceEnabled) {
            $freeResult = Get-TarkovItemsAllFree -TarkovDevMode $tarkovDevMode
            if ($freeResult -is [hashtable] -and $freeResult.Status -eq 'notfound') {
                if ($useFree) {
                    $fetchError = "tarkov.dev no longer has $gameMode data, retrying next cycle"
                }
                else {
                    $freeSourceEnabled = $false
                    Write-Warning "  tarkov.dev no longer has $gameMode data -- switching to paid-only."
                }
            }
            else {
                $freeItems = $freeResult
            }
        }
        if ($useFree -and -not $freeItems -and -not $fetchError) {
            $fetchError = 'No usable tarkov.dev prices, retrying next cycle'
        }
        if ($freeItems) {
            foreach ($f in $freeItems) { if ($f.id) { $freeById[$f.id] = $f } }
        }

        if (-not $fetchError -and -not $useFree) {
            $allItems = Get-TarkovItemsAll -ApiKey $apiKey -GameMode $gameMode -TimeoutSec $fetchTimeoutSec
            if (-not $allItems) {
                $fetchError = 'bulk fetch failed, retrying next cycle'
                if ($script:lastBulkError) {
                    $why = $script:lastBulkError -replace '\s+', ' '
                    if ($why.Length -gt 90) { $why = $why.Substring(0, 90) + '...' }
                    $fetchError = "bulk fetch failed ($why), retrying next cycle"
                }
            }
        }

        $apiLabel = if ($useFree) {
            "tarkov.dev free ($gameMode)"
        } elseif ($freeById.Count -gt 0) {
            "tarkov-market.app + tarkov.dev ($gameMode)"
        } else {
            "tarkov-market.app ($gameMode, paid-only)"
        }

        if (-not $fetchError) {
            $script:nameIndex = @{}
            $catalog = if ($useFree) { $freeItems } else { $allItems }
            foreach ($item in $catalog) {
                foreach ($name in $item.name, $item.shortName) {
                    if (-not $name) { continue }
                    if (-not $script:nameIndex.ContainsKey($name)) { $script:nameIndex[$name] = [Collections.Generic.List[object]]::new() }
                    $script:nameIndex[$name].Add($item)
                    if ($item.name -eq $item.shortName) { break }
                }
            }
            foreach ($section in $itemSections) {
                $cfg       = $ini[$section]
                $label     = if ($cfg['label']) { $cfg['label'] } else { $section -replace '^Item\.', '' }
                $query     = $cfg['query']
                $avgSource = if ($cfg['avgSource']) { $cfg['avgSource'] } else { 'avg7d' }
                $avgSource = Resolve-AverageSource $avgSource $useFree
                $alertVal  = $cfg['alert']

                $soundVal     = $cfg['sound']
                $soundEnabled = $true
                if ($null -ne $soundVal -and $soundVal -ne '') {
                    $soundEnabled = ($soundVal.ToString().ToLower() -in @('yes','true','1','on'))
                }

                if (-not $query -or -not $alertVal) {
                    Write-Warning "  [$section] missing 'query' or 'alert' -- skipping"
                    continue
                }

                if ($alertVal -match '^([BSbs])(.+)$') {
                    $direction = $Matches[1].ToUpper(); $alertVal = $Matches[2]
                }
                else { $direction = 'B' }

                $bsColor = if ($direction -eq 'B') { 'Green' } else { 'Red' }

                if ($useFree) {
                    $apiItems = if ($freeItems) { Find-TarkovItemLocal -AllItems $freeItems -Query $query } else { $null }
                }
                elseif ($cfg['bsgId'] -and -not $script:nameIndex.ContainsKey($query) -and $freeById.ContainsKey($cfg['bsgId'])) {
                    # New items can appear on tarkov.dev before the market catalog lists them.
                    $quote = $freeById[$cfg['bsgId']]
                    $apiItems = Merge-PriceSources -PaidItem $null -FreeItem (ConvertTo-FreeQuote $quote $query)
                }
                else {
                    $paidMatches = Find-TarkovItemLocal -AllItems $allItems -Query $query
                    if ($paidMatches) {
                        $apiItems = @($paidMatches | ForEach-Object {
                            $quote = if ($_.bsgId -and $freeById.ContainsKey($_.bsgId)) { $freeById[$_.bsgId] } else { $null }
                            $free = ConvertTo-FreeQuote $quote $_.name
                            Merge-PriceSources -PaidItem $_ -FreeItem $free
                        })
                    }
                    else { $apiItems = $null }
                }
                if (-not $apiItems) { continue }

                $usedVal = $cfg['used']
                if ($usedVal -and $usedVal.ToLower() -eq 'yes') {
                    $apiItem = $apiItems | Sort-Object { [long]$_.price } | Select-Object -First 1
                }
                else {
                    $apiItem = $apiItems | Sort-Object { [long]$_.price } -Descending | Select-Object -First 1
                }

                $currentPrice = [long]$apiItem.price
                if ($currentPrice -le 0) { continue }
                $updatedAgo   = Format-UpdatedAgo (Get-QuoteTime $apiItem)

                $prevPrice = $lastPrices[$section]
                $changed   = ($null -ne $prevPrice) -and ($prevPrice -ne $currentPrice)
                if ($changed) { $anyChanged = $true }
                $lastPrices[$section] = $currentPrice

                $avg24h = [long]$apiItem.avg24hPrice
                $avg7d  = [long]$apiItem.avg7daysPrice

                $refAvg = Get-RefAvg -AvgSource $avgSource -Avg24h $avg24h -Avg7d $avg7d

                $diffVal   = if ($refAvg -and $refAvg -gt 0) { ($currentPrice - $refAvg) / $refAvg * 100.0 } else { $null }
                $diffLabel = if ($null -ne $diffVal)         { '{0:+0.0;-0.0}%' -f $diffVal }                else { '' }

                $decision = Get-AlertDecision $alertVal $direction $currentPrice $refAvg $label $avgSource $cfg['minPremiumPct']
                $triggered = $decision.Triggered
                $targetPrice = $decision.Target
                $targetNote = $decision.Note
                $targetCalculated = $decision.Calculated

                # Наблюдение копим отдельно и вливаем после цикла: иначе Buy-секция
                # считала бы перцентиль без текущей точки, а Sell-секция того же
                # предмета — уже с ней.
                $cycleObs[$label] = @{ price = $currentPrice; avg24h = $avg24h; avg7d = $avg7d }

                $targetOverride = $cfg['target']
                if ($targetOverride -and $targetOverride -match '^\d+$') {
                    $targetPrice = [long]$targetOverride
                    $targetCalculated = $false
                }

                # ── colors ───────────────────────────────────────────────────────

                $priceColor   = if ($triggered) { 'Yellow' } else { 'Cyan' }
                $labelColor   = if ($triggered) { $bsColor  } else { 'Gray' }
                $targetColor  = if ($triggered) { 'Yellow' } else { 'DarkGray' }
                $updatedColor = if ($changed)   { 'Yellow' } else { 'DarkGray' }

                $diffColor = if ($triggered) {
                    'Yellow'
                } elseif ($null -eq $diffVal) {
                    'DarkGray'
                } elseif ($direction -eq 'B') {
                    if   ($diffVal -lt 0) { 'Green' } elseif ($diffVal -gt 0) { 'Red' } else { 'Gray' }
                } else {
                    if   ($diffVal -gt 0) { 'Green' } elseif ($diffVal -lt 0) { 'Red' } else { 'Gray' }
                }

                $rowsBySection[$section] = [PSCustomObject]@{
                    direction    = $direction
                    bsColor      = $bsColor
                    label        = $label
                    labelColor   = $labelColor
                    currentPrice = $currentPrice
                    priceColor   = $priceColor
                    targetPrice  = $targetPrice
                    targetNote   = $targetNote
                    targetCalculated = $targetCalculated
                    targetColor  = $targetColor
                    diffLabel    = $diffLabel
                    diffColor    = $diffColor
                    avg24h       = $avg24h
                    avg7d        = $avg7d
                    updatedAgo   = $updatedAgo
                    updatedColor = $updatedColor
                    source       = $apiItem.source
                    triggered    = $triggered
                }

                # ── alert bookkeeping ────────────────────────────────────────────
                $entered = Update-AlertState $alertState $section $triggered
                if ($triggered) {
                    $alerts += @{ Label = $label; Direction = $direction; Section = $section }
                    if ($entered -and $soundEnabled) { $freshAlerts += $label }
                }
            }
        }

        # ── history phase: одна точка на предмет за цикл, после всех секций ──
        if (-not $fetchError) {
            $now = Get-Date
            foreach ($kv in $cycleObs.GetEnumerator()) {
                Add-PriceObservation -Label $kv.Key -Price ([long]$kv.Value.price) `
                    -Avg24h ([long]$kv.Value.avg24h) -Avg7d ([long]$kv.Value.avg7d) -Time $now
            }
        }

        # ── log phase: append JSON line if data changed (or first cycle) ──
        if ($logEnabled -and -not $fetchError -and ($firstCycle -or $anyChanged)) {
            Write-PriceLogEntry -Path $logPath -Clock $timestamp `
                -Rows $rowsBySection -Sections $displaySections -Alerts $alerts -GameMode $gameMode
        }

        # ── render phase: clear screen, print everything in one burst ───
        if ($Once) {
            if ($fetchError) { throw $fetchError }
            if (-not $rowsBySection.Count) { throw 'No matching quotes' }
            $rowsBySection.Values | Select-Object label, currentPrice, targetPrice, triggered, source
            break
        }
        [Console]::Clear()
        Reset-DebugFrame
        $headerBase = "Tarkov Price Alert | $apiLabel | $($itemSections.Count) items"
        if (-not $fetchError) { $lastDataStamp = $timestamp }
        wh "$headerBase | every ${checkIntervalSec}s | Ctrl+C" DarkGray

        $mid   = " $timestamp | * calculated target | n/N history "
        # Reserve the final cell to avoid automatic line wrapping.
        $sides = [Math]::Max(0, [int][Math]::Floor(($lineWidth - 1 - $mid.Length) / 2))
        wh (($dash * $sides) + $mid + ($dash * $sides)) DarkGray

        if ($fetchError) {
            wh ""
            wh "  $fetchError" DarkGray
            Complete-DebugFrame -Timestamp $timestamp
            Wait-Cycle -Seconds $checkIntervalSec -Base $headerBase -CycleNo $cycleNo -Suffix "data $lastDataStamp"
            continue
        }

        if ($threeColumn) {
            Write-PricePanels
        }
        elseif (-not $twoColumn) {
            Write-ColumnHeader

            foreach ($section in $displaySections) {
                if ($section -match '^Separator\.') {
                    Write-SeparatorRow $section $lineWidth
                    continue
                }
                if (-not $rowsBySection.ContainsKey($section)) { continue }
                Write-ItemRow $rowsBySection[$section]
                wh ""
            }
        }
        else {
            Write-ColumnHeader -NoNewline
            [Console]::CursorLeft = $colWidth
            Set-DebugCursorLeft $colWidth
            wh $gutterText DarkGray -NoNewline
            Write-ColumnHeader -NoNewline
            wh ""

            $maxRows = [Math]::Max($leftSections.Count, $rightSections.Count)
            for ($i = 0; $i -lt $maxRows; $i++) {
                $leftSec  = if ($i -lt $leftSections.Count)  { $leftSections[$i]  } else { $null }
                $rightSec = if ($i -lt $rightSections.Count) { $rightSections[$i] } else { $null }

                if ($leftSec) {
                    if ($leftSec -match '^Separator\.') {
                        Write-SeparatorRow $leftSec $colWidth -NoNewline
                    } elseif ($rowsBySection.ContainsKey($leftSec)) {
                        Write-ItemRow $rowsBySection[$leftSec]
                    }
                }
                [Console]::CursorLeft = $colWidth
                Set-DebugCursorLeft $colWidth
                wh $gutterText DarkGray -NoNewline
                if ($rightSec) {
                    if ($rightSec -match '^Separator\.') {
                        Write-SeparatorRow $rightSec $colWidth -NoNewline
                    } elseif ($rowsBySection.ContainsKey($rightSec)) {
                        Write-ItemRow $rowsBySection[$rightSec]
                    }
                }
                wh ""
            }
        }

        wh ""

        $alertRightCol   = $colWidth + $gutterText.Length
        $alertsTwoColumn = $twoColumn -and ($splitTriggers -or $alertWrapAfter -gt 0)
        if ($threeColumn) {
            Write-PanelAlerts
        }
        elseif ($alerts.Count -eq 0) {
            if ($alertsTwoColumn) {
                wh "  no good deals :(" DarkGray -NoNewline
                [Console]::CursorLeft = $alertRightCol
                Set-DebugCursorLeft $alertRightCol
                wh "  no good deals :(" DarkGray -NoNewline
                wh ""
            } else {
                wh "  no good deals :(" DarkGray
            }
        }
        else {
            if ($twoColumn -and $alertWrapAfter -gt 0) {
                # Buy alerts always in the left half, sell always in the right --
                # each half wraps into its own extra sub-column(s) past
                # alertWrapAfter rows, so a lopsided burst (e.g. mostly buys)
                # never grows past the console window, and buy/sell never mix.
                $buyAlerts  = @($alerts | Where-Object { $_.Direction -eq 'B' })
                $sellAlerts = @($alerts | Where-Object { $_.Direction -eq 'S' })
                $buyLayout  = Get-AlertColumnLayout -Alerts $buyAlerts  -WrapAfter $alertWrapAfter -MaxWidth $colWidth
                $sellLayout = Get-AlertColumnLayout -Alerts $sellAlerts -WrapAfter $alertWrapAfter -MaxWidth $colWidth

                $maxRows = 0
                foreach ($c in $buyLayout.Columns)  { $maxRows = [Math]::Max($maxRows, $c.Count) }
                foreach ($c in $sellLayout.Columns) { $maxRows = [Math]::Max($maxRows, $c.Count) }

                for ($i = 0; $i -lt $maxRows; $i++) {
                    $x = 0
                    if ($i -eq 0 -and $buyAlerts.Count -eq 0) {
                        wh "  no good deals :(" DarkGray -NoNewline
                    }
                    foreach ($c in $buyLayout.Columns) {
                        [Console]::CursorLeft = $x
                        Set-DebugCursorLeft $x
                        if ($i -lt $c.Count) { Write-Alert $c[$i] -NoNewline }
                        $x += $buyLayout.ColWidth
                    }
                    $x = $alertRightCol
                    if ($i -eq 0 -and $sellAlerts.Count -eq 0) {
                        [Console]::CursorLeft = $x
                        Set-DebugCursorLeft $x
                        wh "  no good deals :(" DarkGray -NoNewline
                    }
                    foreach ($c in $sellLayout.Columns) {
                        [Console]::CursorLeft = $x
                        Set-DebugCursorLeft $x
                        if ($i -lt $c.Count) { Write-Alert $c[$i] -NoNewline }
                        $x += $sellLayout.ColWidth
                    }
                    wh ""
                }
            }
            elseif ($twoColumn -and $splitTriggers) {
                $leftAlerts  = @($alerts | Where-Object { $leftSections.Contains($_.Section) })
                $rightAlerts = @($alerts | Where-Object { $rightSections.Contains($_.Section) })
                $maxAlerts   = [Math]::Max($leftAlerts.Count, $rightAlerts.Count)
                for ($i = 0; $i -lt $maxAlerts; $i++) {
                    if ($i -lt $leftAlerts.Count)  { Write-Alert $leftAlerts[$i]  -NoNewline }
                    elseif ($i -eq 0) { wh "  no good deals :(" DarkGray -NoNewline }
                    [Console]::CursorLeft = $alertRightCol
                    Set-DebugCursorLeft $alertRightCol
                    if ($i -lt $rightAlerts.Count) { Write-Alert $rightAlerts[$i] -NoNewline }
                    elseif ($i -eq 0) { wh "  no good deals :(" DarkGray -NoNewline }
                    wh ""
                }
            }
            else {
                foreach ($a in $alerts) { Write-Alert $a }
            }
        }
        if ($freshAlerts.Count -gt 0 -and $volume -gt 0) {
            if (Test-Path $soundFile) {
                try   { Play-SoundWithVolume -FilePath $soundFile -Volume $volume }
                catch { Write-Warning "  Could not play sound: $_" }
            }
            else { Write-Warning "  Sound file not found: $soundFile" }
        }
        Complete-DebugFrame -Timestamp $timestamp
        Wait-Cycle -Seconds $checkIntervalSec -Base $headerBase -CycleNo $cycleNo -Suffix "data $lastDataStamp"
    }
}
finally {
    Write-Host ""
    wh "Stopped." Cyan
}
