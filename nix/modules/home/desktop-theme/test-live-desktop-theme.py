import importlib.util
from pathlib import Path
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("audit", Path(__file__).with_name("audit-desktop-theme.py"))
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class LiveTheme(unittest.TestCase):
    def test_detects_drift_and_broken_links_without_changing_files(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            expected = root / "generated"
            expected.write_text("Everforest")
            live = root / "live"
            live.write_text("Minimal")
            broken = root / "broken"
            broken.symlink_to(root / "absent")
            kde = root / "kdeglobals"
            kde.write_text("[General]\nColorScheme=light\n[Colors:Window]\nBackgroundNormal=255,255,255\n")
            obsidian = root / "Notes/.obsidian/appearance.json"
            obsidian.parent.mkdir(parents=True)
            obsidian.write_text('{"cssTheme": "Minimal"}')
            settings = {"files": {str(live): str(expected), str(broken): str(expected)},
                        "kde": str(kde), "palettes": {"light": {"Colors:Window": {"BackgroundNormal": "239,235,212"}}},
                        "vaults": [str(root / "Notes")], "appearance": {"cssTheme": "Everforest"}}
            self.assertEqual(len(module.audit(settings)), 4)
            self.assertEqual(live.read_text(), "Minimal")
            self.assertTrue(broken.is_symlink())
            live.write_text("Everforest")
            broken.unlink()
            broken.symlink_to(expected)
            kde.write_text("[General]\nColorScheme=light\n[Colors:Window]\nBackgroundNormal=239,235,212\n")
            obsidian.write_text('{"cssTheme": "Everforest"}')
            self.assertEqual(module.audit(settings), [])

    def test_compares_numbers_by_value(self):
        # Nix's toINI writes 0.55 as 0.550000, while toJSON passes it on as 0.55.
        with tempfile.TemporaryDirectory() as directory:
            kde = Path(directory) / "kdeglobals"
            kde.write_text("[General]\nColorScheme=light\n[ColorEffects:Disabled]\nContrastAmount=0.550000\n")
            settings = {"files": {}, "kde": str(kde), "vaults": [], "appearance": {},
                        "palettes": {"light": {"ColorEffects:Disabled": {"ContrastAmount": 0.55}}}}
            self.assertEqual(module.audit(settings), [])

    def test_checks_the_palette_of_the_active_scheme(self):
        with tempfile.TemporaryDirectory() as directory:
            kde = Path(directory) / "kdeglobals"
            settings = {"files": {}, "kde": str(kde), "vaults": [], "appearance": {},
                        "palettes": {"light": {"WM": {"activeForeground": "1,1,1"}},
                                     "dark": {"WM": {"activeForeground": "9,9,9"}}}}
            for scheme, color, failures in (("dark", "9,9,9", 0), ("dark", "1,1,1", 1), ("other", "9,9,9", 1)):
                kde.write_text(f"[General]\nColorScheme={scheme}\n[WM]\nactiveForeground={color}\n")
                self.assertEqual(len(module.audit(settings)), failures, (scheme, color))

    def test_switched_programs_agree_with_kde(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            kde = root / "kdeglobals"
            kde.write_text("[General]\nColorScheme=dark\n")
            for name in ("light", "dark"):
                (root / name).mkdir()
            current = root / "current"
            settings = {"files": {}, "kde": str(kde), "vaults": [], "appearance": {},
                        "palettes": {"light": {}, "dark": {}},
                        "switched": {"current": str(current), "modes": {
                            name: {"name": name, "files": str(root / name)} for name in ("light", "dark")}}}
            self.assertEqual(len(module.audit(settings)), 1)
            for target, failures in (("light", 1), ("dark", 0)):
                current.unlink(missing_ok=True)
                current.symlink_to(root / target)
                self.assertEqual(len(module.audit(settings)), failures, target)


if __name__ == "__main__":
    unittest.main()
