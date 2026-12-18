function Invoke-GeminiTriage {
    param($Listing, [string]$FloodZone, [int]$SpringMin, [int]$WcMin)
    $uri = "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent?key=$($Config.GeminiApiKey)"
    $prompt = @"
Analyze this Texas property listing for a budget-friendly land/RV/mobile-home setup.
Return ONLY valid JSON with these exact keys:
- has_existing_utilities (boolean)
- rv_or_mobile_allowed (string: "yes", "no", or "unclear")
- red_flags (string)
- deal_score (integer 1-10)
- summary (string: 1-2 sentences)

Price: $($Listing.price)
Flood Zone: $FloodZone
5PM Commute A: $SpringMin min | 5PM Commute B: $WcMin min
Description: $($Listing.description)
"@
    $body = @{
        contents         = @(@{ parts = @(@{ text = $prompt }) })
        generationConfig = @{ responseMimeType = "application/json" }
    } | ConvertTo-Json -Depth 6

    try {
        $resp = Invoke-RestMethod -Uri $uri -Method Post -Body $body -ContentType "application/json"
        return ($resp.candidates[0].content.parts[0].text | ConvertFrom-Json)
    } catch {
        return [PSCustomObject]@{
            has_existing_utilities = $false
            rv_or_mobile_allowed   = "unclear"
            red_flags              = "Gemini API call failed"
            deal_score             = 0
            summary                = "Error scoring listing."
        }
    }
}