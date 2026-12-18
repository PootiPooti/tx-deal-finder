#Requires -Version 7.0

# Load modular functions
Get-ChildItem -Path (Join-Path $PSScriptRoot "Functions" "*.ps1") | ForEach-Object {
    . $_.FullName
}

$Config = @{
    ApifyToken       = $env:APIFY_TOKEN
    ApifyActorId     = "maxcopell~zillow-scraper"
    GoogleMapsKey    = $env:GOOGLE_MAPS_KEY
    GeminiApiKey     = $env:GEMINI_API_KEY
    DiscordWebhook   = $env:DISCORD_WEBHOOK

    # Private config injected via GitHub Secrets
    SpringAddr       = $env:SPRING_ADDR
    WestColumbiaAddr = $env:WEST_COLUMBIA_ADDR
    SearchUrl        = $env:SEARCH_URL

    MaxItems         = 25
    MaxPrice         = 35000
    MinDealScore     = 7
    RequireZoneX     = $true

    SeenFile         = Join-Path $PSScriptRoot ".." "data" "seen_listings.json"
}

$dataDir = Split-Path -Parent $Config.SeenFile
if (-not (Test-Path $dataDir)) {
    New-Item -ItemType Directory -Path $dataDir -Force | Out-Null
}

$seenMap = @{}
if (Test-Path $Config.SeenFile) {
    $rawSeen = Get-Content -Path $Config.SeenFile -Raw
    if (-not [string]::IsNullOrWhiteSpace($rawSeen)) {
        $parsedSeen = $rawSeen | ConvertFrom-Json
        if ($parsedSeen -is [System.Array]) {
            # Migrate old array format -> hashtable (null price backfills silently on next run)
            foreach ($oldId in $parsedSeen) {
                $seenMap[[string]$oldId] = $null
            }
        }
        elseif ($null -ne $parsedSeen) {
            foreach ($prop in $parsedSeen.PSObject.Properties) {
                $seenMap[$prop.Name] = if ($null -ne $prop.Value) { [int]$prop.Value } else { $null }
            }
        }
    }
}
Write-Information "Loaded $($seenMap.Count) previously seen listing IDs." -InformationAction Continue

Write-Information "Fetching listings from Apify..." -InformationAction Continue
$apifyUri = "https://api.apify.com/v2/actors/$($Config.ApifyActorId)/run-sync-get-dataset-items?token=$($Config.ApifyToken)&maxItems=$($Config.MaxItems)"
$urls = $Config.SearchUrl -split '\|' | ForEach-Object { @{ url = $_.Trim() } }
$apifyInput = @{ searchUrls = @($urls) } | ConvertTo-Json -Depth 4

$rawListings = Invoke-RestMethod -Uri $apifyUri -Method Post -Body $apifyInput -ContentType "application/json"
$listings = if ($rawListings -is [System.Array]) {
    $rawListings
} elseif ($null -ne $rawListings) {
    @($rawListings)
} else {
    @()
}
Write-Information "Apify returned $($listings.Count) listing(s)." -InformationAction Continue

$departureUtc = Get-NextMonday5pmUtc

$stats = @{
    SkippedSeen  = 0
    PriceDrops   = 0
    SkippedPrice = 0
    ZeroPrice    = 0
    OverMaxPrice = 0
    SkippedFlood = 0
    FloodErrors  = 0
    Scored       = 0
    Posted       = 0
}
$loggedPriceSample = $false

