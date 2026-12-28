# Builds the AWS Security & Cost Command Center (single HTML file).
# Data: Security Hub findings, Cost Explorer spend, AWS Config inventory. All calls are read-only.
# Page design lives in dashboard-template.html; this script only fills in the data placeholders.
param(
    [string]$Profile = "kiro-readonly",
    [string]$Region = "ap-south-1",
    [string]$OutFile = (Join-Path $PSScriptRoot "..\site\data.js")
)

$ErrorActionPreference = "Stop"

function Get-Source($f) {
    if ($f.GeneratorId -like 'security-control/*') { return "Security Hub controls (FSBP/CIS)" }
    return $f.ProductName
}

# 1. Active findings (all pages).
$filterFile = Join-Path $env:TEMP "sh-active-filter.json"
Set-Content -Path $filterFile -Value '{"RecordState":[{"Value":"ACTIVE","Comparison":"EQUALS"}]}' -Encoding ASCII
$findings = New-Object System.Collections.Generic.List[object]
$nextToken = $null
do {
    $cliArgs = @("securityhub", "get-findings", "--profile", $Profile, "--region", $Region,
                 "--filters", "file://$filterFile", "--max-results", "100", "--output", "json")
    if ($nextToken) { $cliArgs += @("--next-token", $nextToken) }
    $page = (& aws @cliArgs) | ConvertFrom-Json
    foreach ($f in $page.Findings) { $findings.Add($f) }
    $nextToken = $page.NextToken
} while ($nextToken)

$items = @(foreach ($f in $findings) {
    $resList = @(foreach ($r in $f.Resources) { [pscustomobject]@{ type = $r.Type; id = $r.Id; region = $r.Region } })
    [pscustomobject]@{
        id             = $f.Id
        severity       = $f.Severity.Label
        title          = $f.Title
        description    = $f.Description
        source         = Get-Source $f
        product        = $f.ProductName
        controlId      = if ($f.Compliance -and $f.Compliance.SecurityControlId) { $f.Compliance.SecurityControlId } else { "" }
        compliance     = if ($f.Compliance) { $f.Compliance.Status } else { "" }
        resourceType   = if ($resList.Count) { $resList[0].type } else { "Unknown" }
        resources      = $resList
        workflow       = if ($f.Workflow) { $f.Workflow.Status } else { "" }
        updatedAt      = $f.UpdatedAt
        firstObserved  = $f.FirstObservedAt
        remediation    = if ($f.Remediation -and $f.Remediation.Recommendation) { $f.Remediation.Recommendation.Text } else { "" }
        remediationUrl = if ($f.Remediation -and $f.Remediation.Recommendation) { $f.Remediation.Recommendation.Url } else { "" }
    }
})
$dataJson = ConvertTo-Json -InputObject $items -Depth 6 -Compress
if (-not $dataJson) { $dataJson = "[]" }
$dataJson = $dataJson.Replace("</", "<\/")

# 2. Account metadata.
$account = (& aws sts get-caller-identity --profile $Profile --query Account --output text)
$meta = @{ account = [string]$account; region = $Region; generated = (Get-Date -Format "yyyy-MM-dd HH:mm") }
$metaJson = (ConvertTo-Json -InputObject $meta -Compress).Replace("</", "<\/")

# 3. Cost Explorer: daily spend by service (30 days), usage types, and month-end forecast.
$costOk = $true
$costErr = ""
$costRows = New-Object System.Collections.Generic.List[object]
try {
    $start = (Get-Date).AddDays(-30).ToString("yyyy-MM-dd")
    $end   = (Get-Date).ToString("yyyy-MM-dd")
    $nt = $null
    do {
        $ceArgs = @("ce", "get-cost-and-usage", "--profile", $Profile, "--region", "us-east-1",
                    "--time-period", "Start=$start,End=$end", "--granularity", "DAILY",
                    "--metrics", "UnblendedCost", "--group-by", "Type=DIMENSION,Key=SERVICE", "--output", "json")
        if ($nt) { $ceArgs += @("--next-page-token", $nt) }
        $pg = (& aws @ceArgs) | ConvertFrom-Json
        foreach ($t in $pg.ResultsByTime) {
            foreach ($g in $t.Groups) {
                $costRows.Add([pscustomobject]@{ date = $t.TimePeriod.Start; service = $g.Keys[0]; amount = [double]$g.Metrics.UnblendedCost.Amount })
            }
        }
        $nt = $pg.NextPageToken
    } while ($nt)
} catch {
    $costOk = $false
    $costErr = "Cost data unavailable: " + $_.Exception.Message
}

