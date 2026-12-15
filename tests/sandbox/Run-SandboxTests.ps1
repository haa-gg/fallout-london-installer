<#
.SYNOPSIS
    Launches Windows Sandbox with FOLON_Installer mapped and streams live test results back via CLI.
    Requires Windows Sandbox feature ('Containers-DisposableClientVM') enabled.
#>
[CmdletBinding()]
param(
    [int]$TimeoutSeconds = 240,
    [switch]$KeepWindowOpen
)

$ErrorActionPreference = "Stop"
$SandboxExe = Join-Path $env:SystemRoot "System32\WindowsSandbox.exe"
if (-not (Test-Path -LiteralPath $SandboxExe)) {
    throw @"
Windows Sandbox is not enabled yet.
Run this in an elevated (Administrator) PowerShell prompt, then reboot once:
  Enable-WindowsOptionalFeature -Online -FeatureName Containers-DisposableClientVM -All
"@
}

$Here     = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Split-Path -Parent (Split-Path -Parent $Here)
$OutDir   = Join-Path $Here "out"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$StatusFile = Join-Path $OutDir "status.txt"
$LogFile    = Join-Path $OutDir "sandbox_results.log"
foreach ($f in @($StatusFile, $LogFile)) {
    if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force }
}

$WsbPath = Join-Path $Here "folon_matrix.wsb"
$WsbXml = @"
<Configuration>
  <VGpu>Disable</VGpu>
  <Networking>Enable</Networking>
  <MappedFolders>
    <MappedFolder>
      <HostFolder>$RepoRoot</HostFolder>
      <SandboxFolder>C:\FOLON_Repo</SandboxFolder>
      <ReadOnly>true</ReadOnly>
    </MappedFolder>
    <MappedFolder>
      <HostFolder>$OutDir</HostFolder>
      <SandboxFolder>C:\FOLON_Out</SandboxFolder>
      <ReadOnly>false</ReadOnly>
    </MappedFolder>
  </MappedFolders>
  <LogonCommand>
    <Command>powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File C:\FOLON_Repo\tests\sandbox\Sandbox-Runner.ps1</Command>
  </LogonCommand>
</Configuration>
"@
Set-Content -Path $WsbPath -Value $WsbXml -Encoding UTF8

Write-Host ("Launching Windows Sandbox ({0})..." -f $WsbPath) -ForegroundColor Cyan
Start-Process -FilePath $SandboxExe -ArgumentList "`"$WsbPath`""

$deadline = (Get-Date).AddSeconds($TimeoutSeconds)
while ((Get-Date) -lt $deadline) {
    if (Test-Path -LiteralPath $StatusFile) { break }
    Start-Sleep -Seconds 2
}

if (-not (Test-Path -LiteralPath $StatusFile)) {
    throw "Timed out after $TimeoutSeconds s waiting for Windows Sandbox test completion. Check $LogFile if created."
}

$status = (Get-Content -LiteralPath $StatusFile -Raw).Trim()
if (Test-Path -LiteralPath $LogFile) {
    Write-Host "`n--- Windows Sandbox Output ---" -ForegroundColor Yellow
    Get-Content -LiteralPath $LogFile | Write-Host
}

if (-not $KeepWindowOpen) {
    Get-Process -Name "WindowsSandbox", "WindowsSandboxClient", "WindowsSandboxRemoteSession" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
}

if ($status -ne "PASS") {
    throw ("Windows Sandbox suite failed: {0}" -f $status)
}
Write-Host "`nAll Windows Sandbox scenarios PASSED." -ForegroundColor Green