foreach ($item in $listings) {
    $id = [string]($item.zpid ?? $item.id ?? $item.propertyUrl ?? $item.detailUrl)

    $rawPrice = $item.listingPrice?.value ?? $item.listingPrice ?? $item.unformattedPrice ?? $item.price
    if ($rawPrice -is [System.Collections.IDictionary]) {
        $rawPrice = $rawPrice.value ?? $rawPrice.amount ?? $rawPrice.formatted
    } elseif ($rawPrice -is [System.Management.Automation.PSCustomObject]) {
        $rawPrice = $rawPrice.value ?? $rawPrice.amount ?? $rawPrice.formatted ?? $rawPrice.text
    }
    if ($rawPrice -is [System.Array]) { $rawPrice = $rawPrice[0] }
    $priceDigits = ([string]$rawPrice) -replace '[^\d]', ''
    $price = if ($priceDigits) { [int]$priceDigits } else { 0 }

    $lat = [double]($item.coordinates?.latitude ?? $item.latLong?.latitude ?? 0)
    $lng = [double]($item.coordinates?.longitude ?? $item.latLong?.longitude ?? 0)
    $address = [string]($item.listingAddress?.full ?? $item.listingAddress ?? $item.address)
    $detailUrl = [string]($item.propertyUrl ?? $item.detailUrl)

    if (-not $id) {
        $stats.SkippedSeen++
        continue
    }

    $priceDropBadge = ""
    if ($seenMap.ContainsKey($id)) {
        $prevPrice = $seenMap[$id]
        if ($null -ne $prevPrice -and $price -gt 0 -and $price -lt $prevPrice) {
            $dropAmount = $prevPrice - $price
            $priceDropBadge = "**PRICE DROP: -`$$($dropAmount.ToString('N0'))** (was `$$($prevPrice.ToString('N0')))`n"
            $stats.PriceDrops++
            Write-Information "Price drop detected for ID $id -> -`$$($dropAmount.ToString('N0')) (was `$$($prevPrice.ToString('N0')), now `$$($price.ToString('N0')))" -InformationAction Continue
        }
        else {
            if ($null -eq $prevPrice -and $price -gt 0) {
                $seenMap[$id] = $price
            }
            $stats.SkippedSeen++
            continue
        }
    }

    if ($price -gt $Config.MaxPrice -or $price -eq 0) {
        $seenMap[$id] = if ($price -gt 0) { $price } else { $null }
        $stats.SkippedPrice++
        if ($price -eq 0) { $stats.ZeroPrice++ } else { $stats.OverMaxPrice++ }

        if (-not $loggedPriceSample) {
            $propNames = ($item.PSObject.Properties.Name | Select-Object -First 12) -join ', '
            Write-Information "Price debug (ID $id): price=$price | listingPrice=$($item.listingPrice) | unformattedPrice=$($item.unformattedPrice) | priceRaw=$($item.price) | props=[$propNames]" -InformationAction Continue
            $loggedPriceSample = $true
        }
        continue
    }

    $floodZone = Get-FemaFloodZone -Lat $lat -Lng $lng
    if ($Config.RequireZoneX -and $floodZone -ne "X") {
        if ($floodZone -eq "ERROR") {
            $stats.FloodErrors++
            Write-Warning "Flood lookup ERROR for ID $id (lat=$lat, lng=$lng) - skipping without caching so it retries next run"
        }
        else {
            $seenMap[$id] = if ($price -gt 0) { $price } else { $null }
            $stats.SkippedFlood++
            Write-Information "Skipping ID $id - Flood Zone: $floodZone" -InformationAction Continue
        }
        continue
    }

    $seenMap[$id] = if ($price -gt 0) { $price } else { $null }

    $commuteA = Get-CommuteDuration -Origin $address -Destination $Config.SpringAddr -DepartureUtc $departureUtc -ApiKey $Config.GoogleMapsKey
    $commuteB = Get-CommuteDuration -Origin $address -Destination $Config.WestColumbiaAddr -DepartureUtc $departureUtc -ApiKey $Config.GoogleMapsKey
    $ai       = Invoke-GeminiTriage -Listing $item -FloodZone $floodZone -CommuteAMin $commuteA -CommuteBMin $commuteB -ApiKey $Config.GeminiApiKey
    $stats.Scored++

    Write-Information "Scored ID $id -> $($ai.deal_score)/10 (Zone $floodZone) | Utilities=$($ai.has_existing_utilities) | RV/Mobile=$($ai.rv_or_mobile_allowed) | Summary=$($ai.summary)" -InformationAction Continue

    if ($ai.deal_score -le 3) {
        $itemJson = $item | ConvertTo-Json -Depth 3 -Compress
        Write-Information "Low-score payload ($id): $itemJson" -InformationAction Continue
    }

    if ($ai.deal_score -ge $Config.MinDealScore -and $Config.DiscordWebhook) {
        $msg = @{
            content = "${priceDropBadge}**Deal Score $($ai.deal_score)/10** | `$$price` | Zone **$floodZone**`n" +
                      "**$address**`n" +
                      "5 PM Commutes: **${commuteA}m** / **${commuteB}m**`n" +
                      "Utilities: $($ai.has_existing_utilities) | RV/Mobile: $($ai.rv_or_mobile_allowed)`n" +
                      "$($ai.summary)`n$detailUrl"
        } | ConvertTo-Json
        Invoke-RestMethod -Uri $Config.DiscordWebhook -Method Post -Body $msg -ContentType "application/json"
        $stats.Posted++
    }
}

$seenMap | ConvertTo-Json -Depth 3 | Set-Content -Path $Config.SeenFile -Encoding UTF8
Write-Information "Summary: Fetched=$($listings.Count) | SkippedSeen=$($stats.SkippedSeen) | PriceDrops=$($stats.PriceDrops) | SkippedPrice=$($stats.SkippedPrice) (Zero=$($stats.ZeroPrice), Over=$($stats.OverMaxPrice)) | SkippedFlood=$($stats.SkippedFlood) (Errors=$($stats.FloodErrors)) | Scored=$($stats.Scored) | Posted=$($stats.Posted)" -InformationAction Continue
Write-Information "Scan complete." -InformationAction Continue
