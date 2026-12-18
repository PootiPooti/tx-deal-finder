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

    $encodedOrigin = [Uri]::EscapeDataString($originStr.Trim())
    $encodedDest   = [Uri]::EscapeDataString($Destination.Trim())
    $departureUnix = [int64][Math]::Floor(($DepartureUtc.ToUniversalTime() - [datetime]'1970-01-01T00:00:00Z').TotalSeconds)

    $uri = "https://maps.googleapis.com/maps/api/distancematrix/json" +
           "?origins=$encodedOrigin&destinations=$encodedDest" +
           "&departure_time=$departureUnix&key=$ApiKey"

    try {
        $resp = Invoke-RestMethod -Uri $uri -Method Get -TimeoutSec $TimeoutSec
        if ($null -eq $resp) {
            Write-Warning "Get-CommuteDuration received null response for '$originStr' -> '$Destination'"
            return -1
        }

        # 1. Distance Matrix shape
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

        # 2. Routes API / mock fallback shape (e.g., duration = "3660s" or durationSeconds)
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
