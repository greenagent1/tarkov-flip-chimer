BeforeAll {
    $root = Split-Path $PSScriptRoot
    $script:tools = "$root/skills/tarkov-flip-chimer/scripts"
    . "$root/Check-TarkovPrices.ps1" -LibraryOnly
    $script:at = [datetime]'2026-01-01T00:00:00Z'
}
Describe 'Configuration' {
    It 'validates every shipped INI without a key' {
        foreach ($f in Get-ChildItem "$root/examples/*.ini","$root/config.example.ini") {
            $check = & "$tools/Test-Config.ps1" $f.FullName -Public | ConvertFrom-Json
            $check.valid | Should -BeTrue -Because ($check.errors -join ',')
        }
    }
    It 'loads each example after copying it without renaming' {
        foreach ($file in Get-ChildItem "$root/examples/*.ini") {
            $profiles = (New-Item -ItemType Directory "$TestDrive/$($file.BaseName)").FullName
            $market = $file.Name.Split('.')[1]
            if ($market -ne 'pvp') { Set-Content "$profiles/config.pvp.ini" sentinel }
            Copy-Item -LiteralPath $file.FullName -Destination $profiles
            Resolve-ConfigName $profiles $market | Should -Be $file.Name
        }
    }
    It 'matches only one distinct mode token and skips backup files' {
        Get-ProfileMode 'my-PVE_gear.ini' | Should -Be pve
        Get-ProfileMode 'pve.ini' | Should -Be pve
        Get-ProfileMode 'loot.pvps.ini' | Should -Be pvps
        Get-ProfileMode 'pvpsales.ini' | Should -BeNullOrEmpty
        Get-ProfileMode 'config.pvp.bak.ini' | Should -BeNullOrEmpty
        Get-ProfileMode 'config.pvp.pve.ini' | Should -BeNullOrEmpty
    }
    It 'prioritizes personal profiles and lets the menu select another' {
        $profiles = (New-Item -ItemType Directory "$TestDrive/menu").FullName
        Copy-Item "$root/examples/*.ini" $profiles
        Resolve-ConfigName $profiles pvp | Should -Be config.pvp.adaptive.ini
        Set-Content "$profiles/config.pvp.ini" sentinel
        Resolve-ConfigName $profiles pvp | Should -Be config.pvp.ini
        Mock Read-ProfileKey { [char]'3' }
        Resolve-ConfigName $profiles pvp -ChooseProfile | Should -Be config.pvp.two-columns.ini
        Mock Read-ProfileKey { [char]13 }
        Resolve-ConfigName $profiles pvp -ChooseProfile | Should -Be config.pvp.ini
        Get-Content "$profiles/config.pvp.ini" | Should -Be sentinel
    }
    It 'takes the second profile immediately without prefilled input' {
        Mock Read-ProfileKey { [char]'2' }
        Mock Read-Host { throw 'Unexpected line prompt' }
        Read-ProfileNumber 2 | Should -Be 2
        Should -Invoke Read-ProfileKey -Times 1 -Exactly
    }
    It 'selects the second PvE file with a single 2 in the nested menu' {
        $folder = (New-Item -ItemType Directory "$TestDrive/pve-menu").FullName
        Set-Content "$folder/config.pve.ini" first
        Set-Content "$folder/config.pve.tm.ini" second
        Mock Read-ProfileKey { [char]'2' }
        Mock Read-Host { throw 'No prefilled text prompt' }
        Resolve-ConfigName $folder pve -ChooseProfile | Should -Be config.pve.tm.ini
        Should -Invoke Read-ProfileKey -Times 1 -Exactly
    }
    It 'accepts multi-digit profile numbers in larger menus' {
        Mock Read-Host { '12' }
        Read-ProfileNumber 12 | Should -Be 12
    }
    It 'uses the seasonal feed before legacy paths without mixing markets' {
        $feeds = @(Get-FreeFeedNames pvps)
        $feeds[0] | Should -Be 'pvp-season'
        $feeds | Should -Not -Contain 'regular'
        Get-FreeFeedNames pvp | Should -Be regular
        Get-FreeFeedNames pve | Should -Be pve
    }
    It 'keeps market lists distinct and balances buy and sell panels' {
        $queries = @{}
        foreach ($exampleFile in (Get-ChildItem "$root/examples/*.ini").Name) {
            $ini = Read-IniFile "$root/examples/$exampleFile"
            $side = 'B'
            $rows = @{ B=0; S=0 }
            foreach ($section in $ini.Keys) {
                if ($section -eq 'Column.Break') { $side = 'S' }
                if ($section -match '^(Item|Separator)\.') { $rows[$side]++ }
                if ($section -notmatch '^Item\.') { continue }
                $item = $ini[$section]
                if ($queries.ContainsKey($item.query)) { $queries[$item.query] | Should -Be $exampleFile }
                $queries[$item.query] = $exampleFile
                if ($exampleFile -like 'config.pvp.*.ini') { $item.alert.Substring(0,1) | Should -Be $side }
            }
            if ($exampleFile -like 'config.pvp.*.ini') { $rows.S | Should -Be $rows.B }
        }
    }
    It 'preserves hex colors and reads legacy comments and bare buy values' {
        $file = "$TestDrive/legacy.ini"
        @('[General]','[Separator.H]','color=#aabbcc ; ink','[Item.A]','query=X # old','alert=100') | Set-Content $file
        $ini = Read-IniFile $file
        $ini['Separator.H'].color | Should -Be '#aabbcc'
        $ini['Item.A'].query | Should -Be X
        (Get-AlertDecision $ini['Item.A'].alert B 99).Triggered | Should -BeTrue
    }
    It 'preserves priority without creating or replacing files' {
        foreach ($name in 'config.example.ini','config.ini','config.pvp.ini','config.pve.ini') {
            Set-Content "$TestDrive/$name" sentinel
            Resolve-ConfigName $TestDrive pve | Should -Be $name
            Get-Content "$TestDrive/$name" | Should -Be sentinel
        }
        Resolve-ConfigName $TestDrive pvps | Should -Be config.pvp.ini
    }
    It 'detects duplicates and invalid rules without printing a secret' {
        $file = "$TestDrive/broken.ini"
        @('[General]','apiKey=sentinel','[Item.X]','query=X','[Item.X]','alert=Bp100') | Set-Content $file
        $json = & "$tools/Test-Config.ps1" $file -Public
        $json | Should -Not -Match 'sentinel'
        ($json | ConvertFrom-Json).errors.Count | Should -BeGreaterOrEqual 3
    }
}
Describe 'Quotes' {
    It 'selects the newer valid quote while preserving the weekly average' {
        $m = @{price=70;avg7daysPrice=90;updated='2026-01-01T04:00:00+03:00'}
        $f = @{price=80;updated='2026-01-01T01:01:00Z'}
        (Merge-PriceSources $m $f).price | Should -Be 80
        (Merge-PriceSources $m $f).avg7daysPrice | Should -Be 90
        $f.updated='2026-01-01T01:00:00Z'
        (Merge-PriceSources $m $f).source | Should -Be paid
        $f.updated='unknown'
        (Merge-PriceSources $m $f).source | Should -Be paid
        $m.price=0
        (Merge-PriceSources $m $f).source | Should -Be free
        $f.price='bad'
        Merge-PriceSources $m $f | Should -BeNullOrEmpty
    }
    It 'shows the age of the last free market scan even after an item update' {
        Mock Invoke-CachedJsonGet {
            if ($Uri -like '*/items_en') { return @{Status='ok';Data=@{data=@{'x Name'='Example'}}} }
            return @{Status='ok';Data=@{data=@{items=@{x=@{
                lastLowPrice=40000;lastScan='2026-12-07T11:58:05Z';updated='2026-12-20T08:58:02Z'
            }}}}}
        }
        $quote = Get-TarkovItemsAllFree 'pvp-season'
        $quote.price | Should -Be 40000
        $now = [datetimeoffset]::Parse('2026-12-20T12:00:00Z').UtcDateTime
        Format-UpdatedAgo (Get-QuoteTime $quote) $now | Should -Be '13d ago'
        (Merge-PriceSources $null $quote).updated | Should -Be (Get-QuoteTime $quote)
    }
    It 'keeps the paid price when only the free catalog timestamp is newer' {
        $json = '{"data":{"items":{"x":{"lastLowPrice":80,"avg24hPrice":75,"lastScan":"2026-01-01T00:30:00Z","updated":"2026-01-01T02:00:00Z"}}}}'
        if ($PSVersionTable.PSVersion.Major -ge 7) {
            $feed = [System.Text.Json.JsonSerializer]::Deserialize($json,[DevFeed],[System.Text.Json.JsonSerializerOptions]$null)
        } else { $feed = ConvertFrom-JsonCompat $json }
        $free = ConvertTo-FreeQuote $feed.data.items['x'] 'X'
        $paid = @{price=70;avg24hPrice=65;updated='2026-01-01T01:00:00Z'}
        $merged = Merge-PriceSources $paid $free
        $merged.source | Should -Be paid
        $merged.price | Should -Be 70
        $merged.avg24hPrice | Should -Be 65
        $merged.updated | Should -Be $paid.updated
        $single = Merge-PriceSources $null $free
        $single.updated | Should -Be (ConvertTo-UpdatedDateTime '2026-01-01T00:30:00Z')
    }
    It 'uses a fresher scan and compares time zones before breaking ties' {
        $free = @{price=80;avg24hPrice=75;lastScan='2026-01-01T04:01:00+03:00';updated='2026-01-01T00:00:00Z'}
        $paid = @{price=70;avg7daysPrice=90;updated='2026-01-01T01:00:00Z'}
        $merged = Merge-PriceSources $paid $free
        $merged.source | Should -Be free
        $merged.avg24hPrice | Should -Be 75
        $merged.avg7daysPrice | Should -Be 90
        $merged.updated | Should -Be (ConvertTo-UpdatedDateTime '2026-01-01T01:01:00Z')
        $free.lastScan = '2026-01-01T04:00:00+03:00'
        (Merge-PriceSources $paid $free).source | Should -Be paid
    }
    It 'falls back to updated for missing, empty or invalid scans' {
        $paid = @{price=70;updated='2026-01-01T01:00:00Z'}
        $free = @{price=80;updated='2026-01-01T01:30:00Z'}
        $now = [datetimeoffset]::Parse('2026-01-01T01:40:00Z').UtcDateTime
        foreach ($scan in $null,'','bad-date') {
            $free.lastScan = $scan
            (Merge-PriceSources $paid $free).source | Should -Be free
            Format-UpdatedAgo (Get-QuoteTime $free) $now | Should -Be '10m ago'
        }
        $free.Remove('lastScan')
        Format-UpdatedAgo (Get-QuoteTime $free) $now | Should -Be '10m ago'
        $free.updated = $null
        Format-UpdatedAgo (Get-QuoteTime $free) $now | Should -Be ''
        (Merge-PriceSources $paid $free).source | Should -Be paid
    }
    It 'prefers an exact match to a pricier variant' {
        $a = @(@{name='ABC';price=100},@{name='ABC Plus';price=500})
        (Find-TarkovItemLocal $a ABC).price | Should -Be 100
    }
    It 'distinguishes unavailable feeds and transient errors offline' {
        Mock Invoke-CachedJsonGet { @{Status='notfound'} }
        (Get-TarkovItemsAllFree season).Status | Should -Be notfound
        Mock Invoke-CachedJsonGet { @{Status='error'} }
        Get-TarkovItemsAllFree regular | Should -BeNullOrEmpty
    }
}
Describe 'Targets and notification edges' {
    BeforeEach {
        $script:priceHistory = @{}
        $script:adaptivePrices = $false
    }
    It 'supports integer, blended and extrapolated anchors with free fallback' {
        Get-RefAvg 0.75 200 100 | Should -Be 175
        Get-RefAvg 1.3 200 100 | Should -Be 230
        Get-RefAvg 180000 0 0 | Should -Be 180000
        Get-RefAvg 0.5 100 0 | Should -BeNullOrEmpty
        Resolve-AverageSource 0.5 $true | Should -Be avg24h
        Resolve-AverageSource '' $false | Should -Be avg7d
    }
    It 'uses strict comparisons for fixed and percentage targets' {
        (Get-AlertDecision 100 B 100).Triggered | Should -BeFalse
        (Get-AlertDecision 100 S 101).Triggered | Should -BeTrue
        (Get-AlertDecision '10%' B 89 100).Triggered | Should -BeTrue
        (Get-AlertDecision '10%' S 110 100).Triggered | Should -BeFalse
        (Get-AlertDecision '10%' S 111 100).Triggered | Should -BeTrue
        (Get-AlertDecision '10%' S 111 0).Triggered | Should -BeFalse
        (Get-AlertDecision oops S 111).Triggered | Should -BeFalse
        (Get-AlertDecision 100 B 0).Triggered | Should -BeFalse
    }
    It 'rearms only after exiting the range' {
        $state = @{}
        Update-AlertState $state x $true | Should -BeTrue
        Update-AlertState $state x $true | Should -BeFalse
        Update-AlertState $state x $false | Should -BeFalse
        Update-AlertState $state x $true | Should -BeTrue
    }
    It 'interpolates residuals, skips duplicates and expires old changes' {
        Get-PercentileMinObs 5 | Should -Be 40
        foreach ($v in 100..119) { Add-PriceObservation X $v 100 0 $at }
        Add-PriceObservation X 119 100 0 $at
        $script:priceHistory.X.Count | Should -Be 20
        (Get-AlertDecision p10 B 200 200 X avg24h '' $at).Target | Should -Be 204
        (Get-AlertDecision p5 B 90 100 X avg24h '' $at).Target | Should -BeNullOrEmpty
        (Get-AlertDecision p10 B 90 100 X avg24h '' $at.AddDays(8)).Triggered | Should -BeFalse
    }
    It 'applies adaptive sale floors and corrects for zero recent buy hits' {
        $script:adaptivePrices = $true
        foreach ($v in 100..119) { Add-PriceObservation X $v 100 0 $at }
        (Get-AlertDecision p90 S 120 120 X avg24h 10 $at).Target | Should -Be 132
        [PriceWindow]::Target((1..40),20,10,$true) | Should -Be 24
    }
}
Describe 'Assistant' {
    It 'accounts for fees, batches and missing costs' {
        $d = & "$tools/Measure-Deal.ps1" -Costs 80,20 -SalePrice 65 -Units 2 -Fee 10 -Hours 2 | ConvertFrom-Json
        $d.net | Should -Be 20
        $d.roiPct | Should -Be 20
        $d.breakEvenPerUnit | Should -Be 55
        $d.netPerHour | Should -Be 10
        (& "$tools/Measure-Deal.ps1" -Costs 100 -SalePrice 200 | ConvertFrom-Json).net | Should -BeNullOrEmpty
    }
    It 'reports missing history' {
        (& "$tools/Measure-History.ps1" "$TestDrive/missing" X | ConvertFrom-Json).status | Should -Be missing_history
    }
    It 'excludes gaps, separates observation and time weights, and counts crossings' {
        $file = "$TestDrive/history.jsonl"
        foreach ($m in 0,1,3,30) {
            $price = if ($m -eq 1) { 200 } else { 100 }
            @{time=$at.AddMinutes($m).ToString('o');gameMode='pvp';items=@(@{label='X';currentPrice=$price;source='free'})} |
                ConvertTo-Json -Compress -Depth 4 | Add-Content $file
        }
        $d = & "$tools/Measure-History.ps1" $file X -Since $at -Until $at.AddDays(1) -Alerts B150,Sp90 | ConvertFrom-Json
        $d.status | Should -Be small_sample
        $d.mean | Should -Be 125
        $d.percentiles.p50 | Should -Be 100
        $d.timePercentiles.p50 | Should -Be 200
        $d.coveredSeconds | Should -Be 180
        $d.alerts.B150.activeSeconds | Should -Be 60
        $d.alerts.B150.entries | Should -Be 3
        $d.alerts.Sp90.eligible | Should -Be 0
    }
    It 'scores a new low against only earlier changes' {
        $file = "$TestDrive/replay.jsonl"
        $i = 0
        foreach ($price in (100..119)+1) {
            @{time=$at.AddMinutes($i++).ToString('o');gameMode='pvp';items=@(@{label='X';currentPrice=$price})} |
                ConvertTo-Json -Compress -Depth 4 | Add-Content $file
        }
        $d = & "$tools/Measure-History.ps1" $file X -Since $at -Until $at.AddDays(1) -Adaptive | ConvertFrom-Json
        $d.alerts.Bp10.lastTarget | Should -Be 102
        $d.alerts.Bp10.eligible | Should -Be 1
        $d.alerts.Bp10.entries | Should -Be 1
    }
    It 'backs up and preserves comments, CRLF and credentials while editing one threshold' {
        $file = "$TestDrive/config.ini"
        $text = "[General]"+[Environment]::NewLine+"apiKey=sentinel"+[Environment]::NewLine+"[Item.X]"+[Environment]::NewLine+"query=X"+[Environment]::NewLine+"alert = Bp10 ; buy"
        [IO.File]::WriteAllText($file,$text)
        $edited = & "$tools/Set-WatchRule.ps1" $file X Bp15 | ConvertFrom-Json
        [IO.File]::ReadAllText($file) | Should -BeExactly ($text.Replace('Bp10','Bp15'))
        [IO.File]::ReadAllText("$TestDrive/$($edited.backup)") | Should -BeExactly $text
        { & "$tools/Set-WatchRule.ps1" $file X Bp100 } | Should -Throw
        [IO.File]::ReadAllText($file) | Should -BeExactly ($text.Replace('Bp10','Bp15'))
    }
    It 'ships a single discoverable skill with local references' {
        $folder = Split-Path $tools
        $body = Get-Content "$folder/SKILL.md" -Raw
        $body | Should -Match '(?s)^---\r?\nname: tarkov-flip-chimer\r?\ndescription: [^\r\n]{1,1024}\r?\n---'
        foreach ($ref in [regex]::Matches($body,'\(references/([a-z-]+\.md)\)')) {
            Test-Path "$folder/references/$($ref.Groups[1].Value)" | Should -BeTrue
        }
    }
}
