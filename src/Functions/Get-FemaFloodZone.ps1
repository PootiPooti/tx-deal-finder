function Get-FemaFloodZone {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [double]$Lat,

        [Parameter(Mandatory)]
        [double]$Lng,

        [int]$MaxRetries = 2,
        [int]$BaseDelayMs = 600,
        [int]$TimeoutSec = 15
    )

    if ($Lat -eq 0 -and $Lng -eq 0) {
        return "ERROR"
    }

    $encodedGeometry = [Uri]::EscapeDataString("$Lng,$Lat")
    $uri = "https://hazards.fema.gov/arcgis/rest/services/public/NFHL/MapServer/28/query" +
           "?geometry=$encodedGeometry&geometryType=esriGeometryPoint&inSR=4326" +
           "&spatialRel=esriSpatialRelIntersects&outFields=FLD_ZONE,ZONE_SUBTY&returnGeometry=false&f=json"

    for ($attempt = 0; $attempt -le $MaxRetries; $attempt++) {
        try {
            $response = Invoke-RestMethod -Uri $uri -Method Get -TimeoutSec $TimeoutSec -Headers @{
                "User-Agent" = "tx-deal-finder/1.0"
            }

            if ($response.error) {
                throw "FEMA ArcGIS error code $($response.error.code): $($response.error.message)"
            }

            $features = @($response.features)
            if ($features.Count -eq 0) {
                return "UNKNOWN"
            }

            $zone = [string]$features[0].attributes.FLD_ZONE
            if ([string]::IsNullOrWhiteSpace($zone)) {
                return "UNKNOWN"
            }

            return $zone.Trim().ToUpperInvariant()
        }
        catch {
            if ($attempt -lt $MaxRetries) {
                $sleepMs = [int]($BaseDelayMs * [Math]::Pow(2, $attempt)) + (Get-Random -Minimum 50 -Maximum 250)
                Start-Sleep -Milliseconds $sleepMs
                continue
            }

            Write-Warning "Get-FemaFloodZone failed for ($Lat, $Lng) after $($MaxRetries + 1) attempt(s): $($_.Exception.Message)"
            return "ERROR"
        }
    }

    return "ERROR"
}
