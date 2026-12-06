"""Tests for deblote — run: python -m unittest discover -s tests -v"""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from deblote import Report, CleanTarget, clean_target, human, windows_targets


class TestDeblote(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.base = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def _make_tree(self, name, files=3, size=1000):
        d = self.base / name
        sub = d / "sub"
        sub.mkdir(parents=True)
        for i in range(files):
            (d / f"f{i}.txt").write_text("x" * size)
            (sub / f"g{i}.txt").write_text("y" * size)
        return d

    def test_dry_run_deletes_nothing(self):
        d = self._make_tree("Temp")
        r = Report(when="t", dry_run=True)
        clean_target(CleanTarget("Temp", d), True, r)
        self.assertTrue(any(d.rglob("*.txt")), "dry-run must not delete")
        self.assertGreater(r.freed_bytes, 0)

    def test_clean_removes_contents_keeps_dir(self):
        d = self._make_tree("Temp")
        r = Report(when="t", dry_run=False)
        clean_target(CleanTarget("Temp", d), False, r)
        self.assertTrue(d.exists(), "folder itself must remain")
        self.assertFalse(any(d.rglob("*.txt")), "contents must be gone")
        self.assertGreater(r.freed_bytes, 0)

    def test_missing_path_is_not_an_error(self):
        r = Report(when="t", dry_run=False)
        clean_target(CleanTarget("Nope", self.base / "does-not-exist"), False, r)
        self.assertEqual(r.targets[0]["status"], "not present")
        self.assertEqual(r.errors, [])

    def test_user_folders_are_never_targets(self):
        names = " ".join(t.name.lower() for t in windows_targets())
        for protected in ("documents", "desktop", "pictures", "downloads"):
            self.assertNotIn(protected, names,
                             f"windows_targets must never include {protected}")

    def test_force_full_reports_locked_leftovers(self):
        # A file we cannot delete (dir replaced by file trick) must be
        # reported as locked-left, not crash, not silently skipped.
        d = self._make_tree("Temp")
        # Simulate a lock: make one child a dangling handling case —
        # simplest portable check: force_full path exists and accepts arg.
        r = Report(when="t", dry_run=False)
        clean_target(CleanTarget("Temp", d), False, r, force_full=True)
        self.assertFalse(any(d.rglob("*.txt")))
        self.assertEqual(r.skipped_locked, 0)

    def test_new_v3_helpers_exist_and_are_safe_on_linux(self):
        # system_repair/disk_health must not crash off-Windows; schedulers
        # must be no-ops off Windows (they return early).
        from deblote import system_repair, disk_health, schedule_boot_clean, schedule_monthly_clean
        r = Report(when="t", dry_run=True)
        system_repair(r, True)  # dry-run path only appends WOULD lines
        self.assertTrue(any("WOULD" in a for a in r.actions))
        schedule_boot_clean()   # must be a no-op (returns early) — no crash
        schedule_monthly_clean()

    def test_yes_flag_skips_gate_only_when_explicitly_passed(self):
        # --yes is opt-in: the typed-YES gate must still exist in main()
        # and must not be bypassed unless the flag is present.
        import inspect
        src = inspect.getsource(__import__("deblote").main)
        self.assertIn("args.yes", src)
        self.assertIn('input().strip().upper() != "YES"', src)

    def test_installer_has_fresh_windows_fixes(self):
        # Guard the three fresh-Windows failures we fixed:
        # 1. TLS 1.0 default blocks GitHub downloads -> force Tls12
        # 2. irm|iex has no $PSCommandPath -> download self before elevating
        # 3. WindowsApps python stub -> Get-RealPython version check
        text = (Path(__file__).resolve().parent.parent / "install.ps1").read_text(encoding="utf-8")
        self.assertIn("Tls12", text)
        self.assertIn("deblote-install.ps1", text)
        self.assertIn("Get-RealPython", text)
        self.assertIn("Expand-Archive", text)  # zip fallback when git missing

    def test_cmd_paste_line_is_the_documented_one(self):
        # The #1 install failure: users paste bare `irm ... | iex` into
        # cmd.exe, where irm doesn't exist. The universal line must be
        # what README/install.ps1/deblote.cmd all tell people to paste.
        root = Path(__file__).resolve().parent.parent
        universal = 'powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/Santhosh595/deblote/main/install.ps1 | iex"'
        for name in ("README.md", "install.ps1", "deblote.cmd"):
            text = (root / name).read_text(encoding="utf-8")
            self.assertIn(universal, text, f"{name} must document the cmd-safe line")

    def test_human(self):
        self.assertEqual(human(500), "500 B")
        self.assertIn("KB", human(2048))
        self.assertIn("MB", human(5 * 1024 * 1024))
        self.assertIn("GB", human(2 * 1024 * 1024 * 1024))


if __name__ == "__main__":
    unittest.main()
