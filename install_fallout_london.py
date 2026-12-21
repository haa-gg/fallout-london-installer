#!/usr/bin/env python3
"""
Standalone CLI installer for Fallout: London on Linux & Steam Deck (SteamOS).
Builds an isolated 1.10.163.0 copy + Non-Steam Proton shortcut & prefix alongside
an existing Steam Next-Gen / modded Fallout 4 install.
"""

import argparse
import datetime
import hashlib
import json
import os
import platform
import re
import shutil
import stat
import struct
import subprocess
import sys
import time
import urllib.request
import zipfile
import zlib
from pathlib import Path
from typing import Dict, List, Optional, Tuple

DOWNGRADE_MANIFESTS = [
    (377160, 377161, "7497069378349273908", "Base Content A"),
    (377160, 377162, "5847529232406005096", "Base Content B"),
    (377160, 377163, "5819088023757897745", "Base English Voices/Strings"),
    (377160, 377164, "2178106366609958945", "Base Executable (1.10.163.0)"),
    (377160, 435870, "1691678129192680960", "Automatron Content"),
    (377160, 435871, "5106118861901111234", "Automatron English"),
    (377160, 435880, "1255562923187931216", "Wasteland Workshop"),
    (377160, 435881, "1207717296920736193", "Far Harbor Content"),
    (377160, 435882, "8482181819175811242", "Far Harbor English"),
    (377160, 480630, "5527412439359349504", "Contraptions Workshop"),
    (377160, 480631, "6588493486198824788", "Vault-Tec Workshop Content"),
    (377160, 393885, "5000262035721758737", "Vault-Tec Workshop English"),
    (377160, 490650, "4873048792354485093", "Nuka-World Content"),
    (377160, 393895, "7677765994120765493", "Nuka-World English"),
]

REQUIRED_ESMS = [
    "Fallout4.esm",
    "DLCRobot.esm",
    "DLCworkshop01.esm",
    "DLCworkshop02.esm",
    "DLCworkshop03.esm",
    "DLCCoast.esm",
    "DLCNukaWorld.esm",
]

ESTIMATED_FOLON_BYTES = int(39.1 * (1024 ** 3))

ROOT_WHITELIST = {
    "fallout4.exe": "Fallout4.exe",
    "fallout4launcher.exe": "Fallout4Launcher.exe",
    "fallout4_default.ini": "Fallout4_Default.ini",
    "gfsdk_godrayslib.x64.dll": "GFSDK_GodraysLib.x64.dll",
    "gfsdk_ssao_d3d11.win64.dll": "GFSDK_SSAO_D3D11.win64.dll",
    "low.ini": "Low.ini",
    "medium.ini": "Medium.ini",
    "high.ini": "High.ini",
    "ultra.ini": "Ultra.ini",
    "bink2w64.dll": "bink2w64.dll",
    "cudart64_75.dll": "cudart64_75.dll",
    "flexextrelease_x64.dll": "flexExtRelease_x64.dll",
    "flexrelease_x64.dll": "flexRelease_x64.dll",
    "msvcp110.dll": "msvcp110.dll",
    "msvcr110.dll": "msvcr110.dll",
    "nvtoolsext64_1.dll": "nvToolsExt64_1.dll",
    "steam_api64.dll": "steam_api64.dll",
    "customcontrolmap.txt": "CustomControlMap.txt",
    "eula.txt": "EULA.txt",
    "nvdebris.txt": "nvdebris.txt",
}

FOLON_ROOT_FILES = {
    "customcontrolmap.txt": "CustomControlMap.txt",
    "f4se_1_10_163.dll": "f4se_1_10_163.dll",
    "f4se_loader.exe": "f4se_loader.exe",
    "f4se_readme.txt": "f4se_readme.txt",
    "f4se_steam_loader.dll": "f4se_steam_loader.dll",
    "f4se_whatsnew.txt": "f4se_whatsnew.txt",
    "winhttp.dll": "WinHTTP.dll",
    "xse pluginpreloader.xml": "xSE PluginPreloader.xml",
}

BASE_DATA_RE = re.compile(
    r"^(Fallout4\.(esm|cdx)|Fallout4 - Geometry\.csg|Fallout4 - (Animations|Interface|Materials|Meshes|MeshesExtra|Misc|Nvflex|Shaders|Sounds|Startup|Textures[1-9]|Voices.*)\.ba2)$",
    re.IGNORECASE,
)
DLC_DATA_RE = re.compile(
    r"^(DLCRobot|DLCworkshop01|DLCworkshop02|DLCworkshop03|DLCCoast|DLCNukaWorld)\.(esm|cdx)$|^(DLCRobot|DLCworkshop01|DLCworkshop02|DLCworkshop03|DLCCoast|DLCNukaWorld) - .+\.ba2$",
    re.IGNORECASE,
)
STRINGS_RE = re.compile(
    r"^(Fallout4|DLCRobot|DLCworkshop01|DLCworkshop02|DLCworkshop03|DLCCoast|DLCNukaWorld)_",
    re.IGNORECASE,
)


def section(title: str) -> None:
    print(f"\n=== {title} ===", flush=True)


def format_gb(num_bytes: int) -> str:
    return f"{num_bytes / (1024 ** 3):.2f} GB"


def find_children_ci(parent: Path, name: str, want_dir: Optional[bool] = None) -> List[Path]:
    """Find all child entries matching name case-insensitively on POSIX filesystems."""
    if not parent.is_dir():
        return []
    matches: List[Path] = []
    target_low = name.lower()
    try:
        for entry in sorted(parent.iterdir(), key=lambda e: e.name):
            if entry.name.lower() == target_low:
                if want_dir is None or (entry.is_dir() if want_dir else entry.is_file()):
                    matches.append(entry)
    except OSError:
        return []
    return matches


def find_child_ci(parent: Path, name: str, want_dir: Optional[bool] = None) -> Optional[Path]:
    """Find first child entry matching name case-insensitively (preferring exact case)."""
    if not parent.is_dir():
        return None
    exact = parent / name
    if exact.exists():
        if want_dir is None or (exact.is_dir() if want_dir else exact.is_file()):
            return exact
    matches = find_children_ci(parent, name, want_dir)
    return matches[0] if matches else None


def find_rel_ci(root: Path, rel_parts: List[str], want_dir: Optional[bool] = None) -> Optional[Path]:
    """Traverse relative path case-insensitively across split-case directories on POSIX."""
    candidates: List[Path] = [root]
    for idx, part in enumerate(rel_parts):
        is_last = idx == len(rel_parts) - 1
        nxt: List[Path] = []
        for c in candidates:
            nxt.extend(find_children_ci(c, part, want_dir if is_last else True))
        if not nxt:
            return None
        candidates = nxt
    return candidates[0]


def make_writable(path: Path) -> None:
    if path.exists():
        try:
            mode = path.stat().st_mode
            if not (mode & stat.S_IWUSR):
                os.chmod(path, mode | stat.S_IWUSR)
        except OSError:
            pass


def copy_file_force(src: Path, dst: Path) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    # Remove case-insensitive sibling collision if any
    existing_ci = find_child_ci(dst.parent, dst.name, want_dir=False)
    if existing_ci is not None and existing_ci != dst:
        make_writable(existing_ci)
        existing_ci.unlink()
    make_writable(dst)
    shutil.copy2(src, dst)
    make_writable(dst)


def remove_file_ci(parent: Path, filename: str) -> None:
    target = find_child_ci(parent, filename, want_dir=False)
    if target is not None:
        make_writable(target)
        target.unlink()


def read_pe_file_version(exe_path: Path) -> str:
    """Read Product/FileVersion string from PE VS_FIXEDFILEINFO without external packages."""
    try:
        data = exe_path.read_bytes()
        sig = b"\xbd\x04\xef\xfe"  # 0xFEEF04BD little-endian
        idx = data.find(sig)
        if idx < 0 or idx + 16 > len(data):
            return ""
        ms, ls = struct.unpack_from("<II", data, idx + 8)
        return f"{ms >> 16}.{ms & 0xFFFF}.{ls >> 16}.{ls & 0xFFFF}"
    except Exception:
        return ""


