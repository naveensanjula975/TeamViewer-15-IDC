#!/usr/bin/env python3
"""Check the TeamViewer 15 full client on macOS or install an edited copy."""

import argparse
import ctypes
import mmap
import os
import platform
import plistlib
import re
import secrets
import shutil
import stat
import string
import subprocess
import sys
import tempfile
from contextlib import ExitStack
from pathlib import Path
from typing import NamedTuple
from xml.parsers.expat import ExpatError


APP = Path("/Applications/TeamViewer.app")
SCRIPT = Path(__file__).name
BANNER = """\
+-----------------------------------------+
|  <==  TeamViewer 15 IDC for macOS  ==>  |
+-----------------------------------------+"""
HELP = f"""From the script directory, use a regular macOS account.

1. Check the installation without making changes.
   python3 {SCRIPT} --check

2. Optional. Quit TeamViewer and stop its background services first.
   sudo python3 -I {SCRIPT} --apply

Review the paths before confirming. Press Enter without typing to cancel.
Editing the app replaces its publisher signature and may break remote access.
Keep another way to access this Mac and save the printed recovery path."""
SYSTEM_ROOT = Path("/")
BACKUP_PARENT = Path("/Library/Application Support")
BUNDLE_ID = "com.teamviewer.TeamViewer"
REQUIREMENT = (
    f'anchor apple generic and identifier "{BUNDLE_ID}" '
    'and certificate leaf[subject.OU] = "H7UGFBUGV6"'
)
BINARIES = (
    "MacOS/TeamViewer",
    "MacOS/TeamViewer_Service",
    "MacOS/TeamViewer_Desktop_Proxy",
    "Helpers/TeamViewer_Assignment",
    "Helpers/Restarter",
)
PREFERENCE_NAMES = {
    "com.teamviewer.teamviewer.plist",
    "com.teamviewer.teamviewer.preferences.plist",
}
# Only capture the fixed-width fields. Never overwrite arbitrary bytes after a prefix.
FIELDS = re.compile(
    rb"IOPlatformExpert(?P<device>Device)(?=\x00)"
    rb"|IOPlatformSerialNumber\x00(?P<serial>[a-zA-Z0-9]{8})(?=\x00)"
)


class Preference(NamedTuple):
    path: Path
    directory_fd: int
    scope: str
    original: os.stat_result


class Edit(NamedTuple):
    offset: int
    field: str
    original: bytes


def invoking_user():
    import pwd  # Only available on Unix.

    uid = os.geteuid()
    if uid == 0:
        uid = int(os.environ.get("SUDO_UID", "0"))
        if uid <= 0:
            raise RuntimeError("Run from a regular macOS account, using sudo only for --apply.")
    try:
        return pwd.getpwuid(uid)
    except KeyError as exc:
        raise RuntimeError(f"No local account for UID {uid}.") from exc


def preferences(stack, home, uid):
    """Pin the two directories so privileged moves cannot follow replaced paths."""
    result = []
    for scope, base, owner in (("User", home, uid), ("System", SYSTEM_ROOT, 0)):
        directory = base / "Library" / "Preferences"
        fd = None
        try:
            for part in (base, "Library", "Preferences"):
                fd = os.open(part, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=fd)
                stack.callback(os.close, fd)
        except FileNotFoundError:
            continue

        for name in sorted(os.listdir(fd)):
            if name.casefold() not in PREFERENCE_NAMES:
                continue
            try:
                info = os.stat(name, dir_fd=fd, follow_symlinks=False)
            except FileNotFoundError:
                continue  # Removed after it was listed.
            if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1 or info.st_uid != owner:
                raise RuntimeError(f"Unsafe preference file: {directory / name}")
            result.append(Preference(directory / name, fd, scope, info))
    return result


def check_bundle(app):
    contents = app / "Contents"
    for folder in (app, contents, contents / "MacOS", contents / "Helpers"):
        if not stat.S_ISDIR(folder.lstat().st_mode):
            raise RuntimeError(f"Expected a directory, not a link: {folder}")
    info_path = contents / "Info.plist"
    if not stat.S_ISREG(info_path.lstat().st_mode):
        raise RuntimeError(f"Invalid bundle metadata file: {info_path}")
    with info_path.open("rb") as stream:
        info = plistlib.load(stream)
    if not isinstance(info, dict) or info.get("CFBundleIdentifier") != BUNDLE_ID:
        raise RuntimeError(f"Expected the TeamViewer full client at {app}.")
    version = info.get("CFBundleShortVersionString")
    if not isinstance(version, str) or not re.fullmatch(r"15(?:\.[0-9]+)+", version):
        raise RuntimeError(f"Unsupported TeamViewer version: {version!r}. Expected 15.x.")
    if info.get("CFBundleExecutable") != "TeamViewer":
        raise RuntimeError("Unexpected main executable in Info.plist.")
    for relative in BINARIES:
        path = contents / relative
        entry = path.lstat()
        if (
            not stat.S_ISREG(entry.st_mode)
            or entry.st_nlink != 1
            or not entry.st_size
            or not entry.st_mode & 0o111
        ):
            raise RuntimeError(f"Expected a regular, nonempty executable: {path}")
    return version


