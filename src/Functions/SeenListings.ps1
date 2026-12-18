function Import-SeenListings {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    $seenMap = @{}
    if (-not (Test-Path -Path $Path)) {
        return $seenMap
    }

    $rawSeen = Get-Content -Path $Path -Raw
    if ([string]::IsNullOrWhiteSpace($rawSeen)) {
        return $seenMap
    }

    $parsedSeen = $rawSeen | ConvertFrom-Json
    if ($parsedSeen -is [System.Array]) {
        # Migrate legacy flat array -> hashtable with null prices for silent backfill
        foreach ($oldId in $parsedSeen) {
            $seenMap[[string]$oldId] = $null
        }
    }
    elseif ($null -ne $parsedSeen) {
        foreach ($prop in $parsedSeen.PSObject.Properties) {
            $seenMap[$prop.Name] = if ($null -ne $prop.Value) { [int]$prop.Value } else { $null }
        }
    }

    return $seenMap
}

function Resolve-SeenListingStatus {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable]$SeenMap,

        [Parameter(Mandatory)]
        [string]$Id,

        [int]$Price = 0
    )

    if (-not $SeenMap.ContainsKey($Id)) {
        return [pscustomobject]@{
            Action        = "New"
            PreviousPrice = $null
            DropAmount    = 0
            Badge         = ""
        }
    }

    $prevPrice = $SeenMap[$Id]
    if ($null -ne $prevPrice -and $Price -gt 0 -and $Price -lt $prevPrice) {
        $dropAmount = $prevPrice - $Price
        return [pscustomobject]@{
            Action        = "PriceDrop"
            PreviousPrice = $prevPrice
            DropAmount    = $dropAmount
            Badge         = "**PRICE DROP: -`$$($dropAmount.ToString('N0'))** (was `$$($prevPrice.ToString('N0')))`n"
        }
    }

    # Backfill price silently if migrated from legacy array
    if ($null -eq $prevPrice -and $Price -gt 0) {
        $SeenMap[$Id] = $Price
    }

    return [pscustomobject]@{
        Action        = "Skip"
        PreviousPrice = $prevPrice
        DropAmount    = 0
        Badge         = ""
    }
}
