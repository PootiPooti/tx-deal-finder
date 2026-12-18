BeforeAll {
    . (Join-Path $PSScriptRoot ".." "src" "Functions" "SeenListings.ps1")
}

Describe "Import-SeenListings" {
    It "returns an empty hashtable when the file does not exist" {
        $missingPath = Join-Path $TestDrive "does_not_exist.json"
        $result = Import-SeenListings -Path $missingPath

        $result | Should -BeOfType [hashtable]
        $result.Count | Should -Be 0
    }

    It "migrates legacy JSON array format to a hashtable with null prices" {
        $legacyPath = Join-Path $TestDrive "legacy_seen.json"
        '["2055924907", "2058216604"]' | Set-Content -Path $legacyPath -Encoding UTF8

        $result = Import-SeenListings -Path $legacyPath

        $result.Count | Should -Be 2
        $result.ContainsKey("2055924907") | Should -BeTrue
        $result["2055924907"] | Should -BeNullOrEmpty
        $result.ContainsKey("2058216604") | Should -BeTrue
        $result["2058216604"] | Should -BeNullOrEmpty
    }

    It "loads existing key-value map with integer and null prices intact" {
        $mapPath = Join-Path $TestDrive "map_seen.json"
        '{"2055924907": 17500, "2058216604": null}' | Set-Content -Path $mapPath -Encoding UTF8

        $result = Import-SeenListings -Path $mapPath

        $result.Count | Should -Be 2
        $result["2055924907"] | Should -Be 17500
        $result["2058216604"] | Should -BeNullOrEmpty
    }
}

Describe "Resolve-SeenListingStatus" {
    It "returns New for an unseen listing ID" {
        $map = @{ "2055924907" = 17500 }
        $status = Resolve-SeenListingStatus -SeenMap $map -Id "999999" -Price 20000

        $status.Action | Should -Be "New"
        $status.DropAmount | Should -Be 0
        $status.Badge | Should -Be ""
    }

    It "returns Skip and backfills price silently for migrated entries with null price" {
        $map = @{ "2055924907" = $null }
        $status = Resolve-SeenListingStatus -SeenMap $map -Id "2055924907" -Price 17500

        $status.Action | Should -Be "Skip"
        $map["2055924907"] | Should -Be 17500
    }

    It "returns Skip when the current price is unchanged or higher" {
        $map = @{ "2055924907" = 17500 }

        (Resolve-SeenListingStatus -SeenMap $map -Id "2055924907" -Price 17500).Action | Should -Be "Skip"
        (Resolve-SeenListingStatus -SeenMap $map -Id "2055924907" -Price 19000).Action | Should -Be "Skip"
    }

    It "returns Skip when the current price is 0 (unparsed)" {
        $map = @{ "2055924907" = 17500 }
        $status = Resolve-SeenListingStatus -SeenMap $map -Id "2055924907" -Price 0

        $status.Action | Should -Be "Skip"
    }

    It "returns PriceDrop with drop amount and Discord badge when price drops" {
        $map = @{ "2055924907" = 17500 }
        $status = Resolve-SeenListingStatus -SeenMap $map -Id "2055924907" -Price 15000

        $status.Action | Should -Be "PriceDrop"
        $status.PreviousPrice | Should -Be 17500
        $status.DropAmount | Should -Be 2500
        $status.Badge | Should -Match '\*\*PRICE DROP: -\$2,500\*\* \(was \$17,500\)'
    }
}
