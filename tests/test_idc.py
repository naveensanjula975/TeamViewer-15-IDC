"""Isolated tests. Never use the installed application or real preferences."""

import importlib.util
import io
import os
import plistlib
import shlex
import shutil
import subprocess
import sys
import tempfile
import unittest
from contextlib import ExitStack, redirect_stderr, redirect_stdout
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "TeamViewer-15-idc.py"
spec = importlib.util.spec_from_file_location("idc", SCRIPT)
idc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(idc)

SAMPLE = b"prefix\0IOPlatformExpertDevice\0IOPlatformSerialNumber\0ABCDEFGH\0end"
UNRELATED = b"IOPlatformExpertOther!\0IOPlatformSerialNumber\0too-long!\0"


class MacWorkflow(unittest.TestCase):
    def setUp(self):
        self.stack = ExitStack()
        self.addCleanup(self.stack.close)
        self.root = Path(self.stack.enter_context(tempfile.TemporaryDirectory()))
        self.app = self.root / "Test App.app"
        self.home = self.root / "nonstandard home"
        self.prefs = self.home / "Library/Preferences"
        self.prefs.mkdir(parents=True)
        self.pref = self.prefs / "com.TeamViewer.TeamViewer.plist"
        self.pref.write_bytes(b"settings")
        self.contents = self.app / "Contents"
        self.info = self.contents / "Info.plist"
        self.files = [self.contents / name for name in idc.BINARIES]
        for index, path in enumerate(self.files):
            path.parent.mkdir(exist_ok=True, parents=True)
            path.write_bytes(SAMPLE * 2 if index < 2 else UNRELATED)
            path.chmod(0o755)
        self.info.write_bytes(plistlib.dumps({
            "CFBundleIdentifier": idc.BUNDLE_ID,
            "CFBundleExecutable": "TeamViewer",
            "CFBundleShortVersionString": "15.84.8",
        }))
        self.user = SimpleNamespace(pw_dir=str(self.home), pw_uid=os.getuid())
        self.stack.enter_context(patch.multiple(
            idc, APP=self.app, SYSTEM_ROOT=self.root / "system", BACKUP_PARENT=self.root,
        ))
        self.stack.enter_context(patch.object(sys, "platform", "darwin"))
        self.stack.enter_context(patch.object(idc, "invoking_user", return_value=self.user))
        self.run_tool = self.stack.enter_context(patch.object(idc, "run", side_effect=self.tool))
        self.processes = self.stack.enter_context(
            patch.object(idc, "process_paths", return_value=["/sbin/launchd"])
        )
        self.log = self.stack.enter_context(redirect_stdout(io.StringIO()))
        self.errors = self.stack.enter_context(redirect_stderr(io.StringIO()))

    @staticmethod
    def tool(command, *args, **kwargs):
        if command == "/usr/bin/ditto":
            shutil.copytree(*args)
        elif command != "/usr/bin/codesign":
            raise AssertionError(command)

    def settings(self):
        return idc.preferences(self.stack, self.home, self.user.pw_uid)

    def apply(self, answer="APPLY"):
        with patch.object(os, "geteuid", return_value=0), patch("builtins.input", return_value=answer):
            return idc.main(["--apply"])

    def assert_originals(self):
        self.assertEqual(self.pref.read_bytes(), b"settings")
        self.assertEqual(self.files[0].read_bytes(), SAMPLE * 2)
        self.assertEqual(self.files[1].read_bytes(), SAMPLE * 2)

    def test_help_explains_commands_and_cancellation_without_checking_app(self):
        with patch.object(idc, "check_bundle", side_effect=AssertionError):
            with self.assertRaises(SystemExit) as result:
                idc.main(["--help"])
        self.assertEqual(result.exception.code, 0)
        help_text = self.log.getvalue()
        self.assertIn(idc.BANNER, help_text)
        self.assertIn(f"python3 {SCRIPT.name} --check", help_text)
        self.assertIn(f"sudo python3 -I {SCRIPT.name} --apply", help_text)
        self.assertIn("Press Enter without typing to cancel", help_text)
        self.run_tool.assert_not_called()

    def test_check_displays_mode_progress_and_result(self):
        self.assertEqual(idc.main([]), 0)
        report = self.log.getvalue()
        self.assertTrue(report.startswith(f"{idc.BANNER}\nRead-only check"))
        self.assertIn(f"python3 {SCRIPT.name} --help", report)
        self.assertIn(f"User: {self.pref}", report)
        self.assertIn("[4/4] Running processes", report)
        self.assertIn("No running TeamViewer processes found", report)
        self.assertTrue(report.rstrip().endswith("No changes made."))

    def test_default_and_explicit_checks_are_read_only(self):
        for args in ([], ["--check"], ["--dry-run"]):
            with self.subTest(args=args), patch("builtins.input", side_effect=AssertionError):
                self.run_tool.reset_mock()
                self.processes.reset_mock()
                self.assertEqual(idc.main(args), 0, self.errors.getvalue())
                self.run_tool.assert_called_once()
                self.processes.assert_called_once_with()
                verify = self.run_tool.call_args.args
                self.assertIn("--verify", verify)
                self.assertIn("--all-architectures", verify)
                self.assertIn(f"-R={idc.REQUIREMENT}", verify)
                self.assert_originals()
                self.assertFalse(list(self.root.glob("TeamViewer-IDC-*")))

    def test_apply_needs_root_and_exact_option(self):
        with patch.object(os, "geteuid", return_value=501):
            self.assertEqual(idc.main(["--apply"]), 1)
        with self.assertRaises(SystemExit):
            idc.main(["--app"])
        with self.assertRaises(SystemExit):
            idc.main(["--check", "--apply"])
        self.run_tool.assert_not_called()

    def test_wrong_platform(self):
        with patch.object(sys, "platform", "linux"):
            self.assertEqual(idc.main([]), 1)
        self.run_tool.assert_not_called()

    def test_preferences_are_narrowly_scoped(self):
        for name in ("notteamviewer.plist", "com.teamviewer.host.plist", self.pref.name + ".bak"):
            (self.prefs / name).touch()
        self.assertEqual([p.path for p in self.settings()], [self.pref])
        self.pref.unlink()
        self.assertEqual(self.settings(), [])

    def test_unsafe_preference_link_is_rejected(self):
        self.pref.unlink()
        self.pref.symlink_to(self.info)
        with self.assertRaisesRegex(RuntimeError, "Unsafe"):
            self.settings()

    def test_missing_helper_and_malformed_metadata_fail_before_changes(self):
        self.files[-1].unlink()
        self.assertEqual(self.apply(), 1)
        self.files[-1].symlink_to(self.files[0])
        self.assertEqual(self.apply(), 1)
        self.info.write_bytes(b"not a plist")
        self.assertEqual(self.apply(), 1)
        self.run_tool.assert_not_called()
        self.assert_originals()

    def test_wrong_version_and_product(self):
        metadata = plistlib.loads(self.info.read_bytes())
        for key, value in (("CFBundleShortVersionString", "16.0"), ("CFBundleIdentifier", "other")):
            self.info.write_bytes(plistlib.dumps({**metadata, key: value}))
            self.assertEqual(self.apply(), 1)
        self.run_tool.assert_not_called()
        self.assert_originals()

    def test_no_matches_fails_without_prompt_or_writes(self):
        for path in self.files:
            path.write_bytes(UNRELATED)
        with patch("builtins.input", side_effect=AssertionError):
            self.assertEqual(idc.main([]), 1)
        self.assertIn("No supported fields", self.errors.getvalue())
        self.assertTrue(all(path.read_bytes() == UNRELATED for path in self.files))

    def test_failed_vendor_verification_stops_before_scan(self):
        self.run_tool.side_effect = RuntimeError("invalid signature")
        with patch.object(idc, "scan", side_effect=AssertionError):
            self.assertEqual(self.apply(), 1)
        self.assert_originals()

    def test_decline_and_running_app_create_no_backups(self):
        self.assertEqual(self.apply(""), 1)
        self.processes.return_value = ["/sbin/launchd", str(self.files[1])]
        self.assertEqual(idc.main([]), 0)
        self.assertIn("TeamViewer is running", self.log.getvalue())
        self.assertEqual(self.apply(), 1)
        self.assertIn("Quit TeamViewer", self.errors.getvalue())
        self.assertFalse(list(self.root.glob("TeamViewer-IDC-*")))
        self.assert_originals()

    def test_empty_preferences_still_require_confirmation(self):
        self.pref.unlink()
        with patch.object(os, "geteuid", return_value=0):
            with patch("builtins.input", side_effect=EOFError) as prompt:
                self.assertEqual(idc.main(["--apply"]), 130)
                prompt.assert_called_once()
                self.assertIn("Enter to cancel", prompt.call_args.args[0])
        report = self.log.getvalue()
        self.assertTrue(report.startswith(f"{idc.BANNER}\nApply mode"))
        self.assertIn("Remote access may stop working", report)
        self.assertIn("No matching preferences", report)
        self.assertNotIn("listed preferences will move", report)
        self.assertFalse(list(self.root.glob("TeamViewer-IDC-*")))
        self.assertEqual(self.files[0].read_bytes(), SAMPLE * 2)

    def test_staged_copy_must_match_the_confirmed_plan(self):
        def change_copy(command, *args, **kwargs):
            result = self.tool(command, *args, **kwargs)
            if command == "/usr/bin/ditto":
                staged_main = args[-1] / "Contents" / idc.BINARIES[0]
                staged_main.write_bytes(SAMPLE)
            return result

        self.run_tool.side_effect = change_copy
        self.assertEqual(self.apply(), 1)
        self.assertIn("Bundle contents changed", self.errors.getvalue())
        self.assertFalse(list(self.root.glob("TeamViewer-IDC-*")))
        self.assert_originals()

    def test_restart_during_preparation_leaves_everything_untouched(self):
        with patch.object(idc, "is_running", side_effect=[False, True]):
            self.assertEqual(self.apply(), 1)
        self.assertIn("started during preparation", self.errors.getvalue())
        self.assertFalse(list(self.root.glob("TeamViewer-IDC-*")))
        self.assert_originals()

    def test_replaced_preference_is_never_moved(self):
        prefs = self.settings()
        self.pref.rename(self.prefs / "previous")
        self.pref.write_bytes(b"replacement")
        with self.assertRaisesRegex(RuntimeError, "changed since"):
            idc.install(self.app, self.root / "missing.app", prefs)
        self.assertEqual(self.pref.read_bytes(), b"replacement")
        self.assertEqual((self.prefs / "previous").read_bytes(), b"settings")

    def test_signing_or_verification_failure_discards_staging_only(self):
        for failure in ("--sign", "--verify"):
            def fail_tool(command, *args, **kwargs):
                if failure in args and args[-1] != self.app:
                    if failure == "--sign" or not any(str(a).startswith("-R=") for a in args):
                        raise RuntimeError("signing error")
                return self.tool(command, *args, **kwargs)

            self.run_tool.side_effect = fail_tool
            self.assertEqual(self.apply(), 1)
            self.assertIn("signing error", self.errors.getvalue())
            self.assertFalse(list(self.root.glob("TeamViewer-IDC-*")))
            self.assert_originals()

    @unittest.skipUnless(sys.platform == "darwin", "requires Darwin renameatx_np")
    def test_apply_exchanges_bundles_and_keeps_originals(self):
        self.assertEqual(self.apply(), 0, self.errors.getvalue())
        backup, = self.root.glob("TeamViewer-IDC-*")
        self.assertIn(f"Recovery directory: {backup}", self.log.getvalue())
        self.assertIn("Restart macOS", self.log.getvalue())
        self.assertEqual(backup.stat().st_mode & 0o777, 0o700)
        self.assertEqual((backup / "User" / self.pref.name).read_bytes(), b"settings")
        self.assertFalse(self.pref.exists())
        for path in self.files[:2]:
            saved = backup / self.app.name / path.relative_to(self.app)
            self.assertEqual(saved.read_bytes(), SAMPLE * 2)
            self.assertNotEqual(path.read_bytes(), SAMPLE * 2)
            self.assertEqual(path.stat().st_size, len(SAMPLE * 2))
        self.assertEqual(self.files[0].read_bytes(), self.files[1].read_bytes())
        self.assertEqual(self.files[2].read_bytes(), UNRELATED)
        signs = [c.args[-1] for c in self.run_tool.call_args_list if "--sign" in c.args]
        self.assertEqual(signs, [backup / self.app.name / "Contents" / idc.BINARIES[1],
                                 backup / self.app.name])

    @unittest.skipUnless(sys.platform == "darwin", "requires Darwin renameatx_np")
    def test_exchange_error_rolls_back_preferences(self):
        with self.assertRaises(OSError):
            idc.install(self.app, self.root / "missing.app", self.settings())
        self.assert_originals()

    @unittest.skipUnless(sys.platform == "darwin", "requires Darwin renameatx_np")
    def test_rollback_never_overwrites_recreated_preferences(self):
        original_rename = idc.rename

        def fail_swap(source, target, **kwargs):
            if kwargs.get("flags") == idc.RENAME_SWAP:
                self.pref.write_bytes(b"new settings")
                raise OSError("swap failed")
            original_rename(source, target, **kwargs)

        with patch.object(idc, "rename", side_effect=fail_swap):
            self.assertEqual(self.apply(), 1)
        backup, = self.root.glob("TeamViewer-IDC-*")
        self.assertEqual((backup / "User" / self.pref.name).read_bytes(), b"settings")
        self.assertEqual(self.pref.read_bytes(), b"new settings")
        self.assertIn("Backup retained", self.errors.getvalue())

    def signed_tool(self, command, *args, **kwargs):
        """Like codesign, reject the publisher requirement for an edited bundle."""
        if any(str(arg).startswith("-R=") for arg in args):
            if (args[-1] / "Contents" / idc.BINARIES[0]).read_bytes() != SAMPLE * 2:
                raise RuntimeError("codesign failed: requirement not satisfied")
        return self.tool(command, *args, **kwargs)

    def applied_backup(self):
        """Apply the edit, then recreate preferences as TeamViewer would on launch."""
        self.run_tool.side_effect = self.signed_tool
        self.assertEqual(self.apply(), 0, self.errors.getvalue())
        backup, = self.root.glob("TeamViewer-IDC-*")
        self.edited = self.files[0].read_bytes()
        self.pref.write_bytes(b"new settings")
        return backup

    def restore(self, backup, answer="RESTORE"):
        with patch.object(os, "geteuid", return_value=0):
            with patch("builtins.input", side_effect=[answer]):
                return idc.main(["--restore", str(backup)])

    def assert_not_restored(self, backup):
        self.assertEqual(self.files[0].read_bytes(), self.edited)
        self.assertEqual(self.pref.read_bytes(), b"new settings")
        saved_main = backup / self.app.name / "Contents" / idc.BINARIES[0]
        self.assertEqual(saved_main.read_bytes(), SAMPLE * 2)
        self.assertEqual((backup / "User" / self.pref.name).read_bytes(), b"settings")

    @unittest.skipUnless(sys.platform == "darwin", "requires Darwin renameatx_np")
    def test_restore_returns_originals_and_keeps_what_it_replaced(self):
        backup = self.applied_backup()
        self.assertEqual(self.restore(backup), 0, self.errors.getvalue())
        self.assert_originals()
        edited_main = backup / self.app.name / "Contents" / idc.BINARIES[0]
        self.assertEqual(edited_main.read_bytes(), self.edited)
        replaced = backup / "Replaced" / "User" / self.pref.name
        self.assertEqual(replaced.read_bytes(), b"new settings")
        self.assertFalse((backup / "User" / self.pref.name).exists())
        self.assertIn("Restart macOS", self.log.getvalue())

    @unittest.skipUnless(sys.platform == "darwin", "requires Darwin renameatx_np")
    def test_apply_prints_a_restore_command_that_works_when_pasted(self):
        with patch.object(idc, "BACKUP_PARENT", self.root / "Application Support"):
            idc.BACKUP_PARENT.mkdir()
            self.assertEqual(self.apply(), 0, self.errors.getvalue())
            backup, = idc.BACKUP_PARENT.iterdir()
        command, = [line for line in self.log.getvalue().splitlines() if "sudo" in line]
        self.assertEqual(
            shlex.split(command),
            ["sudo", "python3", "-I", SCRIPT.name, "--restore", str(backup)],
        )

    @unittest.skipUnless(sys.platform == "darwin", "requires Darwin renameatx_np")
    def test_restore_works_when_the_edited_app_was_deleted(self):
        backup = self.applied_backup()
        shutil.rmtree(self.app)
        self.assertEqual(self.restore(backup), 0, self.errors.getvalue())
        self.assert_originals()

    @unittest.skipUnless(sys.platform == "darwin", "requires Darwin renameatx_np")
    def test_restore_sets_aside_new_preferences_when_none_were_backed_up(self):
        self.pref.unlink()
        backup = self.applied_backup()
        self.assertEqual(self.restore(backup), 0, self.errors.getvalue())
        self.assertFalse(self.pref.exists())
        replaced = backup / "Replaced" / "User" / self.pref.name
        self.assertEqual(replaced.read_bytes(), b"new settings")

    @unittest.skipUnless(sys.platform == "darwin", "requires Darwin renameatx_np")
    def test_restore_needs_root_and_confirmation(self):
        backup = self.applied_backup()
        with patch.object(os, "geteuid", return_value=501):
            self.assertEqual(idc.main(["--restore", str(backup)]), 1)
        self.assertIn("requires sudo", self.errors.getvalue())
        self.assertEqual(self.restore(backup, ""), 1)
        self.assertIn("Cancelled", self.errors.getvalue())
        self.assert_not_restored(backup)

    @unittest.skipUnless(sys.platform == "darwin", "requires Darwin renameatx_np")
    def test_restore_stops_if_teamviewer_runs_before_or_after_confirmation(self):
        backup = self.applied_backup()
        for running in ([True], [False, True]):
            with self.subTest(running=running):
                with patch.object(idc, "is_running", side_effect=running):
                    self.assertEqual(self.restore(backup), 1)
                self.assertIn("TeamViewer", self.errors.getvalue())
                self.assert_not_restored(backup)

    @unittest.skipUnless(sys.platform == "darwin", "requires Darwin renameatx_np")
    def test_restore_rejects_a_backup_that_holds_the_edited_app(self):
        backup = self.applied_backup()
        self.assertEqual(self.restore(backup), 0, self.errors.getvalue())
        self.assertEqual(self.restore(backup), 1)
        self.assertIn("requirement not satisfied", self.errors.getvalue())
        self.assert_originals()

    @unittest.skipUnless(sys.platform == "darwin", "requires Darwin renameatx_np")
    def test_restore_rejects_untrusted_directories(self):
        backup = self.applied_backup()
        outside = self.home / backup.name
        shutil.copytree(backup, outside)
        link = self.root / "TeamViewer-IDC-link"
        link.symlink_to(backup)
        shared = self.root / "TeamViewer-IDC-shared"
        shutil.copytree(backup, shared)
        shared.chmod(0o755)
        renamed = self.root / "Other"
        shutil.copytree(backup, renamed)
        for path in (outside, link, shared, renamed, self.root / "TeamViewer-IDC-missing"):
            with self.subTest(path=path):
                self.assertEqual(self.restore(path), 1)
                self.assert_not_restored(backup)

    @unittest.skipUnless(sys.platform == "darwin", "requires Darwin renameatx_np")
    def test_restore_rejects_preferences_from_another_account(self):
        backup = self.applied_backup()
        self.pref.unlink()
        self.user.pw_uid += 1
        self.assertEqual(self.restore(backup), 1)
        self.assertIn("Unsafe preference file", self.errors.getvalue())
        self.assertEqual((backup / "User" / self.pref.name).read_bytes(), b"settings")
        self.assertFalse(self.pref.exists())

    @unittest.skipUnless(sys.platform == "darwin", "requires Darwin renameatx_np")
    def test_restore_rolls_back_preferences_if_the_app_exchange_fails(self):
        backup = self.applied_backup()
        original_rename = idc.rename

        def fail_swap(source, target, **kwargs):
            if kwargs.get("flags") == idc.RENAME_SWAP:
                raise OSError("swap failed")
            original_rename(source, target, **kwargs)

        with patch.object(idc, "rename", side_effect=fail_swap):
            self.assertEqual(self.restore(backup), 1)
        self.assertIn("swap failed", self.errors.getvalue())
        self.assert_not_restored(backup)


