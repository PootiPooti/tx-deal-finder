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
        $element = $resp.rows[0].elements[0]

        if ($element.status -ne "OK") {
            Write-Warning "Get-CommuteDuration status '$($element.status)' for '$originStr' -> '$Destination'"
            return -1
        }

        $seconds = [int]($element.duration_in_traffic?.value ?? $element.duration.value)
        return [int][Math]::Round($seconds / 60.0)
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
