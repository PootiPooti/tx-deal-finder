function Get-NextMonday5pmUtc {
    $now = Get-Date
    $daysUntilMonday = ((1 - [int]$now.DayOfWeek + 7) % 7)
    if ($daysUntilMonday -eq 0) { $daysUntilMonday = 7 }
    $nextMonLocal = $now.Date.AddDays($daysUntilMonday).AddHours(17)
    return $nextMonLocal.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
}