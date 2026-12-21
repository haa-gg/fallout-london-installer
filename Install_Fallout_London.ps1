<#
.SYNOPSIS
    Standalone CLI installer for Fallout: London alongside an existing Steam/CC Fallout 4 install.
#>
[CmdletBinding()]
param(
    [string]$TargetDir,
    [string]$SteamGameDir,
    [string]$FolonSourceDir,
    [string]$BugfixArchivePath,
    [string]$DxvkArchivePath,
    [switch]$SkipDepotDownloader,
    [switch]$SkipGogDownload,
    [switch]$SkipSteamShortcut,
    [switch]$SkipBugfixPatch,
    [switch]$InstallDxvkFix,
    [switch]$SkipDxvkFix,
    [switch]$ForceConfig,
    [switch]$DryRun,
    [switch]$NonInteractive,
    [string]$TestSteamRoot,
    [string]$TestSteamUserDataDir,
    [string]$TestProfileRoot,
    [string]$TestShellRoot,
    [string]$TestGpuVendor
)

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$ScriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$AssetsDir  = Join-Path $ScriptRoot "assets"
$PayloadDir = Join-Path $ScriptRoot "payload"
$ToolsDir   = Join-Path $ScriptRoot "tools"

$TaskbarHelperSource = @'
using System;
using System.IO;
using System.Runtime.InteropServices;

namespace FolonInstaller {
    public static class TaskbarHelper {
        static IntPtr _hBig = IntPtr.Zero;
        static IntPtr _hSmall = IntPtr.Zero;

        [DllImport("kernel32.dll")]
        static extern IntPtr GetConsoleWindow();

        [DllImport("user32.dll")]
        static extern bool IsWindowVisible(IntPtr hWnd);

        [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern IntPtr LoadImage(IntPtr hInst, string lpszName, uint uType, int cxDesired, int cyDesired, uint fuLoad);

        [DllImport("user32.dll", CharSet = CharSet.Auto, SetLastError = true)]
        static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);

        [DllImport("shell32.dll")]
        static extern int SHGetPropertyStoreForWindow(IntPtr hwnd, ref Guid riid, [MarshalAs(UnmanagedType.Interface)] out object propertyStore);

        [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
        static extern int SHGetPropertyStoreFromParsingName(string pszPath, IntPtr pbc, uint flags, ref Guid riid, [MarshalAs(UnmanagedType.Interface)] out object ppv);

        [DllImport("ole32.dll")]
        static extern int PropVariantClear(ref PropVariant pvar);

        [StructLayout(LayoutKind.Sequential)]
        struct PropertyKey {
            public Guid fmtid;
            public uint pid;
        }

        [StructLayout(LayoutKind.Sequential)]
        struct PropVariant {
            public ushort vt;
            public ushort wReserved1;
            public ushort wReserved2;
            public ushort wReserved3;
            public IntPtr p;
            public IntPtr p2;
        }

        [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IPropertyStore {
            int GetCount(out uint cProps);
            int GetAt(uint iProp, out PropertyKey pkey);
            int GetValue(ref PropertyKey key, out PropVariant pv);
            int SetValue(ref PropertyKey key, ref PropVariant pv);
            int Commit();
        }

        static void SetPropString(IPropertyStore store, Guid fmtid, uint pid, string value) {
            PropertyKey pk = new PropertyKey { fmtid = fmtid, pid = pid };
            PropVariant pv = new PropVariant { vt = 31, p = Marshal.StringToCoTaskMemUni(value) };
            try { store.SetValue(ref pk, ref pv); }
            finally { PropVariantClear(ref pv); }
        }

        public static bool SetConsoleTaskbarIcon(string icoPath, string appId, string displayName) {
            if (string.IsNullOrEmpty(icoPath) || !File.Exists(icoPath)) return false;
            IntPtr hwnd = GetConsoleWindow();
            if (hwnd == IntPtr.Zero || !IsWindowVisible(hwnd)) return false;

            if (_hBig == IntPtr.Zero)
                _hBig = LoadImage(IntPtr.Zero, icoPath, 1, 256, 256, 0x0010);
            if (_hSmall == IntPtr.Zero)
                _hSmall = LoadImage(IntPtr.Zero, icoPath, 1, 16, 16, 0x0010);

            UIntPtr res;
            if (_hBig != IntPtr.Zero)
                SendMessageTimeout(hwnd, 0x0080, (IntPtr)1, _hBig, 0x0002, 500, out res);
            if (_hSmall != IntPtr.Zero)
                SendMessageTimeout(hwnd, 0x0080, (IntPtr)0, _hSmall, 0x0002, 500, out res);

            try {
                Guid iid = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99");
                object storeObj;
                if (SHGetPropertyStoreForWindow(hwnd, ref iid, out storeObj) == 0 && storeObj != null) {
                    IPropertyStore store = (IPropertyStore)storeObj;
                    try {
                        Guid aum = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3");
                        SetPropString(store, aum, 5, appId);
                        SetPropString(store, aum, 3, icoPath + ",0");
                        SetPropString(store, aum, 4, displayName);
                        store.Commit();
                    }
                    finally { Marshal.ReleaseComObject(store); }
                }
            } catch { }
            return (_hBig != IntPtr.Zero || _hSmall != IntPtr.Zero);
        }

        public static bool SetShortcutAppId(string lnkPath, string appId) {
            if (string.IsNullOrEmpty(lnkPath) || !File.Exists(lnkPath)) return false;
            Guid iid = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99");
            object storeObj;
            int hr = SHGetPropertyStoreFromParsingName(lnkPath, IntPtr.Zero, 2, ref iid, out storeObj);
            if (hr != 0 || storeObj == null) return false;
            IPropertyStore store = (IPropertyStore)storeObj;
            try {
                Guid aum = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3");
                SetPropString(store, aum, 5, appId);
                store.Commit();
                return true;
            }
            finally { Marshal.ReleaseComObject(store); }
        }
    }
}
'@

function Set-ConsoleTaskbarIcon {
    try { $Host.UI.RawUI.WindowTitle = "Fallout: London Standalone Installer" } catch {}
    $ico = Join-Path $AssetsDir "Fallout4_london_icon.ico"
    if (-not (Test-Path $ico)) { return }
    try {
        if (-not ("FolonInstaller.TaskbarHelper" -as [type])) {
            Add-Type -TypeDefinition $TaskbarHelperSource -Language CSharp
        }
        $null = [FolonInstaller.TaskbarHelper]::SetConsoleTaskbarIcon($ico, "Fallout.London.Installer", "Fallout: London Installer")
    } catch { }
}

# Official Steam App 377160 pre-Next-Gen (1.10.163.0) Depot -> Manifest table (English Base + 6 DLCs)
$DowngradeManifests = @(
    @{ App = 377160; Depot = 377161; Manifest = "7497069378349273908"; Name = "Base Content A" },
    @{ App = 377160; Depot = 377162; Manifest = "5847529232406005096"; Name = "Base Content B" },
    @{ App = 377160; Depot = 377163; Manifest = "5819088023757897745"; Name = "Base English Voices/Strings" },
    @{ App = 377160; Depot = 377164; Manifest = "2178106366609958945"; Name = "Base Executable (1.10.163.0)" },
    @{ App = 377160; Depot = 435870; Manifest = "1691678129192680960"; Name = "Automatron Content" },
    @{ App = 377160; Depot = 435871; Manifest = "5106118861901111234"; Name = "Automatron English" },
    @{ App = 377160; Depot = 435880; Manifest = "1255562923187931216"; Name = "Wasteland Workshop" },
    @{ App = 377160; Depot = 435881; Manifest = "1207717296920736193"; Name = "Far Harbor Content" },
    @{ App = 377160; Depot = 435882; Manifest = "8482181819175811242"; Name = "Far Harbor English" },
    @{ App = 377160; Depot = 480630; Manifest = "5527412439359349504"; Name = "Contraptions Workshop" },
    @{ App = 377160; Depot = 480631; Manifest = "6588493486198824788"; Name = "Vault-Tec Workshop Content" },
    @{ App = 377160; Depot = 393885; Manifest = "5000262035721758737"; Name = "Vault-Tec Workshop English" },
    @{ App = 377160; Depot = 490650; Manifest = "4873048792354485093"; Name = "Nuka-World Content" },
    @{ App = 377160; Depot = 393895; Manifest = "7677765994120765493"; Name = "Nuka-World English" }
)

$RequiredEsms = @(
    "Fallout4.esm",
    "DLCRobot.esm",
    "DLCworkshop01.esm",
    "DLCworkshop02.esm",
    "DLCworkshop03.esm",
    "DLCCoast.esm",
    "DLCNukaWorld.esm"
)

$EstimatedFolonBytes = 39.1GB

function Write-Section($Title) {
    Write-Host ""
    Write-Host ("=== {0} ===" -f $Title) -ForegroundColor Cyan
}

function Format-GB($Bytes) {
    return "{0:N2} GB" -f ($Bytes / 1GB)
}

function Remove-ReadOnlyAttribute([string]$Path) {
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        $item = Get-Item -LiteralPath $Path -Force
        if ($item.Attributes -band [System.IO.FileAttributes]::ReadOnly) {
            $item.Attributes = $item.Attributes -bxor [System.IO.FileAttributes]::ReadOnly
        }
    }
}

function Copy-FileForce([string]$Source, [string]$Destination) {
    $parent = Split-Path -Parent $Destination
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    Remove-ReadOnlyAttribute $Destination
    [System.IO.File]::Copy($Source, $Destination, $true)
    Remove-ReadOnlyAttribute $Destination
}

function Remove-FileForce([string]$Path) {
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        Remove-ReadOnlyAttribute $Path
        Remove-Item -LiteralPath $Path -Force
    }
}

