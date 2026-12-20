"""Small synthetic files exercise packaging without running Windows binaries."""
import contextlib
import io
import json
from pathlib import Path
import struct
import tempfile
import unittest
import zipfile

from scripts import bundle as b

VERSION = "3.0.24"


def fixture(folder):
    root = folder / "VLCPortable.vl"
    for d in ("App/AppInfo", "Data/VLC", "Data/TraceGuard", "Other/Source", "App/VLC/plugins"):
        (root / d).mkdir(parents=True, exist_ok=True)
    pe = bytearray(12000)
    pe[:2] = b"MZ"
    struct.pack_into("<I", pe, 60, 128)
    pe[128:134] = b"PE\0\0\x64\x86"
    for p in ("VLCPortable.exe", "App/VLC/vlc.exe", "App/VLC/libvlc.dll"):
        (root / p).write_bytes(pe)
    for p in ("appicon.ico", "appicon_16.png", "appicon_32.png"):
        (root / "App/AppInfo" / p).write_bytes(b"sample")
    for p in ("installer.ini", "help.html"):
        (root / ("Other/Source" if p.endswith("ini") else "") / p).write_bytes(
            (b.TEMPLATE.parent / p).read_bytes())
    return root


def installers(folder, root):
    env = {"PACKAGE_ID": "VLCPortable.vl", "PACKAGE_VERSION": VERSION + ".0"}
    for name, key in [("custom-nsis", "CUSTOM"), ("official", "OFFICIAL")]:
        path = folder / (name + ".paf.exe")
        path.write_bytes((root / "VLCPortable.exe").read_bytes() + name.encode())
        sha = b.digest(path)
        Path(str(path) + ".json").write_text(json.dumps({
            "app_id": "VLCPortable.vl", "folder": root.name,
            "version": VERSION + ".0", "engine": name, "sha256": sha}))
        env[key + "_FILE"] = str(path)
        env[key + "_SHA"] = sha
    return env


class PackageTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        self.root = fixture(self.folder)
        self.dist = self.folder / "dist"
        self.enterContext(contextlib.redirect_stdout(io.StringIO()))

    def build(self):
        b.build_zip(self.root, self.dist, VERSION)

    def test_layout(self):
        self.build()
        with zipfile.ZipFile(next(self.dist.glob("*.zip"))) as z:
            self.assertTrue(all(n.startswith("VLCPortable.vl/") for n in z.namelist()))
            for p in ("VLCPortable.exe", "Data/VLC/", "Data/TraceGuard/", "help.html"):
                self.assertIn("VLCPortable.vl/" + p, z.namelist())
            text = z.read("VLCPortable.vl/App/AppInfo/appinfo.ini").decode().splitlines()
            for line in ("AppID=VLCPortable.vl", "Start=VLCPortable.exe",
                         "Type=PortableApps.comFormat", "PackageVersion=3.0.24.0"):
                self.assertIn(line, text)

    def test_legacy_id_rejected(self):
        ini = b.metadata(VERSION).replace("VLCPortable.vl", "VLCPortable")
        with self.assertRaisesRegex(ValueError, "AppID"):
            b.verify_identity(ini, VERSION)

    def test_wrong_root(self):
        self.root = self.root.rename(self.folder / "VLCPortable")
        with self.assertRaisesRegex(ValueError, "Incorrect app folder"):
            self.build()

    def test_user_data_rejected(self):
        (self.root / "Data/VLC/vlcrc").touch()
        with self.assertRaisesRegex(ValueError, "User data"):
            self.build()

    def test_stranded_profile_rejected(self):
        (self.root / "App/VLC/portable").mkdir()
        with self.assertRaisesRegex(ValueError, "profile"):
            self.build()

    def test_version(self):
        for bad in ("3.0", "3.0.24 (VL)", "3.0.24\n", "3.0.65536", "../3.0.24"):
            with self.assertRaises(ValueError):
                b.metadata(bad)

    def test_all_output_modes(self):
        env = installers(self.folder, self.root)
        for mode, count in [("custom-nsis", 1), ("official", 1), ("both", 2), ("zip-only", 0)]:
            with self.subTest(mode=mode):
                self.dist = self.folder / ("dist-" + mode)
                self.build()
                b.collect(self.dist, VERSION, mode, env if count else {})
                self.assertEqual(len(list(self.dist.glob("*.paf.exe"))), count)
                sums = (self.dist / "SHA256SUMS.txt").read_text().splitlines()
                self.assertEqual(len(sums), count + 1)
                for line in sums:
                    sha, name = line.split("  ")
                    self.assertEqual(b.digest(self.dist / name), sha)

    def test_bad_installer_hash(self):
        self.build()
        env = installers(self.folder, self.root)
        env["CUSTOM_SHA"] = "0" * 64
        with self.assertRaisesRegex(ValueError, "checksum"):
            b.collect(self.dist, VERSION, "custom-nsis", env)

    def test_wrong_installer_id(self):
        self.build()
        env = installers(self.folder, self.root)
        env["PACKAGE_ID"] = "VLCPortable"
        with self.assertRaisesRegex(ValueError, "AppID"):
            b.collect(self.dist, VERSION, "official", env)
