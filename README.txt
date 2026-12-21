Fallout: London Standalone Installer (for Steam Fallout 4 + Creation Club)
===========================================================================

What this does:
1. Finds your existing Steam Fallout 4 install (verifies Base + all 6 DLCs).
2. Copies ONLY the clean vanilla Base + 6 DLC files (~30 GB) to a brand-new folder.
   - Completely leaves behind Creation Club (cc*) content, Hi-Res pack, and old mods.
   - Your original Steam Fallout 4 + Creation Club install is NEVER modified.
3. Uses DepotDownloader to differential-downgrade ONLY changed files in that copy
   back to Fallout 4 1.10.163.0 (saves downloading ~20+ GB of matching .ba2s).
4. Downloads and merges Fallout: London (~39 GB, free on GOG) via gogdl (or uses
   an already-downloaded GOG folder or offline setup_fallout_london_*.exe).
5. Optionally installs the Community Bugfix Pack (prompted [Y/n] or -SkipBugfixPatch):
   - FixCanResumeStack.dll (fixes 60s save freeze)
   - HangRescue.dll (prevents PC/cursor lockups; Ctrl+Alt+Backspace force-kills)
   - FOLON_QuestBugfixes.esp (ESL plugin fixing Swan & Mitre, Fidei Defensor, and Islington Flight 1984 Pig-Rat CTD)
   - DXVK v2.4.1 (auto-enabled on Windows AMD GPUs for New Game / Metro train Bink video crash fix; override with -InstallDxvkFix / -SkipDxvkFix)
6. Applies borderless flip-model INI settings matched to your monitor/CPU and
   LaunchFalloutLondon.exe (also sets the top-hat Fallout: London icon on the
   Windows Taskbar while both the installer and the game are running).
7. Safely restarts Steam (if open), registers "Fallout: London" as a second Non-Steam
   game with custom library artwork, creates Desktop & Start Menu shortcuts, and
   adds a Restore Steam FO4 Profile shortcut. On launch/exit, LaunchFalloutLondon.exe
   cleanly swaps:
     - Documents\My Games\Fallout4_SteamCC <-> Fallout4_London
     - %LOCALAPPDATA%\Fallout4_SteamCC    <-> Fallout4_London

How to run:
- Windows: Double-click Install_Fallout_London.bat
  (or run: powershell -NoProfile -ExecutionPolicy Bypass -File Install_Fallout_London.ps1)
- Linux / Steam Deck (SteamOS Desktop Mode):
  Double-click Install_Fallout_London_SteamDeck.desktop in Dolphin, or run:
  bash Install_Fallout_London_Linux.sh

Requirements:
- Steam copy of Fallout 4 + all 6 official DLCs (Automatron, Wasteland Workshop,
  Far Harbor, Contraptions Workshop, Vault-Tec Workshop, Nuka-World).
- ~75 GB free space on the target drive (~69-70 GB final install size).
- Free GOG account with Fallout: London claimed at:
  https://www.gog.com/en/game/fallout_london (unless supplying an offline copy).