def compute_nonsteam_appid(quoted_exe: str, app_name: str) -> int:
    crc = zlib.crc32((quoted_exe + app_name).encode("utf-8")) & 0xFFFFFFFF
    return crc | 0x80000000


def parse_text_vdf(text: str) -> List[Tuple[str, object]]:
    """Minimal Valve KeyValues text VDF parser preserving key order & types."""
    tokens: List[str] = []
    i = 0
    n = len(text)
    while i < n:
        ch = text[i]
        if ch.isspace():
            i += 1
        elif ch == "/" and i + 1 < n and text[i + 1] == "/":
            nl = text.find("\n", i)
            i = n if nl < 0 else nl + 1
        elif ch in "{}":
            tokens.append(ch)
            i += 1
        elif ch == '"':
            buf = []
            i += 1
            while i < n:
                c = text[i]
                if c == "\\":
                    if i + 1 < n:
                        nxt = text[i + 1]
                        if nxt == "n":
                            buf.append("\n")
                        elif nxt == "t":
                            buf.append("\t")
                        else:
                            buf.append(nxt)
                        i += 2
                        continue
                if c == '"':
                    i += 1
                    break
                buf.append(c)
                i += 1
            tokens.append('"' + "".join(buf))
        else:
            start = i
            while i < n and not text[i].isspace() and text[i] not in '{}"':
                i += 1
            tokens.append('"' + text[start:i])

    pos = [0]

    def parse_map(stop_at_brace: bool) -> List[Tuple[str, object]]:
        items: List[Tuple[str, object]] = []
        while pos[0] < len(tokens):
            tok = tokens[pos[0]]
            if tok == "}":
                if stop_at_brace:
                    pos[0] += 1
                break
            if not tok.startswith('"'):
                raise ValueError(f"Unexpected VDF token: {tok}")
            key = tok[1:]
            pos[0] += 1
            if pos[0] >= len(tokens):
                break
            val_tok = tokens[pos[0]]
            if val_tok == "{":
                pos[0] += 1
                items.append((key, parse_map(True)))
            elif val_tok.startswith('"'):
                pos[0] += 1
                items.append((key, val_tok[1:]))
            else:
                raise ValueError(f"Unexpected VDF value token for {key}: {val_tok}")
        return items

    return parse_map(False)


def dump_text_vdf(nodes: List[Tuple[str, object]], indent: int = 0) -> str:
    def esc(s: str) -> str:
        return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\t", "\\t")

    lines: List[str] = []
    pad = "\t" * indent
    for key, val in nodes:
        if isinstance(val, list):
            lines.append(f'{pad}"{esc(key)}"')
            lines.append(f"{pad}{{")
            lines.append(dump_text_vdf(val, indent + 1))
            lines.append(f"{pad}}}")
        else:
            lines.append(f'{pad}"{esc(key)}"\t\t"{esc(str(val))}"')
    return "\n".join(lines)


def vdf_ensure_path(nodes: List[Tuple[str, object]], path_keys: List[str]) -> List[Tuple[str, object]]:
    cur = nodes
    for key in path_keys:
        found = None
        for idx, (k, v) in enumerate(cur):
            if k.lower() == key.lower() and isinstance(v, list):
                found = v
                break
        if found is None:
            found = []
            cur.append((key, found))
        cur = found
    return cur


def set_proton_compat_tool(config_vdf: Path, app_id: int, proton_name: str) -> None:
    if config_vdf.is_file():
        raw = config_vdf.read_text(encoding="utf-8", errors="replace")
        bak = config_vdf.with_name(f"{config_vdf.name}.bak.{datetime.datetime.now().strftime('%Y%m%d%H%M%S')}")
        shutil.copy2(config_vdf, bak)
        tree = parse_text_vdf(raw) if raw.strip() else [("InstallConfigStore", [])]
    else:
        config_vdf.parent.mkdir(parents=True, exist_ok=True)
        tree = [("InstallConfigStore", [])]

    mapping = vdf_ensure_path(tree, ["InstallConfigStore", "Software", "Valve", "Steam", "CompatToolMapping"])
    entry_val: List[Tuple[str, object]] = [
        ("name", proton_name),
        ("config", ""),
        ("priority", "250"),
    ]
    key_str = str(app_id)
    updated = False
    for idx, (k, _) in enumerate(mapping):
        if k == key_str:
            mapping[idx] = (key_str, entry_val)
            updated = True
            break
    if not updated:
        mapping.append((key_str, entry_val))

    config_vdf.write_text(dump_text_vdf(tree) + "\n", encoding="utf-8")


def _read_cstr(buf: bytes, pos: int) -> Tuple[str, int]:
    end = buf.find(b"\x00", pos)
    if end < 0:
        return buf[pos:].decode("utf-8", errors="replace"), len(buf)
    return buf[pos:end].decode("utf-8", errors="replace"), end + 1


def _read_bin_map(buf: bytes, pos: int) -> Tuple[List[Tuple[str, int, object]], int]:
    import struct

    items: List[Tuple[str, int, object]] = []
    while pos < len(buf):
        t = buf[pos]
        pos += 1
        if t == 0x08:
            break
        k, pos = _read_cstr(buf, pos)
        if t == 0x00:
            children, pos = _read_bin_map(buf, pos)
            items.append((k, 0x00, children))
        elif t == 0x01:
            s, pos = _read_cstr(buf, pos)
            items.append((k, 0x01, s))
        elif t == 0x02:
            val = struct.unpack_from("<I", buf, pos)[0]
            pos += 4
            items.append((k, 0x02, val))
        else:
            raise ValueError(f"Unsupported binary VDF type byte: {t}")
    return items, pos


def _write_bin_map(out: bytearray, items: List[Tuple[str, int, object]]) -> None:
    import struct

    for k, t, v in items:
        out.append(t)
        out.extend(k.encode("utf-8"))
        out.append(0)
        if t == 0x00:
            _write_bin_map(out, v)  # type: ignore[arg-type]
        elif t == 0x01:
            out.extend(str(v).encode("utf-8"))
            out.append(0)
        elif t == 0x02:
            out.extend(struct.pack("<I", int(v) & 0xFFFFFFFF))
    out.append(0x08)


def upsert_shortcuts_vdf(
    vdf_path: Path,
    app_name: str,
    exe_path: Path,
    start_dir: Path,
    icon_path: Path,
    launch_options: str,
) -> int:
    if vdf_path.is_file() and vdf_path.stat().st_size > 0:
        root, _ = _read_bin_map(vdf_path.read_bytes(), 0)
    else:
        root = [("shortcuts", 0x00, [])]

    shortcuts_list = None
    for k, t, v in root:
        if k.lower() == "shortcuts" and t == 0x00:
            shortcuts_list = v
            break
    if shortcuts_list is None:
        shortcuts_list = []
        root.append(("shortcuts", 0x00, shortcuts_list))

    quoted_exe = f'"{str(exe_path).strip(chr(34))}"'
    quoted_dir = f'"{str(start_dir).strip(chr(34))}"'
    app_id = compute_nonsteam_appid(quoted_exe, app_name)

    entry_fields: List[Tuple[str, int, object]] = [
        ("appid", 0x02, app_id),
        ("AppName", 0x01, app_name),
        ("Exe", 0x01, quoted_exe),
        ("StartDir", 0x01, quoted_dir),
        ("icon", 0x01, str(icon_path)),
        ("ShortcutPath", 0x01, ""),
        ("LaunchOptions", 0x01, launch_options),
        ("IsHidden", 0x02, 0),
        ("AllowDesktopConfig", 0x02, 1),
        ("AllowOverlay", 0x02, 1),
        ("OpenVR", 0x02, 0),
        ("Devkit", 0x02, 0),
        ("DevkitGameID", 0x01, ""),
        ("DevkitOverrideAppID", 0x02, 0),
        ("LastPlayTime", 0x02, 0),
        ("FlatpakAppID", 0x01, ""),
        ("sortas", 0x01, ""),
        ("tags", 0x00, []),
    ]

    max_idx = -1
    existing_pos = None
    for idx, (ek, et, ev) in enumerate(shortcuts_list):
        if ek.isdigit():
            max_idx = max(max_idx, int(ek))
        if et == 0x00 and isinstance(ev, list):
            for fk, _, fv in ev:
                if fk.lower() == "appname" and str(fv).lower() == app_name.lower():
                    existing_pos = idx
                    break
                if fk.lower() == "exe" and any(x in str(fv).lower() for x in ("f4se_loader.exe", "launchfalloutlondon")):
                    existing_pos = idx
                    break

    if existing_pos is not None:
        old_key = shortcuts_list[existing_pos][0]
        shortcuts_list[existing_pos] = (old_key, 0x00, entry_fields)
    else:
        shortcuts_list.append((str(max_idx + 1), 0x00, entry_fields))

    vdf_path.parent.mkdir(parents=True, exist_ok=True)
    out = bytearray()
    _write_bin_map(out, root)
    vdf_path.write_bytes(bytes(out))
    return app_id


