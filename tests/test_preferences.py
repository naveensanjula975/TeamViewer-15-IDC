"""Test preference discovery using temporary user and system directories."""

import importlib.util
import os
import tempfile
import unittest
from contextlib import ExitStack
from pathlib import Path
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[1] / "TeamViewer-15-idc.py"
spec = importlib.util.spec_from_file_location("idc", SCRIPT)
idc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(idc)


class PreferenceDiscovery(unittest.TestCase):
    def setUp(self):
        self.stack = ExitStack()
        self.addCleanup(self.stack.close)
        root = Path(self.stack.enter_context(tempfile.TemporaryDirectory()))
        self.stack.enter_context(patch.object(idc, "SYSTEM_ROOT", root / "system"))
        self.home = root / "home"
        self.directory = self.home / "Library" / "Preferences"
        self.directory.mkdir(parents=True)
        self.path = self.directory / "com.teamviewer.TeamViewer.plist"

    def discover(self):
        return idc.preferences(self.stack, self.home, os.getuid())

    def test_missing_directories_are_not_created(self):
        self.directory.rmdir()
        self.assertEqual(self.discover(), [])
        self.assertFalse(self.directory.exists())
        self.assertFalse(idc.SYSTEM_ROOT.exists())

    def test_both_supported_names_preserve_original_case(self):
        second = self.directory / "COM.TeamViewer.TeamViewer.Preferences.PLIST"
        self.path.touch()
        second.touch()
        self.assertCountEqual(
            [(pref.scope, pref.path) for pref in self.discover()],
            [("User", self.path), ("User", second)],
        )

    def test_file_removed_after_listing_is_ignored(self):
        with patch.object(idc.os, "listdir", return_value=[self.path.name]):
            self.assertEqual(self.discover(), [])

    def test_wrong_owner_is_rejected(self):
        self.path.touch()
        with self.assertRaisesRegex(RuntimeError, "Unsafe preference file"):
            idc.preferences(self.stack, self.home, self.path.stat().st_uid + 1)

    def test_hard_link_is_rejected(self):
        self.path.touch()
        os.link(self.path, self.home / "other")
        with self.assertRaisesRegex(RuntimeError, "Unsafe preference file"):
            self.discover()

    def test_directory_with_preference_name_is_rejected(self):
        self.path.mkdir()
        with self.assertRaisesRegex(RuntimeError, "Unsafe preference file"):
            self.discover()

    def test_symlinked_preferences_directory_is_rejected(self):
        self.path.touch()
        target = self.home / "redirected"
        self.directory.rename(target)
        self.directory.symlink_to(target, target_is_directory=True)
        with self.assertRaises(OSError):
            self.discover()

    def test_directory_handle_stays_bound_to_original_after_replacement(self):
        self.path.touch()
        pref, = self.discover()
        self.directory.rename(self.home / "original")
        self.directory.mkdir()
        self.path.touch()

        pinned = os.stat(pref.path.name, dir_fd=pref.directory_fd)
        self.assertTrue(os.path.samestat(pinned, pref.original))
        self.assertFalse(os.path.samestat(pinned, self.path.stat()))
