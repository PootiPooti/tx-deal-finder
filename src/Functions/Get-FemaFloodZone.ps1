function Get-FemaFloodZone {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [double]$Lat,

        [Parameter(Mandatory)]
        [double]$Lng,

        [int]$MaxRetries = 4,
        [int]$BaseDelayMs = 1500,
        [int]$TimeoutSec = 25
    )

    if ($Lat -eq 0 -and $Lng -eq 0) {
        return "ERROR"
    }

    # Pin TLS 1.2 for compatibility with government ArcGIS endpoints
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    # Gentle pacing between requests to avoid triggering TLS handshake throttling
    Start-Sleep -Milliseconds (Get-Random -Minimum 300 -Maximum 700)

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
                $sleepMs = [int]($BaseDelayMs * [Math]::Pow(2, $attempt)) + (Get-Random -Minimum 250 -Maximum 750)
                Write-Warning "Get-FemaFloodZone attempt $($attempt + 1)/$($MaxRetries + 1) failed for ($Lat, $Lng): $($_.Exception.Message). Retrying in ${sleepMs}ms..."
                Start-Sleep -Milliseconds $sleepMs
                continue
            }

            Write-Warning "Get-FemaFloodZone failed for ($Lat, $Lng) after $($MaxRetries + 1) attempt(s): $($_.Exception.Message)"
            return "ERROR"
        }
    }

    return "ERROR"
}
