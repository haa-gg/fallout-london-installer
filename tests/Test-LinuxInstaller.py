#!/usr/bin/env python3
"""Comprehensive verification suite for install_fallout_london.py (Linux / Steam Deck)."""

import os
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_ROOT))
import install_fallout_london as folon  # noqa: E402


def write_file(path: Path, data: bytes = b"mock", readonly: bool = False) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    if readonly:
        os.chmod(path, 0o444)


def make_messy_fo4(root: Path, omit_nuka: bool = False, mixed_case: bool = False) -> None:
    for f in ("Fallout4.exe", "Fallout4Launcher.exe", "Fallout4_Default.ini", "steam_api64.dll", "bink2w64.dll"):
        write_file(root / f)
    data = root / "Data"
    clean = [
        "Fallout4.esm", "Fallout4.cdx", "Fallout4 - Geometry.csg",
        "Fallout4 - Animations.ba2", "Fallout4 - Textures1.ba2", "Fallout4 - Voices.ba2",
        "DLCRobot.esm", "DLCworkshop01.esm", "DLCworkshop02.esm", "DLCworkshop03.esm", "DLCCoast.esm",
    ]
    if not omit_nuka:
        clean.append("DLCNukaWorld.esm")
    for f in clean:
        write_file(data / f)

    vid_dir = data / ("video" if mixed_case else "Video")
    str_dir = data / ("strings" if mixed_case else "Strings")
    write_file(vid_dir / "GameIntro_V3_B.bk2")
    write_file(vid_dir / "Ending_Male.bk2")
    write_file(str_dir / "Fallout4_en.STRINGS")

    # Next-Gen CC & ENB/mod clutter that must NOT leak
    for junk in (
        root / "Fallout4.ccc",
        root / "d3d11.dll",
        root / "f4se_loader.exe",
        root / "enbseries/enbbloom.fx",
        data / "Fallout4.ccc",
        data / "ccBGSFO4001-Test.esl",
        data / "ccBGSFO4001-Test - Main.ba2",
        data / "DLCUltraHighResolution.esm",
        data / "Fallout4 - TexturesPatch.ba2",
        data / "Scripts/OldMod.pex",
        str_dir / "ccBGSFO4001_en.STRINGS",
    ):
        write_file(junk)


def make_mock_folon(root: Path, nested: bool = False, include_buffout: bool = False) -> None:
    base = (root / "Fallout London") if nested else root
    for f in (
        "f4se_loader.exe", "f4se_1_10_163.dll", "WinHTTP.dll", "xSE PluginPreloader.xml",
        "Data/LondonWorldSpace.esm", "Data/LondonWorldSpace-DLCBlock.esp",
    ):
        write_file(base / f)
    prefs_dir = base / "fallout4" if nested else base / "Fallout4"
    write_file(prefs_dir / ("fallout4prefs.ini" if nested else "Fallout4Prefs.ini"), b"[Display]\r\niSize W=800\r\n")
    if include_buffout:
        write_file(
            base / "Data/F4SE/Plugins/Buffout4/config.toml",
            b"[Patches]\nMemoryManager = true\nAchievements = true\n",
        )


