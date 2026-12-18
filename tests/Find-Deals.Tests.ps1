BeforeAll {
    $srcPath = Join-Path $PSScriptRoot ".." "src"
    Get-ChildItem -Path (Join-Path $srcPath "Functions" "*.ps1") | ForEach-Object {
        . $_.FullName
    }
}

Describe "Script Syntax Validation" {
    It "Parses all .ps1 files in src/ with zero syntax errors" {
        $files = Get-ChildItem -Path (Join-Path $PSScriptRoot ".." "src") -Filter "*.ps1" -Recurse
        foreach ($file in $files) {
            $errors = $null
            [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$errors) | Out-Null
            $errors.Count | Should -Be 0
        }
    }
}

Describe "Get-NextMonday5pmUtc" {
    It "Returns an ISO-8601 UTC timestamp in the future" {
        $result = Get-NextMonday5pmUtc
        $result | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$'
        ([datetime]::Parse($result).ToUniversalTime()) | Should -BeGreaterThan ([datetime]::UtcNow)
    }
}

Describe "Get-FemaFloodZone" {
    It "Returns the FLD_ZONE attribute when FEMA returns a feature" {
        Mock Invoke-RestMethod {
            return [PSCustomObject]@{
                features = @(@{ attributes = @{ FLD_ZONE = "X" } })
            }
        }
        Get-FemaFloodZone -Lat 29.35 -Lng -95.45 | Should -Be "X"
    }

    It "Returns UNKNOWN when FEMA returns no features" {
        Mock Invoke-RestMethod { return [PSCustomObject]@{ features = @() } }
        Get-FemaFloodZone -Lat 29.35 -Lng -95.45 | Should -Be "UNKNOWN"
    }
}

Describe "Get-CommuteDuration" {
    It "Converts route duration seconds to rounded minutes" {
        Mock Invoke-RestMethod {
            return [PSCustomObject]@{ routes = @(@{ duration = "3660s" }) }
        }
        Get-CommuteDuration -Origin "123 Main St" -Destination "456 Oak Ave" -DepartureUtc "2026-12-21T23:00:00Z" -ApiKey "fake-key" | Should -Be 999
    }
}
