<p align="center">
  <img src="assets/Fallout4_london_icon.png" alt="Fallout: London Top-Hat Pip-Boy" width="220">
</p>

# Fallout: London Standalone Installer (for Steam Fallout 4)

A self-contained Windows PowerShell installer that lets Steam *Fallout 4* owners (including heavily modded or Creation Club Next-Gen installs) set up **Fallout: London** in a clean, isolated second directory — **without deleting your existing Steam/CC setup**.

## What It Does

1. **Auto-detects your Steam Fallout 4 install** (`libraryfolders.vdf` + `appmanifest_377160.acf`) and checks for Base + all 6 official DLCs.
2. **Estimates disk usage & prompts for an install folder** (`~33 GB` clean base/DLC copy + `~39.1 GB` Fallout: London ≈ `~72 GB` total; `>= 75 GB` free space recommended).
3. **Copies ONLY clean Base + 6 DLC files** into the new folder — skips all Creation Club (`cc*`, `Fallout4.ccc`), `Fallout4 - TexturesPatch.ba2`, the High-Res Texture Pack, and existing mods/F4SE/ENB files.
4. **Differential-downgrades to `1.10.163.0`** using [DepotDownloader](https://github.com/SteamRE/DepotDownloader) (auto-downloaded on first run). Existing matching `.ba2` files are SHA-1 verified and skipped so only changed files download.
5. **Downloads & merges Fallout: London** (free on GOG) using [heroic-gogdl](https://github.com/Heroic-Games-Launcher/heroic-gogdl) (auto-downloaded on first run), an already-downloaded GOG folder, or an offline `setup_fallout_london_*.exe` installer.
6. **Applies stability fixes & profile-swapping launcher** (`LaunchFalloutLondon.exe` with custom icon, `FixCanResumeStack.dll`, tuned `Fallout4.ini` / `Fallout4Prefs.ini` / `x-cell.toml` / `HighFPSPhysicsFix.ini`).
7. **Registers `"Fallout: London"` in Steam** (`shortcuts.vdf` + custom `config/grid/` library artwork + Desktop shortcut). On launch/exit, `LaunchFalloutLondon.exe` cleanly swaps:
6. **Optionally installs the Community Bugfix Pack** (`[Y/n]` prompt, or pass `-SkipBugfixPatch`):
   - `FixCanResumeStack.dll` (fixes 60-second Papyrus save/quicksave freeze)
   - `HangRescue.dll` (anti-lockup Task Manager watchdog & `Ctrl+Alt+Backspace` kill)
   - `FOLON_QuestBugfixes.esp` + `BugfixMonitor.pex` (ESL-flagged zero-conflict plugin that auto-unsticks *Swan & Mitre* `Stage 107 / InsideSMScene / Nelson` and *Fidei Defensor* `Stage 55/58 -> 59/60` after escaping Guildhall)
7. **Applies stability configs & launcher** (`LaunchFalloutLondon.exe` with custom icon, borderless DXGI flip-model `HighFPSPhysicsFix.ini`, `x-cell.toml` with `bThreads=false`, and hardware-matched `Fallout4Prefs.ini`).
8. **Registers `"Fallout: London"` in Steam** (cleanly restarts Steam if running so `shortcuts.vdf` isn't overwritten, writes custom `config/grid/` library artwork, and adds a `Restore Steam FO4 Profile.lnk` recovery shortcut). On launch/exit, `LaunchFalloutLondon.exe` cleanly swaps:
   - `Documents\My Games\Fallout4_SteamCC` ↔ `Fallout4_London`
   - `%LOCALAPPDATA%\Fallout4_SteamCC` ↔ `Fallout4_London`

## Hang & Freeze Protection (`HangRescue.dll`)

- Automatically uses **Borderless Windowed (DXGI Flip Model)** with Windows Ghosting enabled (`DisableProcessWindowsGhosting=false`) and normal process priority (`bThreads=false`) so a stall won't lock up your monitor or starve Task Manager.
- **`Ctrl + Shift + Esc`**: Immediately unlocks cursor clipping (`ClipCursor(NULL)`), drops game priority to `BelowNormal`, and yields focus cleanly for Task Manager.
- **`Ctrl + Alt + Backspace`**: Instant force-kill (`< 60 ms`) even if the main game thread is deadlocked.

## Requirements

- Windows 10 / 11 (uses built-in PowerShell 5.1 & .NET Framework 4.x — no Python required).
- Windows 10 / 11 (built-in PowerShell 5.1 & .NET Framework 4.x; installer checks/installs VC++ 2015–2022 x64 runtime if missing).
- **Steam** copy of *Fallout 4* with **all 6 official DLCs** (Automatron, Wasteland Workshop, Far Harbor, Contraptions Workshop, Vault-Tec Workshop, Nuka-World).
- Free **GOG** account with [Fallout: London](https://www.gog.com/en/game/fallout_london) claimed in your library (unless supplying an offline copy).
- `>= 75 GB` free disk space on your chosen install drive.

## Usage

1. Download the latest `FOLON_Installer-v*.zip` from **Releases** and extract it anywhere.
2. Double-click **`Install_Fallout_London.bat`** (or run `Install_Fallout_London.ps1` in PowerShell).
3. Follow the prompts (Steam login for the 1.10.163.0 downgrade manifests, then GOG OAuth code or offline folder).
4. Restart Steam once when finished so **"Fallout: London"** appears with its custom artwork in your Steam Library.

> [!NOTE]
> If `LaunchFalloutLondon.exe` ever closes unexpectedly mid-crash, run `LaunchFalloutLondon.exe --restore-steam` or launch it again cleanly to restore your Steam/CC `Documents\My Games\Fallout4` profile.

## Building From Source

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1 -Version v1.0.0
```