def find_steam_root(home: Path, override_root: Optional[str] = None) -> Tuple[Optional[Path], bool]:
    """Return (steam_root, is_flatpak)."""
    if override_root:
        p = Path(override_root).expanduser()
        is_fp = "com.valvesoftware.steam" in str(p).lower()
        return (p.resolve() if p.exists() else p), is_fp

    candidates = [
        (home / ".local/share/Steam", False),
        (home / ".steam/steam", False),
        (home / ".steam/root", False),
        (home / ".var/app/com.valvesoftware.Steam/.local/share/Steam", True),
        (home / "snap/steam/common/.local/share/Steam", False),
    ]
    for cand, is_fp in candidates:
        if (cand / "steamapps").is_dir() or (cand / "config").is_dir() or (cand / "userdata").is_dir():
            return cand.resolve(), is_fp
    return None, False


def find_steam_fallout4(steam_root: Optional[Path]) -> Optional[Path]:
    if steam_root is None:
        return None
    libs: List[Path] = [steam_root]
    vdf_path = find_rel_ci(steam_root, ["steamapps", "libraryfolders.vdf"], want_dir=False)
    if vdf_path is not None:
        raw = vdf_path.read_text(encoding="utf-8", errors="replace")
        for m in re.finditer(r'"path"\s+"([^"]+)"', raw):
            lib = Path(m.group(1).replace("\\\\", "/"))
            if lib not in libs:
                libs.append(lib)

    for lib in libs:
        acf = find_rel_ci(lib, ["steamapps", "appmanifest_377160.acf"], want_dir=False)
        if acf is not None:
            acf_raw = acf.read_text(encoding="utf-8", errors="replace")
            m = re.search(r'"installdir"\s+"([^"]+)"', acf_raw)
            if m:
                cand = lib / "steamapps" / "common" / m.group(1)
                if find_child_ci(cand, "Fallout4.exe", want_dir=False) is not None:
                    return cand
        direct = lib / "steamapps" / "common" / "Fallout 4"
        if find_child_ci(direct, "Fallout4.exe", want_dir=False) is not None:
            return direct
    return None


def get_whitelist_files(source_root: Path) -> List[Tuple[Path, str, int]]:
    entries: List[Tuple[Path, str, int]] = []
    seen_rel = set()

    def add_entry(src: Path, rel: str) -> None:
        key = rel.lower()
        if key not in seen_rel:
            seen_rel.add(key)
            entries.append((src, rel, src.stat().st_size))

    for item in source_root.iterdir():
        if item.is_file():
            canon = ROOT_WHITELIST.get(item.name.lower())
            if canon:
                add_entry(item, canon)

    data_dirs = find_children_ci(source_root, "Data", want_dir=True)
    if not data_dirs:
        raise FileNotFoundError(f"Data directory not found in: {source_root}")

    for data_dir in data_dirs:
        for item in data_dir.iterdir():
            if not item.is_file():
                continue
            low = item.name.lower()
            if (
                low.startswith("cc")
                or low == "fallout4.ccc"
                or low.startswith("dlcultrahighresolution")
                or low == "fallout4 - texturespatch.ba2"
            ):
                continue
            if BASE_DATA_RE.match(item.name) or DLC_DATA_RE.match(item.name):
                add_entry(item, f"Data/{item.name}")

        for video_dir in find_children_ci(data_dir, "Video", want_dir=True):
            for item in video_dir.iterdir():
                if item.is_file() and item.name.lower().endswith(".bk2") and not item.name.lower().startswith("ending_"):
                    add_entry(item, f"Data/Video/{item.name}")

        for strings_dir in find_children_ci(data_dir, "Strings", want_dir=True):
            for item in strings_dir.iterdir():
                if item.is_file() and not item.name.lower().startswith("cc") and STRINGS_RE.match(item.name):
                    add_entry(item, f"Data/Strings/{item.name}")

    return entries


def copy_whitelist_files(entries: List[Tuple[Path, str, int]], dest_root: Path) -> None:
    dest_root.mkdir(parents=True, exist_ok=True)
    copied = 0
    reused = 0
    total_bytes = sum(sz for _, _, sz in entries)
    for src, rel, sz in entries:
        dst = dest_root / rel
        if dst.is_file():
            st_src = src.stat()
            st_dst = dst.stat()
            if st_dst.st_size == st_src.st_size and abs(st_dst.st_mtime - st_src.st_mtime) < 2:
                reused += 1
                continue
        copy_file_force(src, dst)
        copied += 1
    print(f"Copied {copied} files, reused {reused} matching files ({format_gb(total_bytes)}).")


def download_url(url: str, out_path: Path) -> None:
    req = urllib.request.Request(url, headers={"User-Agent": "FOLON-Installer-Linux"})
    with urllib.request.urlopen(req, timeout=60) as resp, open(out_path, "wb") as f:
        shutil.copyfileobj(resp, f)


def resolve_github_asset_url(repo: str, asset_name: str, direct_fallback: str) -> str:
    api_url = f"https://api.github.com/repos/{repo}/releases/latest"
    try:
        req = urllib.request.Request(api_url, headers={"User-Agent": "FOLON-Installer-Linux"})
        with urllib.request.urlopen(req, timeout=30) as resp:
            rel = json.loads(resp.read().decode("utf-8"))
        for asset in rel.get("assets", []):
            if asset.get("name") == asset_name:
                return asset["browser_download_url"]
    except Exception:
        pass
    return direct_fallback


