#!/usr/bin/env bash
set -euo pipefail

REPO_WIN="/mnt/e/Fallout 4 GOTY/FOLON_Installer"
ZIP_PATH="$(ls -1v "$REPO_WIN"/dist/FOLON_Installer-v*.zip | tail -n 1)"
echo "Using archive: $ZIP_PATH"
DISTRO_ID="$(. /etc/os-release && echo "${ID:-unknown}")"
echo "=========================================================="
echo "  Running FOLON Linux E2E Suite on: $DISTRO_ID"
echo "=========================================================="

for cmd in python3 unzip curl tar pgrep rsync; do
    if command -v "$cmd" >/dev/null 2>&1; then
        echo "[tool] $cmd -> $(command -v "$cmd")"
    else
        echo "[tool] $cmd -> MISSING"
    fi
done

WORK="$(mktemp -d /tmp/folon_wsl_e2e_XXXXXX)"
cleanup() {
    chmod -R u+rwX "$WORK" >/dev/null 2>&1 || true
    rm -rf "$WORK"
}
trap cleanup EXIT

# Copy repo into native ext4 (without tools/dist) so all file ops & permissions run on real Linux ext4
STAGE="$WORK/repo_extract"
mkdir -p "$STAGE"
if command -v unzip >/dev/null 2>&1; then
    unzip -q "$ZIP_PATH" -d "$STAGE"
else
    python3 -c "import zipfile, sys; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])" "$ZIP_PATH" "$STAGE"
    chmod +x "$STAGE/FOLON_Installer/Install_Fallout_London_Linux.sh" "$STAGE/FOLON_Installer/install_fallout_london.py"
fi

INSTALLER_DIR="$STAGE/FOLON_Installer"
echo "[check] Line endings & +x permission on Install_Fallout_London_Linux.sh and .desktop:"
test -x "$INSTALLER_DIR/Install_Fallout_London_Linux.sh"
test -x "$INSTALLER_DIR/Install_Fallout_London_SteamDeck.desktop"
if grep -q $'\r' "$INSTALLER_DIR/Install_Fallout_London_Linux.sh"; then
    echo "FAIL: CR found in Install_Fallout_London_Linux.sh!" >&2
    exit 1
fi
if grep -q $'\r' "$INSTALLER_DIR/Install_Fallout_London_SteamDeck.desktop"; then
    echo "FAIL: CR found in Install_Fallout_London_SteamDeck.desktop!" >&2
    exit 1
fi
bash -n "$INSTALLER_DIR/Install_Fallout_London_Linux.sh"

echo "[check] Verifying release zip contains zero PE (.exe / .dll) binaries:"
if unzip -l "$ZIP_PATH" | grep -qiE '\.(exe|dll)$'; then
    echo "FAIL: PE binary found inside main release archive $ZIP_PATH!" >&2
    unzip -l "$ZIP_PATH" | grep -iE '\.(exe|dll)$' >&2
    exit 1
fi

# Provide the companion FOLON_Bugfix_DLLs.zip alongside extracted archive for offline CI verification
if [ -f "$REPO_WIN/dist/FOLON_Bugfix_DLLs.zip" ]; then
    mkdir -p "$INSTALLER_DIR/tools"
    cp "$REPO_WIN/dist/FOLON_Bugfix_DLLs.zip" "$INSTALLER_DIR/tools/FOLON_Bugfix_DLLs.zip"
fi

# Run unit tests directly on native Linux ext4
echo "[step] Running Test-LinuxInstaller.py on real Linux ext4..."
cp -r "$REPO_WIN/tests" "$INSTALLER_DIR/"
python3 "$INSTALLER_DIR/tests/Test-LinuxInstaller.py"

