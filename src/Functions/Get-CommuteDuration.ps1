@'
function Get-CommuteDuration {
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Origin,

        [AllowNull()]
        [string]$Destination,

        [datetime]$DepartureUtc,

        [Parameter(Mandatory)]
        [string]$ApiKey,

        [int]$TimeoutSec = 15
    )

    $originStr = if ($Origin -is [pscustomobject] -or $Origin -is [System.Collections.IDictionary]) {
        [string]($Origin.full ?? $Origin.street ?? "")
    } else {
        [string]$Origin
    }

    if ([string]::IsNullOrWhiteSpace($originStr) -or [string]::IsNullOrWhiteSpace($Destination)) {
        Write-Warning "Get-CommuteDuration skipped: missing Origin or Destination."
        return -1
    }

    $uri = "https://routes.googleapis.com/directions/v2:computeRoutes"
    $headers = @{
        "X-Goog-Api-Key"   = $ApiKey
        "X-Goog-FieldMask" = "routes.duration"
    }
    $body = @{
        origin            = @{ address = $originStr.Trim() }
        destination       = @{ address = $Destination.Trim() }
        travelMode        = "DRIVE"
        routingPreference = "TRAFFIC_AWARE"
        departureTime     = $DepartureUtc.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    } | ConvertTo-Json -Depth 4

    try {
        $resp = Invoke-RestMethod -Uri $uri -Method Post -Headers $headers -Body $body -ContentType "application/json" -TimeoutSec $TimeoutSec
        if ($null -eq $resp) {
            Write-Warning "Get-CommuteDuration received null response for '$originStr' -> '$Destination'"
            return -1
        }

        # 1. Routes API shape (e.g., duration = "3660s" or durationSeconds)
        $routes = @($resp.routes)
        if ($routes.Count -gt 0 -and $null -ne $routes[0]) {
            $route = $routes[0]
            if ($null -ne $route.durationSeconds) {
                return [int][Math]::Round([double]$route.durationSeconds / 60.0)
            }
            if ($route.duration -match '^(\d+)s$') {
                return [int][Math]::Round([double]$Matches[1] / 60.0)
            }
        }

        # 2. Legacy Distance Matrix mock fallback
        $rows = @($resp.rows)
        if ($rows.Count -gt 0 -and $null -ne $rows[0]) {
            $elements = @($rows[0].elements)
            $element = if ($elements.Count -gt 0) { $elements[0] } else { $null }
            if ($null -ne $element) {
                if ($element.status -and $element.status -ne "OK") {
                    Write-Warning "Get-CommuteDuration status '$($element.status)' for '$originStr' -> '$Destination'"
                    return -1
                }
                $seconds = [int]($element.duration_in_traffic?.value ?? $element.duration?.value ?? -1)
                if ($seconds -ge 0) {
                    return [int][Math]::Round($seconds / 60.0)
                }
            }
        }

        $respSnippet = $resp | ConvertTo-Json -Depth 3 -Compress
        Write-Warning "Get-CommuteDuration unexpected response shape for '$originStr' -> '$Destination': $respSnippet"
        return -1
    }
    catch {
        $detail = $_.Exception.Message
        if ($_.ErrorDetails?.Message) {
            $detail = "$detail | Body: $($_.ErrorDetails.Message)"
        }
        Write-Warning "Get-CommuteDuration failed for '$originStr' -> '$Destination': $detail"
        return -1
    }
}
'@ | Set-Content -Path .\src\Functions\Get-CommuteDuration.ps1 -Encoding UTF8
