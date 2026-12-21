<#
.SYNOPSIS
    Recompiles LaunchFalloutLondon.exe and builds the slim GitHub Release zip archive.
#>
[CmdletBinding()]
param(
    [string]$Version = "v1.1.4"
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path

$csc = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if (-not (Test-Path $csc)) {
    throw "csc.exe (.NET Framework 4.x) not found at $csc"
}

$ico = Join-Path $Root "assets\Fallout4_london_icon.ico"
$src = Join-Path $Root "payload\LaunchFalloutLondon.cs"
$exe = Join-Path $Root "payload\LaunchFalloutLondon.exe"

Write-Host "Compiling LaunchFalloutLondon.exe..." -ForegroundColor Cyan
& $csc /nologo /target:winexe /optimize+ /win32icon:"$ico" /reference:System.Windows.Forms.dll /out:"$exe" "$src"
if ($LASTEXITCODE -ne 0) { throw "csc.exe failed with exit code $LASTEXITCODE" }

$distDir = Join-Path $Root "dist"
$stageDir = Join-Path $distDir "FOLON_Installer"
$zipPath = Join-Path $distDir ("FOLON_Installer-{0}.zip" -f $Version)
$bugfixDllStage = Join-Path $distDir "FOLON_Bugfix_DLLs_Stage"
$bugfixZipPath = Join-Path $distDir "FOLON_Bugfix_DLLs.zip"

if (Test-Path $stageDir)       { Remove-Item $stageDir -Recurse -Force }
if (Test-Path $zipPath)        { Remove-Item $zipPath -Force }
if (Test-Path $bugfixDllStage) { Remove-Item $bugfixDllStage -Recurse -Force }
if (Test-Path $bugfixZipPath)  { Remove-Item $bugfixZipPath -Force }
New-Item -ItemType Directory -Force -Path $stageDir | Out-Null
New-Item -ItemType Directory -Force -Path $bugfixDllStage | Out-Null

    foreach ($f in @("Install_Fallout_London.bat", "Install_Fallout_London.ps1", "Install_Fallout_London_Linux.sh", "Install_Fallout_London_SteamDeck.desktop", "install_fallout_london.py", "README.txt", "README.md", "LICENSE")) {
        $p = Join-Path $Root $f
        if (Test-Path $p) { Copy-Item $p $stageDir -Force }
    }
    Copy-Item (Join-Path $Root "assets")  (Join-Path $stageDir "assets")  -Recurse -Force
    Copy-Item (Join-Path $Root "payload") (Join-Path $stageDir "payload") -Recurse -Force

    # Keep main Nexus release zip 100% PE-free (LaunchFalloutLondon.exe compiles locally from LaunchFalloutLondon.cs;
    # optional FixCanResumeStack.dll and HangRescue.dll ship in FOLON_Bugfix_DLLs.zip and are SHA-256 verified on download)
    foreach ($peName in @("LaunchFalloutLondon.exe", "FixCanResumeStack.dll", "HangRescue.dll")) {
        $peInStage = Join-Path $stageDir ("payload\{0}" -f $peName)
        if (Test-Path $peInStage) { Remove-Item $peInStage -Force }
    }
    foreach ($dllName in @("FixCanResumeStack.dll", "HangRescue.dll")) {
        Copy-Item (Join-Path $Root ("payload\{0}" -f $dllName)) (Join-Path $bugfixDllStage $dllName) -Force
    }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::CreateFromDirectory($stageDir, $zipPath, [System.IO.Compression.CompressionLevel]::Optimal, $true)
    [System.IO.Compression.ZipFile]::CreateFromDirectory($bugfixDllStage, $bugfixZipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)
    Remove-Item $stageDir -Recurse -Force
    Remove-Item $bugfixDllStage -Recurse -Force

    # Assert zero PE (.exe / .dll) files leaked into the main release zip
    $zCheck = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
        $peEntries = @($zCheck.Entries | Where-Object { $_.FullName -match '\.(exe|dll)$' } | Select-Object -ExpandProperty FullName)
        if ($peEntries.Count -gt 0) {
            throw ("Unexpected PE files in main zip: {0}" -f ($peEntries -join ", "))
        }
    } finally {
        $zCheck.Dispose()
    }

    # If Python 3 is available on the build machine, stamp Unix +x mode on Linux entry scripts inside the archive
    $py = Get-Command python -ErrorAction SilentlyContinue
    if ($py) {
        & $py.Source -c "
import zipfile
zp = r'$zipPath'
tmp = zp + '.tmp'
with zipfile.ZipFile(zp, 'r') as zin, zipfile.ZipFile(tmp, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zout:
    for info in zin.infolist():
        data = zin.read(info.filename)
        if info.filename.endswith(('.sh', '.py', '.desktop')):
            info.create_system = 3
            info.external_attr = (0o100755 << 16)
        zout.writestr(info, data)
import os; os.replace(tmp, zp)
"
    }

    $zipInfo = Get-Item $zipPath
    $bfInfo  = Get-Item $bugfixZipPath
    Write-Host ("Built PE-free release archive: {0} ({1:N2} MB)" -f $zipInfo.FullName, ($zipInfo.Length / 1MB)) -ForegroundColor Green
    Write-Host ("Built bugfix DLL archive     : {0} ({1:N2} KB)" -f $bfInfo.FullName, ($bfInfo.Length / 1KB)) -ForegroundColor Green