class SystemChecks(unittest.TestCase):
    def test_tool_failure_and_timeout_are_not_silent(self):
        result = subprocess.CompletedProcess([], 1, "", "bad signature")
        with patch.object(subprocess, "run", return_value=result):
            with self.assertRaisesRegex(RuntimeError, "bad signature"):
                idc.verify(Path("sample.app"), vendor=True)
        with patch.object(subprocess, "run", side_effect=subprocess.TimeoutExpired("codesign", 180)):
            with self.assertRaises(subprocess.TimeoutExpired):
                idc.verify(Path("sample.app"), vendor=True)

    def test_running_check_matches_only_the_expected_app(self):
        app = Path("/Applications/TeamViewer.app")
        for path, expected in (
            (f"{app}/Contents/MacOS/TeamViewer_Service", True),
            ("/Applications/TeamViewer.app.old/Contents/MacOS/TeamViewer", False),
            ("/private/tmp/TeamViewer.app/Contents/MacOS/TeamViewer", False),
        ):
            with self.subTest(path=path), patch.object(idc, "process_paths", return_value=[path]):
                self.assertEqual(idc.is_running(app), expected)

    def test_process_lookup_errors_are_not_reported_as_stopped(self):
        with patch.object(idc, "process_paths", side_effect=RuntimeError("lookup failed")):
            with self.assertRaisesRegex(RuntimeError, "lookup failed"):
                idc.is_running(Path("sample.app"))

    @unittest.skipUnless(sys.platform == "darwin", "requires Darwin libproc")
    def test_process_paths_include_root_services(self):
        # launchd runs as root, even when the tests use a standard account.
        self.assertIn("/sbin/launchd", idc.process_paths())

    def test_sudo_uid_selects_account_and_direct_root_is_rejected(self):
        with patch.object(os, "geteuid", return_value=0), patch.dict(os.environ, clear=True):
            with self.assertRaises(RuntimeError):
                idc.invoking_user()
            os.environ["SUDO_UID"] = "501"
            with patch("pwd.getpwuid") as lookup:
                idc.invoking_user()
                lookup.assert_called_once_with(501)
