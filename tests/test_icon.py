"""Addon icon (#60): the .toc IconTexture and the Lua icon uses resolve to a shipped, valid TGA,
and deploy/rollback ship it. The WoW client loads only BLP/TGA."""
import os
import re
import struct
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEX = "Interface\\AddOns\\UpgradeScout\\Media\\UpgradeScout-icon"
TGA = "Media/UpgradeScout-icon.tga"


def read(rel):
    with open(os.path.join(ROOT, rel), encoding="utf-8") as f:
        return f.read()


class IconTest(unittest.TestCase):
    def test_toc_icon_points_at_shipped_tga(self):
        m = re.search(r"^## IconTexture:\s*(.+?)\s*$", read("UpgradeScout.toc"), re.M)
        self.assertEqual(m.group(1), TEX)  # no extension: the client appends it
        self.assertTrue(os.path.isfile(os.path.join(ROOT, TGA)))

    def test_tga_header(self):
        with open(os.path.join(ROOT, TGA), "rb") as f:
            data = f.read()
        self.assertEqual((data[0], data[1], data[2]), (0, 0, 2))  # no id, no palette, uncompressed true-colour
        w, h = struct.unpack("<HH", data[12:16])
        self.assertEqual((w, h, data[16]), (128, 128, 32))
        self.assertEqual(len(data), 18 + 128 * 128 * 4)

    def test_lua_uses_new_icon_only(self):
        lua = read("UpgradeScout.lua")
        self.assertNotIn("INV_Misc_Spyglass_02", lua)
        self.assertEqual(lua.count(TEX.replace("\\", "\\\\")), 2)  # minimap button + frame portrait

    def test_deploy_ships_the_icon(self):
        # deploy.ps1 and rollback.ps1 both take their file list from ShippedFiles
        self.assertIn("'%s'" % TGA, read("tools/DeployHistory.ps1"))

    def test_backup_and_rollback_with_nested_icon(self):
        """Backup over an install that has Media/ works, and rollback to a pre-icon backup (no icon in its
        manifest) restores lua + toc without a 'no recorded hash' failure."""
        ps = r"""
$ErrorActionPreference = 'Stop'
. '@ROOT@\tools\DeployHistory.ps1'
$t = '@TMP@'; $dest = Join-Path $t 'AddOns\UpgradeScout'; $hist = Join-Path $t 'hist'
New-Item -ItemType Directory -Force $dest | Out-Null
Set-Content -LiteralPath (Join-Path $dest 'UpgradeScout.lua') 'old'
Set-Content -LiteralPath (Join-Path $dest 'UpgradeScout.toc') '## Version: 0.1.0'
$null = Backup-Installed $dest $hist 'test'
Start-Sleep -Seconds 1
New-Item -ItemType Directory -Force (Join-Path $dest 'Media') | Out-Null
Set-Content -LiteralPath (Join-Path $dest 'Media\UpgradeScout-icon.tga') 'tga'
Set-Content -LiteralPath (Join-Path $dest 'UpgradeScout.lua') 'new'
$b = Backup-Installed $dest $hist 'test'
if (-not (Test-Path (Join-Path $b 'Media\UpgradeScout-icon.tga'))) { throw 'icon not backed up' }
"""
        with tempfile.TemporaryDirectory() as tmp:
            script = ps.replace("@ROOT@", ROOT).replace("@TMP@", tmp)
            r = subprocess.run(["powershell", "-NoProfile", "-NonInteractive", "-Command", script],
                               capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            hist = os.path.join(tmp, "hist")
            backups = sorted(d for d in os.listdir(hist) if os.path.isdir(os.path.join(hist, d)))
            self.assertEqual(len(backups), 2)
            r = subprocess.run(["powershell", "-NoProfile", "-NonInteractive", "-File",
                                os.path.join(ROOT, "tools", "rollback.ps1"), "-Destination",
                                os.path.join(tmp, "AddOns", "UpgradeScout"), "-HistoryDir", hist, "-To", backups[0]],
                               capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            with open(os.path.join(tmp, "AddOns", "UpgradeScout", "UpgradeScout.lua")) as f:
                self.assertEqual(f.read().strip(), "old")


if __name__ == "__main__":
    unittest.main(argv=[sys.argv[0]], verbosity=1)