class TestLinuxInstaller(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="folon_linux_test_"))

    def tearDown(self) -> None:
        for p in self.tmp.rglob("*"):
            try:
                if p.is_file():
                    os.chmod(p, 0o666)
            except OSError:
                pass
        shutil.rmtree(self.tmp, ignore_errors=True)

    def test_1_steamdeck_sd_library_proton_prefix_buffout(self) -> None:
        home = self.tmp / "home/deck"
        steam_root = home / ".local/share/Steam"
        sd_lib = self.tmp / "run/media/mmcblk0p1/SteamLibrary"
        fo4_src = sd_lib / "steamapps/common/Fallout 4"
        folon_src = self.tmp / "Downloads/Folon"
        dest_root = home / "Games/Fallout London"

        make_messy_fo4(fo4_src, mixed_case=True)
        make_mock_folon(folon_src, include_buffout=True)

        vdf = f'"libraryfolders"\n{{\n\t"0"\t{{ "path" "{steam_root}" }}\n\t"1"\t{{ "path" "{sd_lib}" }}\n}}\n'.replace("\\", "\\\\")
        write_file(steam_root / "steamapps/libraryfolders.vdf", vdf.encode("utf-8"))
        write_file(sd_lib / "steamapps/appmanifest_377160.acf", b'"AppState" { "installdir" "Fallout 4" }')
        write_file(
            steam_root / "config/config.vdf",
            b'"InstallConfigStore"\n{\n\t"Software"\n\t{\n\t\t"Valve"\n\t\t{\n\t\t\t"Steam"\n\t\t\t{\n\t\t\t\t"CompatToolMapping"\n\t\t\t\t{\n\t\t\t\t\t"377160"\n\t\t\t\t\t{\n\t\t\t\t\t\t"name"\t\t"proton_9"\n\t\t\t\t\t\t"config"\t\t""\n\t\t\t\t\t\t"priority"\t\t"250"\n\t\t\t\t\t}\n\t\t\t\t}\n\t\t\t}\n\t\t}\n\t}\n}\n',
        )
        # Seed existing Non-Steam shortcut in userdata
        vdf_bin = steam_root / "userdata/99887766/config/shortcuts.vdf"
        folon.upsert_shortcuts_vdf(vdf_bin, "Existing NonSteam Game", Path("/opt/other/game.exe"), Path("/opt/other"), Path("/opt/icon.png"), "")

        with mock.patch.dict(os.environ, {"SteamDeck": "1"}):
            rc = folon.main([
                "--target", str(dest_root),
                "--folon-source-dir", str(folon_src),
                "--skip-depot-downloader",
                "--non-interactive",
                "--proton", "proton_experimental",
                "--test-steam-root", str(steam_root),
                "--test-home", str(home),
            ])
        self.assertEqual(rc, 0)

        # Verify zero CC/NextGen leaks
        for leak in (
            "Fallout4.ccc", "d3d11.dll", "Data/Fallout4.ccc",
            "Data/ccBGSFO4001-Test.esl", "Data/DLCUltraHighResolution.esm",
            "Data/Fallout4 - TexturesPatch.ba2", "Data/Scripts/OldMod.pex",
            "Data/Video/Ending_Male.bk2",
        ):
            self.assertIsNone(folon.find_rel_ci(dest_root, leak.split("/"), want_dir=False), f"Leaked: {leak}")

        # Verify Buffout4 MemoryManager=false patched for Proton
        buffout_cfg = (dest_root / "Data/F4SE/Plugins/Buffout4/config.toml").read_text(encoding="utf-8")
        self.assertIn("MemoryManager = false", buffout_cfg)
        self.assertIn("Achievements = true", buffout_cfg)

        # Verify shortcuts.vdf preserved existing + added Fallout: London
        root_bin, _ = folon._read_bin_map(vdf_bin.read_bytes(), 0)
        sc_items = dict((k, v) for k, _, v in root_bin)["shortcuts"]
        names = []
        folon_appid = None
        for _, _, fields in sc_items:
            fmap = dict((fk.lower(), fv) for fk, _, fv in fields)
            names.append(fmap.get("appname"))
            if fmap.get("appname") == "Fallout: London":
                folon_appid = fmap.get("appid")
                self.assertIn("WINEDLLOVERRIDES", fmap.get("launchoptions", ""))
                self.assertIn("-forcesteamloader", fmap.get("launchoptions", ""))
        self.assertIn("Existing NonSteam Game", names)
        self.assertIn("Fallout: London", names)
        self.assertIsNotNone(folon_appid)

        # Verify config.vdf preserved 377160 and mapped new AppID to proton_experimental
        cfg_tree = folon.parse_text_vdf((steam_root / "config/config.vdf").read_text(encoding="utf-8"))
        mapping = dict(folon.vdf_ensure_path(cfg_tree, ["InstallConfigStore", "Software", "Valve", "Steam", "CompatToolMapping"]))
        self.assertIn("377160", mapping)
        self.assertIn(str(folon_appid), mapping)
        self.assertEqual(dict(mapping[str(folon_appid)])["name"], "proton_experimental")

        # Verify isolated compatdata prefix populated with 1280x800 Steam Deck resolution + Plugins.txt
        pfx_user = steam_root / f"steamapps/compatdata/{folon_appid}/pfx/drive_c/users/steamuser"
        prefs = (pfx_user / "Documents/My Games/Fallout4/Fallout4Prefs.ini").read_text(encoding="utf-8")
        self.assertIn("iSize W=1280", prefs)
        self.assertIn("iSize H=800", prefs)
        self.assertIn("bBorderless=1", prefs)
        plugins = (pfx_user / "AppData/Local/Fallout4/Plugins.txt").read_text(encoding="utf-8")
        self.assertIn("*LondonWorldSpace.esm", plugins)
        self.assertIn("*FOLON_QuestBugfixes.esp", plugins)

        # Verify .desktop file & artwork
        desktop_file = home / ".local/share/applications/fallout-london.desktop"
        self.assertTrue(desktop_file.is_file())
        rungameid = (folon_appid << 32) | 0x02000000
        self.assertIn(f"steam://rungameid/{rungameid}", desktop_file.read_text(encoding="utf-8"))
        self.assertTrue((steam_root / f"userdata/99887766/config/grid/{folon_appid}p.png").is_file())

    def test_2_flatpak_detection_readonly_nested_skip_bugfix(self) -> None:
        home = self.tmp / "home/user"
        fp_steam = home / ".var/app/com.valvesoftware.Steam/.local/share/Steam"
        fo4_src = fp_steam / "steamapps/common/Fallout 4"
        folon_src = self.tmp / "FolonNested"
        dest_root = self.tmp / "Target"

        make_messy_fo4(fo4_src)
        make_mock_folon(folon_src, nested=True)
        write_file(fp_steam / "steamapps/libraryfolders.vdf", b'"libraryfolders" {}')
        write_file(fp_steam / "userdata/444555/config/shortcuts.vdf", b"")
        # Dirty read-only target files
        write_file(dest_root / "Fallout4.exe", b"old", readonly=True)
        write_file(dest_root / "Fallout4.ccc", b"stale", readonly=True)

        detected, is_fp = folon.find_steam_root(home)
        self.assertTrue(is_fp)
        self.assertEqual(detected.resolve(), fp_steam.resolve())

        rc = folon.main([
            "--steam-game-dir", str(fo4_src),
            "--target", str(dest_root),
            "--folon-source-dir", str(folon_src),
            "--skip-depot-downloader",
            "--skip-bugfix-patch",
            "--non-interactive",
            "--test-steam-root", str(fp_steam),
            "--test-home", str(home),
        ])
        self.assertEqual(rc, 0)
        self.assertFalse((dest_root / "Data/FOLON_QuestBugfixes.esp").exists())
        self.assertFalse((dest_root / "Fallout4.ccc").exists())

    def test_3_guardrails_missing_dlc_and_target_inside_source(self) -> None:
        fo4_src = self.tmp / "FO4_Bad"
        make_messy_fo4(fo4_src, omit_nuka=True)
        with self.assertRaises(FileNotFoundError):
            folon.main(["--steam-game-dir", str(fo4_src), "--target", str(self.tmp / "Out"), "--dry-run", "--non-interactive"])

        fo4_ok = self.tmp / "FO4_Ok"
        make_messy_fo4(fo4_ok)
        with self.assertRaises(ValueError):
            folon.main(["--steam-game-dir", str(fo4_ok), "--target", str(fo4_ok / "Sub"), "--dry-run", "--non-interactive"])

    def test_4_pe_version_reader_on_real_exe_if_present(self) -> None:
        real_exe = Path(r"E:\Fallout 4 GOTY\Fallout4.exe")
        if real_exe.is_file():
            self.assertEqual(folon.read_pe_file_version(real_exe), "1.10.163.0")

    def test_5_steamdeck_target_picker_and_desktop_launcher(self) -> None:
        home = self.tmp / "home/deck"
        home.mkdir(parents=True, exist_ok=True)
        media_root = self.tmp / "run/media"
        sd_card = media_root / "deck/STEAMDECK_SD"
        sd_card.mkdir(parents=True, exist_ok=True)

        # Mock distinct st_dev and statvfs free space (Internal=25 GB, SD=400 GB)
        fake_home_stat = mock.MagicMock(st_dev=100, st_mode=0o40755)
        fake_sd_stat = mock.MagicMock(st_dev=200, st_mode=0o40755)
        orig_stat = Path.stat

        def fake_stat(p: Path, *args, **kwargs):
            if str(p).startswith(str(sd_card)):
                return fake_sd_stat
            if str(p).startswith(str(home)):
                return fake_home_stat
            return orig_stat(p, *args, **kwargs)

        def fake_statvfs(p: Path):
            if str(p).startswith(str(sd_card)):
                return mock.MagicMock(f_bavail=400 * (1024 ** 3) // 4096, f_frsize=4096)
            return mock.MagicMock(f_bavail=25 * (1024 ** 3) // 4096, f_frsize=4096)

        with mock.patch.object(Path, "stat", fake_stat), mock.patch.object(os, "statvfs", fake_statvfs, create=True):
            targets = folon.discover_linux_install_targets(home, media_roots=[media_root])
            self.assertEqual(len(targets), 2)
            self.assertEqual(targets[1][1], sd_card / "Games/Fallout London")

            with mock.patch("builtins.input", return_value=""):
                chosen_default = folon.prompt_linux_install_target(home, 72 * (1024 ** 3), media_roots=[media_root])
                self.assertEqual(chosen_default, sd_card / "Games/Fallout London")

            with mock.patch("builtins.input", return_value="1"):
                chosen_one = folon.prompt_linux_install_target(home, 72 * (1024 ** 3), media_roots=[media_root])
                self.assertEqual(chosen_one, home / "Games/Fallout London")

            custom_dir = str(self.tmp / "CustomPath")
            with mock.patch("builtins.input", return_value=custom_dir):
                chosen_custom = folon.prompt_linux_install_target(home, 72 * (1024 ** 3), media_roots=[media_root])
                self.assertEqual(chosen_custom, Path(custom_dir))

        desktop_launcher = REPO_ROOT / "Install_Fallout_London_SteamDeck.desktop"
        self.assertTrue(desktop_launcher.is_file())
        raw = desktop_launcher.read_bytes()
        self.assertNotIn(b"\r", raw)
        txt = raw.decode("utf-8")
        self.assertIn("Install_Fallout_London_Linux.sh", txt)
        self.assertIn("Terminal=true", txt)
        self.assertIn("%k", txt)
        dfv = shutil.which("desktop-file-validate")
        if dfv:
            import subprocess
            r = subprocess.run([dfv, str(desktop_launcher)], capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, msg=f"desktop-file-validate failed: {r.stdout} {r.stderr}")

        # Verify recursive resolve_folon_payload_root handles non-"Fallout London" subdir + GOGDL_CONFIG_PATH isolation
        custom_stage = self.tmp / "CustomStage"
        write_file(custom_stage / "AltGogFolder/sub/Data/LondonWorldSpace.esm")
        resolved = folon.resolve_folon_payload_root(custom_stage)
        self.assertEqual(resolved, custom_stage / "AltGogFolder/sub")
        py_src = (REPO_ROOT / "install_fallout_london.py").read_text(encoding="utf-8")
        self.assertIn("GOGDL_CONFIG_PATH", py_src)
        self.assertIn("FOLON_Bugfix_DLLs.zip", py_src)


if __name__ == "__main__":
    unittest.main(verbosity=2)

