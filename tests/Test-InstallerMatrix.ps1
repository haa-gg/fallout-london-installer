<#
.SYNOPSIS
    Automated messy-Windows configuration matrix test harness for Install_Fallout_London.ps1 and LaunchFalloutLondon.exe.
#>
[CmdletBinding()]
param(
    [switch]$KeepArtifacts
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$InstallerPath = Join-Path $RepoRoot "Install_Fallout_London.ps1"
$LauncherExe = Join-Path $RepoRoot "payload\LaunchFalloutLondon.exe"

Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

namespace FolonMatrixTest {
    public static class Helper {
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
        static extern int SHGetPropertyStoreFromParsingName(string pszPath, IntPtr pbc, uint flags, ref Guid riid, [MarshalAs(UnmanagedType.Interface)] out object ppv);
        [DllImport("ole32.dll")]
        static extern int PropVariantClear(ref PV pvar);
        [StructLayout(LayoutKind.Sequential)] struct PK { public Guid f; public uint p; }
        [StructLayout(LayoutKind.Sequential)] struct PV { public ushort vt, r1, r2, r3; public IntPtr p, p2; }
        [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface PS { int C(out uint c); int A(uint i, out PK k); int G(ref PK k, out PV v); int S(ref PK k, ref PV v); int Commit(); }

        public static string ReadLnkAppId(string path) {
            Guid iid = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99");
            object o;
            if (SHGetPropertyStoreFromParsingName(path, IntPtr.Zero, 0, ref iid, out o) != 0 || o == null) return null;
            PS s = (PS)o;
            try {
                PK k = new PK { f = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"), p = 5 };
                PV pv;
                if (s.G(ref k, out pv) != 0) return null;
                try { return pv.vt == 31 && pv.p != IntPtr.Zero ? Marshal.PtrToStringUni(pv.p) : null; }
                finally { PropVariantClear(ref pv); }
            } finally { Marshal.ReleaseComObject(s); }
        }

        public static void WriteSampleShortcutsVdf(string path, string[] appNames) {
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            using (FileStream fs = File.Create(path))
            using (BinaryWriter bw = new BinaryWriter(fs)) {
                bw.Write((byte)0x00); WriteCStr(bw, "shortcuts");
                for (int i = 0; i < appNames.Length; i++) {
                    int idx = i * 2; // sparse non-contiguous indices (0, 2, ...)
                    bw.Write((byte)0x00); WriteCStr(bw, idx.ToString());
                    bw.Write((byte)0x02); WriteCStr(bw, "appid"); bw.Write((uint)(0x80000100u + i));
                    bw.Write((byte)0x01); WriteCStr(bw, "AppName"); WriteCStr(bw, appNames[i]);
                    bw.Write((byte)0x01); WriteCStr(bw, "Exe"); WriteCStr(bw, "\"C:\\Games\\" + appNames[i] + "\\game.exe\"");
                    bw.Write((byte)0x00); WriteCStr(bw, "tags");
                    bw.Write((byte)0x01); WriteCStr(bw, "0"); WriteCStr(bw, "Favorites");
                    bw.Write((byte)0x08);
                    bw.Write((byte)0x08);
                }
                bw.Write((byte)0x08);
                bw.Write((byte)0x08);
            }
        }

        public static string[] ReadShortcutNames(string path) {
            List<string> names = new List<string>();
            using (FileStream fs = File.OpenRead(path))
            using (BinaryReader br = new BinaryReader(fs)) {
                SkipOrReadMap(br, names, 0);
            }
            return names.ToArray();
        }

        static string ReadCStr(BinaryReader br) {
            List<byte> buf = new List<byte>();
            while (br.BaseStream.Position < br.BaseStream.Length) {
                byte b = br.ReadByte();
                if (b == 0) break;
                buf.Add(b);
            }
            return Encoding.UTF8.GetString(buf.ToArray());
        }

        static void WriteCStr(BinaryWriter bw, string s) {
            bw.Write(Encoding.UTF8.GetBytes(s ?? ""));
            bw.Write((byte)0);
        }

        static void SkipOrReadMap(BinaryReader br, List<string> names, int depth) {
            while (br.BaseStream.Position < br.BaseStream.Length) {
                byte t = br.ReadByte();
                if (t == 0x08) break;
                string k = ReadCStr(br);
                if (t == 0x00) {
                    SkipOrReadMap(br, names, depth + 1);
                } else if (t == 0x01) {
                    string val = ReadCStr(br);
                    if (depth == 2 && string.Equals(k, "AppName", StringComparison.OrdinalIgnoreCase)) {
                        names.Add(val);
                    }
                } else if (t == 0x02) {
                    br.ReadUInt32();
                } else {
                    throw new InvalidDataException("Unexpected VDF type: " + t);
                }
            }
        }
    }
}
'@

function New-MockFile([string]$Path, [string]$Content = "mock", [switch]$ReadOnly) {
    $parent = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    [System.IO.File]::WriteAllText($Path, $Content, [System.Text.Encoding]::ASCII)
    if ($ReadOnly) {
        $item = Get-Item -LiteralPath $Path
        $item.IsReadOnly = $true
    }
}

function New-MessyFallout4Tree([string]$Root, [switch]$IncludeNextGenMods, [switch]$OmitNukaWorld) {
    $rootClean = @(
        "Fallout4.exe", "Fallout4Launcher.exe", "Fallout4_Default.ini",
        "GFSDK_GodraysLib.x64.dll", "bink2w64.dll", "steam_api64.dll"
    )
    foreach ($f in $rootClean) { New-MockFile (Join-Path $Root $f) }

    $dataClean = @(
        "Fallout4.esm", "Fallout4.cdx", "Fallout4 - Geometry.csg",
        "Fallout4 - Animations.ba2", "Fallout4 - Interface.ba2", "Fallout4 - Materials.ba2",
        "Fallout4 - Meshes.ba2", "Fallout4 - MeshesExtra.ba2", "Fallout4 - Misc.ba2",
        "Fallout4 - Nvflex.ba2", "Fallout4 - Shaders.ba2", "Fallout4 - Sounds.ba2",
        "Fallout4 - Startup.ba2", "Fallout4 - Textures1.ba2", "Fallout4 - Voices.ba2",
        "DLCRobot.esm", "DLCRobot - Main.ba2",
        "DLCworkshop01.esm", "DLCworkshop01 - Main.ba2",
        "DLCworkshop02.esm", "DLCworkshop02 - Main.ba2",
        "DLCworkshop03.esm", "DLCworkshop03 - Main.ba2",
        "DLCCoast.esm", "DLCCoast - Main.ba2"
    )
    if (-not $OmitNukaWorld) {
        $dataClean += @("DLCNukaWorld.esm", "DLCNukaWorld - Main.ba2")
    }
    foreach ($f in $dataClean) { New-MockFile (Join-Path $Root ("Data\" + $f)) }
    New-MockFile (Join-Path $Root "Data\Strings\Fallout4_en.STRINGS")
    New-MockFile (Join-Path $Root "Data\Strings\DLCRobot_en.STRINGS")
    New-MockFile (Join-Path $Root "Data\Video\GameIntro_V3_B.bk2")
    New-MockFile (Join-Path $Root "Data\Video\Ending_Male.bk2")

    if ($IncludeNextGenMods) {
        # Root mods & Next-Gen junk that MUST NOT leak
        foreach ($junk in @(
            "Fallout4.ccc", "d3d11.dll", "dxgi.dll", "d3dcompiler_46e.dll",
            "f4se_loader.exe", "f4se_1_10_984.dll", "enblocal.ini",
            "enbseries\enbbloom.fx", "__vortex_staging_folder\mod.txt"
        )) {
            New-MockFile (Join-Path $Root $junk)
        }
        # Data CC / Hi-Res / TexturePatch / loose mod files that MUST NOT leak
        for ($c = 1; $c -le 12; $c++) {
            New-MockFile (Join-Path $Root ("Data\ccBGSFO40{0:D2}-Test.esl" -f $c))
            New-MockFile (Join-Path $Root ("Data\ccBGSFO40{0:D2}-Test - Main.ba2" -f $c))
        }
        foreach ($dataJunk in @(
            "Fallout4.ccc",
            "DLCUltraHighResolution.esm",
            "DLCUltraHighResolution - Textures01.ba2",
            "Fallout4 - TexturesPatch.ba2",
            "RandomOldMod.esp",
            "Strings\ccBGSFO4001_en.STRINGS",
            "Textures\Mods\old_retexture.dds",
            "Scripts\OldBrokenMod.pex",
            "F4SE\Plugins\OldBuffout4.dll"
        )) {
            New-MockFile (Join-Path $Root ("Data\" + $dataJunk))
        }
    }
}

function New-MockFolonTree([string]$Root, [switch]$NestedWrapper) {
    $actual = if ($NestedWrapper) { Join-Path $Root "Fallout London" } else { $Root }
    foreach ($f in @(
        "CustomControlMap.txt", "f4se_1_10_163.dll", "f4se_loader.exe",
        "f4se_readme.txt", "f4se_steam_loader.dll", "f4se_whatsnew.txt",
        "WinHTTP.dll", "xSE PluginPreloader.xml",
        "Data\LondonWorldSpace.esm", "Data\LondonWorldSpace-DLCBlock.esp",
        "Data\LondonWorldSpace - Main.ba2",
        "Fallout4\Fallout4Prefs.ini"
    )) {
        New-MockFile (Join-Path $actual $f)
    }
    Set-Content -LiteralPath (Join-Path $actual "Fallout4\Fallout4Prefs.ini") -Value "[Display]`r`niSize W=800`r`n[General]`r`niNumHWThreads=2`r`n" -Encoding ASCII
}

$MatrixRoot = Join-Path $env:TEMP ("folon_matrix_" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path $MatrixRoot | Out-Null
$Results = New-Object System.Collections.Generic.List[object]

function Assert-True([bool]$Cond, [string]$Msg) {
    if (-not $Cond) { throw ("Assertion failed: " + $Msg) }
}

function Invoke-Scenario([string]$Name, [scriptblock]$Body) {
    Write-Host ("`n>>> Running scenario: {0}" -f $Name) -ForegroundColor Cyan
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
    # ------------------------------------------------------------------
    # Scenario 1: Multi-library VDF + dead library + Next-Gen/Mods + multiple Steam userdata
    # ------------------------------------------------------------------
    Invoke-Scenario "1_MultiLib_NextGenModded_AutoDetect" {
        $s = Join-Path $MatrixRoot "S1"
        $steamRoot = Join-Path $s "Program Files (x86)\Steam"
        $lib2 = Join-Path $s "My Steam Library (SSD)"
        $deadLib = Join-Path $s "MissingDrive\SteamLib"
        $fo4Src = Join-Path $lib2 "steamapps\common\Fallout 4 GOTY Special"
        $folonSrc = Join-Path $s "FolonGog"
        $target = Join-Path $s "Installed (London)"
        $prof = Join-Path $s "ProfileRoot"
        $shell = Join-Path $s "ShellRoot"

        New-MockFile (Join-Path $steamRoot "steam.exe")
        New-MessyFallout4Tree $fo4Src -IncludeNextGenMods
        New-MockFolonTree $folonSrc

        $escDead = $deadLib.Replace('\', '\\')
        $escLib1 = $steamRoot.Replace('\', '\\')
        $escLib2 = $lib2.Replace('\', '\\')
        $vdf = @"
"libraryfolders"
{
	"0" { "path" "$escLib1" }
	"1" { "path" "$escDead" }
	"2" { "path" "$escLib2" }
}
"@
        New-MockFile (Join-Path $steamRoot "steamapps\libraryfolders.vdf") $vdf
        New-MockFile (Join-Path $deadLib "steamapps\appmanifest_377160.acf") '"AppState" { "installdir" "GhostFallout" }'
        New-MockFile (Join-Path $lib2 "steamapps\appmanifest_377160.acf") '"AppState" { "installdir" "Fallout 4 GOTY Special" }'

        # Two Steam accounts: 10001 older, 20002 newer with existing shortcuts
        $vdfOld = Join-Path $steamRoot "userdata\10001\config\shortcuts.vdf"
        $vdfNew = Join-Path $steamRoot "userdata\20002\config\shortcuts.vdf"
        [FolonMatrixTest.Helper]::WriteSampleShortcutsVdf($vdfOld, @("OldAccountGame"))
        [FolonMatrixTest.Helper]::WriteSampleShortcutsVdf($vdfNew, @("CyberpunkModded", "SkyrimVR"))
        (Get-Item $vdfOld).LastWriteTimeUtc = (Get-Date).ToUniversalTime().AddDays(-30)
        (Get-Item $vdfNew).LastWriteTimeUtc = (Get-Date).ToUniversalTime().AddMinutes(-5)

        & $InstallerPath -TargetDir $target -FolonSourceDir $folonSrc -SkipDepotDownloader -NonInteractive -TestSteamRoot $steamRoot -TestProfileRoot $prof -TestShellRoot $shell -TestGpuVendor "NVIDIA"

        # Zero Next-Gen/CC/ENB/mod leaks
        foreach ($forbidden in @(
            "Fallout4.ccc", "d3d11.dll", "dxgi.dll", "enblocal.ini",
            "enbseries\enbbloom.fx", "__vortex_staging_folder\mod.txt",
            "Data\Fallout4.ccc", "Data\ccBGSFO4001-Test.esl", "Data\ccBGSFO4001-Test - Main.ba2",
            "Data\DLCUltraHighResolution.esm", "Data\Fallout4 - TexturesPatch.ba2",
            "Data\RandomOldMod.esp", "Data\Textures\Mods\old_retexture.dds",
            "Data\Scripts\OldBrokenMod.pex", "Data\F4SE\Plugins\OldBuffout4.dll",
            "Data\Strings\ccBGSFO4001_en.STRINGS", "Data\Video\Ending_Male.bk2"
        )) {
            Assert-True (-not (Test-Path -LiteralPath (Join-Path $target $forbidden))) "Forbidden file leaked: $forbidden"
        }

        # Required outputs + bugfix pack + launcher
        foreach ($req in @(
            "Fallout4.exe", "LaunchFalloutLondon.exe", "Fallout4_london_icon.ico", "steam_appid.txt",
            "Data\LondonWorldSpace.esm", "Data\FOLON_QuestBugfixes.esp",
            "Data\F4SE\Plugins\HangRescue.dll", "Data\F4SE\Plugins\FixCanResumeStack.dll",
            "Data\Video\GameIntro_V3_B.bk2", "Data\Strings\Fallout4_en.STRINGS"
        )) {
            Assert-True (Test-Path -LiteralPath (Join-Path $target $req)) "Missing required file: $req"
        }

        # Shortcuts & AppID verification
        $scNames = [FolonMatrixTest.Helper]::ReadShortcutNames($vdfNew)
        Assert-True ($scNames -contains "CyberpunkModded" -and $scNames -contains "SkyrimVR" -and $scNames -contains "Fallout: London") ("Unexpected VDF shortcuts: " + ($scNames -join ","))
        $oldNames = [FolonMatrixTest.Helper]::ReadShortcutNames($vdfOld)
        Assert-True (-not ($oldNames -contains "Fallout: London")) "Wrong Steam userdata account updated"

        $deskLnk = Join-Path $shell "Desktop\Fallout London.lnk"
        $smLnk   = Join-Path $shell "StartMenuPrograms\Fallout London.lnk"
        Assert-True ((Test-Path -LiteralPath $deskLnk) -and ([FolonMatrixTest.Helper]::ReadLnkAppId($deskLnk) -eq "Fallout.London.Game")) "Desktop .lnk missing or wrong AppID"
        Assert-True ((Test-Path -LiteralPath $smLnk) -and ([FolonMatrixTest.Helper]::ReadLnkAppId($smLnk) -eq "Fallout.London.Game")) "StartMenu .lnk missing or wrong AppID"

        # Profile + Prefs check
        $prefs = Get-Content -Raw (Join-Path $prof "MyGames\Fallout4_London\Fallout4Prefs.ini")
        Assert-True ($prefs -match 'bBorderless=1' -and $prefs -match 'bFull Screen=0') "Borderless prefs not applied"
    }

    # ------------------------------------------------------------------
    # Scenario 2: ReadOnly existing files in dirty TargetDir + Nested Folon wrapper + SkipBugfixPatch + idempotent VDF re-run
    # ------------------------------------------------------------------
    Invoke-Scenario "2_ReadOnly_DirtyTarget_NestedFolon_SkipBugfix" {
        $s = Join-Path $MatrixRoot "S2"
        $steamRoot = Join-Path $s "Steam"
        $fo4Src = Join-Path $steamRoot "steamapps\common\Fallout 4"
        $folonSrc = Join-Path $s "FolonWrapper"
        $target = Join-Path $s "ExistingTarget"
        $prof = Join-Path $s "Profile"
        $shell = Join-Path $s "Shell"

        New-MockFile (Join-Path $steamRoot "steam.exe")
        New-MockFile (Join-Path $steamRoot "userdata\55555\config\shortcuts.vdf") "" # 0-byte existing file edge case
        New-MessyFallout4Tree $fo4Src
        New-MockFolonTree $folonSrc -NestedWrapper

        # Dirty target with ReadOnly files matching names and different timestamps/content
        New-MockFile (Join-Path $target "Fallout4.exe") "old_ro" -ReadOnly
        New-MockFile (Join-Path $target "LaunchFalloutLondon.exe") "old_ro" -ReadOnly
        New-MockFile (Join-Path $target "CustomControlMap.txt") "old_ro" -ReadOnly
        New-MockFile (Join-Path $target "Data\Fallout4.esm") "old_ro" -ReadOnly
        New-MockFile (Join-Path $target "Fallout4.ccc") "stale_ccc" -ReadOnly

        & $InstallerPath -SteamGameDir $fo4Src -TargetDir $target -FolonSourceDir $folonSrc -SkipDepotDownloader -SkipBugfixPatch -NonInteractive -TestSteamRoot $steamRoot -TestProfileRoot $prof -TestShellRoot $shell

        # Run a second time to verify VDF idempotency (should still have 1 Fallout: London entry, not 2)
        & $InstallerPath -SteamGameDir $fo4Src -TargetDir $target -FolonSourceDir $folonSrc -SkipDepotDownloader -SkipBugfixPatch -NonInteractive -TestSteamRoot $steamRoot -TestProfileRoot $prof -TestShellRoot $shell

        Assert-True (-not (Test-Path -LiteralPath (Join-Path $target "Data\FOLON_QuestBugfixes.esp"))) "Skipped bugfix ESP still copied"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $target "Data\F4SE\Plugins\HangRescue.dll"))) "Skipped HangRescue still copied"
        $plugins = Get-Content -Raw (Join-Path $prof "LocalApp\Fallout4_London\Plugins.txt")
        Assert-True (($plugins -notmatch 'FOLON_QuestBugfixes\.esp') -and ($plugins -match '\*LondonWorldSpace\.esm')) "Plugins.txt mismatch on SkipBugfixPatch"

        $vdfOut = Join-Path $steamRoot "userdata\55555\config\shortcuts.vdf"
        $names = [FolonMatrixTest.Helper]::ReadShortcutNames($vdfOut)
        $folonCount = @($names | Where-Object { $_ -eq "Fallout: London" }).Count
        Assert-True ($folonCount -eq 1) "Expected exactly 1 Steam shortcut after re-run, got $folonCount"
    }

    # ------------------------------------------------------------------
    # Scenario 3: Brackets + Apostrophes + Spaces in paths & Never-launched Vanilla Profile Swap
    # ------------------------------------------------------------------
    Invoke-Scenario "3_SpecialChars_LiteralPath_ProfileSwap" {
        $s = Join-Path $MatrixRoot "Dave's [Messy] Windows & Games"
        $steamRoot = Join-Path $s "Steam [Main]"
        $fo4Src = Join-Path $steamRoot "steamapps\common\Fallout 4 [GOTY]"
        $folonSrc = Join-Path $s "FOLON's Payload [GOG]"
        $target = Join-Path $s "Fallout London [Play]"
        $prof = Join-Path $s "User Profile [OneDrive]"
        $shell = Join-Path $s "Shell"

        New-MockFile (Join-Path $steamRoot "steam.exe")
        New-MockFile (Join-Path $steamRoot "steamapps\libraryfolders.vdf") ('"libraryfolders" { "0" { "path" "' + $steamRoot.Replace('\', '\\') + '" } }')
        New-MockFile (Join-Path $steamRoot "steamapps\appmanifest_377160.acf") '"AppState" { "installdir" "Fallout 4 [GOTY]" }'
        New-Item -ItemType Directory -Force (Join-Path $steamRoot "userdata\99999") | Out-Null # no config dir yet!
        New-MessyFallout4Tree $fo4Src
        New-MockFolonTree $folonSrc

        & $InstallerPath -TargetDir $target -FolonSourceDir $folonSrc -SkipDepotDownloader -NonInteractive -TestSteamRoot $steamRoot -TestProfileRoot $prof -TestShellRoot $shell -TestGpuVendor "NVIDIA"

        # Fresh user (no MyGames\Fallout4 yet) -> test launcher swap to London and restore
        $p1 = Start-Process -FilePath $LauncherExe -ArgumentList ("--test-swap `"{0}`"" -f $prof) -Wait -PassThru
        Assert-True ($p1.ExitCode -eq 0) "Launcher --test-swap failed"
        Assert-True (Test-Path -LiteralPath (Join-Path $prof "MyGames\Fallout4\Fallout4.ini")) "Fallout4.ini not active after swap"
        Assert-True (Test-Path -LiteralPath (Join-Path $prof "MyGames\Fallout4_SteamCC")) "SteamCC placeholder backup missing"

        $p2 = Start-Process -FilePath $LauncherExe -ArgumentList ("--test-swap `"{0}`" restore" -f $prof) -Wait -PassThru
        Assert-True ($p2.ExitCode -eq 0) "Launcher --test-swap restore failed"
        Assert-True (Test-Path -LiteralPath (Join-Path $prof "MyGames\Fallout4_London\Fallout4.ini")) "London profile not preserved on restore"
    }

    # ------------------------------------------------------------------
    # Scenario 4: Negative & Edge Guardrails
    # ------------------------------------------------------------------
    Invoke-Scenario "4a_Reject_TargetInsideSource" {
        $s = Join-Path $MatrixRoot "S4a"
        $fo4Src = Join-Path $s "Fallout 4"
        New-MessyFallout4Tree $fo4Src
        $threw = $false
        try {
            & $InstallerPath -SteamGameDir $fo4Src -TargetDir (Join-Path $fo4Src "FOLON") -DryRun -NonInteractive -TestSteamRoot (Join-Path $s "NoSteam")
        } catch {
            if ($_.Exception.Message -match 'Destination cannot be the same as or inside') { $threw = $true }
        }
        Assert-True $threw "Expected error when TargetDir is inside SteamGameDir"
    }

    Invoke-Scenario "4b_Reject_MissingDLC" {
        $s = Join-Path $MatrixRoot "S4b"
        $fo4Src = Join-Path $s "Fallout 4"
        New-MessyFallout4Tree $fo4Src -OmitNukaWorld
        $threw = $false
        try {
            & $InstallerPath -SteamGameDir $fo4Src -TargetDir (Join-Path $s "Out") -DryRun -NonInteractive -TestSteamRoot (Join-Path $s "NoSteam")
        } catch {
            if ($_.Exception.Message -match 'Missing required DLC/Base ESM files' -and $_.Exception.Message -match 'DLCNukaWorld\.esm') { $threw = $true }
        }
        Assert-True $threw "Expected missing DLCNukaWorld.esm failure"
    }

    Invoke-Scenario "4c_PreserveUserIni_UnlessForceConfig" {
        $s = Join-Path $MatrixRoot "S4c"
        $steamRoot = Join-Path $s "Steam"
        $fo4Src = Join-Path $steamRoot "steamapps\common\Fallout 4"
        $folonSrc = Join-Path $s "Folon"
        $target = Join-Path $s "Target"
        $prof = Join-Path $s "Profile"
        $shell = Join-Path $s "Shell"
        New-MockFile (Join-Path $steamRoot "steam.exe")
        New-Item -ItemType Directory -Force (Join-Path $steamRoot "userdata\77777") | Out-Null
        New-MessyFallout4Tree $fo4Src
        New-MockFolonTree $folonSrc
        $customIni = Join-Path $prof "MyGames\Fallout4_London\Fallout4.ini"
        New-MockFile $customIni "[General]`r`nsIntroSequence=CUSTOM_USER_KEEP`r`n"

        & $InstallerPath -SteamGameDir $fo4Src -TargetDir $target -FolonSourceDir $folonSrc -SkipDepotDownloader -NonInteractive -TestSteamRoot $steamRoot -TestProfileRoot $prof -TestShellRoot $shell
        $afterNoForce = Get-Content -LiteralPath $customIni -Raw
        Assert-True ($afterNoForce -match 'CUSTOM_USER_KEEP') "Existing Fallout4.ini was overwritten without -ForceConfig"

        & $InstallerPath -SteamGameDir $fo4Src -TargetDir $target -FolonSourceDir $folonSrc -SkipDepotDownloader -NonInteractive -ForceConfig -TestSteamRoot $steamRoot -TestProfileRoot $prof -TestShellRoot $shell
        $afterForce = Get-Content -LiteralPath $customIni -Raw
        Assert-True ($afterForce -notmatch 'CUSTOM_USER_KEEP') "Existing Fallout4.ini was not refreshed with -ForceConfig"
    }

    Invoke-Scenario "4d_NestedCustomFolonSubdir_And_GogdlCfgIsolation" {
        $s = Join-Path $MatrixRoot "S4d"
        $steamRoot = Join-Path $s "Steam"
        $fo4Src = Join-Path $steamRoot "steamapps\common\Fallout 4"
        $folonOuter = Join-Path $s "FolonStagingLike"
        $folonInner = Join-Path $folonOuter "NestedBuild_1491728574"
        $target = Join-Path $s "Target"
        $prof = Join-Path $s "Profile"
        $shell = Join-Path $s "Shell"
        New-MockFile (Join-Path $steamRoot "steam.exe")
        New-Item -ItemType Directory -Force (Join-Path $steamRoot "userdata\55555") | Out-Null
        New-MessyFallout4Tree $fo4Src
        New-MockFolonTree $folonInner

        & $InstallerPath -SteamGameDir $fo4Src -TargetDir $target -FolonSourceDir $folonOuter -SkipDepotDownloader -NonInteractive -TestSteamRoot $steamRoot -TestProfileRoot $prof -TestShellRoot $shell
        Assert-True (Test-Path -LiteralPath (Join-Path $target "Data\LondonWorldSpace.esm")) "Recursive Resolve-FolonPayloadRoot failed for custom subdir"
        $psTxt = Get-Content -LiteralPath $InstallerPath -Raw
        Assert-True ($psTxt -match 'GOGDL_CONFIG_PATH') "GOGDL_CONFIG_PATH isolation missing in Install_Fallout_London.ps1"
    }

    Invoke-Scenario "4e_ZeroPE_ZipSim_CompilesCs_And_VerifiesBugfixZip" {
        $s = Join-Path $MatrixRoot "S4e"
        $strippedRepo = Join-Path $s "StrippedInstaller"
        $strippedPayload = Join-Path $strippedRepo "payload"
        New-Item -ItemType Directory -Force -Path $strippedRepo | Out-Null
        Copy-Item (Join-Path $RepoRoot "Install_Fallout_London.ps1") $strippedRepo -Force
        Copy-Item (Join-Path $RepoRoot "assets") (Join-Path $strippedRepo "assets") -Recurse -Force
        Copy-Item (Join-Path $RepoRoot "payload") $strippedPayload -Recurse -Force
        foreach ($pe in @("LaunchFalloutLondon.exe", "FixCanResumeStack.dll", "HangRescue.dll")) {
            $p = Join-Path $strippedPayload $pe
            if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }
        }
        $bfZip = Join-Path $s "FOLON_Bugfix_DLLs.zip"
        $bfTmp = Join-Path $s "bf_stage"
        New-Item -ItemType Directory -Force -Path $bfTmp | Out-Null
        Copy-Item (Join-Path $RepoRoot "payload\FixCanResumeStack.dll") $bfTmp -Force
        Copy-Item (Join-Path $RepoRoot "payload\HangRescue.dll") $bfTmp -Force
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [System.IO.Compression.ZipFile]::CreateFromDirectory($bfTmp, $bfZip)

        $steamRoot = Join-Path $s "Steam"
        $fo4Src = Join-Path $steamRoot "steamapps\common\Fallout 4"
        $folonSrc = Join-Path $s "Folon"
        $target = Join-Path $s "Target"
        $prof = Join-Path $s "Profile"
        $shell = Join-Path $s "Shell"
        New-MockFile (Join-Path $steamRoot "steam.exe")
        New-Item -ItemType Directory -Force (Join-Path $steamRoot "userdata\66666") | Out-Null
        New-MessyFallout4Tree $fo4Src
        New-MockFolonTree $folonSrc

        $strippedInstaller = Join-Path $strippedRepo "Install_Fallout_London.ps1"
        & $strippedInstaller -SteamGameDir $fo4Src -TargetDir $target -FolonSourceDir $folonSrc -BugfixArchivePath $bfZip -SkipDepotDownloader -NonInteractive -TestSteamRoot $steamRoot -TestProfileRoot $prof -TestShellRoot $shell -TestGpuVendor "NVIDIA"
        $compiledExe = Join-Path $target "LaunchFalloutLondon.exe"
        Assert-True (Test-Path -LiteralPath $compiledExe) "On-the-fly csc.exe did not compile LaunchFalloutLondon.exe"
        Assert-True (Test-Path -LiteralPath (Join-Path $target "Data\F4SE\Plugins\FixCanResumeStack.dll")) "FixCanResumeStack.dll not installed from bugfix zip"
        Assert-True (Test-Path -LiteralPath (Join-Path $target "Data\F4SE\Plugins\HangRescue.dll")) "HangRescue.dll not installed from bugfix zip"
        $pTest = Start-Process -FilePath $compiledExe -ArgumentList ("--test-swap `"{0}`"" -f $prof) -Wait -PassThru
        Assert-True ($pTest.ExitCode -eq 0) "Locally compiled LaunchFalloutLondon.exe --test-swap failed"
    }

    Invoke-Scenario "4f_AmdGpu_DxvkVideoFix_EnbProxy_And_DualGpu" {
        $s = Join-Path $MatrixRoot "S4f [AMD & DXVK]"
        $tarCmd = Get-Command tar.exe -ErrorAction SilentlyContinue
        Assert-True ($null -ne $tarCmd) "tar.exe must be available on Windows 10/11"

        # Build mock dxvk-2.4.1.tar.gz containing x64/d3d11.dll + x64/dxgi.dll + x86/decoy
        $dxvkStage = Join-Path $s "dxvk_build\dxvk-2.4.1"
        New-MockFile (Join-Path $dxvkStage "x64\d3d11.dll") "DXVK_X64_D3D11"
        New-MockFile (Join-Path $dxvkStage "x64\dxgi.dll")  "DXVK_X64_DXGI"
        New-MockFile (Join-Path $dxvkStage "x86\d3d11.dll") "WRONG_X86_D3D11"
        $dxvkTgz = Join-Path $s "dxvk-2.4.1.tar.gz"
        & $tarCmd.Source -czf $dxvkTgz -C (Join-Path $s "dxvk_build") "dxvk-2.4.1"
        Assert-True ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $dxvkTgz)) "Failed creating mock dxvk-2.4.1.tar.gz"

        $steamRoot = Join-Path $s "Steam"
        $fo4Src = Join-Path $steamRoot "steamapps\common\Fallout 4"
        $folonSrc = Join-Path $s "Folon"
        New-MockFile (Join-Path $steamRoot "steam.exe")
        New-Item -ItemType Directory -Force (Join-Path $steamRoot "userdata\88888") | Out-Null
        New-MessyFallout4Tree $fo4Src
        New-MockFolonTree $folonSrc

        # 1) Pure AMD GPU -> installs x64 d3d11.dll + dxgi.dll and keeps borderless + NVFlex=0
        $tAmd = Join-Path $s "TargetAmd"
        $pAmd = Join-Path $s "ProfAmd"
        & $InstallerPath -SteamGameDir $fo4Src -TargetDir $tAmd -FolonSourceDir $folonSrc -DxvkArchivePath $dxvkTgz -SkipDepotDownloader -NonInteractive -TestSteamRoot $steamRoot -TestProfileRoot $pAmd -TestShellRoot (Join-Path $s "Shell1") -TestGpuVendor "AMD"
        Assert-True ((Get-Content -Raw -LiteralPath (Join-Path $tAmd "d3d11.dll")) -eq "DXVK_X64_D3D11") "DXVK x64 d3d11.dll missing or wrong arch"
        Assert-True ((Get-Content -Raw -LiteralPath (Join-Path $tAmd "dxgi.dll"))  -eq "DXVK_X64_DXGI")  "DXVK x64 dxgi.dll missing"
        $prefsAmd = Get-Content -Raw -LiteralPath (Join-Path $pAmd "MyGames\Fallout4_London\Fallout4Prefs.ini")
        Assert-True ($prefsAmd -match 'bBorderless=1' -and $prefsAmd -match 'bFull Screen=0' -and $prefsAmd -match 'bNVFlexEnable=0') "Borderless/NVFlex requirements failed on AMD DXVK target"

        # 2) Dual GPU (Ryzen AMD iGPU + NVIDIA RTX dGPU) -> skips automatic DXVK unless -InstallDxvkFix
        $tDual = Join-Path $s "TargetDual"
        & $InstallerPath -SteamGameDir $fo4Src -TargetDir $tDual -FolonSourceDir $folonSrc -DxvkArchivePath $dxvkTgz -SkipDepotDownloader -NonInteractive -TestSteamRoot $steamRoot -TestProfileRoot (Join-Path $s "ProfDual") -TestShellRoot (Join-Path $s "Shell2") -TestGpuVendor "AMD+NVIDIA"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $tDual "d3d11.dll"))) "Dual AMD+NVIDIA host should not auto-install DXVK"

        # 3) Explicit -SkipDxvkFix on AMD -> skips DXVK
        $tSkip = Join-Path $s "TargetSkip"
        & $InstallerPath -SteamGameDir $fo4Src -TargetDir $tSkip -FolonSourceDir $folonSrc -DxvkArchivePath $dxvkTgz -SkipDxvkFix -SkipDepotDownloader -NonInteractive -TestSteamRoot $steamRoot -TestProfileRoot (Join-Path $s "ProfSkip") -TestShellRoot (Join-Path $s "Shell3") -TestGpuVendor "AMD"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $tSkip "d3d11.dll"))) "-SkipDxvkFix did not skip DXVK on AMD"

        # 4) Existing ENB d3d11.dll + enblocal.ini -> installs DXVK as dxvk.dll and wires [PROXY]
        $tEnb = Join-Path $s "TargetEnb"
        New-MockFile (Join-Path $tEnb "d3d11.dll") "ENB_D3D11_KEEP"
        New-MockFile (Join-Path $tEnb "enblocal.ini") "[GLOBAL]`r`nUseEffect=true`r`n"
        & $InstallerPath -SteamGameDir $fo4Src -TargetDir $tEnb -FolonSourceDir $folonSrc -DxvkArchivePath $dxvkTgz -InstallDxvkFix -SkipDepotDownloader -NonInteractive -TestSteamRoot $steamRoot -TestProfileRoot (Join-Path $s "ProfEnb") -TestShellRoot (Join-Path $s "Shell4") -TestGpuVendor "NVIDIA"
        Assert-True ((Get-Content -Raw -LiteralPath (Join-Path $tEnb "d3d11.dll")) -eq "ENB_D3D11_KEEP") "Existing ENB d3d11.dll was overwritten"
        Assert-True ((Get-Content -Raw -LiteralPath (Join-Path $tEnb "dxvk.dll"))  -eq "DXVK_X64_D3D11") "DXVK proxy dxvk.dll not created for ENB"
        $enbOut = Get-Content -Raw -LiteralPath (Join-Path $tEnb "enblocal.ini")
        Assert-True ($enbOut -match '\[PROXY\]' -and $enbOut -match 'EnableProxyLibrary=true' -and $enbOut -match 'ProxyLibrary=dxvk\.dll') "enblocal.ini [PROXY] not configured"
    }
} finally {
    Write-Host "`n==================== MATRIX SUMMARY ====================" -ForegroundColor Yellow
    $Results | Format-Table -AutoSize
    $failed = @($Results | Where-Object { $_.Status -eq "FAIL" })
    if (-not $KeepArtifacts -and (Test-Path -LiteralPath $MatrixRoot)) {
        # Clear ReadOnly attributes before cleanup
        Get-ChildItem -LiteralPath $MatrixRoot -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
            try { if ($_.Attributes -band [IO.FileAttributes]::ReadOnly) { $_.Attributes = $_.Attributes -bxor [IO.FileAttributes]::ReadOnly } } catch {}
        }
        Remove-Item -LiteralPath $MatrixRoot -Recurse -Force -ErrorAction SilentlyContinue
    } elseif ($KeepArtifacts) {
        Write-Host ("Kept test artifacts in: {0}" -f $MatrixRoot) -ForegroundColor Gray
    }
    if ($failed.Count -gt 0) {
        throw ("Matrix failed ({0} scenario(s))." -f $failed.Count)
    }
    Write-Host ("All {0} messy-config scenarios PASSED." -f $Results.Count) -ForegroundColor Green
}