# ------------------------------------------------------------------
# Scenario L1: Messy split-case ext4 tree + symlinked ~/.steam/steam + spaces/brackets + ReadOnly overwrites
# ------------------------------------------------------------------
echo "[step] Running L1: Messy split-case ext4 + symlinked Steam + special chars + ReadOnly..."
MESSY_HOME="$WORK/home/gamer"
REAL_STEAM="$MESSY_HOME/.local/share/Steam"
SYMLINK_STEAM="$MESSY_HOME/.steam"
SD_LIB="$WORK/run/media/mmcblk0p1/My SD [Games] & Stuff"
FO4_DIR="$SD_LIB/steamapps/common/Fallout 4 [Next-Gen]"
FOLON_DIR="$WORK/Downloads/Dave's FOLON [GOG]"
TARGET_DIR="$WORK/Out/Fallout London [Isolated]"

mkdir -p "$REAL_STEAM/steamapps" "$REAL_STEAM/userdata/11223344/config" "$SYMLINK_STEAM" "$MESSY_HOME/.local/share"
ln -s "$REAL_STEAM" "$SYMLINK_STEAM/steam"
ln -s "$REAL_STEAM" "$SYMLINK_STEAM/root"

# Build split-case Fallout 4 tree (some ESMs in Data/, some in data/!)
mkdir -p "$FO4_DIR/Data/Video" "$FO4_DIR/data/Strings" "$FO4_DIR/enbseries"
for f in Fallout4.exe Fallout4Launcher.exe Fallout4_Default.ini steam_api64.dll bink2w64.dll; do
    echo "mock" > "$FO4_DIR/$f"
done
for f in Fallout4.esm DLCRobot.esm DLCworkshop01.esm DLCworkshop02.esm "Fallout4 - Textures1.ba2"; do
    echo "mock" > "$FO4_DIR/Data/$f"
done
# Put remaining official DLCs in lowercase data/ and mixed-case subdirs!
for f in DLCworkshop03.esm DLCCoast.esm DLCNukaWorld.esm; do
    echo "mock" > "$FO4_DIR/data/$f"
done
echo "mock" > "$FO4_DIR/Data/Video/Intro.bk2"
echo "mock" > "$FO4_DIR/Data/Video/Ending_A.bk2"
echo "mock" > "$FO4_DIR/data/Strings/Fallout4_en.STRINGS"
# Polluting CC / mods in both Data/ and data/
for junk in Fallout4.ccc d3d11.dll f4se_loader.exe enbseries/fx.ini Data/ccBGS01.esl data/ccBGS02.ba2 "Data/Fallout4 - TexturesPatch.ba2" Data/DLCUltraHighResolution.esm; do
    echo "junk" > "$FO4_DIR/$junk"
done

# Nested lowercase FOLON payload with Buffout4 + lowercase fallout4prefs.ini
mkdir -p "$FOLON_DIR/Fallout London/Data/F4SE/Plugins/Buffout4" "$FOLON_DIR/Fallout London/fallout4"
for f in f4se_loader.exe f4se_1_10_163.dll WinHTTP.dll "xSE PluginPreloader.xml"; do
    echo "folon" > "$FOLON_DIR/Fallout London/$f"
done
echo "folon" > "$FOLON_DIR/Fallout London/Data/LondonWorldSpace.esm"
echo "folon" > "$FOLON_DIR/Fallout London/Data/LondonWorldSpace-DLCBlock.esp"
printf '[Display]\r\niSize W=800\r\n' > "$FOLON_DIR/Fallout London/fallout4/fallout4prefs.ini"
printf '[Patches]\nMemoryManager = true\n' > "$FOLON_DIR/Fallout London/Data/F4SE/Plugins/Buffout4/config.toml"

# Pre-seed ReadOnly dirty target
mkdir -p "$TARGET_DIR/Data"
echo "old" > "$TARGET_DIR/Fallout4.exe"
chmod 444 "$TARGET_DIR/Fallout4.exe"
echo "ccc" > "$TARGET_DIR/Fallout4.ccc"
chmod 444 "$TARGET_DIR/Fallout4.ccc"