def ensure_depot_downloader(tools_dir: Path) -> Path:
    dd_dir = tools_dir / "depotdownloader"
    exe = dd_dir / "DepotDownloader"
    if exe.is_file():
        os.chmod(exe, exe.stat().st_mode | stat.S_IXUSR)
        return exe

    arch = platform.machine().lower()
    asset_name = "DepotDownloader-linux-arm64.zip" if arch in ("aarch64", "arm64") else "DepotDownloader-linux-x64.zip"
    dd_dir.mkdir(parents=True, exist_ok=True)
    zip_path = dd_dir / asset_name
    url = resolve_github_asset_url(
        "SteamRE/DepotDownloader",
        asset_name,
        f"https://github.com/SteamRE/DepotDownloader/releases/latest/download/{asset_name}",
    )
    print(f"Downloading {asset_name} from SteamRE/DepotDownloader...")
    download_url(url, zip_path)
    with zipfile.ZipFile(zip_path, "r") as zf:
        zf.extractall(dd_dir)
    zip_path.unlink()
    if not exe.is_file():
        raise FileNotFoundError(f"DepotDownloader missing after extraction in {dd_dir}")
    os.chmod(exe, exe.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
    return exe


def ensure_gogdl(tools_dir: Path) -> Path:
    tools_dir.mkdir(parents=True, exist_ok=True)
    exe = tools_dir / "gogdl"
    if exe.is_file():
        os.chmod(exe, exe.stat().st_mode | stat.S_IXUSR)
        return exe

    arch = platform.machine().lower()
    asset_name = "gogdl_linux_arm64" if arch in ("aarch64", "arm64") else "gogdl_linux_x86_64"
    url = resolve_github_asset_url(
        "Heroic-Games-Launcher/heroic-gogdl",
        asset_name,
        f"https://github.com/Heroic-Games-Launcher/heroic-gogdl/releases/latest/download/{asset_name}",
    )
    print(f"Downloading {asset_name} from Heroic-Games-Launcher/heroic-gogdl...")
    download_url(url, exe)
    os.chmod(exe, exe.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
    return exe


def invoke_depot_downgrade(tools_dir: Path, dest_root: Path) -> None:
    dd = ensure_depot_downloader(tools_dir)
    print("\nSteam login required to fetch Fallout 4 1.10.163.0 downgrade depots.")
    print("  [1] Steam username + password / Steam Guard 2FA")
    print("  [2] QR Code login via Steam Mobile App")
    auth_choice = input("Choose Steam login method [1/2] (default 1): ").strip() or "1"
    use_qr = auth_choice == "2"
    steam_user = ""
    if not use_qr:
        steam_user = input("Enter your Steam account username: ").strip()
        if not steam_user:
            raise ValueError("Steam username cannot be blank.")

    for idx, (app, depot, manifest, name) in enumerate(DOWNGRADE_MANIFESTS):
        print(f"[{idx + 1}/{len(DOWNGRADE_MANIFESTS)}] Verifying/downgrading Depot {depot} ({name})...")
        cmd = [
            str(dd), "-app", str(app), "-depot", str(depot), "-manifest", manifest,
            "-dir", str(dest_root), "-validate", "-remember-password",
        ]
        if use_qr:
            if idx == 0 or not steam_user:
                cmd.append("-qr")
            else:
                cmd.extend(["-username", steam_user])
        else:
            cmd.extend(["-username", steam_user])

        res = subprocess.run(cmd)
        if res.returncode != 0:
            raise RuntimeError(f"DepotDownloader failed on depot {depot} ({name}) with exit code {res.returncode}")

        if use_qr and not steam_user:
            entered = input("Optional: enter your Steam username to reuse token for remaining depots (or press Enter for QR): ").strip()
            if entered:
                steam_user = entered

    remove_file_ci(dest_root, "Fallout4.ccc")
    fo4_exe = find_child_ci(dest_root, "Fallout4.exe", want_dir=False)
    if fo4_exe:
        print(f"Downgraded Fallout4.exe version: {read_pe_file_version(fo4_exe)}")


def resolve_folon_payload_root(path: Path) -> Optional[Path]:
    if not path.is_dir():
        return None
    if find_rel_ci(path, ["Data", "LondonWorldSpace.esm"], want_dir=False) is not None:
        return path
    nested = find_child_ci(path, "Fallout London", want_dir=True)
    if nested is not None and find_rel_ci(nested, ["Data", "LondonWorldSpace.esm"], want_dir=False) is not None:
        return nested
    # Fallback depth-limited walk in case gogdl or a user folder uses a different subdir name
    for root, dirs, files in os.walk(path):
        rel_depth = len(Path(root).relative_to(path).parts)
        if rel_depth > 3:
            dirs[:] = []
            continue
        if Path(root).name.lower() == "data":
            for fn in files:
                if fn.lower() == "londonworldspace.esm":
                    return Path(root).parent
    return None


def merge_tree_ci(src_dir: Path, dst_dir: Path, move_files: bool) -> None:
    """Case-insensitive recursive directory merge on POSIX filesystems."""
    dst_dir.mkdir(parents=True, exist_ok=True)
    for item in src_dir.iterdir():
        if item.is_dir():
            sub_dst = find_child_ci(dst_dir, item.name, want_dir=True) or (dst_dir / item.name)
            merge_tree_ci(item, sub_dst, move_files)
        elif item.is_file():
            target = find_child_ci(dst_dir, item.name, want_dir=False) or (dst_dir / item.name)
            make_writable(target)
            target.parent.mkdir(parents=True, exist_ok=True)
            if move_files:
                shutil.move(str(item), str(target))
                make_writable(target)
            else:
                shutil.copy2(item, target)
                make_writable(target)


def merge_folon_folder(folon_root: Path, dest_root: Path, move_files: bool) -> None:
    same_fs = False
    try:
        same_fs = os.stat(folon_root).st_dev == os.stat(dest_root).st_dev
    except OSError:
        pass
    do_move = move_files and same_fs

    for item in folon_root.iterdir():
        if item.is_file():
            canon = FOLON_ROOT_FILES.get(item.name.lower())
            if canon:
                dst = dest_root / canon
                if do_move:
                    remove_file_ci(dest_root, canon)
                    shutil.move(str(item), str(dst))
                    make_writable(dst)
                else:
                    copy_file_force(item, dst)

    for canonical_sub in ("Data", "Fallout4"):
        src_subs = find_children_ci(folon_root, canonical_sub, want_dir=True)
        if not src_subs:
            continue
        dst_sub = find_child_ci(dest_root, canonical_sub, want_dir=True) or (dest_root / canonical_sub)
        print(f"Merging Fallout: London '{canonical_sub}' into destination...")
        for src_sub in src_subs:
            merge_tree_ci(src_sub, dst_sub, do_move)

    if find_rel_ci(dest_root, ["Data", "LondonWorldSpace.esm"], want_dir=False) is None:
        raise FileNotFoundError(f"Merge failed: Data/LondonWorldSpace.esm missing in {dest_root}")


def install_folon_content(tools_dir: Path, dest_root: Path, provided_source: Optional[str]) -> None:
    if provided_source:
        src_p = Path(provided_source).expanduser()
        root = resolve_folon_payload_root(src_p)
        if root is None:
            raise FileNotFoundError(f"Could not find Data/LondonWorldSpace.esm inside: {provided_source}")
        merge_folon_folder(root, dest_root, move_files=False)
        return

    print("\nChoose how to obtain Fallout: London (~39 GB):")
    print("  [1] Download automatically from GOG via gogdl (Fallout: London is free on GOG)")
    print("  [2] Use an already-downloaded Fallout: London folder (e.g. from Heroic / GOG)")
    print("  [3] Use an offline GOG installer (setup_fallout_london_*.exe via innoextract)")
    choice = input("Select option [1/2/3] (default 1): ").strip() or "1"

    staging = dest_root / "_FOLON_Staging"
    if choice == "1":
        gogdl = ensure_gogdl(tools_dir)
        auth_json = tools_dir / "gog_auth.json"
        auth_url = "https://auth.gog.com/auth?client_id=46899977096215655&redirect_uri=https%3A%2F%2Fembed.gog.com%2Fon_login_success%3Forigin%3Dclient&response_type=code&layout=client2"
        print("\nOpen this GOG login URL in your browser (claim Fallout: London for free on GOG first):")
        print(f"  {auth_url}")
        if shutil.which("xdg-open"):
            subprocess.Popen(["xdg-open", auth_url], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        code_input = input("Paste the full redirect URL (or '?code=...' value): ").strip()
        m = re.search(r"code=([^&\s]+)", code_input)
        code = m.group(1) if m else code_input
        if not code:
            raise ValueError("No GOG auth code provided.")
        if subprocess.run([str(gogdl), "--auth-config-path", str(auth_json), "auth", "--code", code]).returncode != 0:
            raise RuntimeError("gogdl auth failed.")
        staging.mkdir(parents=True, exist_ok=True)
        root = resolve_folon_payload_root(staging)
        if root is not None:
            print(f"Found existing staged Fallout: London files at '{root}'; reusing them.")
        else:
            # Isolate gogdl's manifest cache so a prior Heroic/gogdl manifest never causes a false "Nothing to do" skip
            gogdl_cfg = staging / ".gogdl_cfg"
            stale_manifests = gogdl_cfg / "heroic_gogdl/manifests"
            if stale_manifests.exists():
                shutil.rmtree(stale_manifests, ignore_errors=True)
            gogdl_cfg.mkdir(parents=True, exist_ok=True)
            gogdl_env = dict(os.environ, GOGDL_CONFIG_PATH=str(gogdl_cfg))
            print("Downloading Fallout: London (1491728574) into staging...")
            if subprocess.run(
                [str(gogdl), "--auth-config-path", str(auth_json), "download", "1491728574", "--platform", "windows", "--path", str(staging)],
                env=gogdl_env,
            ).returncode != 0:
                raise RuntimeError("gogdl download failed.")
            root = resolve_folon_payload_root(staging)
        if root is None:
            found = ", ".join(sorted(p.name for p in staging.iterdir())) if staging.is_dir() else ""
            raise FileNotFoundError(
                f"Downloaded folder did not contain Data/LondonWorldSpace.esm inside {staging} (found entries: [{found}]). "
                "Confirm Fallout: London (Free) is claimed on your GOG account (https://www.gog.com/en/game/fallout_london)."
            )
        merge_folon_folder(root, dest_root, move_files=True)
        shutil.rmtree(staging, ignore_errors=True)
    elif choice == "2":
        folder = input("Enter path to existing Fallout: London folder: ").strip().strip('"').strip("'")
        root = resolve_folon_payload_root(Path(folder).expanduser())
        if root is None:
            raise FileNotFoundError(f"Could not find Data/LondonWorldSpace.esm inside: {folder}")
        merge_folon_folder(root, dest_root, move_files=False)
    elif choice == "3":
        if not shutil.which("innoextract"):
            raise RuntimeError("Option [3] requires 'innoextract' installed on Linux, or use Option [1]/[2].")
        exe_path = Path(input("Enter path to setup_fallout_london_*.exe: ").strip().strip('"').strip("'")).expanduser()
        if not exe_path.is_file():
            raise FileNotFoundError(f"Installer not found: {exe_path}")
        staging.mkdir(parents=True, exist_ok=True)
        if subprocess.run(["innoextract", "--extract", "--output-dir", str(staging), str(exe_path)]).returncode != 0:
            raise RuntimeError("innoextract failed.")
        root = resolve_folon_payload_root(staging)
        if root is None:
            raise FileNotFoundError(f"Extracted installer did not contain Data/LondonWorldSpace.esm inside {staging}")
        merge_folon_folder(root, dest_root, move_files=True)
        shutil.rmtree(staging, ignore_errors=True)
    else:
        raise ValueError(f"Invalid option selected: {choice}")


def set_ini_key_value(path: Path, section_name: str, key: str, value: str) -> None:
    if not path.is_file():
        return
    lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    header = f"[{section_name}]"
    sec_idx = next((i for i, ln in enumerate(lines) if ln.strip().lower() == header.lower()), -1)
    if sec_idx < 0:
        lines.extend([header, f"{key}={value}"])
    else:
        updated = False
        insert_at = sec_idx + 1
        key_pat = re.compile(rf"^{re.escape(key)}\s*=", re.IGNORECASE)
        for i in range(sec_idx + 1, len(lines)):
            t = lines[i].strip()
            if re.match(r"^\[.+\]$", t):
                break
            insert_at = i + 1
            if key_pat.match(t):
                lines[i] = f"{key}={value}"
                updated = True
                break
        if not updated:
            lines.insert(insert_at, f"{key}={value}")
    make_writable(path)
    path.write_text("\r\n".join(lines) + "\r\n", encoding="ascii", errors="replace")


def detect_linux_display_and_cpu() -> Dict[str, object]:
    is_deck = False
    if os.environ.get("SteamDeck") == "1":
        is_deck = True
    else:
        for probe in (Path("/etc/os-release"), Path("/sys/devices/virtual/dmi/id/product_name")):
            if probe.is_file():
                txt = probe.read_text(encoding="utf-8", errors="replace").lower()
                if any(k in txt for k in ("steamos", "jupiter", "galileo")):
                    is_deck = True
                    break

    w, h = (1280, 800) if is_deck else (1920, 1080)
    if not is_deck and shutil.which("xrandr"):
        try:
            out = subprocess.check_output(["xrandr", "--current"], text=True, stderr=subprocess.DEVNULL, timeout=3)
            m = re.search(r"\b(\d{3,4})x(\d{3,4})\s+\d+\.\d+\*", out)
            if m:
                cw, ch = int(m.group(1)), int(m.group(2))
                if cw >= 800 and ch >= 600:
                    w, h = cw, ch
        except Exception:
            pass

    threads = max(4, min(12, os.cpu_count() or 4))
    return {"width": w, "height": h, "threads": threads, "is_steam_deck": is_deck}


def patch_buffout4_for_proton(dest_root: Path) -> bool:
    """Disable Buffout4 Windows MemoryManager under Wine/Proton to avoid startup segfaults."""
    for rel in (["Data", "F4SE", "Plugins", "Buffout4", "config.toml"], ["Data", "F4SE", "Plugins", "Buffout4.toml"]):
        cfg = find_rel_ci(dest_root, rel, want_dir=False)
        if cfg is not None:
            txt = cfg.read_text(encoding="utf-8", errors="replace")
            new_txt, n = re.subn(r"(?m)^(\s*MemoryManager\s*=\s*)true\b", r"\1false", txt)
            if n > 0:
                make_writable(cfg)
                cfg.write_text(new_txt, encoding="utf-8")
                return True
    return False


BUGFIX_DLL_SHA256 = {
    "FixCanResumeStack.dll": "01d3810370023ca79d8bb169ad77826041afe16e1baedaf8ebfb3ea4ee19a43b",
    "HangRescue.dll": "9c877ea50cd0a3977c9fa110a7899880cfa94c5cd654f817397571a64efff060",
}


def file_sha256(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest().lower()


def ensure_bugfix_dlls(
    script_root: Path,
    tools_dir: Path,
    payload_dir: Path,
    plugins_dir: Path,
    bugfix_archive: Optional[str] = None,
) -> None:
    names = ("FixCanResumeStack.dll", "HangRescue.dll")
    if all((payload_dir / n).is_file() and file_sha256(payload_dir / n) == BUGFIX_DLL_SHA256[n] for n in names):
        for n in names:
            copy_file_force(payload_dir / n, plugins_dir / n)
        return

    cache_dir = tools_dir / "bugfix_dlls"
    if all((cache_dir / n).is_file() and file_sha256(cache_dir / n) == BUGFIX_DLL_SHA256[n] for n in names):
        for n in names:
            copy_file_force(cache_dir / n, plugins_dir / n)
        return

    cache_dir.mkdir(parents=True, exist_ok=True)
    candidates = [Path(bugfix_archive).expanduser()] if bugfix_archive else []
    candidates.extend([
        payload_dir / "FOLON_Bugfix_DLLs.zip",
        tools_dir / "FOLON_Bugfix_DLLs.zip",
        script_root / "dist/FOLON_Bugfix_DLLs.zip",
    ])
    zip_path = next((p for p in candidates if p.is_file()), None)
    cleanup_zip = False
    if zip_path is None:
        zip_path = cache_dir / "FOLON_Bugfix_DLLs.zip"
        cleanup_zip = True
        url = resolve_github_asset_url(
            "haa-gg/fallout-london-installer",
            "FOLON_Bugfix_DLLs.zip",
            "https://github.com/haa-gg/fallout-london-installer/releases/latest/download/FOLON_Bugfix_DLLs.zip",
        )
        print("Downloading verified Community Bugfix DLLs from GitHub Releases...")
        download_url(url, zip_path)

    with zipfile.ZipFile(zip_path, "r") as zf:
        zf.extractall(cache_dir)
    if cleanup_zip:
        zip_path.unlink(missing_ok=True)

    for n in names:
        src = cache_dir / n
        if not src.is_file() or file_sha256(src) != BUGFIX_DLL_SHA256[n]:
            raise RuntimeError(f"SHA-256 verification failed for downloaded bugfix DLL: {n}")
        copy_file_force(src, plugins_dir / n)


def install_overlay_and_proton_prefix(
    script_root: Path,
    tools_dir: Path,
    dest_root: Path,
    proton_prefix_root: Path,
    include_bugfixes: bool,
    force_config: bool,
    bugfix_archive: Optional[str] = None,
) -> Dict[str, object]:
    payload_dir = script_root / "payload"
    assets_dir = script_root / "assets"

    data_dir = find_child_ci(dest_root, "Data", want_dir=True) or (dest_root / "Data")
    f4se_dir = find_child_ci(data_dir, "F4SE", want_dir=True) or (data_dir / "F4SE")
    plugins_dir = find_child_ci(f4se_dir, "Plugins", want_dir=True) or (f4se_dir / "Plugins")
    plugins_dir.mkdir(parents=True, exist_ok=True)

    if include_bugfixes:
        ensure_bugfix_dlls(script_root, tools_dir, payload_dir, plugins_dir, bugfix_archive=bugfix_archive)
        patch_src = payload_dir / "bugfix_patch"
        esp_src = patch_src / "FOLON_QuestBugfixes.esp"
        if esp_src.is_file():
            copy_file_force(esp_src, data_dir / "FOLON_QuestBugfixes.esp")
            copy_file_force(
                patch_src / "Scripts/FOLON_QuestBugfixes/BugfixMonitor.pex",
                data_dir / "Scripts/FOLON_QuestBugfixes/BugfixMonitor.pex",
            )
            copy_file_force(
                patch_src / "Scripts/Source/User/FOLON_QuestBugfixes/BugfixMonitor.psc",
                data_dir / "Scripts/Source/User/FOLON_QuestBugfixes/BugfixMonitor.psc",
            )

    copy_file_force(payload_dir / "ini/x-cell.toml", plugins_dir / "x-cell.toml")
    copy_file_force(payload_dir / "ini/HighFPSPhysicsFix.ini", plugins_dir / "HighFPSPhysicsFix.ini")
    copy_file_force(assets_dir / "Fallout4_london_icon.png", dest_root / "Fallout4_london_icon.png")
    copy_file_force(assets_dir / "Fallout4_london_icon.ico", dest_root / "Fallout4_london_icon.ico")

    # Isolated Proton Non-Steam App works directly with Fallout4 Steam AppID hint
    (dest_root / "steam_appid.txt").write_text("377160", encoding="ascii")
    remove_file_ci(dest_root, "Fallout4.ccc")
    remove_file_ci(data_dir, "Fallout4.ccc")

    buffout_patched = patch_buffout4_for_proton(dest_root)

    # Pre-populate the isolated Proton Non-Steam prefix (drive_c/users/steamuser/...)
    user_root = proton_prefix_root / "pfx/drive_c/users/steamuser"
    docs_fo4 = user_root / "Documents/My Games/Fallout4"
    local_fo4 = user_root / "AppData/Local/Fallout4"
    docs_fo4.mkdir(parents=True, exist_ok=True)
    local_fo4.mkdir(parents=True, exist_ok=True)

    doc_ini = docs_fo4 / "Fallout4.ini"
    doc_prefs = docs_fo4 / "Fallout4Prefs.ini"
    if force_config or not doc_ini.is_file():
        copy_file_force(payload_dir / "ini/Fallout4.ini", doc_ini)
    if force_config or not doc_prefs.is_file():
        copy_file_force(payload_dir / "ini/Fallout4Prefs.ini", doc_prefs)

    host_info = detect_linux_display_and_cpu()
    for p in (doc_prefs, find_rel_ci(dest_root, ["Fallout4", "Fallout4Prefs.ini"], want_dir=False)):
        if p is not None and p.is_file():
            set_ini_key_value(p, "Display", "iSize W", str(host_info["width"]))
            set_ini_key_value(p, "Display", "iSize H", str(host_info["height"]))
            set_ini_key_value(p, "Display", "bFull Screen", "0")
            set_ini_key_value(p, "Display", "bBorderless", "1")
            set_ini_key_value(p, "Display", "bMaximizeWindow", "0")
            set_ini_key_value(p, "General", "iNumHWThreads", str(host_info["threads"]))
            if host_info["is_steam_deck"]:
                set_ini_key_value(p, "Controls", "bGamepadEnable", "1")
                set_ini_key_value(p, "NVFlex", "bNVFlexEnable", "0")
                set_ini_key_value(p, "NVFlex", "bNVFlexDrawDebris", "0")
                set_ini_key_value(p, "NVFlex", "bNVFlexInstanceDebris", "0")

    plugins_txt = (
        "# This file is used by Fallout4 to keep track of your downloaded content.\r\n"
        "# Please do not modify this file.\r\n"
        "*LondonWorldSpace.esm\r\n"
        "*LondonWorldSpace-DLCBlock.esp\r\n"
    )
    if include_bugfixes and find_child_ci(data_dir, "FOLON_QuestBugfixes.esp", want_dir=False) is not None:
        plugins_txt += "*FOLON_QuestBugfixes.esp\r\n"

    dlc_list_txt = (
        "DLCCoast.esm\r\nDLCNukaWorld.esm\r\nDLCRobot.esm\r\n"
        "DLCworkshop01.esm\r\nDLCworkshop02.esm\r\nDLCworkshop03.esm\r\n"
        "LondonWorldSpace.esm\r\n"
    )
    (local_fo4 / "Plugins.txt").write_bytes(plugins_txt.encode("ascii"))
    (local_fo4 / "DLCList.txt").write_bytes(dlc_list_txt.encode("ascii"))

    msg = "FixCanResumeStack.dll, HangRescue.dll, FOLON_QuestBugfixes.esp" if include_bugfixes else "optional bugfixes skipped"
    deck_tag = " [Steam Deck]" if host_info["is_steam_deck"] else ""
    print(f"Configured {host_info['width']}x{host_info['height']} borderless ({host_info['threads']} threads){deck_tag}, {msg}.")
    if buffout_patched:
        print("Patched Buffout4 MemoryManager=false for Proton compatibility.")
    return host_info


def test_install_integrity(dest_root: Path, include_bugfixes: bool) -> None:
    required = [
        ["Fallout4.exe"],
        ["f4se_loader.exe"],
        ["f4se_1_10_163.dll"],
        ["steam_appid.txt"],
        ["Fallout4_london_icon.png"],
        ["Data", "Fallout4.esm"],
        ["Data", "LondonWorldSpace.esm"],
        ["Data", "LondonWorldSpace-DLCBlock.esp"],
        ["Data", "F4SE", "Plugins", "HighFPSPhysicsFix.ini"],
        ["Data", "F4SE", "Plugins", "x-cell.toml"],
    ]
    if include_bugfixes:
        required.extend([
            ["Data", "F4SE", "Plugins", "FixCanResumeStack.dll"],
            ["Data", "F4SE", "Plugins", "HangRescue.dll"],
            ["Data", "FOLON_QuestBugfixes.esp"],
            ["Data", "Scripts", "FOLON_QuestBugfixes", "BugfixMonitor.pex"],
        ])
    missing = ["/".join(r) for r in required if find_rel_ci(dest_root, r, want_dir=False) is None]
    if missing:
        raise FileNotFoundError(f"Post-install verification failed; missing files: {', '.join(missing)}")
    if find_child_ci(dest_root, "Fallout4.ccc", want_dir=False) is not None:
        raise RuntimeError("Post-install verification failed: unexpected Fallout4.ccc found in isolated directory.")
    fo4_exe = find_child_ci(dest_root, "Fallout4.exe", want_dir=False)
    ver = read_pe_file_version(fo4_exe) if fo4_exe else ""
    if not ver.startswith("1.10.163"):
        print(f"WARNING: Expected Fallout4.exe 1.10.163.0, found '{ver}'.")
    else:
        print(f"Integrity check passed (Fallout4.exe {ver}, F4SE, FOLON, fixes verified).")


def register_steam_linux_shortcut(
    script_root: Path,
    steam_root: Optional[Path],
    dest_root: Path,
    proton_tool: str,
    is_flatpak: bool,
    allow_steam_restart: bool,
) -> Optional[int]:
    if steam_root is None:
        print("WARNING: Steam root not found; skipping Steam Non-Steam shortcut registration.")
        return None

    userdata = steam_root / "userdata"
    user_dirs = [d for d in userdata.iterdir() if d.is_dir() and d.name.isdigit() and d.name != "0"] if userdata.is_dir() else []
    if not user_dirs:
        print("WARNING: No Steam userdata account directory found; skipping Steam shortcut registration.")
        return None

    def score_dir(d: Path) -> float:
        s = d / "config/shortcuts.vdf"
        return s.stat().st_mtime if s.is_file() else d.stat().st_mtime

    target_user = max(user_dirs, key=score_dir)
    config_dir = target_user / "config"
    vdf_path = config_dir / "shortcuts.vdf"
    grid_dir = config_dir / "grid"
    grid_dir.mkdir(parents=True, exist_ok=True)

    did_shutdown = False
    if allow_steam_restart:
        try:
            running = subprocess.run(["pgrep", "-x", "steam"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
        except Exception:
            running = False
        if running:
            print("Steam is running; shutting down cleanly so shortcuts.vdf/config.vdf aren't overwritten...")
            if is_flatpak and shutil.which("flatpak"):
                subprocess.run(["flatpak", "run", "com.valvesoftware.Steam", "-shutdown"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            elif shutil.which("steam"):
                subprocess.run(["steam", "-shutdown"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            for _ in range(30):
                time.sleep(0.5)
                if subprocess.run(["pgrep", "-x", "steam"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode != 0:
                    did_shutdown = True
                    time.sleep(2.0)
                    break

    if vdf_path.is_file():
        bak = vdf_path.with_name(f"shortcuts.vdf.bak.{datetime.datetime.now().strftime('%Y%m%d%H%M%S')}")
        shutil.copy2(vdf_path, bak)

    exe_path = dest_root / "f4se_loader.exe"
    icon_path = dest_root / "Fallout4_london_icon.png"
    launch_opts = 'WINEDLLOVERRIDES="WinHTTP=n,b;xaudio2_7=n,b" %command% -forcesteamloader'
    app_id = upsert_shortcuts_vdf(vdf_path, "Fallout: London", exe_path, dest_root, icon_path, launch_opts)

    assets = script_root / "assets"
    copy_file_force(assets / "steam_grid_portrait.png", grid_dir / f"{app_id}p.png")
    copy_file_force(assets / "steam_grid_wide.png", grid_dir / f"{app_id}.png")
    copy_file_force(assets / "steam_grid_hero.png", grid_dir / f"{app_id}_hero.png")
    copy_file_force(assets / "Fallout4_london_icon.png", grid_dir / f"{app_id}_logo.png")
    copy_file_force(assets / "Fallout4_london_icon.png", grid_dir / f"{app_id}_icon.png")

    global_config_vdf = steam_root / "config/config.vdf"
    set_proton_compat_tool(global_config_vdf, app_id, proton_tool)

    print(f"Registered 'Fallout: London' in Steam (userdata/{target_user.name}, AppID {app_id}, Proton={proton_tool}) with custom artwork.")
    if did_shutdown:
        cmd = ["flatpak", "run", "com.valvesoftware.Steam"] if is_flatpak else ["steam"]
        if shutil.which("systemd-run") and os.environ.get("XDG_RUNTIME_DIR"):
            subprocess.Popen(
                ["systemd-run", "--user", "--quiet", "--collect", *cmd],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
        else:
            subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    return app_id


def create_linux_desktop_entry(home: Path, dest_root: Path, app_id: Optional[int], is_flatpak: bool) -> None:
    apps_dir = home / ".local/share/applications"
    apps_dir.mkdir(parents=True, exist_ok=True)
    desktop_file = apps_dir / "fallout-london.desktop"
    if app_id is not None:
        rungameid = (app_id << 32) | 0x02000000
        exec_cmd = f"flatpak run com.valvesoftware.Steam steam://rungameid/{rungameid}" if is_flatpak else f"steam steam://rungameid/{rungameid}"
    else:
        exec_cmd = f'xdg-open "{dest_root}"'
    content = (
        "[Desktop Entry]\n"
        "Type=Application\n"
        "Name=Fallout: London\n"
        "Comment=Launch Fallout: London (Isolated Proton Prefix + F4SE)\n"
        f"Exec={exec_cmd}\n"
        f"Icon={dest_root / 'Fallout4_london_icon.png'}\n"
        "Categories=Game;\n"
        "Terminal=false\n"
    )
    desktop_file.write_text(content, encoding="utf-8")
    os.chmod(desktop_file, 0o755)
    print(f"Created Desktop Application shortcut: {desktop_file}")


def discover_linux_install_targets(
    home: Path,
    media_roots: Optional[List[Path]] = None,
) -> List[Tuple[str, Path, int]]:
    """Return candidate (label, target_path, free_bytes) tuples for Home + mounted SD/external drives."""
    candidates: List[Tuple[str, Path]] = [("Internal / Home", home / "Games/Fallout London")]
    roots = media_roots if media_roots is not None else [Path("/run/media"), Path("/mnt")]

    for base in roots:
        if not base.is_dir():
            continue
        try:
            children = sorted(base.iterdir())
        except OSError:
            continue
        # Visit direct mounts / mmcblk symlinks first so friendly paths beat UUID subdirs
        direct_mounts = [c for c in children if c.is_dir() and (c.name.startswith("mmcblk") or os.path.ismount(c))]
        nested_dirs = [c for c in children if c.is_dir() and not (c.name.startswith("mmcblk") or os.path.ismount(c))]
        for child in direct_mounts:
            lbl = "microSD / mmcblk0p1" if child.name == "mmcblk0p1" else child.name
            candidates.append((f"External ({lbl})", child / "Games/Fallout London"))
        for child in nested_dirs:
            try:
                subchildren = sorted(child.iterdir())
            except OSError:
                subchildren = []
            for sub in subchildren:
                if sub.is_dir() and (os.path.ismount(sub) or media_roots is not None):
                    candidates.append((f"External ({sub.name})", sub / "Games/Fallout London"))

    results: List[Tuple[str, Path, int]] = []
    seen_devs: set = set()
    for label, target in candidates:
        probe = target
        while not probe.exists() and probe != probe.parent:
            probe = probe.parent
        if not probe.exists():
            continue
        try:
            st_dev = probe.stat().st_dev
            if st_dev in seen_devs and label != "Internal / Home":
                continue
            seen_devs.add(st_dev)
            free_bytes = 0
            if hasattr(os, "statvfs"):
                vfs = os.statvfs(probe)
                free_bytes = vfs.f_bavail * vfs.f_frsize
            results.append((label, target, free_bytes))
        except OSError:
            continue
    return results


def prompt_linux_install_target(
    home: Path,
    est_total: int,
    media_roots: Optional[List[Path]] = None,
) -> Path:
    """Display selectable install locations (Internal + SD/external mounts) and return chosen Path."""
    targets = discover_linux_install_targets(home, media_roots=media_roots)
    if not targets:
        default_target = home / "Games/Fallout London"
        inp = input(f"Install Fallout: London to directory [default: {default_target}]: ").strip().strip('"').strip("'")
        return Path(inp).expanduser() if inp else default_target

    needed = est_total + 3 * (1024 ** 3)
    default_idx = 0
    if targets[0][2] < needed:
        best_idx = max(range(len(targets)), key=lambda i: targets[i][2])
        if targets[best_idx][2] > targets[0][2]:
            default_idx = best_idx

    if len(targets) == 1:
        default_target = targets[0][1]
        inp = input(f"Install Fallout: London to directory [default: {default_target}]: ").strip().strip('"').strip("'")
        return Path(inp).expanduser() if inp else default_target

    print("\nAvailable install locations:")
    for idx, (label, path, free_bytes) in enumerate(targets, start=1):
        rec = " [recommended]" if (idx - 1) == default_idx else ""
        free_str = f"{format_gb(free_bytes)} free" if free_bytes > 0 else "free space unknown"
        print(f"  [{idx}] {label}: {path} ({free_str}){rec}")
    inp = input(f"Choose [1-{len(targets)}] or enter custom path [default: {default_idx + 1}]: ").strip().strip('"').strip("'")
    if not inp:
        return targets[default_idx][1]
    if inp.isdigit():
        choice = int(inp)
        if 1 <= choice <= len(targets):
            return targets[choice - 1][1]
    return Path(inp).expanduser()


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Standalone Fallout: London installer for Linux & Steam Deck.")
    parser.add_argument("--target", dest="target_dir", help="Destination directory for isolated Fallout: London install.")
    parser.add_argument("--steam-game-dir", dest="steam_game_dir", help="Path to existing Steam Fallout 4 directory.")
    parser.add_argument("--folon-source-dir", dest="folon_source_dir", help="Path to existing downloaded Fallout: London directory.")
    parser.add_argument("--skip-depot-downloader", action="store_true")
    parser.add_argument("--skip-gog-download", action="store_true")
    parser.add_argument("--skip-steam-shortcut", action="store_true")
    parser.add_argument("--skip-bugfix-patch", action="store_true")
    parser.add_argument("--force-config", action="store_true")
    parser.add_argument("--proton", default="proton_experimental", help="Steam Proton compatibility tool name (default: proton_experimental).")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--non-interactive", action="store_true")
    parser.add_argument("--test-steam-root", help="Override Steam root path for testing.")
    parser.add_argument("--test-home", help="Override HOME directory for testing.")
    parser.add_argument("--bugfix-archive", help="Optional path to FOLON_Bugfix_DLLs.zip.")
    args = parser.parse_args(argv)

    script_root = Path(__file__).resolve().parent
    tools_dir = script_root / "tools"
    home = Path(args.test_home).expanduser().resolve() if args.test_home else Path.home()

    print("==========================================================")
    print("  Fallout: London Installer (Linux / Steam Deck Proton)   ")
    print("==========================================================")

    section("1. Detecting Steam Fallout 4")
    steam_root, is_flatpak = find_steam_root(home, args.test_steam_root)
    steam_game_dir = Path(args.steam_game_dir).expanduser() if args.steam_game_dir else find_steam_fallout4(steam_root)

    if steam_game_dir is None or find_child_ci(steam_game_dir, "Fallout4.exe", want_dir=False) is None:
        if args.non_interactive:
            raise FileNotFoundError("Could not auto-detect Fallout 4 and --non-interactive was specified.")
        raw_in = input("Could not auto-detect Fallout 4. Enter path to your Steam Fallout 4 folder: ").strip().strip('"').strip("'")
        steam_game_dir = Path(raw_in).expanduser()

    fo4_exe = find_child_ci(steam_game_dir, "Fallout4.exe", want_dir=False)
    if fo4_exe is None:
        raise FileNotFoundError(f"Fallout4.exe not found in: {steam_game_dir}")

    print(f"Steam root     : {steam_root}{' (Flatpak)' if is_flatpak else ''}")
    print(f"Fallout 4 path : {steam_game_dir}")
    print(f"Current exe ver: {read_pe_file_version(fo4_exe)}")

    data_dirs = find_children_ci(steam_game_dir, "Data", want_dir=True)
    missing_esms = [
        e for e in REQUIRED_ESMS
        if not any(find_child_ci(dd, e, want_dir=False) is not None for dd in data_dirs)
    ]
    if missing_esms:
        msg = f"Missing required DLC/Base ESM files in Data/: {', '.join(missing_esms)}"
        print(f"WARNING: {msg}")
        if args.non_interactive:
            raise FileNotFoundError(msg)
        if not args.dry_run:
            if not re.match(r"^[Yy]", input("Fallout: London requires Fallout 4 + all 6 DLCs. Continue anyway? [y/N]: ").strip()):
                return 1
    else:
        print("Verified Base + all 6 official DLCs.")

    section("2. Scanning Clean Base + DLC Files & Estimating Space")
    whitelist = get_whitelist_files(steam_game_dir)
    base_bytes = sum(sz for _, _, sz in whitelist)
    est_total = base_bytes + ESTIMATED_FOLON_BYTES
    print(f"Clean Steam copy  : {format_gb(base_bytes)} ({len(whitelist)} files, excludes Creation Club / mods)")
    print(f"Fallout: London   : ~{format_gb(ESTIMATED_FOLON_BYTES)}")
    print(f"Total install size: ~{format_gb(est_total)} (recommended free space: >= 75 GB)")

    if args.target_dir:
        dest_root = Path(args.target_dir).expanduser()
    else:
        default_target = home / "Games/Fallout London"
        if args.dry_run or args.non_interactive:
            dest_root = default_target
        else:
            dest_root = prompt_linux_install_target(home, est_total)

    norm_src = os.path.abspath(str(steam_game_dir)).rstrip("/\\")
    norm_dst = os.path.abspath(str(dest_root)).rstrip("/\\")
    if norm_dst == norm_src or norm_dst.startswith(norm_src + os.sep):
        raise ValueError(f"Destination cannot be the same as or inside your existing Steam Fallout 4 folder ({steam_game_dir}).")

    if is_flatpak and not args.dry_run:
        fp_msg = f"flatpak override --user --filesystem=\"{dest_root}\" com.valvesoftware.Steam"
        print(f"Flatpak Steam detected - if Non-Steam launch can't read custom paths, run:\n  {fp_msg}")

    if hasattr(os, "statvfs"):
        probe = dest_root if dest_root.exists() else dest_root.parent
        while not probe.exists() and probe != probe.parent:
            probe = probe.parent
        if probe.exists():
            st = os.statvfs(probe)
            free_bytes = st.f_bavail * st.f_frsize
            print(f"Target mount free space: {format_gb(free_bytes)}")
            if free_bytes < est_total + 3 * (1024 ** 3) and not args.dry_run and not args.non_interactive:
                if not re.match(r"^[Yy]", input("Free space looks tight for a ~70 GB install. Continue anyway? [y/N]: ").strip()):
                    return 1

    if args.dry_run:
        section("Dry-Run Verification")
        leaks = [rel for _, rel, _ in whitelist if re.search(r"(^|/)(cc|Fallout4\.ccc|DLCUltraHighResolution|Fallout4 - TexturesPatch)", rel, re.IGNORECASE)]
        print(f"Dry-run whitelist leaks check: {len(leaks)} unwanted entries")
        print("Dry-run completed cleanly with zero changes.")
        return 0

    section("3. Copying Clean Steam Base + DLCs")
    copy_whitelist_files(whitelist, dest_root)

    if not args.skip_depot_downloader:
        section("4. Differential Downgrade to 1.10.163.0")
        invoke_depot_downgrade(tools_dir, dest_root)
    else:
        print("Skipping DepotDownloader step (--skip-depot-downloader).")

    if not args.skip_gog_download:
        section("5. Downloading & Installing Fallout: London")
        install_folon_content(tools_dir, dest_root, args.folon_source_dir)
    else:
        print("Skipping Fallout: London download (--skip-gog-download).")

    section("6. Applying Proton Configs, Fixes & Shortcut")
    include_bugfixes = not args.skip_bugfix_patch
    if include_bugfixes and not args.non_interactive:
        print("\nOptional Community Bugfix Pack includes:")
        print("  - FixCanResumeStack.dll  : Fixes 60-second save/quicksave freeze")
        print("  - FOLON_QuestBugfixes.esp: Fixes Swan & Mitre, Fidei Defensor & Islington Flight 1984 Pig-Rat CTD")
        if re.match(r"^[Nn]", input("Install optional Community Bugfix Pack? [Y/n]: ").strip()):
            include_bugfixes = False

    app_id: Optional[int] = None
    if not args.skip_steam_shortcut:
        app_id = register_steam_linux_shortcut(
            script_root=script_root,
            steam_root=steam_root,
            dest_root=dest_root,
            proton_tool=args.proton,
            is_flatpak=is_flatpak,
            allow_steam_restart=(args.test_steam_root is None and args.test_home is None),
        )
        create_linux_desktop_entry(home, dest_root, app_id, is_flatpak)
    else:
        quoted_exe = f'"{str(dest_root / "f4se_loader.exe")}"'
        app_id = compute_nonsteam_appid(quoted_exe, "Fallout: London")

    compat_base = (steam_root / "steamapps/compatdata") if steam_root else (dest_root / "_ProtonPrefix")
    proton_prefix_root = compat_base / str(app_id)
    install_overlay_and_proton_prefix(script_root, tools_dir, dest_root, proton_prefix_root, include_bugfixes, args.force_config, args.bugfix_archive)
    test_install_integrity(dest_root, include_bugfixes)

    print("\n==========================================================")
    print(" Fallout: London (Linux / Steam Deck) install complete!")
    print(f" Game folder  : {dest_root}")
    print(f" Proton prefix: {proton_prefix_root}")
    print(" Restart Steam (or return to Gaming Mode) to launch 'Fallout: London' directly.")
    print(" Your Steam Fallout 4 / Creation Club prefix (377160) stays untouched.")
    print("==========================================================")
    return 0


if __name__ == "__main__":
    sys.exit(main())