def run(*command):
    result = subprocess.run(
        command, capture_output=True, text=True, errors="replace", timeout=180
    )
    if result.returncode:
        detail = result.stderr.strip() or result.stdout.strip() or f"exit {result.returncode}"
        raise RuntimeError(f"{Path(command[0]).name} failed: {detail}")


def verify(app, *, vendor):
    requirement = [f"-R={REQUIREMENT}"] if vendor else []
    run(
        "/usr/bin/codesign", "--verify", "--deep", "--strict", "--all-architectures",
        *requirement, app,
    )


def process_paths():
    """List executable paths, including services running as root.

    macOS hides the arguments used by pgrep -f from standard accounts, but not these paths.
    """
    native = ctypes.CDLL(None)
    native.proc_listallpids.argtypes = (ctypes.c_void_p, ctypes.c_int)
    native.proc_listallpids.restype = ctypes.c_int
    native.proc_pidpath.argtypes = (ctypes.c_int, ctypes.c_void_p, ctypes.c_uint32)
    native.proc_pidpath.restype = ctypes.c_int

    capacity = native.proc_listallpids(None, 0)
    while capacity > 0:
        # Leave room for processes that start between calls. A full buffer may be truncated.
        capacity *= 2
        pids = (ctypes.c_int * capacity)()
        count = native.proc_listallpids(pids, ctypes.sizeof(pids))
        if count < capacity:
            break
    else:
        raise RuntimeError("Could not list running processes.")

    paths = []
    buffer = ctypes.create_string_buffer(4096)  # PROC_PIDPATHINFO_MAXSIZE
    for pid in pids[:max(count, 0)]:
        # Processes can exit during the scan, so an individual lookup may fail.
        length = native.proc_pidpath(pid, buffer, len(buffer)) if pid > 0 else 0
        if length > 0:
            paths.append(os.fsdecode(buffer.raw[:length]))
    if not paths:
        raise RuntimeError("Could not inspect running processes.")
    return paths


def is_running(app):
    prefix = f"{app}/Contents/"
    return any(path.startswith(prefix) for path in process_paths())


def scan(app):
    """Scan without loading each universal executable into a Python bytes object."""
    plan = {}
    for relative in BINARIES:
        with (app / "Contents" / relative).open("rb") as stream:
            with mmap.mmap(stream.fileno(), 0, access=mmap.ACCESS_READ) as data:
                edits = [
                    Edit(match.start(match.lastgroup), match.lastgroup, match.group(match.lastgroup))
                    for match in FIELDS.finditer(data)
                ]
        if edits:
            plan[relative] = edits
    if not plan:
        raise RuntimeError("No supported fields found. This build cannot be edited.")
    return plan


def prepare_copy(app, staged, plan):
    run("/usr/bin/ditto", app, staged)
    check_bundle(staged)
    verify(staged, vendor=True)
    if scan(staged) != plan:
        raise RuntimeError("Bundle contents changed after the check. Run the check again.")

    alphabet = string.ascii_letters + string.digits
    replacements = {
        name: "".join(secrets.choice(alphabet) for _ in range(size)).encode("ascii")
        for name, size in (("device", 6), ("serial", 8))
    }
    for relative, edits in plan.items():
        path = staged / "Contents" / relative
        with path.open("r+b") as stream:
            for edit in edits:
                stream.seek(edit.offset)
                stream.write(replacements[edit.field])
        # Seal changed nested executables before the enclosing app.
        if relative != "MacOS/TeamViewer":
            run("/usr/bin/codesign", "--force", "--sign", "-", path)
    run("/usr/bin/codesign", "--force", "--sign", "-", staged)
    verify(staged, vendor=False)


# Darwin's renameatx_np provides atomic exchange and no-overwrite moves.
AT_FDCWD = -2
RENAME_SWAP = 0x02
RENAME_EXCL = 0x04


def rename(source, target, *, src_fd=AT_FDCWD, dst_fd=AT_FDCWD, flags=RENAME_EXCL):
    native = ctypes.CDLL(None, use_errno=True).renameatx_np
    native.argtypes = (ctypes.c_int, ctypes.c_char_p, ctypes.c_int, ctypes.c_char_p, ctypes.c_uint)
    native.restype = ctypes.c_int
    if native(src_fd, os.fsencode(source), dst_fd, os.fsencode(target), flags):
        error = ctypes.get_errno()
        raise OSError(error, os.strerror(error), str(source), None, str(target))


