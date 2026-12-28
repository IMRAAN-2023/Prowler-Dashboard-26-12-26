# Rebuilds the data from AWS and uploads the whole site to https://<your-domain>.
# Build step reads AWS with the read-only profile. Upload step uses the write-only dashboard-uploader profile.
param(
    [Parameter(Mandatory)] [string]$Bucket,
    [string]$UploaderProfile = "dashboard-uploader"
)
$ErrorActionPreference = "Stop"
$dir = $PSScriptRoot
$site = Join-Path $dir "..\site"

& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $dir "Build-Dashboard.ps1")
if ($LASTEXITCODE -ne 0) { throw "Build failed; nothing uploaded." }

aws s3 sync $site "s3://$Bucket/" --profile $UploaderProfile --cache-control "no-cache"
if ($LASTEXITCODE -ne 0) { throw "Upload failed." }
Write-Output "Published https://<your-domain> at $(Get-Date -Format 'yyyy-MM-dd HH:mm')"


