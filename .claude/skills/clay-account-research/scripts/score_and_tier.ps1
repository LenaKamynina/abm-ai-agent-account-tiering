<#
.SYNOPSIS
  Applies this project's finalized ABM scoring model (see CLAUDE.md) to Clay-enriched
  account data and produces the final tiered CSV.

.PARAMETER SourceCsv
  The original raw account-list CSV (used to recover company names and as a fallback
  for fields Clay didn't return, e.g. geography inference from City/State).

.PARAMETER EnrichedCsvPattern
  Glob pattern matching one or more CSVs produced by extract_clay_batch.ps1
  (e.g. "C:\path\to\batch*.csv"). All matching files are combined.

.PARAMETER OutCsv
  Path to write the final scored/tiered CSV.

.NOTES
  IMPORTANT: This script is a snapshot of the model documented in CLAUDE.md as of the
  session that created this skill. Before trusting its output, diff the point values,
  weights, ICP definition, and tier cutoffs below against CLAUDE.md's current "Scoring
  criteria" and "ICP definition" sections - if the user has changed the model since,
  update this script to match. The script is not the source of truth; CLAUDE.md is.

  Implements the "adjusted tiering" rule from CLAUDE.md's "Handling permanently-
  unscoreable criteria" section: a sub-rule or dimension that can never be scored
  (e.g. Tech Stack with no competitor list defined, or Engagement while Clay Audiences
  is disabled) is excluded from that dimension's normalization denominator rather than
  scored 0 while still counting toward the max - and if a whole dimension is dead, the
  Tier 1/2/3 cutoffs scale down proportionally to the achievable ceiling, keeping the
  same 80%/60%/40% cut points.

.EXAMPLE
  .\score_and_tier.ps1 -SourceCsv "C:\path\to\raw_list.csv" -EnrichedCsvPattern "C:\path\to\batch*.csv" -OutCsv "C:\Users\<user>\Desktop\Claude Agent File - Scored.csv"
#>
param(
    [Parameter(Mandatory=$true)][string]$SourceCsv,
    [Parameter(Mandatory=$true)][string]$EnrichedCsvPattern,
    [Parameter(Mandatory=$true)][string]$OutCsv
)

$sourceRows = Import-Csv $SourceCsv
$enriched = Get-ChildItem $EnrichedCsvPattern | ForEach-Object { Import-Csv $_.FullName }

function Remove-Diacritics([string]$s) {
    if (-not $s) { return $s }
    $normalized = $s.Normalize([System.Text.NormalizationForm]::FormD)
    $sb = New-Object System.Text.StringBuilder
    foreach ($c in $normalized.ToCharArray()) {
        if ([System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($c) -ne [System.Globalization.UnicodeCategory]::NonSpacingMark) {
            [void]$sb.Append($c)
        }
    }
    return $sb.ToString().Normalize([System.Text.NormalizationForm]::FormC)
}

# --- ICP / scoring model (mirror of CLAUDE.md as of skill creation - verify before trusting) ---
$matchIndustries = @("Solar Electric Power Generation","Electric Power Generation","Renewable Energy Power Generation","Renewables & Environment","Energy Technology","Wind Electric Power Generation","Services for Renewable Energy","Renewable Energy Semiconductor Manufacturing","Renewable Energy Equipment Manufacturing")
$adjacentIndustries = @("Utilities","Oil and Gas","Electric Power Transmission, Control, and Distribution","Construction","Environmental Services","Engineering Services","Industrial Machinery Manufacturing","Electrical Equipment Manufacturing","Appliances, Electrical, and Electronics Manufacturing","Automation Machinery Manufacturing","Mechanical Or Industrial Engineering","Mining","Oil, Gas, and Mining","Facilities Services","Transportation, Logistics, Supply Chain and Storage")
$usEuCountries = @("US","GB","FR","DE","ES","NL","NO","DK","BE","CH","AT","SE","FI","IT","PT","IE","PL","IS")
$usStates = @("AL","AK","AZ","AR","CA","CO","CT","DE","FL","GA","HI","ID","IL","IN","IA","KS","KY","LA","ME","MD","MA","MI","MN","MS","MO","MT","NE","NV","NH","NJ","NM","NY","NC","ND","OH","OK","OR","PA","RI","SC","SD","TN","TX","UT","VT","VA","WA","WV","WI","WY","DC")
# Add/extend europeRegions here (diacritic-stripped) if geography must be inferred from City/State when Country is missing.
$europeRegions = @("Ile-de-France","Baden-Wurttemberg","Bavaria","Berlin","England","Scotland","Madrid","Zurich","Vienna","Zaragoza")

function Get-IndustryScore($industry) { if ($matchIndustries -contains $industry) {10} elseif ($adjacentIndustries -contains $industry) {3} else {0} }
function Get-EmployeeScore($count) { $n=0; if (-not [int]::TryParse($count,[ref]$n)) {0} elseif ($n -ge 1000) {10} elseif ($n -ge 200) {4} elseif ($n -ge 50) {2} else {0} }
function Get-RevenueScore($rev) {
    if (-not $rev) { return 0 }
    switch -Regex ($rev) {
        '^(100B-1T|10B-100B|1B-10B|500M-1B)$' { return 10 }
        '^(200M-500M|75M-200M|25M-75M)$'      { return 7 }
        '^(10M-25M|5M-10M|1M-5M)$'            { return 3 }
        default { return 0 }
    }
}
function Get-GeoScore($country, $state) {
    if ($usEuCountries -contains $country) { return 5 }
    $stateN = Remove-Diacritics $state
    if ($usStates -contains $stateN) { return 5 }
    if ($europeRegions -contains $stateN) { return 5 }
    return 1
}

# Available-data-only denominators (Tech Stack excluded from Fit; 3 of 5 Intent sub-rules excluded)
$fitAvailableMax = 35     # Industry(10)+Revenue(10)+Employees(10)+Geo(5); Tech Stack's +5 excluded (no competitor list defined)
$intentAvailableMax = 10  # WebsiteTraffic(7)+Hiring(3); third-party surge/content downloads/review-site excluded (no data source)
function Band($raw, $max) { $b = [math]::Ceiling($raw / ($max/5.0)); if ($b -lt 1) {1} elseif ($b -gt 5) {5} else {$b} }

# Weights of dimensions that currently HAVE data. Update if Engagement (Clay Audiences) becomes available.
$fitWeight = 0.4; $intentWeight = 0.3; $engagementWeight = 0.0   # engagement weight zeroed = unavailable
$achievableMax = 5 * ($fitWeight + $intentWeight + $engagementWeight)
$tier1Cut = 0.8 * $achievableMax
$tier2Cut = 0.6 * $achievableMax
$tier3Cut = 0.4 * $achievableMax

$results = foreach ($row in $enriched) {
    $srcRow = $sourceRows | Where-Object { $_.Domain -eq $row.Domain } | Select-Object -First 1
    $companyName = if ($srcRow) { $srcRow.Company } else { $row.Domain }

    $indPts = Get-IndustryScore $row.Industry
    $revPts = Get-RevenueScore $row.AnnualRevenue
    $empPts = Get-EmployeeScore $row.EmployeeCount
    $geoPts = Get-GeoScore $row.Country $srcRow.State
    $rawFit = $indPts + $revPts + $empPts + $geoPts
    $fitScore = Band $rawFit $fitAvailableMax

    $trafficPts = if ([int]$row.MonthlyVisitors -gt 0) {7} else {0}
    $hiringPts  = if ([int]$row.OpenJobsCount -gt 0) {3} else {0}
    $rawIntent = $trafficPts + $hiringPts
    $intentScore = Band $rawIntent $intentAvailableMax

    $engagementScore = 0   # Clay Audiences disabled for this workspace - shown as 0, excluded from tier math via $engagementWeight = 0

    $composite = [math]::Round(($fitWeight * $fitScore) + ($intentWeight * $intentScore) + ($engagementWeight * $engagementScore), 2)

    $tier = if ($composite -ge $tier1Cut) {"Tier 1"} elseif ($composite -ge $tier2Cut) {"Tier 2"} elseif ($composite -ge $tier3Cut) {"Tier 3"} else {"Disqualified"}

    $empN = 0
    if ([int]::TryParse($row.EmployeeCount, [ref]$empN) -and $empN -gt 0 -and $empN -lt 50) {
        $tier = "Disqualified (hard rule: employees <50)"
    }

    [PSCustomObject]@{
        Company = $companyName; Domain = $row.Domain; Industry = $row.Industry
        EmployeeCount = $row.EmployeeCount; AnnualRevenue = $row.AnnualRevenue; Country = $row.Country
        TechStackFull = $row.TechStackFull; MonthlyVisitors = $row.MonthlyVisitors; OpenJobsCount = $row.OpenJobsCount
        RecentNewsSnippet = $row.RecentNewsSnippet

        Fit_IndustryPts = $indPts; Fit_RevenuePts = $revPts; Fit_EmployeePts = $empPts; Fit_GeoPts = $geoPts
        Fit_TechStackPts = "N/A (unscoreable - no competitor/complementary tool list defined)"
        Fit_RawTotal = $rawFit; Fit_AvailableMax = $fitAvailableMax
        "SCORE_StrategicFit(1-5)" = $fitScore

        Intent_WebsiteTrafficPts = $trafficPts; Intent_HiringPts = $hiringPts
        Intent_ThirdPartySurgePts = "N/A (unavailable)"; Intent_ContentDownloadPts = "N/A (unavailable)"; Intent_ReviewSitePts = "N/A (unavailable)"
        Intent_RawTotal = $rawIntent; Intent_AvailableMax = $intentAvailableMax
        "SCORE_BuyingIntent(1-5)" = $intentScore

        "SCORE_StakeholderEngagement(1-5)" = $engagementScore

        Composite_Score = $composite
        AdjustedTierCutoffs = "T1>=$tier1Cut, T2>=$tier2Cut, T3>=$tier3Cut (scaled from base 4.0/3.0/2.0; achievable max=$achievableMax)"
        Tier = $tier
    }
}

$results | Sort-Object -Property Composite_Score -Descending | Export-Csv $OutCsv -NoTypeInformation -Encoding UTF8
"Scored $($results.Count) companies -> $OutCsv"
$results | Group-Object Tier | Sort-Object Name | Select-Object Name, Count | Format-Table -AutoSize
