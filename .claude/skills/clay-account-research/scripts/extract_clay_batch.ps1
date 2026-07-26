<#
.SYNOPSIS
  Parses a saved Clay MCP JSON result (from get-task-context, usually saved to disk
  because it exceeded the conversational token limit) into a compact per-company CSV.

.PARAMETER JsonFile
  Path to the saved Clay tool-result JSON file.

.PARAMETER OutCsv
  Path to write the compact extracted CSV.

.NOTES
  Extracts: entityId/domain, industry, employee_count, annual_revenue, country,
  full tech stack string, open jobs count, monthly website visitors, and a truncated
  recent-news snippet. Long text fields (tech stack lists, news articles) are the reason
  Clay's raw responses are so large — this script keeps only what scoring needs plus a
  short snippet for human review, not the full articles.

.EXAMPLE
  .\extract_clay_batch.ps1 -JsonFile "C:\path\to\saved-result.txt" -OutCsv "C:\path\to\batch1.csv"
#>
param(
    [Parameter(Mandatory=$true)][string]$JsonFile,
    [Parameter(Mandatory=$true)][string]$OutCsv
)

$j = Get-Content $JsonFile -Raw | ConvertFrom-Json

function Get-EnrichValue($company, $name) {
    # In get-task-context responses, enrichments is an array of {name, state, value}.
    # In add-company-data-points responses it's an object keyed by GUID - handle both.
    if ($company.enrichments -is [System.Array]) {
        $e = $company.enrichments | Where-Object { $_.name -eq $name }
        if ($e) { return $e.value }
    } else {
        foreach ($p in $company.enrichments.PSObject.Properties) {
            if ($p.Value.name -eq $name) { return $p.Value.value }
        }
    }
    return $null
}

function Count-OpenJobs($val) {
    if (-not $val) { return 0 }
    try {
        $obj = $val | ConvertFrom-Json -ErrorAction Stop
        if ($obj.jobs) { return $obj.jobs.Count }
    } catch {}
    return 0
}

function Parse-Traffic($val) {
    if (-not $val) { return 0 }
    if ($val -match '([\d,]+)\s*monthly visitors') { return [int]($matches[1] -replace ',','') }
    return 0
}

$rows = foreach ($domain in $j.companies.PSObject.Properties.Name) {
    $c = $j.companies.$domain
    $techStack = Get-EnrichValue $c "Tech Stack"
    $openJobsRaw = Get-EnrichValue $c "Open Jobs"
    $traffic = Get-EnrichValue $c "Website Traffic"
    $news = Get-EnrichValue $c "Recent News"
    $newsSnippet = if ($news) { ($news -replace "`n"," " -replace "`r","").Substring(0, [Math]::Min(300, $news.Length)) } else { "" }

    [PSCustomObject]@{
        Domain            = $domain
        Industry          = $c.industry
        EmployeeCount     = $c.employee_count
        AnnualRevenue     = $c.annual_revenue
        Country           = $c.country
        TechStackFull     = $techStack
        OpenJobsCount     = Count-OpenJobs $openJobsRaw
        MonthlyVisitors   = Parse-Traffic $traffic
        RecentNewsSnippet = $newsSnippet
    }
}

$rows | Export-Csv $OutCsv -NoTypeInformation -Encoding UTF8
"Extracted $($rows.Count) companies to $OutCsv"
