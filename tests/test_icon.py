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
TEX = "Interface\\AddOns\\GearMeter\\Media\\GearMeter-icon"
TGA = "Media/GearMeter-icon.tga"
MIN_TEX = "Interface\\AddOns\\GearMeter\\Media\\GearMeter-minimap"
MIN_TGA = "Media/GearMeter-minimap.tga"


def read(rel):
    with open(os.path.join(ROOT, rel), encoding="utf-8") as f:
        return f.read()


class IconTest(unittest.TestCase):
    def test_toc_icon_points_at_shipped_tga(self):
        m = re.search(r"^## IconTexture:\s*(.+?)\s*$", read("GearMeter.toc"), re.M)
        self.assertEqual(m.group(1), TEX)  # no extension: the client appends it
        self.assertTrue(os.path.isfile(os.path.join(ROOT, TGA)))

    def test_tga_header(self):
        for rel in (TGA, MIN_TGA):
            with open(os.path.join(ROOT, rel), "rb") as f:
                data = f.read()
            self.assertEqual((data[0], data[1], data[2]), (0, 0, 2), rel)  # no id, no palette, uncompressed true-colour
            w, h = struct.unpack("<HH", data[12:16])
            self.assertEqual((w, h, data[16]), (128, 128, 32), rel)
            self.assertEqual(len(data), 18 + 128 * 128 * 4, rel)

    def test_lua_uses_new_icon_only(self):
        lua = read("GearMeter.lua")
        self.assertNotIn("INV_Misc_Spyglass_02", lua)
        # the addon icon is the window portrait only; the minimap button has its own file (#178)
        self.assertEqual(lua.count(TEX.replace("\\", "\\\\") + '"'), 1)
        self.assertEqual(lua.count(MIN_TEX.replace("\\", "\\\\") + '"'), 1)
        self.assertRegex(lua, r'local MINIMAP_ICON = "' + re.escape(MIN_TEX.replace("\\", "\\\\")) + '"')

    def test_minimap_icon_is_separate_from_addon_icon(self):
        """#178 regression: the simple gauge replaced the shared addon icon everywhere. The addon icon must
        stay the original art; the gauge lives only in the minimap file."""
        with open(os.path.join(ROOT, TGA), "rb") as f:
            addon = f.read()
        with open(os.path.join(ROOT, MIN_TGA), "rb") as f:
            mini = f.read()
        self.assertNotEqual(addon, mini)
        self.assertFalse(self.reads_at_20px(addon), "addon icon is the simple minimap gauge again")

    @staticmethod
    def reads_at_20px(data):
        """True when the TGA is the simple icon: >=96% of pixels decisively dark or bright."""
        px = data[18:]
        flat = []
        for i in range(128 * 128):
            b, g, r = px[i * 4:i * 4 + 3]
            flat.append(0.299 * r + 0.587 * g + 0.114 * b)
        return sum(1 for v in flat if v < 70 or v > 150) / len(flat) >= 0.96

    def test_icon_reads_at_minimap_size(self):
        """#178: the minimap button draws the icon at 20px. A single bold glyph survives that; a detailed
        picture turns to mud. Shrink to 20x20 and require two clear tones (dark field, bright glyph) with
        a glyph that covers a real share of the square. Applies to the minimap file."""
        with open(os.path.join(ROOT, MIN_TGA), "rb") as f:
            data = f.read()
        px = data[18:]
        lum = [[0] * 128 for _ in range(128)]
        for y in range(128):
            for x in range(128):
                b, g, r = px[(y * 128 + x) * 4:(y * 128 + x) * 4 + 3]
                lum[y][x] = 0.299 * r + 0.587 * g + 0.114 * b
        n, step = 20, 128 / 20
        small = []
        for j in range(n):
            for i in range(n):
                x0, x1, y0, y1 = int(i * step), int((i + 1) * step), int(j * step), int((j + 1) * step)
                cell = [lum[y][x] for y in range(y0, y1) for x in range(x0, x1)]
                small.append(sum(cell) / len(cell))
        flat = [v for row in lum for v in row]
        decisive = sum(1 for v in flat if v < 70 or v > 150) / len(flat)
        bright = sum(1 for v in small if v > 150) / len(small)
        self.assertGreaterEqual(decisive, 0.96, "icon is mid-tone mush at 20px (%.2f decisive)" % decisive)
        self.assertTrue(0.12 <= bright <= 0.5, "bright glyph covers %.2f of the 20px icon" % bright)

    def test_icon_master_art_ships_in_repo(self):
        self.assertTrue(os.path.isfile(os.path.join(ROOT, "art/GearMeter-minimap-1024.png")))
        self.assertTrue(os.path.isfile(os.path.join(ROOT, "tools/make_icon.py")))

    def test_deploy_ships_the_icon(self):
        # deploy.ps1 and rollback.ps1 both take their file list from ShippedFiles
        shipped = read("tools/DeployHistory.ps1")
        self.assertIn("'%s'" % TGA, shipped)
        self.assertIn("'%s'" % MIN_TGA, shipped)

    def test_backup_and_rollback_with_nested_icon(self):
        """Backup over an install that has Media/ works, and rollback to a pre-icon backup (no icon in its
        manifest) restores lua + toc without a 'no recorded hash' failure."""
        ps = r"""
$ErrorActionPreference = 'Stop'
. '@ROOT@\tools\DeployHistory.ps1'
$t = '@TMP@'; $dest = Join-Path $t 'AddOns\GearMeter'; $hist = Join-Path $t 'hist'
New-Item -ItemType Directory -Force $dest | Out-Null
Set-Content -LiteralPath (Join-Path $dest 'GearMeter.lua') 'old'
Set-Content -LiteralPath (Join-Path $dest 'GearMeter.toc') '## Version: 0.1.0'
$null = Backup-Installed $dest $hist 'test'
Start-Sleep -Seconds 1
New-Item -ItemType Directory -Force (Join-Path $dest 'Media') | Out-Null
Set-Content -LiteralPath (Join-Path $dest 'Media\GearMeter-icon.tga') 'tga'
Set-Content -LiteralPath (Join-Path $dest 'GearMeter.lua') 'new'
$b = Backup-Installed $dest $hist 'test'
if (-not (Test-Path (Join-Path $b 'Media\GearMeter-icon.tga'))) { throw 'icon not backed up' }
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
                                os.path.join(tmp, "AddOns", "GearMeter"), "-HistoryDir", hist, "-To", backups[0]],
                               capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            with open(os.path.join(tmp, "AddOns", "GearMeter", "GearMeter.lua")) as f:
                self.assertEqual(f.read().strip(), "old")


if __name__ == "__main__":
    unittest.main(argv=[sys.argv[0]], verbosity=1)
