function Get-CommuteDuration {
    param([string]$Origin, [string]$Destination, [string]$DepartureUtc)
    $uri = "https://routes.googleapis.com/directions/v2:computeRoutes"
    $headers = @{
        "X-Goog-Api-Key"   = $Config.GoogleMapsKey
        "X-Goog-FieldMask" = "routes.duration"
    }
    $body = @{
        origin            = @{ address = $Origin }
        destination       = @{ address = $Destination }
        travelMode        = "DRIVE"
        routingPreference = "TRAFFIC_AWARE"
        departureTime     = $DepartureUtc
    } | ConvertTo-Json -Depth 4

    try {
        $resp = Invoke-RestMethod -Uri $uri -Method Post -Headers $headers -Body $body -ContentType "application/json"
        $seconds = [int]($resp.routes[0].duration -replace 's$', '')
        return [math]::Round($seconds / 60, 0)
    } catch {
        return -1
    }
}