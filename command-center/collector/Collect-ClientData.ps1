# Collects read-only security, inventory, and cost data from one client account.
# Assumes the client's ShellkodeReadOnly role (created by onboarding/shellkode-readonly-role.yaml)
# with the external ID, then writes a snapshot to clients-data\<client-id>\<timestamp>\snapshot.json.
#
# Usage:
#   .\Collect-ClientData.ps1 -ClientId retail-ez -RoleArn arn:aws:iam::123456789012:role/ShellkodeReadOnly -Regions ap-south-1
#   (the external ID is read from the environment variable SHELLKODE_EXTERNAL_ID, or prompted for)
param(
    [Parameter(Mandatory)] [string]$ClientId,
    [Parameter(Mandatory)] [string]$RoleArn,
    [string[]]$Regions = @("ap-south-1"),
    [string]$SourceProfile = "setup-admin",
    [string]$OutputRoot = (Join-Path $PSScriptRoot "..\clients-data")
)

$ErrorActionPreference = "Stop"
if ($ClientId -notmatch '^[a-z0-9-]{2,40}$') { throw "ClientId must be lowercase letters, digits, and hyphens." }
if ($RoleArn -notmatch '^arn:aws:iam::\d{12}:role/.+$') { throw "RoleArn is not a valid IAM role ARN." }

$externalId = $env:SHELLKODE_EXTERNAL_ID
if (-not $externalId) { $secure = Read-Host "External ID for $ClientId" -AsSecureString; $externalId = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)) }

$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$outDir = Join-Path $OutputRoot "$ClientId\$stamp"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

function Invoke-AwsJson([string[]]$CliArgs) {
    $raw = & aws @CliArgs --output json
    if ($LASTEXITCODE -ne 0) { throw "aws $($CliArgs[0]) $($CliArgs[1]) failed." }
    if ($raw) { return ($raw | ConvertFrom-Json) } else { return $null }
}

# 1. Assume the client role with the external ID. Credentials live in environment variables only for this run.
$creds = Invoke-AwsJson @("sts", "assume-role", "--profile", $SourceProfile, "--role-arn", $RoleArn,
                          "--role-session-name", "shellkode-$ClientId-$stamp", "--external-id", $externalId,
                          "--duration-seconds", "3600")
$externalId = $null
$env:AWS_ACCESS_KEY_ID = $creds.Credentials.AccessKeyId
$env:AWS_SECRET_ACCESS_KEY = $creds.Credentials.SecretAccessKey
$env:AWS_SESSION_TOKEN = $creds.Credentials.SessionToken
Remove-Item Env:AWS_PROFILE -ErrorAction SilentlyContinue

try {
    $who = Invoke-AwsJson @("sts", "get-caller-identity")
    $accountId = $who.Account
    Write-Output "Connected to account $accountId as $($who.Arn)"

    # 2. Security findings (active), per region.
    $findings = New-Object System.Collections.Generic.List[object]
    $filter = Join-Path $env:TEMP "sh-collect-filter.json"
    Set-Content -Path $filter -Value '{"RecordState":[{"Value":"ACTIVE","Comparison":"EQUALS"}]}' -Encoding ASCII
    foreach ($r in $Regions) {
        $next = $null
        do {
            $a = @("securityhub", "get-findings", "--region", $r, "--filters", "file://$filter", "--max-results", "100")
            if ($next) { $a += @("--next-token", $next) }
            $page = Invoke-AwsJson $a
            foreach ($f in $page.Findings) { $findings.Add($f) }
            $next = $page.NextToken
        } while ($next)
    }

    # 3. Inventory from AWS Config, per region.
    $inventory = New-Object System.Collections.Generic.List[object]
    foreach ($r in $Regions) {
        $next = $null
        do {
            $a = @("configservice", "select-resource-config", "--region", $r, "--limit", "100",
                   "--expression", "SELECT resourceId, resourceName, resourceType, awsRegion, tags WHERE resourceType <> 'AWS::Config::ResourceCompliance'")
            if ($next) { $a += @("--next-token", $next) }
            $page = Invoke-AwsJson $a
            foreach ($line in @($page.Results)) { $inventory.Add(($line | ConvertFrom-Json)) }
            $next = $page.NextToken
        } while ($next)
    }

    # 4. Cost by service, last 30 days (Cost Explorer is served from us-east-1).
    $start = (Get-Date).AddDays(-30).ToString("yyyy-MM-dd")
    $end = (Get-Date).ToString("yyyy-MM-dd")
    $cost = Invoke-AwsJson @("ce", "get-cost-and-usage", "--region", "us-east-1", "--time-period", "Start=$start,End=$end",
                             "--granularity", "DAILY", "--metrics", "UnblendedCost", "--group-by", "Type=DIMENSION,Key=SERVICE")

    $snapshot = [pscustomobject]@{
        clientId    = $ClientId
        accountId   = $accountId
        regions     = $Regions
        collectedAt = (Get-Date).ToUniversalTime().ToString("o")
        findings    = @($findings.ToArray())
        inventory   = @($inventory.ToArray())
        cost        = $cost
    }
    $file = Join-Path $outDir "snapshot.json"
    $snapshot | ConvertTo-Json -Depth 30 -Compress | Set-Content -Path $file -Encoding UTF8
    Write-Output "Snapshot written: $file ($($findings.Count) findings, $($inventory.Count) resources)"
}
finally {
    # Always clear the temporary credentials.
    Remove-Item Env:AWS_ACCESS_KEY_ID, Env:AWS_SECRET_ACCESS_KEY, Env:AWS_SESSION_TOKEN -ErrorAction SilentlyContinue
    Remove-Variable creds -ErrorAction SilentlyContinue
}
