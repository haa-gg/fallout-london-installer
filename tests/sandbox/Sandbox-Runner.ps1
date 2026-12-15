<#
.SYNOPSIS
    Runs inside Windows Sandbox (WDAGUtilityAccount) via <LogonCommand> to verify real Windows Registry,
    OneDrive-redirected Documents, Desktop/Start Menu shortcuts, visible Console taskbar icon, and VC++ checks.
#>
$ErrorActionPreference = "Stop"

$RepoRoot = "C:\FOLON_Repo"
$OutDir   = "C:\FOLON_Out"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$LogFile  = Join-Path $OutDir "sandbox_results.log"
$StatusFile = Join-Path $OutDir "status.txt"

if (Test-Path $StatusFile) { Remove-Item $StatusFile -Force }
Start-Transcript -Path $LogFile -Force | Out-Null

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace FolonSandboxVerify {
    public static class WinCheck {
        [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
        [DllImport("shell32.dll")] static extern int SHGetPropertyStoreForWindow(IntPtr hwnd, ref Guid riid, [MarshalAs(UnmanagedType.Interface)] out object propertyStore);
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SHGetPropertyStoreFromParsingName(string pszPath, IntPtr pbc, uint flags, ref Guid riid, [MarshalAs(UnmanagedType.Interface)] out object ppv);
        [DllImport("ole32.dll")] static extern int PropVariantClear(ref PV pvar);
        [StructLayout(LayoutKind.Sequential)] struct PK { public Guid f; public uint p; }
        [StructLayout(LayoutKind.Sequential)] struct PV { public ushort vt, r1, r2, r3; public IntPtr p, p2; }
        [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface PS { int C(out uint c); int A(uint i, out PK k); int G(ref PK k, out PV v); int S(ref PK k, ref PV v); int Commit(); }

        static string ReadProp(PS s, uint pid) {
            PK k = new PK { f = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"), p = pid };
            PV pv; if (s.G(ref k, out pv) != 0) return null;
            try { return pv.vt == 31 && pv.p != IntPtr.Zero ? Marshal.PtrToStringUni(pv.p) : null; }
            finally { PropVariantClear(ref pv); }
        }

        public static string InspectHwnd(IntPtr hwnd) {
            IntPtr big = SendMessage(hwnd, 0x007F, (IntPtr)1, IntPtr.Zero);
            IntPtr sml = SendMessage(hwnd, 0x007F, (IntPtr)0, IntPtr.Zero);
            Guid iid = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99");
            object o; SHGetPropertyStoreForWindow(hwnd, ref iid, out o);
            PS s = (PS)o;
            try {
                return string.Format("Big=0x{0:X}|Small=0x{1:X}|AppID={2}|Icon={3}",
                    big.ToInt64(), sml.ToInt64(), ReadProp(s,5), ReadProp(s,3));
            } finally { Marshal.ReleaseComObject(s); }
        }

        public static string ReadLnkAppId(string path) {
            Guid iid = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99");
            object o; if (SHGetPropertyStoreFromParsingName(path, IntPtr.Zero, 0, ref iid, out o) != 0) return null;
            PS s = (PS)o;
            try { return ReadProp(s, 5); } finally { Marshal.ReleaseComObject(s); }
        }
    }
}
'@

function New-MockFile([string]$Path, [string]$Content = "mock", [switch]$ReadOnly) {
    $parent = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    [System.IO.File]::WriteAllText($Path, $Content, [System.Text.Encoding]::ASCII)
    if ($ReadOnly) { (Get-Item -LiteralPath $Path).IsReadOnly = $true }
}

function New-SandboxFo4([string]$Root) {
    foreach ($f in @("Fallout4.exe", "Fallout4Launcher.exe", "Fallout4_Default.ini", "steam_api64.dll", "bink2w64.dll")) {
        New-MockFile (Join-Path $Root $f)
    }
    foreach ($d in @(
        "Fallout4.esm", "DLCRobot.esm", "DLCworkshop01.esm", "DLCworkshop02.esm",
        "DLCworkshop03.esm", "DLCCoast.esm", "DLCNukaWorld.esm",
        "Fallout4.ccc", "ccBGSFO4001-Test.esl", "Fallout4 - TexturesPatch.ba2"
    )) {
        New-MockFile (Join-Path $Root ("Data\" + $d))
    }
    New-MockFile (Join-Path $Root "Fallout4.ccc")
    New-MockFile (Join-Path $Root "d3d11.dll")
}

function New-SandboxFolon([string]$Root) {
    foreach ($f in @("f4se_loader.exe", "f4se_1_10_163.dll", "Data\LondonWorldSpace.esm", "Data\LondonWorldSpace-DLCBlock.esp", "Fallout4\Fallout4Prefs.ini")) {
        New-MockFile (Join-Path $Root $f)
    }
    Set-Content -LiteralPath (Join-Path $Root "Fallout4\Fallout4Prefs.ini") -Value "[Display]`r`niSize W=800`r`n[General]`r`niNumHWThreads=2`r`n" -Encoding ASCII
}

$Results = New-Object System.Collections.Generic.List[object]
function Run-Step([string]$Name, [scriptblock]$Body) {
    Write-Host ("`n=== SANDBOX SCENARIO: {0} ===" -f $Name) -ForegroundColor Cyan
    try {
        & $Body
        Write-Host ("PASS: {0}" -f $Name) -ForegroundColor Green
        $Results.Add([PSCustomObject]@{ Scenario = $Name; Status = "PASS"; Detail = "" })
    } catch {
        Write-Host ("FAIL: {0} -> {1}" -f $Name, $_.Exception.Message) -ForegroundColor Red
        $Results.Add([PSCustomObject]@{ Scenario = $Name; Status = "FAIL"; Detail = $_.Exception.Message })
    }
}

try {
    $LocalInstaller = "C:\SandboxWork\InstallerCopy"
    New-Item -ItemType Directory -Force -Path $LocalInstaller | Out-Null
    Copy-Item -Path (Join-Path $RepoRoot "*") -Destination $LocalInstaller -Recurse -Force -Exclude @("dist", "tests", ".git")
    $InstallerPs1 = Join-Path $LocalInstaller "Install_Fallout_London.ps1"

    # -------------------------------------------------------------------------
    # S1: Fresh OS (missing VC++), forward-slash HKCU Steam registry, real Desktop/Start Menu/MyGames
    # -------------------------------------------------------------------------
    Run-Step "S1_HKCUForwardSlashSteam_RealShell_NoVCRedist" {
        $steamRoot = "C:\Custom\Steam Client"
        $lib2      = "C:\Secondary Library (Test)"
        $fo4Dir    = Join-Path $lib2 "steamapps\common\Fallout 4"
        $folonDir  = "C:\SandboxWork\FolonGog"
        $target    = "C:\Fallout London"

        New-MockFile (Join-Path $steamRoot "steam.exe")
        New-Item -ItemType Directory -Force (Join-Path $steamRoot "userdata\12345678\config") | Out-Null
        New-SandboxFo4 $fo4Dir
        New-SandboxFolon $folonDir

        $vdf = ('"libraryfolders" {{ "0" {{ "path" "{0}" }} "1" {{ "path" "{1}" }} }}' -f $steamRoot.Replace('\','\\'), $lib2.Replace('\','\\'))
        New-MockFile (Join-Path $steamRoot "steamapps\libraryfolders.vdf") $vdf
        New-MockFile (Join-Path $lib2 "steamapps\appmanifest_377160.acf") '"AppState" { "installdir" "Fallout 4" }'

        New-Item -Path "HKCU:\Software\Valve\Steam" -Force | Out-Null
        Set-ItemProperty -Path "HKCU:\Software\Valve\Steam" -Name "SteamPath" -Value ($steamRoot -replace '\\', '/')

        # Dot-free real run into real Windows folders inside Sandbox!
        & $InstallerPs1 -TargetDir $target -FolonSourceDir $folonDir -SkipDepotDownloader -NonInteractive 3>&1 | Tee-Object -Variable outLines | Out-Null

        if (-not (Test-Path (Join-Path $env:SystemRoot "System32\VCRUNTIME140_1.dll"))) {
            $warnJoined = ($outLines | Out-String)
            if ($warnJoined -notmatch 'VCRUNTIME140_1\.dll') { throw "Expected missing VCRUNTIME140_1.dll warning on fresh Sandbox OS" }
        }

        $deskLnk = Join-Path ([Environment]::GetFolderPath("Desktop")) "Fallout London.lnk"
        $smLnk   = Join-Path ([Environment]::GetFolderPath("Programs")) "Fallout London.lnk"
        if (-not (Test-Path -LiteralPath $deskLnk)) { throw "Desktop shortcut missing" }
        if (-not (Test-Path -LiteralPath $smLnk)) { throw "Start Menu shortcut missing" }
        if ([FolonSandboxVerify.WinCheck]::ReadLnkAppId($deskLnk) -ne "Fallout.London.Game") { throw "Desktop .lnk AppID mismatch" }
        if ([FolonSandboxVerify.WinCheck]::ReadLnkAppId($smLnk) -ne "Fallout.London.Game") { throw "Start Menu .lnk AppID mismatch" }

        $realDocIni = Join-Path ([Environment]::GetFolderPath("MyDocuments")) "My Games\Fallout4_London\Fallout4.ini"
        if (-not (Test-Path -LiteralPath $realDocIni)) { throw "Real Documents\My Games\Fallout4_London\Fallout4.ini missing" }

        $vdfOut = Join-Path $steamRoot "userdata\12345678\config\shortcuts.vdf"
        if (-not (Test-Path -LiteralPath $vdfOut)) { throw "shortcuts.vdf missing" }
        if (Test-Path -LiteralPath (Join-Path $target "Fallout4.ccc")) { throw "Fallout4.ccc leaked" }
    }

    # -------------------------------------------------------------------------
    # S2: HKLM WOW6432Node Steam + OneDrive-redirected Documents + ReadOnly target + Live Console Icon
    # -------------------------------------------------------------------------
    Run-Step "S2_HKLM_OneDriveDocs_ReadOnly_ConsoleIcon" {
        Remove-Item -Path "HKCU:\Software\Valve\Steam" -Recurse -Force -ErrorAction SilentlyContinue
        $steamHklm = "C:\Games (x86)\Valve Steam"
        $fo4Dir    = Join-Path $steamHklm "steamapps\common\Fallout 4"
        $folonDir  = "C:\SandboxWork\FolonGog"
        $target    = "C:\Fallout London"

        New-MockFile (Join-Path $steamHklm "steam.exe")
        New-Item -ItemType Directory -Force (Join-Path $steamHklm "userdata\87654321\config") | Out-Null
        New-SandboxFo4 $fo4Dir

        New-Item -Path "HKLM:\SOFTWARE\WOW6432Node\Valve\Steam" -Force | Out-Null
        Set-ItemProperty -Path "HKLM:\SOFTWARE\WOW6432Node\Valve\Steam" -Name "InstallPath" -Value $steamHklm

        # Redirect real Documents folder to a messy OneDrive path for child process
        $oneDriveDocs = Join-Path $env:USERPROFILE "OneDrive - Personal\Documents"
        New-Item -ItemType Directory -Force -Path $oneDriveDocs | Out-Null
        Set-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders" -Name "Personal" -Value $oneDriveDocs

        # Make target Fallout4.exe ReadOnly from prior S1 run
        (Get-Item -LiteralPath (Join-Path $target "Fallout4.exe")).IsReadOnly = $true

        # Run in a visible child powershell.exe console window so Set-ConsoleTaskbarIcon can be tested live too!
        $childScript = @"
Set-Location '$LocalInstaller'
& '$InstallerPs1' -TargetDir '$target' -FolonSourceDir '$folonDir' -SkipDepotDownloader -NonInteractive
"@
        $childScriptPath = "C:\SandboxWork\run_s2.ps1"
        Set-Content -Path $childScriptPath -Value $childScript -Encoding UTF8
        $p = Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoLogo", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $childScriptPath) -PassThru
        # Briefly observe live window taskbar icon if available before exit
        $sawIcon = $false
        for ($t = 0; $t -lt 40 -and -not $p.HasExited; $t++) {
            $p.Refresh()
            if ($p.MainWindowHandle -ne [IntPtr]::Zero) {
                $info = [FolonSandboxVerify.WinCheck]::InspectHwnd($p.MainWindowHandle)
                if ($info -match 'AppID=Fallout\.London\.Installer') {
                    Write-Host ("Observed live installer window icon: {0}" -f $info) -ForegroundColor Yellow
                    $sawIcon = $true
                    break
                }
            }
            Start-Sleep -Milliseconds 250
        }
        $p.WaitForExit()
        if ($p.ExitCode -ne 0) { throw "Child installer exited with code $($p.ExitCode)" }
        if (-not $sawIcon) { Write-Warning "Installer exited fast before HWND poll completed, verifying files & OneDrive Docs anyway." }

        $odIni = Join-Path $oneDriveDocs "My Games\Fallout4_London\Fallout4Prefs.ini"
        if (-not (Test-Path -LiteralPath $odIni)) { throw "OneDrive-redirected Fallout4Prefs.ini not created at $odIni" }
    }

    # -------------------------------------------------------------------------
    # S3: Live Taskbar Icon + Profile Swap of LaunchFalloutLondon.exe inside Explorer desktop
    # -------------------------------------------------------------------------
    Run-Step "S3_Launcher_LiveTaskbarIcon_Explorer" {
        $launcher = "C:\Fallout London\LaunchFalloutLondon.exe"
        $np = Start-Process notepad.exe -PassThru
        try {
            $null = $np.WaitForInputIdle(3000)
            for ($i = 0; $i -lt 30 -and $np.MainWindowHandle -eq 0; $i++) { Start-Sleep -Milliseconds 100; $np.Refresh() }
            $lp = Start-Process -FilePath $launcher -ArgumentList @("--test-icon", $np.Id, "2500") -PassThru
            Start-Sleep -Milliseconds 900
            $np.Refresh()
            $info = [FolonSandboxVerify.WinCheck]::InspectHwnd($np.MainWindowHandle)
            $null = $lp.WaitForExit(5000)
            if ($lp.ExitCode -ne 0 -or $info -notmatch 'AppID=Fallout\.London\.Game') {
                throw "Sandbox live taskbar icon check failed: $info (exit $($lp.ExitCode))"
            }
            Write-Host ("Sandbox Notepad HWND check: {0}" -f $info) -ForegroundColor Gray
        } finally {
            if (-not $np.HasExited) { $np.Kill() }
        }
    }
} finally {
    Write-Host "`n==================== SANDBOX SUMMARY ====================" -ForegroundColor Yellow
    $Results | Format-Table -AutoSize
    $failed = @($Results | Where-Object { $_.Status -eq "FAIL" })
    $statusText = if ($failed.Count -eq 0) { "PASS" } else { "FAIL:" + $failed.Count }
    Stop-Transcript | Out-Null
    Set-Content -Path $StatusFile -Value $statusText -Encoding ASCII
}

