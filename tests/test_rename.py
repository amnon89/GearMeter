"""Rename UpgradeScout -> GearMeter: the shipped addon carries no old name except the
documented SavedVariables migration, the .toc loads GearMeter.lua, and the only slash
commands are /gm and /gearmeter."""
import os
import re
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OLD = re.compile(r"upgrade ?scout", re.I)


def read(name):
    with open(os.path.join(ROOT, name), encoding="utf-8") as f:
        return f.read()


class Rename(unittest.TestCase):
    def test_old_files_gone(self):
        for f in ("UpgradeScout.lua", "UpgradeScout.toc", "Media/UpgradeScout-icon.tga"):
            self.assertFalse(os.path.exists(os.path.join(ROOT, f)), f)

    def test_lua_has_no_old_name_except_migration(self):
        # the old name may appear only in InitDB's migration block (its comment and code)
        lines = read("GearMeter.lua").splitlines()
        start = next(i for i, l in enumerate(lines) if "function InitDB()" in l)
        end = next(i for i in range(start, len(lines)) if "GearMeterDB = GearMeterDB or {}" in lines[i])
        left = [(i + 1, l) for i, l in enumerate(lines) if OLD.search(l) and not start < i < end]
        self.assertEqual(left, [])
        code = [l for l in lines[start:end] if "UpgradeScoutDB" in l and not l.strip().startswith("--")]
        self.assertTrue(code, "migration from UpgradeScoutDB is missing")

    def test_toc(self):
        toc = read("GearMeter.toc")
        self.assertRegex(toc, r"(?m)^## Title: GearMeter\s*$")
        self.assertRegex(toc, r"(?m)^GearMeter\.lua\s*$")
        self.assertRegex(toc, r"(?m)^## SavedVariables: GearMeterDB, UpgradeScoutDB\s*$")
        self.assertRegex(toc, r"(?m)^## IconTexture: Interface\\AddOns\\GearMeter\\Media\\GearMeter-icon\s*$")
        left = [l for l in toc.splitlines() if OLD.search(l) and not l.startswith("## SavedVariables:")]
        self.assertEqual(left, [])

    def test_slash_commands(self):
        lua = read("GearMeter.lua")
        slash = dict(re.findall(r'(?m)^SLASH_(\w+)\s*=\s*"([^"]+)"', lua))
        self.assertEqual(slash, {"GEARMETER1": "/gm", "GEARMETER2": "/gearmeter"})
        self.assertIn("SlashCmdList.GEARMETER = function", lua)
        self.assertNotRegex(lua, r"/us\b|/scout\b")


if __name__ == "__main__":
    unittest.main(argv=[sys.argv[0]], verbosity=1)
