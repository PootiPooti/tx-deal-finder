function Get-FemaFloodZone {
    param([double]$Lat, [double]$Lng)
    $uri = "https://hazards.fema.gov/arcgis/rest/services/public/NFHL/MapServer/28/query" +
           "?geometry=$Lng,$Lat&geometryType=esriGeometryPoint&inSR=4326" +
           "&spatialRel=esriSpatialRelIntersects&outFields=FLD_ZONE&returnGeometry=false&f=json"
    try {
        $resp = Invoke-RestMethod -Uri $uri -Method Get -TimeoutSec 15
        if ($resp.features.Count -gt 0) { return $resp.features[0].attributes.FLD_ZONE }
        return "UNKNOWN"
    } catch {
        return "ERROR"
    }
}