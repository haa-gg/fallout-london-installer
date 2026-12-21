<p align="center">
  <img src="assets/Fallout4_london_icon.png" alt="Fallout: London Top-Hat Pip-Boy" width="220">
</p>

# Fallout: London Standalone Installer (for Steam Next-Gen & Modded Fallout 4)

[![Latest Release](https://img.shields.io/github/v/release/haa-gg/fallout-london-installer?label=Download%20Latest&color=2ea44f)](https://github.com/haa-gg/fallout-london-installer/releases/latest)
[![Nexus Mods](https://img.shields.io/badge/Nexus%20Mods-Mod%20%23112887-da8e35)](https://www.nexusmods.com/fallout4/mods/112887)
[![Platform](https://img.shields.io/badge/platform-Windows%2010%2F11%20%7C%20Linux%20%2F%20Steam%20Deck-0078d4)](#requirements)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

A self-contained **Windows & Linux / Steam Deck (SteamOS)** installer that lets Steam *Fallout 4* owners — including heavily modded or **Creation Club Next-Gen (`1.10.980+`)** setups — install and play **Fallout: London** in a completely isolated second directory **without deleting or breaking your existing Steam Fallout 4 install, Creation Club items, or saves**.

> **Direct Download:** Grab the latest `FOLON_Installer-v*.zip` from [**GitHub Releases**](https://github.com/haa-gg/fallout-london-installer/releases/latest) or [**Nexus Mods**](https://www.nexusmods.com/fallout4/mods/112887), extract it, and run **`Install_Fallout_London.bat`** (Windows) or **`bash Install_Fallout_London_Linux.sh`** (Linux / Steam Deck Desktop Mode).

<p align="center">
  <img src="assets/FOLON-in-Steam.png" alt="Fallout: London registered alongside Fallout 4 in Steam" width="760">
</p>

---

## Why Use This Instead of a Standard Steam Downgrader?

| Feature | Standard Steam Downgrader | Manual Dual-Install | **Fallout: London Standalone Installer** |
| --- | --- | --- | --- |
| Keeps existing Steam Next-Gen `Fallout 4` + mods intact | No (overwrites live install) | Yes (manual file filtering) | **Yes** (copies only clean Base + 6 DLCs) |
| Excludes Creation Club (`cc*`), Hi-Res Pack & `TexturesPatch` | No | Manual | **Automatic** whitelist filter |
| Differential downgrade to `1.10.163.0` (`DepotDownloader`) | Re-downloads depots over live folder | Manual CLI flags | **Automated** (SHA-1 skips unchanged `.ba2`s) |
| Isolates `Documents\My Games\Fallout4` & `Plugins.txt` | No (shared `Plugins.txt` breaks saves) | Manual renaming before/after | **Automatic** swap via `LaunchFalloutLondon.exe` |
| Steam Library integration + custom top-hat artwork | Replaces `Fallout 4` | Manual Non-Steam setup | **Automatic** (`shortcuts.vdf` + grid art + Taskbar icon) |
| Built-in freeze, lockup & quest-bug fixes | None | Hunt & configure mods separately | **Optional 1-click pack** (`FixCanResumeStack`, `HangRescue`, quest fixes) |

---

## What It Does

1. **Auto-detects your Steam Fallout 4 install** across all Steam libraries (`libraryfolders.vdf` + `appmanifest_377160.acf`) and verifies Base + all 6 official DLCs.
2. **Estimates disk usage & prompts for a clean install folder** (`~33 GB` clean Base/DLC copy + `~39.1 GB` Fallout: London = `~72 GB` total; `>= 75 GB` free space recommended).
3. **Copies ONLY clean Base + 6 official DLC files** into the new folder — skips Creation Club (`cc*`, `Fallout4.ccc`), `Fallout4 - TexturesPatch.ba2`, the High-Res Texture Pack, ENB DLLs, and existing mods.
4. **Differential-downgrades the copy to `1.10.163.0`** using [DepotDownloader](https://github.com/SteamRE/DepotDownloader) (auto-downloaded on first run). Existing matching `.ba2` archives are SHA-1 verified and reused so only changed executables/depots download.
5. **Downloads & merges Fallout: London** (free on GOG) via [heroic-gogdl](https://github.com/Heroic-Games-Launcher/heroic-gogdl) (auto-downloaded on first run), an already-downloaded GOG folder, or an offline `setup_fallout_london_*.exe` installer.
6. **Optionally installs the Community Bugfix Pack** (`[Y/n]` prompt, or pass `-SkipBugfixPatch` / `-InstallDxvkFix` / `-SkipDxvkFix`):
   - `FixCanResumeStack.dll` — fixes the 60-second Papyrus save/quicksave freeze.
   - `HangRescue.dll` — prevents Windows display/Task Manager lockups (`Ctrl+Shift+Esc` frees cursor/priority, `Ctrl+Alt+Backspace` force-kills in `< 60 ms`).
   - `FOLON_QuestBugfixes.esp` + `BugfixMonitor.pex` — ESL-flagged zero-conflict plugin that auto-unsticks *Swan & Mitre* (`Stage 107 / InsideSMScene / Nelson`), *Fidei Defensor* (`Stage 55/58 -> 59/60`), and replaces the crashing burrowing Pig-Rat ambush spawns at *Skylanes Flight 1984* (`FOLIslingtonPlaneCrash`) with safe surface spawns.
   - **DXVK `v2.4.1` (AMD GPU Windows fix)** — auto-detected on Windows AMD GPUs (`-InstallDxvkFix` / `-SkipDxvkFix` to override); downloads & SHA-256 verifies official `dxvk-2.4.1.tar.gz` (`x64/d3d11.dll` + `x64/dxgi.dll`, or wires `dxvk.dll` + `[PROXY]` alongside ENB) to fix AMD Bink video freezes/crashes on **New Game**, **Metro train crash**, and **ending slides**. *(Linux / Steam Deck already uses Proton's built-in DXVK.)*
7. **Applies stability configs, live taskbar icon & launcher**: Borderless DXGI flip-model (`HighFPSPhysicsFix.ini`), `x-cell.toml` (`bThreads=false`), hardware-matched `Fallout4Prefs.ini`, and `LaunchFalloutLondon.exe` with the custom top-hat Vault Boy icon on both the installer and running game taskbar buttons.
8. **Registers `"Fallout: London"` in Steam, Desktop & Start Menu**: Writes Steam `shortcuts.vdf` + custom `config/grid/` artwork, creates Desktop & Start Menu shortcuts tagged with `AppUserModelID`, and includes `Restore Steam FO4 Profile.lnk`. On launch/exit, `LaunchFalloutLondon.exe` automatically swaps:
   - `Documents\My Games\Fallout4_SteamCC` <-> `Fallout4_London`
   - `%LOCALAPPDATA%\Fallout4_SteamCC` <-> `Fallout4_London`

---

## Requirements

- **Windows 10 / 11** (built-in PowerShell 5.1 & .NET Framework 4.x — installer checks and offers to install VC++ 2015–2022 x64 if missing), **OR** **Linux / Steam Deck (SteamOS)** (uses pre-installed `python3` stdlib on SteamOS/Ubuntu — no `pip` or root `pacman` changes required; minimal Arch installs need `sudo pacman -S python`). Detects native, SD-card `/run/media/`, and Flatpak Steam.
- **Steam** copy of *Fallout 4* with **all 6 official DLCs** (*Automatron*, *Wasteland Workshop*, *Far Harbor*, *Contraptions Workshop*, *Vault-Tec Workshop*, *Nuka-World*).
- Free **GOG** account with [Fallout: London](https://www.gog.com/en/game/fallout_london) claimed in your library (unless supplying an offline installer or already-downloaded folder).
- `>= 75 GB` free disk space on your chosen destination drive.

---

## Usage

### Windows
1. Download the latest `FOLON_Installer-v*.zip` from [**Releases**](https://github.com/haa-gg/fallout-london-installer/releases/latest) and extract it anywhere.
2. Double-click **`Install_Fallout_London.bat`** (or run `Install_Fallout_London.ps1` in PowerShell).
3. Follow the prompts (Steam login for the `1.10.163.0` downgrade manifests, then GOG OAuth code or offline folder).
4. Restart Steam once when finished so **"Fallout: London"** appears with its custom artwork in your Steam Library, alongside Desktop and Start Menu shortcuts.

> [!NOTE]
> If `LaunchFalloutLondon.exe` ever closes unexpectedly mid-crash, launch `Restore Steam FO4 Profile.lnk` (or run `LaunchFalloutLondon.exe --restore-steam`) to restore your Steam/CC `Documents\My Games\Fallout4` profile.

### Linux & Steam Deck (SteamOS Desktop Mode)
1. Extract the latest `FOLON_Installer-v*.zip` anywhere (for example `~/Downloads/FOLON_Installer`).
2. **Double-click `Install_Fallout_London_SteamDeck.desktop`** in Dolphin, or open **Konsole** / terminal in that folder and run:
   ```bash
   bash Install_Fallout_London_Linux.sh
   ```
3. Pick an install location when prompted (auto-detects your Internal SSD vs `/run/media/mmcblk0p1` microSD card / external mounts with free space shown). The script copies clean Base + DLC files case-insensitively (handling split-case `Data/` + `data/` directories on `ext4`), downloads Linux `DepotDownloader` + `gogdl`, registers `"Fallout: London"` (`f4se_loader.exe -forcesteamloader` with `WINEDLLOVERRIDES="WinHTTP=n,b;xaudio2_7=n,b"`) in `shortcuts.vdf`, sets **Proton Experimental** in `config.vdf`, sets `1280x800` borderless + `bGamepadEnable=1` + `bNVFlex*=0` on Steam Deck, disables `Buffout4` `MemoryManager` if present for Proton stability, and pre-populates an **isolated Non-Steam Proton prefix** (`compatdata/<AppID>/pfx/`) so your `377160` Fallout 4 prefix is never touched.
4. *(Flatpak Steam only)* If installing outside Flatpak's default paths, run the printed `flatpak override --user --filesystem="<TargetDir>" com.valvesoftware.Steam` command so Steam can launch it cleanly.
5. Restart Steam (or switch back to **Gaming Mode** on Steam Deck) and launch **Fallout: London**.

*(Optional flags: `--proton proton_9`, `--folon-source-dir ~/Games/FOLON`, `--skip-bugfix-patch`, `--dry-run`. Option `[3]` offline `.exe` extraction requires `innoextract` on Linux.)*

---

## Frequently Asked Questions (FAQ)

### How do I install Fallout: London on Steam without losing my Creation Club mods or Next-Gen saves?
Point this installer at a fresh destination folder (for example `D:\Fallout London`). It leaves your original `Steam\steamapps\common\Fallout 4` folder completely untouched, copies only clean Base + DLC files via an explicit whitelist, downgrades *only the copy* to `1.10.163.0`, and isolates `Documents\My Games\Fallout4_London` + `%LOCALAPPDATA%\Fallout4_London` via `LaunchFalloutLondon.exe`.

### Can I still launch my original Next-Gen / Creation Club Fallout 4 from Steam?
Yes. Whenever **Fallout: London** is not running, `Documents\My Games\Fallout4` and `%LOCALAPPDATA%\Fallout4` remain your original Steam Creation Club folders. Launching **"Fallout 4"** normally in Steam runs your unmodified Next-Gen install.

### Do I need to buy Fallout 4 again on GOG?
No. **Fallout: London** itself is free to claim on GOG with any free GOG account, while your Base + 6 DLC files and `1.10.163.0` downgrade depots come from your owned Steam account via `DepotDownloader`.

### Can I add extra Fallout 4 mods to this Fallout: London install?
Yes. Your isolated `Fallout London` folder runs `1.10.163.0` separately from Steam's Next-Gen install, so **pre-Next-Gen (`1.10.163.0`)** mods and F4SE plugins won't affect your Steam Creation Club load order. If adding `.esp`/`.esm` plugins manually on Windows, enable them in `%LOCALAPPDATA%\Fallout4_London\plugins.txt` (below `*LondonWorldSpace.esm`) while the game is closed, or point MO2 at the isolated `Fallout London` folder with its own profile.

### What fixes are included for crashes, freezes, and broken quests?
- **60-second save freeze:** `FixCanResumeStack.dll`
- **Black-screen / Task Manager lockup:** Borderless flip-model + Windows Ghosting + `HangRescue.dll` (`Ctrl+Shift+Esc` and `Ctrl+Alt+Backspace` hotkeys)
- **New Game / Metro train Bink video freeze (AMD GPUs on Windows):** Auto-installs official **DXVK `v2.4.1`** (`d3d11.dll` + `dxgi.dll`) with borderless mode + `bNVFlex*=0` (handles ENB `[PROXY]` automatically; Linux/Steam Deck already uses Proton's built-in DXVK)
- **Known quest & crash fixes:** `FOLON_QuestBugfixes.esp` for *Swan & Mitre* (`Stage 107 / Nelson`), *Fidei Defensor* (escape stage update), and *Skylanes Flight 1984* (unlinks crashing Pig-Rat ambush spawns), plus `bNVFlexDrawDebris=0` / `bNVFlexInstanceDebris=0` for AMD/NVIDIA Weapon Debris stability

---

## Verify Source & Building From Source

All logic lives in readable PowerShell ([Install_Fallout_London.ps1](Install_Fallout_London.ps1)), Python ([install_fallout_london.py](install_fallout_london.py)), and C# ([payload/LaunchFalloutLondon.cs](payload/LaunchFalloutLondon.cs)) — the release zip ships **zero precompiled `.exe`/`.dll` binaries** (`LaunchFalloutLondon.exe` compiles locally via `.NET 4.x csc.exe` during install, and optional F4SE bugfix DLLs are downloaded & SHA-256 verified from `FOLON_Bugfix_DLLs.zip`). You can inspect every line and rebuild the release zip yourself:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1 -Version v1.1.5
```

Run the automated verification suites:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-InstallerMatrix.ps1
python .\tests\Test-LinuxInstaller.py
bash .\tests\linux_wsl_e2e.sh
```

SHA-256 checksums for each build are published in the corresponding [**GitHub Release**](https://github.com/haa-gg/fallout-london-installer/releases/latest) notes.