$usageMap = @{}
try {
    $nt = $null
    do {
        $uArgs = @("ce", "get-cost-and-usage", "--profile", $Profile, "--region", "us-east-1",
                   "--time-period", "Start=$start,End=$end", "--granularity", "DAILY",
                   "--metrics", "UnblendedCost",
                   "--group-by", "Type=DIMENSION,Key=SERVICE", "Type=DIMENSION,Key=USAGE_TYPE", "--output", "json")
        if ($nt) { $uArgs += @("--next-page-token", $nt) }
        $upg = (& aws @uArgs) | ConvertFrom-Json
        foreach ($t in $upg.ResultsByTime) {
            foreach ($g in $t.Groups) {
                $k = $g.Keys[0] + "|" + $g.Keys[1]
                $usageMap[$k] = [double]$usageMap[$k] + [double]$g.Metrics.UnblendedCost.Amount
            }
        }
        $nt = $upg.NextPageToken
    } while ($nt)
} catch {
    Write-Output "Usage-type breakdown unavailable: $($_.Exception.Message)"
}
$usage = @($usageMap.GetEnumerator() | ForEach-Object {
    $parts = $_.Key -split '\|', 2
    [pscustomobject]@{ service = $parts[0]; usageType = $parts[1]; amount = [double]$_.Value }
})

$forecast = $null
try {
    $fs = (Get-Date).ToString("yyyy-MM-dd")
    $fe = (Get-Date -Day 1).AddMonths(1).ToString("yyyy-MM-dd")
    $fcRaw = & aws ce get-cost-forecast --profile $Profile --region us-east-1 --time-period "Start=$fs,End=$fe" --metric UNBLENDED_COST --granularity MONTHLY --output json 2>$null
    if ($LASTEXITCODE -eq 0 -and $fcRaw) {
        $fc = $fcRaw | ConvertFrom-Json
        $forecast = [double]$fc.Total.Amount
    }
} catch {
    $forecast = $null
}

$costPayload = @{
    ok                = [bool]$costOk
    error             = [string]$costErr
    rows              = @($costRows.ToArray())
    usage             = $usage
    forecastRemaining = $forecast
    asOf              = (Get-Date -Format "yyyy-MM-dd HH:mm")
}
$costJson = (ConvertTo-Json -InputObject $costPayload -Depth 5 -Compress).Replace("</", "<\/")

# 4. AWS Config inventory (resources recorded in $Region).
$inventory = New-Object System.Collections.Generic.List[object]
$invOk = $true
$invErr = ""
try {
    $iNext = $null
    do {
        $iArgs = @("configservice", "select-resource-config", "--profile", $Profile, "--region", $Region,
                   "--expression", "SELECT resourceId, resourceName, resourceType, awsRegion, tags WHERE resourceType <> 'AWS::Config::ResourceCompliance'",
                   "--limit", "100", "--output", "json")
        if ($iNext) { $iArgs += @("--next-token", $iNext) }
        $ip = (& aws @iArgs) | ConvertFrom-Json
        foreach ($line in @($ip.Results)) {
            $r = $line | ConvertFrom-Json
            $tagText = ""
            if ($r.tags) {
                $tagText = (@($r.tags.PSObject.Properties | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join ", ")
            }
            $inventory.Add([pscustomobject]@{
                type   = $r.resourceType
                id     = $r.resourceId
                name   = [string]$r.resourceName
                region = $r.awsRegion
                tags   = $tagText
            })
        }
        $iNext = $ip.NextToken
    } while ($iNext)
} catch {
    $invOk = $false
    $invErr = "Inventory unavailable: " + $_.Exception.Message
}
$invPayload = @{
    ok    = [bool]$invOk
    error = [string]$invErr
    items = @($inventory.ToArray())
    asOf  = (Get-Date -Format "yyyy-MM-dd HH:mm")
}
$invJson = (ConvertTo-Json -InputObject $invPayload -Depth 4 -Compress).Replace("</", "<\/")

# 5. Write the data file that every site page loads (site\data.js).
$js = "window.DASH = {`"meta`": $metaJson, `"findings`": $dataJson, `"cost`": $costJson, `"inventory`": $invJson};`r`n"
Set-Content -Path $OutFile -Value $js -Encoding UTF8
Write-Output "Data written to $OutFile ($($items.Count) active findings, $($inventory.Count) resources)"


