"""Addon icon (#60): the .toc IconTexture and the Lua icon uses resolve to a shipped, valid TGA,
and deploy/rollback ship it. The WoW client loads only BLP/TGA."""
import os
import re
import struct
import sys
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


if __name__ == "__main__":
    unittest.main(argv=[sys.argv[0]], verbosity=1)