python3 -c '
import sys, pathlib
real_s, sd_l = sys.argv[1], sys.argv[2]
esc = lambda s: s.replace("\\", "\\\\")
vdf = f"\"libraryfolders\"\n{{\n\t\"0\"\t{{ \"path\" \"{esc(real_s)}\" }}\n\t\"1\"\t{{ \"path\" \"{esc(sd_l)}\" }}\n}}\n"
pathlib.Path(real_s, "steamapps/libraryfolders.vdf").write_text(vdf)
pathlib.Path(sd_l, "steamapps/appmanifest_377160.acf").write_text("\"AppState\" { \"installdir\" \"Fallout 4 [Next-Gen]\" }")
' "$REAL_STEAM" "$SD_LIB"

# Run via the real shell entrypoint (testing symlink ~/.steam/steam discovery!)
HOME="$MESSY_HOME" SteamDeck=1 bash "$INSTALLER_DIR/Install_Fallout_London_Linux.sh" \
    --target "$TARGET_DIR" \
    --folon-source-dir "$FOLON_DIR" \
    --skip-depot-downloader \
    --non-interactive

# Verify outputs & zero leaks
test -f "$TARGET_DIR/Data/Fallout4.esm"
test -f "$TARGET_DIR/Data/DLCNukaWorld.esm"
test -f "$TARGET_DIR/Data/LondonWorldSpace.esm"
test -f "$TARGET_DIR/Data/FOLON_QuestBugfixes.esp"
test ! -e "$TARGET_DIR/Fallout4.ccc"
test ! -e "$TARGET_DIR/d3d11.dll"
test ! -e "$TARGET_DIR/Data/ccBGS01.esl"
test ! -e "$TARGET_DIR/Data/ccBGS02.ba2"
grep -q "MemoryManager = false" "$TARGET_DIR/Data/F4SE/Plugins/Buffout4/config.toml"
test -f "$MESSY_HOME/.local/share/applications/fallout-london.desktop"
test -f "$REAL_STEAM/userdata/11223344/config/shortcuts.vdf"
grep -q "CompatToolMapping" "$REAL_STEAM/config/config.vdf"
grep -q "proton_experimental" "$REAL_STEAM/config/config.vdf"
grep -q "iSize W=1280" "$REAL_STEAM/steamapps/compatdata/"*"/pfx/drive_c/users/steamuser/Documents/My Games/Fallout4/Fallout4Prefs.ini"
grep -q "FOLON_QuestBugfixes.esp" "$REAL_STEAM/steamapps/compatdata/"*"/pfx/drive_c/users/steamuser/AppData/Local/Fallout4/Plugins.txt"
echo "[pass] L1 messy split-case & special-char Linux install passed!"

# ------------------------------------------------------------------
# Scenario L2: Download & execute real Linux DepotDownloader + gogdl binaries
# ------------------------------------------------------------------
echo "[step] Running L2: Download & smoke-test real Linux DepotDownloader & gogdl binaries..."
python3 -c '
import sys, subprocess, pathlib
sys.path.insert(0, sys.argv[1])
import install_fallout_london as folon
tools = pathlib.Path(sys.argv[2])
dd = folon.ensure_depot_downloader(tools)
gg = folon.ensure_gogdl(tools)
r1 = subprocess.run([str(dd), "--help"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
r2 = subprocess.run([str(gg), "--help"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
print(f"DepotDownloader exit={r1.returncode} len={len(r1.stdout)}")
print(f"gogdl exit={r2.returncode} len={len(r2.stdout)}")
if ("-app not specified" not in r1.stdout and r1.returncode != 0) or r2.returncode != 0:
    print("DD_OUT:", r1.stdout[:400])
    print("GG_OUT:", r2.stdout[:400])
    sys.exit(1)
' "$INSTALLER_DIR" "$WORK/tools_smoke"

echo "ALL E2E CHECKS PASSED ON $DISTRO_ID!"

