function Invoke-GeminiTriage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [psobject]$Listing,

        [string]$FloodZone = "UNKNOWN",
        [int]$CommuteAMin = 0,
        [int]$CommuteBMin = 0,

        [Parameter(Mandatory)]
        [string]$ApiKey,

        [string]$Model = "gemini-3.5-flash-lite",

        [int]$MaxAttempts = 3
    )

    $addr = [string]($Listing.listingAddress?.full ?? $Listing.listingAddress ?? $Listing.address)
    $price = [string]($Listing.listingPrice?.formatted ?? $Listing.listingPrice?.amount ?? $Listing.listingPrice?.value ?? $Listing.price ?? "unknown")
    $lotSize = [string]($Listing.lotArea?.formatted ?? $Listing.lotArea?.value ?? "unknown")
    $homeType = [string]($Listing.homeType ?? "LOT")
    $url = [string]($Listing.propertyUrl ?? $Listing.detailUrl ?? "")

    $uri = "https://generativelanguage.googleapis.com/v1beta/models/${Model}:generateContent?key=${ApiKey}"

    $prompt = @"
Evaluate this rural Texas land listing for a buyer who wants FEMA Zone X, mobile/RV or build flexibility, low price, and reasonable commutes.
Return ONLY valid JSON with keys: deal_score (int 0-10), has_existing_utilities (bool), rv_or_mobile_allowed (string: yes/no/unclear), summary (short 1-sentence string).

Address: $addr
Price: $price
Lot Size: $lotSize
Type: $homeType
Flood Zone: $FloodZone
Commute A (min): $CommuteAMin
Commute B (min): $CommuteBMin
URL: $url
"@

    $body = @{
        contents = @(
            @{
                parts = @(
                    @{ text = $prompt }
                )
            }
        )
        generationConfig = @{
            temperature      = 0.2
            responseMimeType = "application/json"
        }
    } | ConvertTo-Json -Depth 6

    try {
        $resp = $null
        for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
            try {
                $resp = Invoke-RestMethod -Uri $uri -Method Post -Body $body -ContentType "application/json" -TimeoutSec 30
                break
            }
            catch {
                $statusCode = [int]$_.Exception.Response?.StatusCode
                $isTransient = $statusCode -in @(429, 503)

                if ($isTransient -and $attempt -lt $MaxAttempts) {
                    $delaySec = [int][Math]::Pow(2, $attempt) # 2s, then 4s
                    Write-Warning "Invoke-GeminiTriage got $statusCode for '$addr' (attempt $attempt/$MaxAttempts). Retrying in ${delaySec}s..."
                    Start-Sleep -Seconds $delaySec
                    continue
                }

                throw
            }
        }

        $rawText = [string]$resp.candidates[0].content.parts[0].text
        if ([string]::IsNullOrWhiteSpace($rawText)) {
            throw "Empty Gemini candidate text in response."
        }

        $cleanJson = ($rawText -replace '^\s*```json\s*|\s*```\s*$', '').Trim()
        $parsed = $cleanJson | ConvertFrom-Json

        return [pscustomobject]@{
            deal_score             = [int]($parsed.deal_score ?? 0)
            has_existing_utilities = [bool]($parsed.has_existing_utilities ?? $false)
            rv_or_mobile_allowed   = [string]($parsed.rv_or_mobile_allowed ?? "unclear")
            summary                = [string]($parsed.summary ?? "No summary returned.")
        }
    }
    catch {
        $detail = $_.Exception.Message
        if ($_.ErrorDetails?.Message) {
            $detail = "$detail | Body: $($_.ErrorDetails.Message)"
        }
        Write-Warning "Invoke-GeminiTriage failed for '$addr' (model=$Model): $detail"

        return [pscustomobject]@{
            deal_score             = 0
            has_existing_utilities = $false
            rv_or_mobile_allowed   = "unclear"
            summary                = "Error scoring listing: $($_.Exception.Message)"
        }
    }
}
