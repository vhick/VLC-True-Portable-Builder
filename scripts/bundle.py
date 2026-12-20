"""Create the portable ZIP, then check the requested shared installer outputs."""
import configparser
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import struct
import sys
import zipfile

APP_ID = "VLCPortable.vl"
LAUNCHER = "VLCPortable.exe"
ROOT = Path("out") / APP_ID
DIST = Path("dist")
TEMPLATE = Path(__file__).with_name("appinfo.ini.in")
INFO = "App/AppInfo/appinfo.ini"
ENGINES = {"zip-only": (), "custom-nsis": ("custom-nsis",),
           "official": ("official",), "both": ("custom-nsis", "official")}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def metadata(version):
    require(re.fullmatch(r"[0-9]{1,5}(?:\.[0-9]{1,5}){2}", version)
            and all(int(n) <= 65535 for n in version.split(".")), "Invalid VLC version")
    return TEMPLATE.read_text(encoding="utf8").format(version=version)


def verify_identity(text, version):
    ini = configparser.ConfigParser(interpolation=None)
    ini.read_string(text)
    for section, key, expected in [
        ("Format", "Type", "PortableApps.comFormat"),
        ("Details", "AppID", APP_ID),
        ("Details", "Name", "VLC Media Player Portable (VL)"),
        ("Control", "Start", LAUNCHER),
        ("Version", "DisplayVersion", version),
        ("Version", "PackageVersion", version + ".0"),
    ]:
        require(ini.get(section, key, fallback="") == expected, f"Unexpected {section}.{key}")


def check_binary(path, x64=False):
    with path.open("rb") as stream:
        header = stream.read(64)
        require(len(header) == 64 and header[:2] == b"MZ", f"Invalid executable {path}")
        stream.seek(struct.unpack_from("<I", header, 60)[0])
        signature = stream.read(6)
        require(len(signature) == 6 and signature[:4] == b"PE\0\0", f"Invalid PE {path}")
        if x64:
            require(signature[4:] == b"\x64\x86", f"Expected x64 binary {path}")


def zip_name(version):
    return f"{APP_ID}-v{version}-win64-b1r2.zip"


def build_zip(root, dist, version):
    require(root.name == APP_ID, "Incorrect app folder")
    entries = sorted(root.rglob("*"))
    for entry in [root, *entries]:
        attr = getattr(entry.lstat(), "st_file_attributes", 0)
        require(not entry.is_symlink() and not attr & stat.FILE_ATTRIBUTE_REPARSE_POINT,
                f"Unexpected link in package {entry}")
        if root / "Data" in entry.parents:
            require(entry.is_dir(), "User data must never be packaged")
    require(not (root / "App/VLC/portable").exists(), "VLC profile found inside App")
    for item in ["Data/VLC", "Data/TraceGuard", "App/VLC/plugins", "Other/Source"]:
        require((root / item).is_dir(), f"Missing folder {item}")
    for item in ["App/AppInfo/appicon.ico", "App/AppInfo/appicon_16.png",
                 "App/AppInfo/appicon_32.png", "help.html", "Other/Source/installer.ini"]:
        require((root / item).is_file(), f"Missing file {item}")
    for exe in (LAUNCHER, "App/VLC/vlc.exe", "App/VLC/libvlc.dll"):
        check_binary(root / exe, x64=True)
    require((root / LAUNCHER).stat().st_size > 10000, "Launcher is too small")
    ini = metadata(version)
    verify_identity(ini, version)
    (root / INFO).write_text(ini, encoding="utf8", newline="\r\n")
    dist.mkdir(parents=True, exist_ok=False)
    target = dist / zip_name(version)
    with zipfile.ZipFile(target, "x", zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
        for entry in [root, *sorted(root.rglob("*"))]:
            archive.write(entry, entry.relative_to(root.parent).as_posix())
    with zipfile.ZipFile(target) as archive:
        require(archive.testzip() is None, "ZIP integrity failure")
        require(all(n.startswith(APP_ID + "/") for n in archive.namelist()), "Wrong ZIP root")
        verify_identity(archive.read(f"{APP_ID}/{INFO}").decode("utf8"), version)
    print("Verified portable ZIP", target)


def collect(dist, version, choice, env):
    expected = ENGINES[choice]
    archive = dist / zip_name(version)
    require(list(dist.iterdir()) == [archive], "Missing ZIP or unexpected output files")
    if expected:
        require(env["PACKAGE_ID"] == APP_ID and env["PACKAGE_VERSION"] == version + ".0",
                "Packager returned the wrong AppID or version")
    for engine in expected:
        key = "CUSTOM" if engine == "custom-nsis" else "OFFICIAL"
        path = Path(env[key + "_FILE"])
        require(path.is_file() and path.name.endswith(".paf.exe"), f"Missing {engine} installer")
        check_binary(path)
        actual = digest(path)
        require(actual == env[key + "_SHA"].lower(), f"{engine} checksum mismatch")
        info = json.loads(Path(str(path) + ".json").read_text(encoding="utf-8-sig"))
        for name, value in [("app_id", APP_ID), ("folder", APP_ID), ("engine", engine),
                            ("version", version + ".0"), ("sha256", actual)]:
            require(info.get(name) == value, f"Wrong installer metadata {name}")
        target = dist / path.name
        require(not target.exists(), "Duplicate installer")
        shutil.copyfile(path, target)
        require(digest(target) == actual, "Installer copy failed")
    files = sorted(dist.iterdir())
    sums = "".join(f"{digest(p)}  {p.name}\n" for p in files)
    (dist / "SHA256SUMS.txt").write_text(sums, encoding="ascii", newline="\n")
    print(sums)


if __name__ == "__main__":
    version = os.environ["VLC_VERSION"]
    if sys.argv[1:] == ["zip"]:
        build_zip(ROOT, DIST, version)
        require((DIST / zip_name(version)).stat().st_size > 10_000_000, "ZIP is too small")
    elif sys.argv[1:] == ["collect"]:
        collect(DIST, version, os.environ["ENGINE"], os.environ)
    else:
        raise SystemExit("Use zip or collect")