def install(app, staged, prefs):
    """Move settings into recovery storage, then atomically exchange the bundles."""
    moved = []
    try:
        for pref in prefs:
            saved = staged.parent / pref.scope / pref.path.name
            saved.parent.mkdir(mode=0o700, exist_ok=True)
            current = os.stat(pref.path.name, dir_fd=pref.directory_fd, follow_symlinks=False)
            if (
                not os.path.samestat(current, pref.original)
                or current.st_ctime_ns != pref.original.st_ctime_ns
            ):
                raise RuntimeError(f"Preference changed since the check: {pref.path}")
            rename(pref.path.name, saved, src_fd=pref.directory_fd)
            moved.append((pref, saved))
            if not os.path.samestat(saved.lstat(), pref.original):
                raise RuntimeError(f"Preference replaced during backup: {pref.path}")
        rename(app, staged, flags=RENAME_SWAP)
    except BaseException:
        for pref, saved in reversed(moved):
            try:
                rename(saved, pref.path.name, dst_fd=pref.directory_fd)
            except OSError as exc:
                print(
                    f"Could not restore {pref.path}. Backup retained at {saved}. {exc}",
                    file=sys.stderr,
                )
        raise


def apply_changes(app, prefs, plan):
    original = app.lstat()
    print("\nReview before continuing")
    print("The edited app will replace the installed app and use an ad hoc signature.")
    if prefs:
        print("The listed preferences will move to a private backup.")
    print("Remote access may stop working. Keep another way to access this Mac.")
    print("A change to the TeamViewer ID is not guaranteed.")
    if input("Type APPLY and press Enter to continue, or press Enter to cancel: ") != "APPLY":
        raise RuntimeError("Cancelled. No changes made.")

    print("\nPreparing and verifying a separate copy...", flush=True)
    backup = Path(tempfile.mkdtemp(prefix="TeamViewer-IDC-", dir=BACKUP_PARENT))
    staged = backup / app.name
    try:
        prepare_copy(app, staged, plan)
        if is_running(app):
            raise RuntimeError("TeamViewer started during preparation. No changes installed.")
        if not os.path.samestat(original, app.lstat()):
            raise RuntimeError("The installed app changed during preparation.")
    except BaseException:
        shutil.rmtree(backup)
        raise

    # From here on, this directory may contain originals. Never auto-delete it.
    print(f"Recovery directory: {backup}")
    print("Installing the verified copy...", flush=True)
    install(app, staged, prefs)
    print("Installed the edited copy. The recovery directory contains the originals.")
    print("Save the recovery path above. See Recovery in README.md to undo the changes.")
    print("Restart macOS before using TeamViewer. This tool cannot verify an ID change.")


def main(argv=None):
    parser = argparse.ArgumentParser(
        description=f"{BANNER}\n\n{__doc__}", allow_abbrev=False,
        formatter_class=argparse.RawDescriptionHelpFormatter, epilog=HELP,
    )
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument(
        "--check", "--dry-run", action="store_true",
        help="inspect the app and preferences without writing (default)",
    )
    mode.add_argument(
        "--apply", action="store_true",
        help="prepare and install an edited copy after confirmation (requires sudo)",
    )
    args = parser.parse_args(argv)
    print(BANNER)
    if args.apply:
        print("Apply mode | Review the report before confirming any changes.")
    else:
        print("Read-only check | No files will be changed.")
    print(f"For instructions, run python3 {SCRIPT} --help")
    try:
        if sys.platform != "darwin":
            raise RuntimeError("This tool requires macOS.")
        if args.apply and os.geteuid() != 0:
            raise RuntimeError("--apply requires sudo from a regular user account.")
        user = invoking_user()
        print("\n[1/4] Installation")
        print(f"  macOS {platform.mac_ver()[0]} ({platform.machine()})")
        print(f"  Expected app: {APP}")
        print(f"  TeamViewer {check_bundle(APP)}")
        with ExitStack() as stack:
            print("\n[2/4] Preferences")
            prefs = preferences(stack, Path(user.pw_dir), user.pw_uid)
            print("  Files that would move to backup:" if prefs else "  No matching preferences.")
            for pref in prefs:
                print(f"  {pref.scope}: {pref.path}")
            print("\n[3/4] Publisher signature and executable files", flush=True)
            verify(APP, vendor=True)
            print("  TeamViewer signature verified.")
            plan = scan(APP)
            for relative in BINARIES:
                count = len(plan.get(relative, []))
                print(f"  {relative}: {count} matching field{'s' if count != 1 else ''}")
            print("\n[4/4] Running processes")
            if is_running(APP):
                warning = (
                    "TeamViewer is running. Quit TeamViewer and stop its background "
                    "services before applying."
                )
                if args.apply:
                    raise RuntimeError(warning)
                print(f"  Warning: {warning}")
            else:
                print("  No running TeamViewer processes found.")
            if args.apply:
                apply_changes(APP, prefs, plan)
            else:
                print("\nRead-only check complete. No changes made.")
        return 0
    except (KeyboardInterrupt, EOFError):
        print("\nCancelled.", file=sys.stderr)
        return 130
    except (
        OSError, RuntimeError, ValueError, OverflowError, plistlib.InvalidFileException,
        ExpatError, subprocess.TimeoutExpired,
    ) as exc:
        sys.stdout.flush()
        print(f"Error: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