function Get-SteamInstallPath {
    if ($TestSteamRoot) {
        $dir = ($TestSteamRoot -replace '/', '\').TrimEnd('\')
        if ($dir -and (Test-Path -LiteralPath (Join-Path $dir "steam.exe") -PathType Leaf)) {
            return $dir
        }
        return $null
    }
    $candidates = @()
    foreach ($regPath in @(
        "HKCU:\Software\Valve\Steam",
        "HKLM:\SOFTWARE\WOW6432Node\Valve\Steam",
        "HKLM:\SOFTWARE\Valve\Steam"
    )) {
        if (Test-Path -LiteralPath $regPath) {
            $props = Get-ItemProperty -LiteralPath $regPath -ErrorAction SilentlyContinue
            if ($props.SteamPath)   { $candidates += ($props.SteamPath -replace '/', '\') }
            if ($props.InstallPath) { $candidates += ($props.InstallPath -replace '/', '\') }
        }
    }
    $candidates += @(
        "C:\Program Files (x86)\Steam",
        "C:\Program Files\Steam"
    )
    foreach ($dir in ($candidates | Select-Object -Unique)) {
        if ($dir -and (Test-Path -LiteralPath (Join-Path $dir "steam.exe") -PathType Leaf)) {
            return $dir.TrimEnd('\')
        }
    }
    return $null
}

function Find-SteamFallout4([string]$SteamRoot) {
    $libs = New-Object System.Collections.Generic.List[string]
    if ($SteamRoot) {
        $libs.Add($SteamRoot)
        $libVdf = Join-Path $SteamRoot "steamapps\libraryfolders.vdf"
        if (Test-Path -LiteralPath $libVdf -PathType Leaf) {
            $raw = Get-Content -Raw -LiteralPath $libVdf -Encoding UTF8
            $vdfMatches = [regex]::Matches($raw, '"path"\s+"([^"]+)"')
            foreach ($m in $vdfMatches) {
                $p = ($m.Groups[1].Value -replace '\\\\', '\').TrimEnd('\')
                if ($p -and -not $libs.Contains($p)) {
                    $libs.Add($p)
                }
            }
        }
    }

    foreach ($lib in $libs) {
        $acf = Join-Path $lib "steamapps\appmanifest_377160.acf"
        if (Test-Path -LiteralPath $acf -PathType Leaf) {
            $acfRaw = Get-Content -Raw -LiteralPath $acf -Encoding UTF8
            $m = [regex]::Match($acfRaw, '"installdir"\s+"([^"]+)"')
            if ($m.Success) {
                $dir = Join-Path $lib ("steamapps\common\" + $m.Groups[1].Value)
                if (Test-Path -LiteralPath (Join-Path $dir "Fallout4.exe") -PathType Leaf) {
                    return $dir
                }
            }
        }
        $direct = Join-Path $lib "steamapps\common\Fallout 4"
        if (Test-Path -LiteralPath (Join-Path $direct "Fallout4.exe") -PathType Leaf) {
            return $direct
        }
    }
    return $null
}

function Get-WhitelistFiles([string]$SourceRoot) {
    $files = New-Object System.Collections.Generic.List[object]

    $rootWhitelist = @(
        "Fallout4.exe", "Fallout4Launcher.exe", "Fallout4_Default.ini",
        "GFSDK_GodraysLib.x64.dll", "GFSDK_SSAO_D3D11.win64.dll",
        "Low.ini", "Medium.ini", "High.ini", "Ultra.ini",
        "bink2w64.dll", "cudart64_75.dll", "flexExtRelease_x64.dll",
        "flexRelease_x64.dll", "msvcp110.dll", "msvcr110.dll",
        "nvToolsExt64_1.dll", "steam_api64.dll",
        "CustomControlMap.txt", "EULA.txt", "nvdebris.txt"
    )
    foreach ($name in $rootWhitelist) {
        $full = Join-Path $SourceRoot $name
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            $fi = Get-Item -LiteralPath $full
            $files.Add([PSCustomObject]@{ Source = $fi.FullName; Rel = $name; Length = $fi.Length })
        }
    }

    $dataDir = Join-Path $SourceRoot "Data"
    if (-not (Test-Path -LiteralPath $dataDir)) {
        throw "Data directory not found in: $SourceRoot"
    }

    $baseDataPattern = '^(Fallout4\.(esm|cdx)|Fallout4 - Geometry\.csg|Fallout4 - (Animations|Interface|Materials|Meshes|MeshesExtra|Misc|Nvflex|Shaders|Sounds|Startup|Textures[1-9]|Voices.*)\.ba2)$'
    $dlcDataPattern  = '^(DLCRobot|DLCworkshop01|DLCworkshop02|DLCworkshop03|DLCCoast|DLCNukaWorld)\.(esm|cdx)$|^(DLCRobot|DLCworkshop01|DLCworkshop02|DLCworkshop03|DLCCoast|DLCNukaWorld) - .+\.ba2$'

    foreach ($fi in (Get-ChildItem -LiteralPath $dataDir -File)) {
        if ($fi.Name -imatch '^cc' -or $fi.Name -ieq 'Fallout4.ccc' -or $fi.Name -imatch '^DLCUltraHighResolution' -or $fi.Name -ieq 'Fallout4 - TexturesPatch.ba2') {
            continue
        }
        if ($fi.Name -imatch $baseDataPattern -or $fi.Name -imatch $dlcDataPattern) {
            $files.Add([PSCustomObject]@{ Source = $fi.FullName; Rel = ("Data\" + $fi.Name); Length = $fi.Length })
        }
    }

    $videoDir = Join-Path $dataDir "Video"
    if (Test-Path -LiteralPath $videoDir) {
        foreach ($fi in (Get-ChildItem -LiteralPath $videoDir -File -Filter "*.bk2")) {
            if ($fi.Name -imatch '^Ending_') { continue }
            $files.Add([PSCustomObject]@{ Source = $fi.FullName; Rel = ("Data\Video\" + $fi.Name); Length = $fi.Length })
        }
    }

    $stringsDir = Join-Path $dataDir "Strings"
    if (Test-Path -LiteralPath $stringsDir) {
        foreach ($fi in (Get-ChildItem -LiteralPath $stringsDir -File)) {
            if ($fi.Name -imatch '^cc') { continue }
            if ($fi.Name -imatch '^(Fallout4|DLCRobot|DLCworkshop01|DLCworkshop02|DLCworkshop03|DLCCoast|DLCNukaWorld)_') {
                $files.Add([PSCustomObject]@{ Source = $fi.FullName; Rel = ("Data\Strings\" + $fi.Name); Length = $fi.Length })
            }
        }
    }

    return $files
}

function Copy-WhitelistFiles($Whitelist, [string]$DestRoot) {
    $totalBytes = ($Whitelist | Measure-Object -Property Length -Sum).Sum
    if (-not $totalBytes) { $totalBytes = 1 }
    $copiedBytes = [long]0
    $skippedCount = 0
    $copiedCount = 0

    New-Item -ItemType Directory -Force -Path $DestRoot | Out-Null
    foreach ($entry in $Whitelist) {
        $dstPath = Join-Path $DestRoot $entry.Rel
        $dstParent = Split-Path -Parent $dstPath
        if (-not (Test-Path -LiteralPath $dstParent)) {
            New-Item -ItemType Directory -Force -Path $dstParent | Out-Null
        }

        $srcInfo = Get-Item -LiteralPath $entry.Source
        $needCopy = $true
        if (Test-Path -LiteralPath $dstPath -PathType Leaf) {
            $dstInfo = Get-Item -LiteralPath $dstPath
            if ($dstInfo.Length -eq $srcInfo.Length -and [Math]::Abs(($dstInfo.LastWriteTimeUtc - $srcInfo.LastWriteTimeUtc).TotalSeconds) -lt 2) {
                $needCopy = $false
            }
        }

        if ($needCopy) {
            Copy-FileForce $entry.Source $dstPath
            [System.IO.File]::SetLastWriteTimeUtc($dstPath, $srcInfo.LastWriteTimeUtc)
            $copiedCount++
        } else {
            $skippedCount++
        }

        $copiedBytes += $entry.Length
        $pct = [int][Math]::Min(100, ($copiedBytes * 100.0) / $totalBytes)
        Write-Progress -Activity "Copying clean Fallout 4 base + DLC files" -Status ("{0} / {1} ({2})" -f (Format-GB $copiedBytes), (Format-GB $totalBytes), $entry.Rel) -PercentComplete $pct
    }
    Write-Progress -Activity "Copying clean Fallout 4 base + DLC files" -Completed
    Write-Host ("Copied {0} files, reused {1} matching files ({2})." -f $copiedCount, $skippedCount, (Format-GB $totalBytes)) -ForegroundColor Green
}

function Ensure-DepotDownloader {
    New-Item -ItemType Directory -Force -Path $ToolsDir | Out-Null
    $exe = Join-Path $ToolsDir "DepotDownloader.exe"
    if (Test-Path $exe) { return $exe }

    Write-Host "Downloading DepotDownloader from GitHub..." -ForegroundColor Yellow
    $zip = Join-Path $ToolsDir "DepotDownloader.zip"
    $directUrl = "https://github.com/SteamRE/DepotDownloader/releases/latest/download/DepotDownloader-windows-x64.zip"
    try {
        Invoke-WebRequest -Uri $directUrl -OutFile $zip -UseBasicParsing
    } catch {
        $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/SteamRE/DepotDownloader/releases/latest" -Headers @{ "User-Agent" = "FOLON-Installer" }
        $asset = $rel.assets | Where-Object { $_.name -eq "DepotDownloader-windows-x64.zip" } | Select-Object -First 1
        if (-not $asset) { throw "Could not find DepotDownloader-windows-x64.zip in latest GitHub release." }
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip -UseBasicParsing
    }
    Expand-Archive -Path $zip -DestinationPath $ToolsDir -Force
    Remove-Item $zip -Force
    if (-not (Test-Path $exe)) { throw "DepotDownloader.exe missing after extraction." }
    return $exe
}

function Ensure-Gogdl {
    New-Item -ItemType Directory -Force -Path $ToolsDir | Out-Null
    $exe = Join-Path $ToolsDir "gogdl.exe"
    if (Test-Path $exe) { return $exe }

    Write-Host "Downloading heroic-gogdl from GitHub..." -ForegroundColor Yellow
    $directUrl = "https://github.com/Heroic-Games-Launcher/heroic-gogdl/releases/latest/download/gogdl_windows_x86_64.exe"
    try {
        Invoke-WebRequest -Uri $directUrl -OutFile $exe -UseBasicParsing
    } catch {
        $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/Heroic-Games-Launcher/heroic-gogdl/releases/latest" -Headers @{ "User-Agent" = "FOLON-Installer" }
        $asset = $rel.assets | Where-Object { $_.name -eq "gogdl_windows_x86_64.exe" } | Select-Object -First 1
        if (-not $asset) { throw "Could not find gogdl_windows_x86_64.exe in latest GitHub release." }
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $exe -UseBasicParsing
    }
    if (-not (Test-Path $exe)) { throw "gogdl.exe missing after download." }
    return $exe
}

function Invoke-DepotDowngrade([string]$DestRoot) {
    $dd = Ensure-DepotDownloader
    Write-Host ""
    Write-Host "Steam authentication is needed to fetch the 1.10.163.0 downgrade files for your account." -ForegroundColor Yellow
    Write-Host "DepotDownloader checks SHA-1 hashes of your copied files and only downloads changed files (~3-8 GB)." -ForegroundColor Gray
    Write-Host "  [1] Steam username + password / Steam Guard 2FA (prompts once, remembers token for all depots)"
    Write-Host "  [2] QR Code login via Steam Mobile App"
    $authChoice = Read-Host "Choose Steam login method [1/2] (default 1)"
    $useQr = ($authChoice -eq "2")
    $steamUser = ""
    if (-not $useQr) {
        $steamUser = (Read-Host "Enter your Steam account username").Trim()
        if (-not $steamUser) { throw "Steam username cannot be blank." }
    }

    for ($i = 0; $i -lt $DowngradeManifests.Count; $i++) {
        $m = $DowngradeManifests[$i]
        Write-Host ("[{0}/{1}] Verifying/downgrading Depot {2} ({3})..." -f ($i + 1), $DowngradeManifests.Count, $m.Depot, $m.Name) -ForegroundColor Cyan

        $ddArgs = @("-app", $m.App, "-depot", $m.Depot, "-manifest", $m.Manifest, "-dir", $DestRoot, "-validate", "-remember-password")
        if ($useQr) {
            if ($i -eq 0 -or -not $steamUser) {
                $ddArgs += "-qr"
            } else {
                $ddArgs += @("-username", $steamUser)
            }
        } else {
            $ddArgs += @("-username", $steamUser)
        }

        & $dd @ddArgs
        if ($LASTEXITCODE -ne 0) {
            throw "DepotDownloader failed on depot $($m.Depot) ($($m.Name)) with exit code $LASTEXITCODE."
        }

        if ($useQr -and -not $steamUser) {
            $entered = (Read-Host "Optional: enter your Steam username so remaining depots reuse your saved token without rescanning QR (or press Enter to re-use QR)").Trim()
            if ($entered) { $steamUser = $entered }
        }
    }

    Remove-FileForce (Join-Path $DestRoot "Fallout4.ccc")

    $ver = (Get-Item -LiteralPath (Join-Path $DestRoot "Fallout4.exe")).VersionInfo.FileVersion
    Write-Host ("Downgraded Fallout4.exe version: {0}" -f $ver) -ForegroundColor Green
}

function Resolve-FolonPayloadRoot([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return $null }
    if (Test-Path -LiteralPath (Join-Path $Path "Data\LondonWorldSpace.esm") -PathType Leaf) {
        return $Path
    }
    $nested = Join-Path $Path "Fallout London"
    if (Test-Path -LiteralPath (Join-Path $nested "Data\LondonWorldSpace.esm") -PathType Leaf) {
        return $nested
    }
    $hit = Get-ChildItem -LiteralPath $Path -Filter "LondonWorldSpace.esm" -File -Recurse -Depth 3 -ErrorAction SilentlyContinue |
        Where-Object { $_.Directory.Name -ieq "Data" } |
        Select-Object -First 1
    if ($hit) {
        return $hit.Directory.Parent.FullName
    }
    return $null
}

function Merge-FolonFolder([string]$FolonRoot, [string]$DestRoot, [bool]$MoveFiles) {
    $sameVolume = ([System.IO.Path]::GetPathRoot($FolonRoot) -ieq [System.IO.Path]::GetPathRoot($DestRoot))
    $canMove = ($MoveFiles -and $sameVolume)

    $rootFiles = @(
        "CustomControlMap.txt",
        "f4se_1_10_163.dll",
        "f4se_loader.exe",
        "f4se_readme.txt",
        "f4se_steam_loader.dll",
        "f4se_whatsnew.txt",
        "WinHTTP.dll",
        "xSE PluginPreloader.xml"
    )
    foreach ($name in $rootFiles) {
        $src = Join-Path $FolonRoot $name
        if (Test-Path -LiteralPath $src -PathType Leaf) {
            $dst = Join-Path $DestRoot $name
            if ($canMove) {
                Remove-FileForce $dst
                Move-Item -LiteralPath $src -Destination $dst -Force
                Remove-ReadOnlyAttribute $dst
            } else {
                Copy-FileForce $src $dst
            }
        }
    }

    foreach ($sub in @("Data", "Fallout4")) {
        $srcSub = Join-Path $FolonRoot $sub
        if (-not (Test-Path -LiteralPath $srcSub)) { continue }
        $dstSub = Join-Path $DestRoot $sub
        Write-Host ("Merging Fallout: London '{0}' into destination..." -f $sub) -ForegroundColor Cyan
        if ($canMove) {
            # robocopy /MOVE on same volume transfers cleanly while merging directories
            & robocopy $srcSub $dstSub /E /MOVE /A-:R /R:2 /W:2 /NFL /NDL /NJH /NJS /NP | Out-Null
            if ($LASTEXITCODE -ge 8) { throw "robocopy /MOVE failed for $sub (exit $LASTEXITCODE)" }
        } else {
            & robocopy $srcSub $dstSub /E /A-:R /R:2 /W:2 /NFL /NDL /NJH /NJS /NP | Out-Null
            if ($LASTEXITCODE -ge 8) { throw "robocopy failed for $sub (exit $LASTEXITCODE)" }
        }
    }

    if (-not (Test-Path -LiteralPath (Join-Path $DestRoot "Data\LondonWorldSpace.esm") -PathType Leaf)) {
        throw "Merge failed: Data\LondonWorldSpace.esm missing in $DestRoot"
    }
}

function Install-FolonContent([string]$DestRoot, [string]$ProvidedSource) {
    if ($ProvidedSource) {
        $root = Resolve-FolonPayloadRoot $ProvidedSource
        if (-not $root) { throw "Could not find Data\LondonWorldSpace.esm inside: $ProvidedSource" }
        Merge-FolonFolder -FolonRoot $root -DestRoot $DestRoot -MoveFiles:$false
        return
    }

    Write-Host ""
    Write-Host "Choose how to obtain Fallout: London (~39 GB):" -ForegroundColor Yellow
    Write-Host "  [1] Download automatically from GOG via gogdl (Fallout: London is free on GOG)"
    Write-Host "  [2] Use an already-downloaded Fallout: London folder (e.g. from GOG Galaxy)"
    Write-Host "  [3] Use an offline GOG installer (setup_fallout_london_*.exe)"
    $choice = Read-Host "Select option [1/2/3] (default 1)"
    if (-not $choice) { $choice = "1" }

    $staging = Join-Path $DestRoot "_FOLON_Staging"
    if ($choice -eq "1") {
        $gogdl = Ensure-Gogdl
        $authJson = Join-Path $ToolsDir "gog_auth.json"
        $authUrl = "https://auth.gog.com/auth?client_id=46899977096215655&redirect_uri=https%3A%2F%2Fembed.gog.com%2Fon_login_success%3Forigin%3Dclient&response_type=code&layout=client2"
        Write-Host ""
        Write-Host "Opening GOG login page in your browser..." -ForegroundColor Cyan
        Write-Host "Make sure Fallout: London is claimed (Free) on your GOG account first:" -ForegroundColor Gray
        Write-Host "  https://www.gog.com/en/game/fallout_london" -ForegroundColor Gray
        Write-Host "After signing in at the blank redirect page, copy the entire URL (or the '?code=...' value) and paste it below." -ForegroundColor Gray
        Start-Process $authUrl

        $codeInput = (Read-Host "Paste GOG redirect URL or auth code").Trim()
        if ($codeInput -match 'code=([^&\s]+)') {
            $code = $Matches[1]
        } else {
            $code = $codeInput
        }
        if (-not $code) { throw "No GOG auth code provided." }

        & $gogdl --auth-config-path $authJson auth --code $code
        if ($LASTEXITCODE -ne 0) { throw "gogdl auth failed (exit $LASTEXITCODE)." }

        New-Item -ItemType Directory -Force -Path $staging | Out-Null
        $root = Resolve-FolonPayloadRoot $staging
        if ($root) {
            Write-Host ("Found existing staged Fallout: London files at '{0}'; reusing them." -f $root) -ForegroundColor Green
        } else {
            # Isolate gogdl's manifest cache inside staging so an unrelated/Heroic %APPDATA%\heroic_gogdl manifest never triggers a false "Nothing to do" skip
            $gogdlCfg = Join-Path $staging ".gogdl_cfg"
            $staleManifests = Join-Path $gogdlCfg "heroic_gogdl\manifests"
            if (Test-Path -LiteralPath $staleManifests) {
                Remove-Item -LiteralPath $staleManifests -Recurse -Force -ErrorAction SilentlyContinue
            }
            New-Item -ItemType Directory -Force -Path $gogdlCfg | Out-Null
            $prevGogdlCfg = $env:GOGDL_CONFIG_PATH
            try {
                $env:GOGDL_CONFIG_PATH = $gogdlCfg
                Write-Host "Downloading Fallout: London (1491728574) into staging..." -ForegroundColor Cyan
                & $gogdl --auth-config-path $authJson download 1491728574 --platform windows --path $staging
                if ($LASTEXITCODE -ne 0) { throw "gogdl download failed (exit $LASTEXITCODE)." }
            } finally {
                if ($null -ne $prevGogdlCfg) { $env:GOGDL_CONFIG_PATH = $prevGogdlCfg } else { Remove-Item Env:GOGDL_CONFIG_PATH -ErrorAction SilentlyContinue }
            }
            $root = Resolve-FolonPayloadRoot $staging
        }
        if (-not $root) {
            $entries = @(Get-ChildItem -LiteralPath $staging -Force -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name) -join ", "
            throw ("Downloaded folder did not contain Data\LondonWorldSpace.esm inside {0} (found entries: [{1}]). Confirm Fallout: London (Free) is claimed on your GOG account (https://www.gog.com/en/game/fallout_london)." -f $staging, $entries)
        }
        Merge-FolonFolder -FolonRoot $root -DestRoot $DestRoot -MoveFiles:$true
        Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
        return
    }
    elseif ($choice -eq "2") {
        $folder = (Read-Host "Enter path to existing Fallout: London folder").Trim().Trim('"')
        $root = Resolve-FolonPayloadRoot $folder
        if (-not $root) { throw "Could not find Data\LondonWorldSpace.esm inside: $folder" }
        Merge-FolonFolder -FolonRoot $root -DestRoot $DestRoot -MoveFiles:$false
        return
    }
    elseif ($choice -eq "3") {
        $exePath = (Read-Host "Enter path to setup_fallout_london_*.exe").Trim().Trim('"')
        if (-not (Test-Path -LiteralPath $exePath -PathType Leaf)) { throw "Installer not found: $exePath" }
        New-Item -ItemType Directory -Force -Path $staging | Out-Null
        Write-Host "Extracting offline GOG installer into staging (this may take a few minutes)..." -ForegroundColor Cyan
        $p = Start-Process -FilePath $exePath -ArgumentList @("/DIR=`"$staging`"", "/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART") -Wait -PassThru
        if ($p.ExitCode -ne 0) { throw "Offline GOG installer exited with code $($p.ExitCode)." }
        $root = Resolve-FolonPayloadRoot $staging
        if (-not $root) { throw "Extracted installer did not contain Data\LondonWorldSpace.esm inside $staging" }
        Merge-FolonFolder -FolonRoot $root -DestRoot $DestRoot -MoveFiles:$true
        Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
        return
    }
    else {
        throw "Invalid option selected: $choice"
    }
}

function Set-IniKeyValue([string]$Path, [string]$Section, [string]$Key, [string]$Value) {
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $lines = [System.Collections.Generic.List[string]](Get-Content -LiteralPath $Path -Encoding UTF8)
    $secHeader = "[{0}]" -f $Section
    $secIdx = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i].Trim() -ieq $secHeader) { $secIdx = $i; break }
    }
    if ($secIdx -lt 0) {
        $lines.Add($secHeader)
        $lines.Add(("{0}={1}" -f $Key, $Value))
    } else {
        $updated = $false
        $insertAt = $secIdx + 1
        for ($i = $secIdx + 1; $i -lt $lines.Count; $i++) {
            $t = $lines[$i].Trim()
            if ($t -match '^\[.+\]$') { break }
            $insertAt = $i + 1
            if ($t -match ("^{0}\s*=" -f [regex]::Escape($Key))) {
                $lines[$i] = "{0}={1}" -f $Key, $Value
                $updated = $true
                break
            }
        }
        if (-not $updated) {
            $lines.Insert($insertAt, ("{0}={1}" -f $Key, $Value))
        }
    }
    [System.IO.File]::WriteAllLines($Path, $lines, [System.Text.Encoding]::ASCII)
}

function Get-HostDisplayAndCpu {
    $w = 1920; $h = 1080
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
        if ($b -and $b.Width -ge 800 -and $b.Height -ge 600) {
            $w = [int]$b.Width
            $h = [int]$b.Height
        }
    } catch {}
    $threads = [Math]::Max(4, [Math]::Min(12, [Environment]::ProcessorCount))
    return @{ Width = $w; Height = $h; Threads = $threads }
}

function Update-HardwarePrefs([string]$PrefsPath, $HostInfo) {
    if (-not (Test-Path -LiteralPath $PrefsPath)) { return }
    Set-IniKeyValue $PrefsPath "Display" "iSize W" ([string]$HostInfo.Width)
    Set-IniKeyValue $PrefsPath "Display" "iSize H" ([string]$HostInfo.Height)
    Set-IniKeyValue $PrefsPath "Display" "bFull Screen" "0"
    Set-IniKeyValue $PrefsPath "Display" "bBorderless" "1"
    Set-IniKeyValue $PrefsPath "Display" "bMaximizeWindow" "0"
    Set-IniKeyValue $PrefsPath "General" "iNumHWThreads" ([string]$HostInfo.Threads)
}

function Test-VcRedistX64([switch]$PromptInstall) {
    $dll = Join-Path $env:SystemRoot "System32\VCRUNTIME140_1.dll"
    if (Test-Path -LiteralPath $dll) {
        Write-Host "VC++ 2015-2022 x64 runtime : OK (VCRUNTIME140_1.dll present)" -ForegroundColor Green
        return $true
    }
    Write-Warning "Missing VCRUNTIME140_1.dll (Visual C++ 2015-2022 x64 Redistributable). F4SE plugins require it to load."
    if (-not $PromptInstall) { return $false }

    $ans = Read-Host "Download and install official Microsoft VC++ x64 Redistributable now? [Y/n]"
    if ($ans -match '^[Nn]') { return $false }

    $vcExe = Join-Path $ToolsDir "vc_redist.x64.exe"
    New-Item -ItemType Directory -Force -Path $ToolsDir | Out-Null
    Write-Host "Downloading vc_redist.x64.exe..." -ForegroundColor Yellow
    Invoke-WebRequest -Uri "https://aka.ms/vs/17/release/vc_redist.x64.exe" -OutFile $vcExe -UseBasicParsing
    $p = Start-Process -FilePath $vcExe -ArgumentList @("/install", "/quiet", "/norestart") -Wait -PassThru
    Remove-Item -LiteralPath $vcExe -Force -ErrorAction SilentlyContinue
    if ($p.ExitCode -ne 0 -and $p.ExitCode -ne 3010) {
        throw "vc_redist.x64.exe failed with exit code $($p.ExitCode)."
    }
    Write-Host "Installed Microsoft VC++ 2015-2022 x64 Redistributable." -ForegroundColor Green
    return $true
}

$BugfixDllHashes = @{
    "FixCanResumeStack.dll" = "01D3810370023CA79D8BB169AD77826041AFE16E1BAEDAF8EBFB3EA4EE19A43B"
    "HangRescue.dll"        = "9C877EA50CD0A3977C9FA110A7899880CFA94C5CD654F817397571A64EFFF060"
}

$DxvkVersion       = "2.4.1"
$DxvkArchiveUrl    = "https://github.com/doitsujin/dxvk/releases/download/v2.4.1/dxvk-2.4.1.tar.gz"
$DxvkArchiveSha256 = "7B23DB4E1386B5D9A3EC0D83DAA8B06096B758639185C11A673373A5AE478D54"
$DxvkDllHashes = @{
    "d3d11.dll" = "6E3D71A0556FD26C463A494DC3146D9D19000A78E5BD1DAAA34FD930BE8A7926"
    "dxgi.dll"  = "BBFA787995C5B2506320E8F7ECC98803531AB095B36AD770E860AA9EA215DD6F"
}

function Get-HostGpuInfo {
    $adapters = New-Object System.Collections.Generic.List[string]
    $hasAmd = $false
    $hasNvidia = $false
    $hasIntel = $false

    if ($TestGpuVendor) {
        foreach ($tok in ($TestGpuVendor -split '[+,;\s]+' | Where-Object { $_ })) {
            $adapters.Add($tok)
            if ($tok -imatch 'AMD|Radeon|1002') { $hasAmd = $true }
            if ($tok -imatch 'NVIDIA|GeForce|10DE') { $hasNvidia = $true }
            if ($tok -imatch 'Intel|Arc|8086') { $hasIntel = $true }
        }
    } else {
        try {
            $gpus = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop)
            foreach ($g in $gpus) {
                $desc = (@($g.Name, $g.AdapterCompatibility, $g.PNPDeviceID) | Where-Object { $_ }) -join " "
                if ($g.Name) { $adapters.Add($g.Name) }
                if ($desc -imatch 'VEN_1002|\bAMD\b|Radeon|Advanced Micro Devices') { $hasAmd = $true }
                if ($desc -imatch 'VEN_10DE|NVIDIA|GeForce') { $hasNvidia = $true }
                if ($desc -imatch 'VEN_8086|\bIntel\b|Arc|Iris|UHD Graphics') { $hasIntel = $true }
            }
        } catch {}
    }

    return [PSCustomObject]@{
        Adapters        = ($adapters -join ", ")
        HasAmd          = $hasAmd
        HasNvidia       = $hasNvidia
        HasIntel        = $hasIntel
        AutoInstallDxvk = ($hasAmd -and -not $hasNvidia)
    }
}

function Test-Sha256Match([string]$Path, [string]$ExpectedHash) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    return ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ieq $ExpectedHash)
}

function Ensure-BugfixDlls([string]$PluginsDir) {
    $names = @("FixCanResumeStack.dll", "HangRescue.dll")
    $cacheDir = Join-Path $ToolsDir "bugfix_dlls"

    # 1. Local dev/repo payload or verified cache
    $allInPayload = $true
    foreach ($n in $names) {
        if (-not (Test-Sha256Match (Join-Path $PayloadDir $n) $BugfixDllHashes[$n])) { $allInPayload = $false; break }
    }
    if ($allInPayload) {
        foreach ($n in $names) { Copy-FileForce (Join-Path $PayloadDir $n) (Join-Path $PluginsDir $n) }
        return
    }

    $allInCache = $true
    foreach ($n in $names) {
        if (-not (Test-Sha256Match (Join-Path $cacheDir $n) $BugfixDllHashes[$n])) { $allInCache = $false; break }
    }
    if ($allInCache) {
        foreach ($n in $names) { Copy-FileForce (Join-Path $cacheDir $n) (Join-Path $PluginsDir $n) }
        return
    }

    # 2. Provided/local archive or GitHub Release download (keeps main Nexus zip PE-free)
    New-Item -ItemType Directory -Force -Path $cacheDir | Out-Null
    $zipCandidates = @()
    if ($BugfixArchivePath) { $zipCandidates += $BugfixArchivePath }
    $zipCandidates += @(
        (Join-Path $PayloadDir "FOLON_Bugfix_DLLs.zip"),
        (Join-Path $ToolsDir "FOLON_Bugfix_DLLs.zip"),
        (Join-Path $ScriptRoot "dist\FOLON_Bugfix_DLLs.zip")
    )
    $localZip = $zipCandidates | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) } | Select-Object -First 1
    $cleanupZip = $false
    if (-not $localZip) {
        $localZip = Join-Path $cacheDir "FOLON_Bugfix_DLLs.zip"
        $cleanupZip = $true
        $dlUrl = "https://github.com/haa-gg/fallout-london-installer/releases/latest/download/FOLON_Bugfix_DLLs.zip"
        try {
            $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/haa-gg/fallout-london-installer/releases/latest" -TimeoutSec 20
            $asset = $rel.assets | Where-Object { $_.name -eq "FOLON_Bugfix_DLLs.zip" } | Select-Object -First 1
            if ($asset) { $dlUrl = $asset.browser_download_url }
        } catch {}
        Write-Host "Downloading verified Community Bugfix DLLs from GitHub Releases..." -ForegroundColor Yellow
        Invoke-WebRequest -Uri $dlUrl -OutFile $localZip -UseBasicParsing
    }

    Expand-Archive -LiteralPath $localZip -DestinationPath $cacheDir -Force
    if ($cleanupZip) { Remove-Item -LiteralPath $localZip -Force -ErrorAction SilentlyContinue }

    foreach ($n in $names) {
        $extracted = Join-Path $cacheDir $n
        if (-not (Test-Sha256Match $extracted $BugfixDllHashes[$n])) {
            throw ("SHA-256 verification failed for downloaded bugfix DLL: {0}" -f $n)
        }
        Copy-FileForce $extracted (Join-Path $PluginsDir $n)
    }
}

function Get-DxvkBinaryPair {
    $names = @("d3d11.dll", "dxgi.dll")
    $cacheDir = Join-Path $ToolsDir ("dxvk-{0}" -f $DxvkVersion)
    $isCustomTestArchive = [bool]($TestProfileRoot -and $DxvkArchivePath)

    if (-not $DxvkArchivePath) {
        $allCached = $true
        foreach ($n in $names) {
            if (-not (Test-Sha256Match (Join-Path $cacheDir $n) $DxvkDllHashes[$n])) { $allCached = $false; break }
        }
        if ($allCached) {
            return @{
                "d3d11.dll" = (Join-Path $cacheDir "d3d11.dll")
                "dxgi.dll"  = (Join-Path $cacheDir "dxgi.dll")
                TempRoot    = $null
            }
        }
    }

    New-Item -ItemType Directory -Force -Path $cacheDir | Out-Null
    $archiveName = ("dxvk-{0}.tar.gz" -f $DxvkVersion)
    $archivePath = $null
    $cleanupArchive = $false

    if ($DxvkArchivePath) {
        if (-not (Test-Path -LiteralPath $DxvkArchivePath -PathType Leaf)) {
            throw ("Specified DXVK archive not found: {0}" -f $DxvkArchivePath)
        }
        $archivePath = $DxvkArchivePath
    } else {
        $localArchive = @(
            (Join-Path $PayloadDir $archiveName),
            (Join-Path $ToolsDir $archiveName),
            (Join-Path $ScriptRoot ("dist\{0}" -f $archiveName))
        ) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1

        if ($localArchive) {
            $archivePath = $localArchive
        } else {
            $archivePath = Join-Path $cacheDir $archiveName
            $cleanupArchive = $true
            Write-Host ("Downloading DXVK v{0} (AMD GPU Bink video crash fix) from GitHub..." -f $DxvkVersion) -ForegroundColor Yellow
            $prevProg = $ProgressPreference
            try {
                $ProgressPreference = 'SilentlyContinue'
                Invoke-WebRequest -Uri $DxvkArchiveUrl -OutFile $archivePath -UseBasicParsing
            } finally {
                $ProgressPreference = $prevProg
            }
        }
    }

    $extractTmp = Join-Path ([System.IO.Path]::GetTempPath()) ("folon_dxvk_" + [guid]::NewGuid().ToString("N"))
    try {
        if (-not $isCustomTestArchive -and -not (Test-Sha256Match $archivePath $DxvkArchiveSha256)) {
            throw ("SHA-256 verification failed for DXVK archive: {0}" -f $archivePath)
        }

        $tarCmd = Get-Command tar.exe -ErrorAction SilentlyContinue
        if (-not $tarCmd) {
            throw "Windows tar.exe not found; cannot extract dxvk-2.4.1.tar.gz automatically."
        }
        New-Item -ItemType Directory -Force -Path $extractTmp | Out-Null
        & $tarCmd.Source -xzf $archivePath -C $extractTmp
        if ($LASTEXITCODE -ne 0) {
            throw ("tar.exe failed extracting DXVK archive (exit {0})." -f $LASTEXITCODE)
        }

        $x64D3d11 = Get-ChildItem -LiteralPath $extractTmp -Recurse -File -Filter "d3d11.dll" | Where-Object { $_.Directory.Name -ieq "x64" } | Select-Object -First 1
        $x64Dxgi  = Get-ChildItem -LiteralPath $extractTmp -Recurse -File -Filter "dxgi.dll"  | Where-Object { $_.Directory.Name -ieq "x64" } | Select-Object -First 1
        if (-not $x64D3d11 -or -not $x64Dxgi) {
            throw "Could not find x64\d3d11.dll and x64\dxgi.dll inside DXVK archive."
        }

        if (-not $isCustomTestArchive) {
            if (-not (Test-Sha256Match $x64D3d11.FullName $DxvkDllHashes["d3d11.dll"])) {
                throw "SHA-256 verification failed for extracted DXVK x64\d3d11.dll."
            }
            if (-not (Test-Sha256Match $x64Dxgi.FullName $DxvkDllHashes["dxgi.dll"])) {
                throw "SHA-256 verification failed for extracted DXVK x64\dxgi.dll."
            }
            Copy-FileForce $x64D3d11.FullName (Join-Path $cacheDir "d3d11.dll")
            Copy-FileForce $x64Dxgi.FullName  (Join-Path $cacheDir "dxgi.dll")
            Remove-Item -LiteralPath $extractTmp -Recurse -Force -ErrorAction SilentlyContinue
            return @{
                "d3d11.dll" = (Join-Path $cacheDir "d3d11.dll")
                "dxgi.dll"  = (Join-Path $cacheDir "dxgi.dll")
                TempRoot    = $null
            }
        }

        return @{
            "d3d11.dll" = $x64D3d11.FullName
            "dxgi.dll"  = $x64Dxgi.FullName
            TempRoot    = $extractTmp
        }
    } catch {
        Remove-Item -LiteralPath $extractTmp -Recurse -Force -ErrorAction SilentlyContinue
        throw
    } finally {
        if ($cleanupArchive) { Remove-Item -LiteralPath $archivePath -Force -ErrorAction SilentlyContinue }
    }
}

function Install-DxvkAmdFix([string]$DestRoot) {
    $bins = Get-DxvkBinaryPair
    try {
        $srcD3d11 = $bins["d3d11.dll"]
        $srcDxgi  = $bins["dxgi.dll"]
        $srcD3d11Hash = (Get-FileHash -LiteralPath $srcD3d11 -Algorithm SHA256).Hash
        $srcDxgiHash  = (Get-FileHash -LiteralPath $srcDxgi  -Algorithm SHA256).Hash

        $dstD3d11 = Join-Path $DestRoot "d3d11.dll"
        $dstDxgi  = Join-Path $DestRoot "dxgi.dll"
        $enbIni   = Join-Path $DestRoot "enblocal.ini"
        $proxyMode = $false
        $d3d11Skipped = $false

        if ((Test-Path -LiteralPath $dstD3d11 -PathType Leaf) -and -not (Test-Sha256Match $dstD3d11 $srcD3d11Hash)) {
            if (Test-Path -LiteralPath $enbIni -PathType Leaf) {
                $dstDxvkProxy = Join-Path $DestRoot "dxvk.dll"
                Copy-FileForce $srcD3d11 $dstDxvkProxy
                Set-IniKeyValue $enbIni "PROXY" "EnableProxyLibrary" "true"
                Set-IniKeyValue $enbIni "PROXY" "InitProxyFunctions" "true"
                Set-IniKeyValue $enbIni "PROXY" "ProxyLibrary" "dxvk.dll"
                $proxyMode = $true
                Write-Host "Existing d3d11.dll (ENB) detected: installed DXVK as dxvk.dll and enabled [PROXY] in enblocal.ini." -ForegroundColor Yellow
            } else {
                $d3d11Skipped = $true
                Write-Warning "Existing custom d3d11.dll detected in game folder (without enblocal.ini); skipping DXVK d3d11.dll overwrite."
            }
        } else {
            Copy-FileForce $srcD3d11 $dstD3d11
        }

        if ((Test-Path -LiteralPath $dstDxgi -PathType Leaf) -and -not (Test-Sha256Match $dstDxgi $srcDxgiHash)) {
            Write-Warning "Existing custom dxgi.dll detected in game folder; skipping DXVK dxgi.dll overwrite."
        } else {
            Copy-FileForce $srcDxgi $dstDxgi
        }

        if (-not $d3d11Skipped) {
            $modeNote = if ($proxyMode) { "dxvk.dll proxy + dxgi.dll" } else { "d3d11.dll + dxgi.dll" }
            Write-Host ("Installed DXVK v{0} ({1}) for AMD GPU New Game/Metro Bink video stability." -f $DxvkVersion, $modeNote) -ForegroundColor Green
            Write-Host "  Tip: DXVK uses Borderless mode (configured). If videos still freeze, disable Steam/RTSS/OBS overlays." -ForegroundColor Gray
        }
        return [PSCustomObject]@{ Installed = (-not $d3d11Skipped); ProxyMode = $proxyMode }
    } finally {
        if ($bins.TempRoot) {
            Remove-Item -LiteralPath $bins.TempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Ensure-LauncherExe([string]$DestRoot) {
    $outExe = Join-Path $DestRoot "LaunchFalloutLondon.exe"
    $prebuilt = Join-Path $PayloadDir "LaunchFalloutLondon.exe"
    if (Test-Path -LiteralPath $prebuilt -PathType Leaf) {
        Copy-FileForce $prebuilt $outExe
        return
    }
    $csPath = Join-Path $PayloadDir "LaunchFalloutLondon.cs"
    if (-not (Test-Path -LiteralPath $csPath -PathType Leaf)) {
        throw "Neither LaunchFalloutLondon.exe nor LaunchFalloutLondon.cs found in payload."
    }
    $csc = @(
        (Join-Path $env:WINDIR "Microsoft.NET\Framework64\v4.0.30319\csc.exe"),
        (Join-Path $env:WINDIR "Microsoft.NET\Framework\v4.0.30319\csc.exe")
    ) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
    if (-not $csc) {
        throw ".NET Framework 4.x csc.exe compiler not found; cannot build LaunchFalloutLondon.exe from source."
    }
    Remove-FileForce $outExe
    $ico = Join-Path $AssetsDir "Fallout4_london_icon.ico"
    $cscArgs = @("/nologo", "/target:winexe", "/optimize+", "/reference:System.Windows.Forms.dll", ("/out:{0}" -f $outExe))
    if (Test-Path -LiteralPath $ico -PathType Leaf) {
        $cscArgs += ("/win32icon:{0}" -f $ico)
    }
    $cscArgs += $csPath
    Write-Host "Compiling LaunchFalloutLondon.exe locally from readable C# source..." -ForegroundColor Cyan
    & $csc @cscArgs
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $outExe -PathType Leaf)) {
        throw "Failed to compile LaunchFalloutLondon.exe locally (csc exit $LASTEXITCODE)."
    }
}

function Install-OverlayAndProfiles([string]$DestRoot, [bool]$IncludeBugfixes = $true, [bool]$IncludeDxvk = $false) {
    $f4sePlugins = Join-Path $DestRoot "Data\F4SE\Plugins"
    New-Item -ItemType Directory -Force -Path $f4sePlugins | Out-Null

    if ($IncludeBugfixes) {
        Ensure-BugfixDlls -PluginsDir $f4sePlugins

        $patchSrc = Join-Path $PayloadDir "bugfix_patch"
        if (Test-Path -LiteralPath (Join-Path $patchSrc "FOLON_QuestBugfixes.esp") -PathType Leaf) {
            Copy-FileForce (Join-Path $patchSrc "FOLON_QuestBugfixes.esp") (Join-Path $DestRoot "Data\FOLON_QuestBugfixes.esp")
            $scriptsDst = Join-Path $DestRoot "Data\Scripts\FOLON_QuestBugfixes"
            $sourceDst  = Join-Path $DestRoot "Data\Scripts\Source\User\FOLON_QuestBugfixes"
            New-Item -ItemType Directory -Force -Path $scriptsDst | Out-Null
            New-Item -ItemType Directory -Force -Path $sourceDst  | Out-Null
            Copy-FileForce (Join-Path $patchSrc "Scripts\FOLON_QuestBugfixes\BugfixMonitor.pex") (Join-Path $scriptsDst "BugfixMonitor.pex")
            Copy-FileForce (Join-Path $patchSrc "Scripts\Source\User\FOLON_QuestBugfixes\BugfixMonitor.psc") (Join-Path $sourceDst "BugfixMonitor.psc")
        }
    }
    Copy-FileForce (Join-Path $PayloadDir "ini\x-cell.toml") (Join-Path $f4sePlugins "x-cell.toml")
    Copy-FileForce (Join-Path $PayloadDir "ini\HighFPSPhysicsFix.ini") (Join-Path $f4sePlugins "HighFPSPhysicsFix.ini")
    Ensure-LauncherExe -DestRoot $DestRoot
    Copy-FileForce (Join-Path $AssetsDir  "Fallout4_london_icon.ico") (Join-Path $DestRoot "Fallout4_london_icon.ico")

    [System.IO.File]::WriteAllText((Join-Path $DestRoot "steam_appid.txt"), "377160", [System.Text.Encoding]::ASCII)
    Remove-FileForce (Join-Path $DestRoot "Fallout4.ccc")

    $myGamesBase = if ($TestProfileRoot) { Join-Path $TestProfileRoot "MyGames" } else { Join-Path ([Environment]::GetFolderPath("MyDocuments")) "My Games" }
    $localBase   = if ($TestProfileRoot) { Join-Path $TestProfileRoot "LocalApp" } else { $env:LOCALAPPDATA }

    $myGamesLondon = Join-Path $myGamesBase "Fallout4_London"
    $localLondon   = Join-Path $localBase "Fallout4_London"
    New-Item -ItemType Directory -Force -Path $myGamesLondon | Out-Null
    New-Item -ItemType Directory -Force -Path $localLondon | Out-Null

    $docIni   = Join-Path $myGamesLondon "Fallout4.ini"
    $docPrefs = Join-Path $myGamesLondon "Fallout4Prefs.ini"
    if ($ForceConfig -or -not (Test-Path -LiteralPath $docIni)) {
        Copy-FileForce (Join-Path $PayloadDir "ini\Fallout4.ini") $docIni
    }
    if ($ForceConfig -or -not (Test-Path -LiteralPath $docPrefs)) {
        Copy-FileForce (Join-Path $PayloadDir "ini\Fallout4Prefs.ini") $docPrefs
    }

    $hostInfo = Get-HostDisplayAndCpu
    Update-HardwarePrefs -PrefsPath $docPrefs -HostInfo $hostInfo
    Update-HardwarePrefs -PrefsPath (Join-Path $DestRoot "Fallout4\Fallout4Prefs.ini") -HostInfo $hostInfo

    if ($IncludeDxvk) {
        foreach ($prefPath in @($docPrefs, (Join-Path $DestRoot "Fallout4\Fallout4Prefs.ini"))) {
            if (Test-Path -LiteralPath $prefPath -PathType Leaf) {
                Set-IniKeyValue $prefPath "NVFlex" "bNVFlexEnable" "0"
                Set-IniKeyValue $prefPath "NVFlex" "bNVFlexDrawDebris" "0"
                Set-IniKeyValue $prefPath "NVFlex" "bNVFlexInstanceDebris" "0"
            }
        }
        $null = Install-DxvkAmdFix -DestRoot $DestRoot
    }

    $pluginsContent = "# This file is used by Fallout4 to keep track of your downloaded content.`r`n# Please do not modify this file.`r`n*LondonWorldSpace.esm`r`n*LondonWorldSpace-DLCBlock.esp`r`n"
    if ($IncludeBugfixes -and (Test-Path -LiteralPath (Join-Path $DestRoot "Data\FOLON_QuestBugfixes.esp") -PathType Leaf)) {
        $pluginsContent += "*FOLON_QuestBugfixes.esp`r`n"
    }
    $dlcListContent = "DLCCoast.esm`r`nDLCNukaWorld.esm`r`nDLCRobot.esm`r`nDLCworkshop01.esm`r`nDLCworkshop02.esm`r`nDLCworkshop03.esm`r`nLondonWorldSpace.esm`r`n"
    [System.IO.File]::WriteAllText((Join-Path $localLondon "Plugins.txt"), $pluginsContent, [System.Text.Encoding]::ASCII)
    [System.IO.File]::WriteAllText((Join-Path $localLondon "DLCList.txt"), $dlcListContent, [System.Text.Encoding]::ASCII)

    $patchParts = @()
    if ($IncludeBugfixes) { $patchParts += "FixCanResumeStack.dll, HangRescue.dll, FOLON_QuestBugfixes.esp" } else { $patchParts += "optional bugfixes skipped" }
    if ($IncludeDxvk) { $patchParts += ("DXVK v{0} (AMD video fix)" -f $DxvkVersion) }
    Write-Host ("Configured {0}x{1} borderless ({2} threads), {3}, and isolated profiles." -f $hostInfo.Width, $hostInfo.Height, $hostInfo.Threads, ($patchParts -join ", ")) -ForegroundColor Green
}

function Test-FolonInstallIntegrity([string]$DestRoot, [bool]$IncludeBugfixes = $true, [bool]$IncludeDxvk = $false) {
    $requiredPaths = @(
        "Fallout4.exe",
        "f4se_loader.exe",
        "f4se_1_10_163.dll",
        "LaunchFalloutLondon.exe",
        "steam_appid.txt",
        "Data\Fallout4.esm",
        "Data\LondonWorldSpace.esm",
        "Data\LondonWorldSpace-DLCBlock.esp",
        "Data\F4SE\Plugins\HighFPSPhysicsFix.ini",
        "Data\F4SE\Plugins\x-cell.toml"
    )
    if ($IncludeBugfixes) {
        $requiredPaths += @(
            "Data\F4SE\Plugins\FixCanResumeStack.dll",
            "Data\F4SE\Plugins\HangRescue.dll",
            "Data\FOLON_QuestBugfixes.esp",
            "Data\Scripts\FOLON_QuestBugfixes\BugfixMonitor.pex"
        )
    }
    if ($IncludeDxvk) {
        $requiredPaths += "dxgi.dll"
        if (Test-Path -LiteralPath (Join-Path $DestRoot "enblocal.ini") -PathType Leaf) {
            $requiredPaths += "dxvk.dll"
        } else {
            $requiredPaths += "d3d11.dll"
        }
    }
    $missing = @()
    foreach ($rel in $requiredPaths) {
        if (-not (Test-Path -LiteralPath (Join-Path $DestRoot $rel))) {
            $missing += $rel
        }
    }
    if ($missing.Count -gt 0) {
        throw ("Post-install verification failed; missing files: {0}" -f ($missing -join ", "))
    }
    if (Test-Path -LiteralPath (Join-Path $DestRoot "Fallout4.ccc")) {
        throw "Post-install verification failed: unexpected Fallout4.ccc found in isolated directory."
    }
    $ver = (Get-Item -LiteralPath (Join-Path $DestRoot "Fallout4.exe")).VersionInfo.FileVersion
    if ($ver -notlike "1.10.163*") {
        Write-Warning ("Expected Fallout4.exe 1.10.163.0, found '{0}'." -f $ver)
    } else {
        Write-Host ("Integrity check passed (Fallout4.exe {0}, F4SE, FOLON, HangRescue, FixCanResumeStack verified)." -f $ver) -ForegroundColor Green
    }
}

$VdfHelperSource = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

namespace FolonInstaller
{
    public class VdfNode
    {
        public string Key;
        public byte Type; // 0x00=Map, 0x01=String, 0x02=UInt32
        public string StrValue;
        public uint UIntValue;
        public List<VdfNode> Children;
    }

    public static class SteamShortcuts
    {
        public static uint ComputeAppId(string quotedExe, string appName)
        {
            byte[] input = Encoding.UTF8.GetBytes(quotedExe + appName);
            uint crc = 0xFFFFFFFFu;
            for (int i = 0; i < input.Length; i++)
            {
                crc ^= input[i];
                for (int j = 0; j < 8; j++)
                {
                    if ((crc & 1u) != 0)
                        crc = (crc >> 1) ^ 0xEDB88320u;
                    else
                        crc >>= 1;
                }
            }
            crc ^= 0xFFFFFFFFu;
            return crc | 0x80000000u;
        }

        private static string ReadCStr(BinaryReader br)
        {
            List<byte> buf = new List<byte>();
            while (br.BaseStream.Position < br.BaseStream.Length)
            {
                byte b = br.ReadByte();
                if (b == 0) break;
                buf.Add(b);
            }
            return Encoding.UTF8.GetString(buf.ToArray());
        }

        private static List<VdfNode> ReadMap(BinaryReader br)
        {
            List<VdfNode> list = new List<VdfNode>();
            while (br.BaseStream.Position < br.BaseStream.Length)
            {
                byte t = br.ReadByte();
                if (t == 0x08) break;
                string k = ReadCStr(br);
                VdfNode node = new VdfNode { Key = k, Type = t };
                if (t == 0x00)
                {
                    node.Children = ReadMap(br);
                }
                else if (t == 0x01)
                {
                    node.StrValue = ReadCStr(br);
                }
                else if (t == 0x02)
                {
                    node.UIntValue = br.ReadUInt32();
                }
                else
                {
                    throw new InvalidDataException("Unsupported VDF type byte: " + t);
                }
                list.Add(node);
            }
            return list;
        }

        private static void WriteCStr(BinaryWriter bw, string s)
        {
            byte[] b = Encoding.UTF8.GetBytes(s ?? "");
            bw.Write(b);
            bw.Write((byte)0);
        }

        private static void WriteMap(BinaryWriter bw, List<VdfNode> nodes)
        {
            foreach (VdfNode n in nodes)
            {
                bw.Write(n.Type);
                WriteCStr(bw, n.Key);
                if (n.Type == 0x00)
                {
                    WriteMap(bw, n.Children ?? new List<VdfNode>());
                }
                else if (n.Type == 0x01)
                {
                    WriteCStr(bw, n.StrValue);
                }
                else if (n.Type == 0x02)
                {
                    bw.Write(n.UIntValue);
                }
            }
            bw.Write((byte)0x08);
        }

        private static VdfNode StrNode(string k, string v)
        {
            return new VdfNode { Key = k, Type = 0x01, StrValue = v ?? "" };
        }

        private static VdfNode IntNode(string k, uint v)
        {
            return new VdfNode { Key = k, Type = 0x02, UIntValue = v };
        }

        public static uint UpsertShortcut(string vdfPath, string appName, string exePath, string startDir, string iconPath)
        {
            List<VdfNode> root;
            if (File.Exists(vdfPath) && new FileInfo(vdfPath).Length > 0)
            {
                using (FileStream fs = File.OpenRead(vdfPath))
                using (BinaryReader br = new BinaryReader(fs))
                {
                    root = ReadMap(br);
                }
            }
            else
            {
                root = new List<VdfNode>
                {
                    new VdfNode { Key = "shortcuts", Type = 0x00, Children = new List<VdfNode>() }
                };
            }

            VdfNode shortcutsNode = null;
            foreach (VdfNode n in root)
            {
                if (string.Equals(n.Key, "shortcuts", StringComparison.OrdinalIgnoreCase) && n.Type == 0x00)
                {
                    shortcutsNode = n;
                    break;
                }
            }
            if (shortcutsNode == null)
            {
                shortcutsNode = new VdfNode { Key = "shortcuts", Type = 0x00, Children = new List<VdfNode>() };
                root.Add(shortcutsNode);
            }

            string quotedExe = "\"" + exePath.Trim('"') + "\"";
            string quotedDir = "\"" + startDir.Trim('"') + "\"";
            uint appId = ComputeAppId(quotedExe, appName);

            List<VdfNode> entryFields = new List<VdfNode>
            {
                IntNode("appid", appId),
                StrNode("AppName", appName),
                StrNode("Exe", quotedExe),
                StrNode("StartDir", quotedDir),
                StrNode("icon", iconPath),
                StrNode("ShortcutPath", ""),
                StrNode("LaunchOptions", ""),
                IntNode("IsHidden", 0),
                IntNode("AllowDesktopConfig", 1),
                IntNode("AllowOverlay", 1),
                IntNode("OpenVR", 0),
                IntNode("Devkit", 0),
                StrNode("DevkitGameID", ""),
                IntNode("DevkitOverrideAppID", 0),
                IntNode("LastPlayTime", 0),
                StrNode("FlatpakAppID", ""),
                StrNode("sortas", ""),
                new VdfNode { Key = "tags", Type = 0x00, Children = new List<VdfNode>() }
            };

            VdfNode existing = null;
            int maxIdx = -1;
            foreach (VdfNode item in shortcutsNode.Children)
            {
                int idx;
                if (int.TryParse(item.Key, out idx) && idx > maxIdx) maxIdx = idx;
                if (item.Children == null) continue;
                foreach (VdfNode f in item.Children)
                {
                    if ((string.Equals(f.Key, "AppName", StringComparison.OrdinalIgnoreCase) && string.Equals(f.StrValue, appName, StringComparison.OrdinalIgnoreCase)) ||
                        (string.Equals(f.Key, "Exe", StringComparison.OrdinalIgnoreCase) && f.StrValue != null && f.StrValue.IndexOf("LaunchFalloutLondon.exe", StringComparison.OrdinalIgnoreCase) >= 0))
                    {
                        existing = item;
                        break;
                    }
                }
            }

            if (existing != null)
            {
                existing.Children = entryFields;
            }
            else
            {
                shortcutsNode.Children.Add(new VdfNode
                {
                    Key = (maxIdx + 1).ToString(),
                    Type = 0x00,
                    Children = entryFields
                });
            }

            Directory.CreateDirectory(Path.GetDirectoryName(vdfPath));
            using (FileStream fs = File.Create(vdfPath))
            using (BinaryWriter bw = new BinaryWriter(fs))
            {
                WriteMap(bw, root);
            }
            return appId;
        }
    }
}
'@

function Register-SteamNonSteamShortcut([string]$SteamRoot, [string]$DestRoot, [string]$OverrideUserDataDir) {
    Add-Type -TypeDefinition $VdfHelperSource -Language CSharp

    $userDirs = New-Object System.Collections.Generic.List[System.IO.DirectoryInfo]
    if ($OverrideUserDataDir) {
        if (Test-Path -LiteralPath $OverrideUserDataDir) {
            $userDirs.Add((Get-Item -LiteralPath $OverrideUserDataDir))
        }
    }
    elseif ($SteamRoot) {
        $userdata = Join-Path $SteamRoot "userdata"
        if (Test-Path -LiteralPath $userdata) {
            foreach ($d in (Get-ChildItem -LiteralPath $userdata -Directory)) {
                if ($d.Name -match '^\d+$' -and $d.Name -ne "0") {
                    $userDirs.Add($d)
                }
            }
        }
    }

    if ($userDirs.Count -eq 0) {
        Write-Warning "No Steam userdata account directory found; skipping Steam shortcut registration."
        return $null
    }

    $targetUserDir = $userDirs | Sort-Object {
        $s = Join-Path $_.FullName "config\shortcuts.vdf"
        if (Test-Path -LiteralPath $s -PathType Leaf) { (Get-Item -LiteralPath $s).LastWriteTimeUtc } else { $_.LastWriteTimeUtc }
    } -Descending | Select-Object -First 1

    $configDir = Join-Path $targetUserDir.FullName "config"
    $vdfPath   = Join-Path $configDir "shortcuts.vdf"
    $gridDir   = Join-Path $configDir "grid"
    New-Item -ItemType Directory -Force -Path $configDir | Out-Null
    New-Item -ItemType Directory -Force -Path $gridDir | Out-Null

    $didShutdownSteam = $false
    if (-not $OverrideUserDataDir -and -not $TestSteamRoot -and $SteamRoot) {
        $steamProc = Get-Process -Name "steam" -ErrorAction SilentlyContinue
        if ($steamProc) {
            Write-Host "Steam is running; closing Steam temporarily so it doesn't overwrite shortcuts.vdf on exit..." -ForegroundColor Yellow
            $steamExe = Join-Path $SteamRoot "steam.exe"
            if (Test-Path -LiteralPath $steamExe -PathType Leaf) {
                & $steamExe -shutdown
                for ($w = 0; $w -lt 30; $w++) {
                    if (-not (Get-Process -Name "steam" -ErrorAction SilentlyContinue)) {
                        $didShutdownSteam = $true
                        break
                    }
                    Start-Sleep -Milliseconds 500
                }
                if (-not $didShutdownSteam) {
                    Write-Warning "Steam did not exit within 15s; please restart Steam manually after setup so shortcuts.vdf isn't overwritten."
                }
            }
        }
    }

    if (Test-Path -LiteralPath $vdfPath -PathType Leaf) {
        $bak = "{0}.bak.{1}" -f $vdfPath, (Get-Date -Format "yyyyMMddHHmmss")
        Copy-FileForce $vdfPath $bak
    }

    $exePath  = Join-Path $DestRoot "LaunchFalloutLondon.exe"
    $iconPath = Join-Path $DestRoot "Fallout4_london_icon.ico"
    $appId = [FolonInstaller.SteamShortcuts]::UpsertShortcut($vdfPath, "Fallout: London", $exePath, $DestRoot, $iconPath)

    Copy-FileForce (Join-Path $AssetsDir "steam_grid_portrait.png") (Join-Path $gridDir ("{0}p.png" -f $appId))
    Copy-FileForce (Join-Path $AssetsDir "steam_grid_wide.png")     (Join-Path $gridDir ("{0}.png" -f $appId))
    Copy-FileForce (Join-Path $AssetsDir "steam_grid_hero.png")     (Join-Path $gridDir ("{0}_hero.png" -f $appId))
    Copy-FileForce (Join-Path $AssetsDir "Fallout4_london_icon.png") (Join-Path $gridDir ("{0}_logo.png" -f $appId))
    Copy-FileForce (Join-Path $AssetsDir "Fallout4_london_icon.png") (Join-Path $gridDir ("{0}_icon.png" -f $appId))

    Write-Host ("Registered 'Fallout: London' in Steam (userdata\{0}, AppID {1}) with custom top-hat artwork." -f $targetUserDir.Name, $appId) -ForegroundColor Green
    if ($didShutdownSteam) {
        $steamExe = Join-Path $SteamRoot "steam.exe"
        Start-Process -FilePath $steamExe | Out-Null
        Write-Host "Relaunched Steam with 'Fallout: London' ready in your Library." -ForegroundColor Green
    }
    return $appId
}

function New-DesktopShortcut([string]$DestRoot, [string]$OverrideShellRoot = "") {
    if (-not ("FolonInstaller.TaskbarHelper" -as [type])) {
        Add-Type -TypeDefinition $TaskbarHelperSource -Language CSharp
    }
    $desktop = if ($OverrideShellRoot) { Join-Path $OverrideShellRoot "Desktop" } else { [Environment]::GetFolderPath("Desktop") }
    $startMenu = if ($OverrideShellRoot) { Join-Path $OverrideShellRoot "StartMenuPrograms" } else { [Environment]::GetFolderPath("Programs") }
    New-Item -ItemType Directory -Force -Path $desktop | Out-Null
    New-Item -ItemType Directory -Force -Path $startMenu | Out-Null
    New-Item -ItemType Directory -Force -Path $DestRoot | Out-Null

    $exePath = Join-Path $DestRoot "LaunchFalloutLondon.exe"
    $icoPath = (Join-Path $DestRoot "Fallout4_london_icon.ico") + ",0"
    $wsh = New-Object -ComObject WScript.Shell

    foreach ($lnkPath in @((Join-Path $desktop "Fallout London.lnk"), (Join-Path $startMenu "Fallout London.lnk"))) {
        $sc = $wsh.CreateShortcut($lnkPath)
        $sc.TargetPath = $exePath
        $sc.WorkingDirectory = $DestRoot
        $sc.IconLocation = $icoPath
        $sc.Description = "Launch Fallout: London (Isolated 1.10.163.0 + F4SE)"
        $sc.Save()
        $null = [FolonInstaller.TaskbarHelper]::SetShortcutAppId($lnkPath, "Fallout.London.Game")
    }
    Write-Host ("Created Desktop & Start Menu shortcuts: Fallout London.lnk") -ForegroundColor Green

    $restoreLnk = Join-Path $DestRoot "Restore Steam FO4 Profile.lnk"
    $rc = $wsh.CreateShortcut($restoreLnk)
    $rc.TargetPath = $exePath
    $rc.Arguments = "--restore-steam"
    $rc.WorkingDirectory = $DestRoot
    $rc.IconLocation = $icoPath
    $rc.Description = "Restore Documents\My Games\Fallout4 back to Steam Creation Club after an unclean exit"
    $rc.Save()
    Write-Host ("Created recovery shortcut: {0}" -f $restoreLnk) -ForegroundColor Green
}

# ==================== MAIN ====================
Set-ConsoleTaskbarIcon
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "   Fallout: London Standalone Installer (for Steam FO4)   " -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

Write-Section "1. Detecting Steam Fallout 4"
$SteamRoot = Get-SteamInstallPath
if (-not $SteamGameDir) {
    $SteamGameDir = Find-SteamFallout4 $SteamRoot
}
if (-not $SteamGameDir -or -not (Test-Path -LiteralPath (Join-Path $SteamGameDir "Fallout4.exe") -PathType Leaf)) {
    if ($NonInteractive) {
        throw "Could not auto-detect Fallout 4 and -NonInteractive was specified."
    }
    $SteamGameDir = (Read-Host "Could not auto-detect Fallout 4. Enter path to your Steam Fallout 4 folder").Trim().Trim('"')
}
if (-not (Test-Path -LiteralPath (Join-Path $SteamGameDir "Fallout4.exe") -PathType Leaf)) {
    throw "Fallout4.exe not found in: $SteamGameDir"
}

$exeVer = (Get-Item -LiteralPath (Join-Path $SteamGameDir "Fallout4.exe")).VersionInfo.FileVersion
$gpuInfo = Get-HostGpuInfo
$includeBugfixesDefault = -not $SkipBugfixPatch
$includeDxvkDefault = if ($SkipDxvkFix) {
    $false
} elseif ($InstallDxvkFix) {
    $true
} elseif ($SkipBugfixPatch) {
    $false
} else {
    $gpuInfo.AutoInstallDxvk
}

Write-Host ("Steam root     : {0}" -f $SteamRoot)
Write-Host ("Fallout 4 path : {0}" -f $SteamGameDir)
Write-Host ("Current exe ver: {0}" -f $exeVer)
if ($gpuInfo.Adapters) {
    $gpuNote = if ($includeDxvkDefault) { " (AMD GPU: DXVK video fix enabled)" } elseif ($gpuInfo.HasAmd -and $gpuInfo.HasNvidia) { " (Dual AMD+NVIDIA: DXVK skipped unless -InstallDxvkFix)" } else { "" }
    Write-Host ("Host GPU       : {0}{1}" -f $gpuInfo.Adapters, $gpuNote)
}

$missingEsms = @()
foreach ($esm in $RequiredEsms) {
    if (-not (Test-Path -LiteralPath (Join-Path $SteamGameDir ("Data\" + $esm)) -PathType Leaf)) {
        $missingEsms += $esm
    }
}
if ($missingEsms.Count -gt 0) {
    Write-Warning ("Missing required DLC/Base ESM files in Data\: {0}" -f ($missingEsms -join ", "))
    if ($NonInteractive) {
        throw ("Missing required DLC/Base ESM files in Data\: {0}" -f ($missingEsms -join ", "))
    }
    if (-not $DryRun) {
        $cont = Read-Host "Fallout: London requires Fallout 4 + all 6 DLCs. Continue anyway? [y/N]"
        if ($cont -notmatch '^[Yy]') { return }
    }
} else {
    Write-Host "Verified Base + all 6 official DLCs." -ForegroundColor Green
}

$null = Test-VcRedistX64 -PromptInstall:(-not $DryRun -and -not $NonInteractive)

Write-Section "2. Scanning Clean Base + DLC Files & Estimating Space"
$Whitelist = Get-WhitelistFiles $SteamGameDir
$BaseBytes = ($Whitelist | Measure-Object -Property Length -Sum).Sum
$EstimatedTotal = $BaseBytes + $EstimatedFolonBytes

Write-Host ("Clean Steam copy  : {0} ({1} files, excludes all Creation Club / mods)" -f (Format-GB $BaseBytes), $Whitelist.Count)
Write-Host ("Fallout: London   : ~{0}" -f (Format-GB $EstimatedFolonBytes))
Write-Host ("Total install size: ~{0} (recommended free space: >= 75 GB)" -f (Format-GB $EstimatedTotal)) -ForegroundColor Yellow

if (-not $TargetDir) {
    $driveRoot = [System.IO.Path]::GetPathRoot($SteamGameDir)
    $defaultTarget = Join-Path $driveRoot "Fallout London"
    if ($DryRun -or $NonInteractive) {
        $TargetDir = $defaultTarget
    } else {
        $inputTarget = (Read-Host ("Install Fallout: London to directory [default: {0}]" -f $defaultTarget)).Trim().Trim('"')
        $TargetDir = if ($inputTarget) { $inputTarget } else { $defaultTarget }
    }
}

$normSrc = [System.IO.Path]::GetFullPath($SteamGameDir).TrimEnd('\').ToLowerInvariant()
$normDst = [System.IO.Path]::GetFullPath($TargetDir).TrimEnd('\').ToLowerInvariant()
if ($normDst -eq $normSrc -or $normDst.StartsWith($normSrc + "\")) {
    throw "Destination cannot be the same as or inside your existing Steam Fallout 4 folder ($SteamGameDir)."
}

$driveLetter = [System.IO.Path]::GetPathRoot($TargetDir).Substring(0, 1)
$psDrive = Get-PSDrive -Name $driveLetter -ErrorAction SilentlyContinue
if ($psDrive) {
    Write-Host ("Target drive ({0}:) free space: {1}" -f $driveLetter, (Format-GB $psDrive.Free))
    if ($psDrive.Free -lt ($EstimatedTotal + 3GB) -and -not $DryRun -and -not $NonInteractive) {
        $contSpace = Read-Host "Free space looks tight for a ~70 GB install. Continue anyway? [y/N]"
        if ($contSpace -notmatch '^[Yy]') { return }
    }
}

if ($DryRun) {
    Write-Section "Dry-Run Verification"
    $ccLeaks = $Whitelist | Where-Object { $_.Rel -match '(^|\\)(cc|Fallout4\.ccc|DLCUltraHighResolution|Fallout4 - TexturesPatch)' }
    Write-Host ("Dry-run whitelist leaks check: {0} unwanted entries" -f $ccLeaks.Count)
    if ($TestSteamUserDataDir) {
        $testExe = Join-Path $TargetDir "LaunchFalloutLondon.exe"
        $appId = Register-SteamNonSteamShortcut -SteamRoot $SteamRoot -DestRoot $TargetDir -OverrideUserDataDir $TestSteamUserDataDir
        Write-Host ("Dry-run VDF shortcut test AppID: {0} (Exe: {1})" -f $appId, $testExe)
    }
    if ($TestProfileRoot) {
        $mockGame = Join-Path $TestProfileRoot "Game"
        Install-OverlayAndProfiles -DestRoot $mockGame -IncludeBugfixes $includeBugfixesDefault -IncludeDxvk $includeDxvkDefault
        New-DesktopShortcut -DestRoot $mockGame -OverrideShellRoot $TestProfileRoot
        Write-Host ("Dry-run overlay, profile & shortcut test completed in: {0}" -f $TestProfileRoot) -ForegroundColor Green
    }
    Write-Host "Dry-run completed cleanly with zero changes to live Steam/game folders." -ForegroundColor Green
    return
}

Write-Section "3. Copying Clean Steam Base + DLCs"
Copy-WhitelistFiles -Whitelist $Whitelist -DestRoot $TargetDir

if (-not $SkipDepotDownloader) {
    Write-Section "4. Differential Downgrade to 1.10.163.0"
    Invoke-DepotDowngrade -DestRoot $TargetDir
} else {
    Write-Host "Skipping DepotDownloader step (-SkipDepotDownloader)." -ForegroundColor Yellow
}

if (-not $SkipGogDownload) {
    Write-Section "5. Downloading & Installing Fallout: London"
    Install-FolonContent -DestRoot $TargetDir -ProvidedSource $FolonSourceDir
} else {
    Write-Host "Skipping Fallout: London download (-SkipGogDownload)." -ForegroundColor Yellow
}

Write-Section "6. Applying Fixes, Tuned Configs & Launcher"
$includeBugfixes = $includeBugfixesDefault
$includeDxvk = $includeDxvkDefault
if (($includeBugfixes -or $includeDxvk) -and -not $NonInteractive) {
    Write-Host ""
    Write-Host "Optional Community Bugfix Pack includes:" -ForegroundColor Yellow
    if ($includeBugfixes) {
        Write-Host "  - FixCanResumeStack.dll  : Fixes 60-second save/quicksave freeze"
        Write-Host "  - HangRescue.dll         : Prevents PC/Task Manager lockup (Ctrl+Alt+Backspace force-kill)"
        Write-Host "  - FOLON_QuestBugfixes.esp: Fixes Swan & Mitre, Fidei Defensor & Islington Flight 1984 Pig-Rat CTD"
    }
    if ($includeDxvk) {
        Write-Host ("  - DXVK v{0} (AMD GPU)  : Fixes New Game intro & Metro train Bink video crashes/freezes" -f $DxvkVersion)
    }
    $bfChoice = Read-Host "Install optional Community Bugfix Pack? [Y/n]"
    if ($bfChoice -match '^[Nn]') {
        $includeBugfixes = $false
        if (-not $InstallDxvkFix) { $includeDxvk = $false }
    }
}
Install-OverlayAndProfiles -DestRoot $TargetDir -IncludeBugfixes $includeBugfixes -IncludeDxvk $includeDxvk
Test-FolonInstallIntegrity -DestRoot $TargetDir -IncludeBugfixes $includeBugfixes -IncludeDxvk $includeDxvk

if (-not $SkipSteamShortcut) {
    Write-Section "7. Registering Non-Steam Game & Custom Artwork"
    $null = Register-SteamNonSteamShortcut -SteamRoot $SteamRoot -DestRoot $TargetDir -OverrideUserDataDir $TestSteamUserDataDir
    New-DesktopShortcut -DestRoot $TargetDir -OverrideShellRoot $TestShellRoot
}

Write-Host ""
Write-Host "==========================================================" -ForegroundColor Green
Write-Host " Fallout: London installation complete!" -ForegroundColor Green
Write-Host (" Game folder : {0}" -f $TargetDir)
Write-Host " Restart Steam once so 'Fallout: London' and its custom artwork appear in your Library."
Write-Host " Launch 'Fallout: London' via Steam or the Desktop shortcut - your Steam CC saves stay untouched."
Write-Host "==========================================================" -ForegroundColor Green

