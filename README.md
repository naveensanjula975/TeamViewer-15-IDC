# TeamViewer 15 IDC for macOS

For a native, read-only interface, see the [SwiftUI app and VS Code instructions](TeamViewer-IDC-macOS/README.md).

This Python 3.9+ script checks the TeamViewer 15 full client at
`/Applications/TeamViewer.app`. It uses macOS tools and the Python standard
library. Run it from a regular macOS account.

## Check the installation

```sh
python3 TeamViewer-15-idc.py
```

The default command, `--check`, and `--dry-run` are read-only. They check the
bundle version, the five expected executables, and the TeamViewer publisher
signature across all architectures. The report lists matching preferences,
counts the legacy fields in each executable, and warns about running processes.
A failed check returns a nonzero exit status.

## Apply the legacy changes

**Changing signed software can prevent it from launching, break remote access,
or invalidate permissions granted to the original app.** A successful local
signature check cannot confirm that TeamViewer will work or assign a new ID.
Keep another way to access this Mac.

Quit TeamViewer and stop its background services first. To opt in, run

```sh
sudo python3 -I TeamViewer-15-idc.py --apply
```

Review the paths and type `APPLY` to confirm. Any other reply cancels. The
script prepares a separate copy, edits only matching fixed-width fields,
ad hoc signs changed components and the bundle, and verifies the result.
It then moves the listed preferences into a private backup and atomically
exchanges the app bundles. The app, preferences and backup must reside on
the same volume with support for macOS atomic renames.

Only the following filenames in the invoking user's `~/Library/Preferences`
and the system's `/Library/Preferences` are eligible, ignoring letter case.

- `com.teamviewer.TeamViewer.plist`
- `com.teamviewer.teamviewer.preferences.plist`

Save the printed recovery path. Restart macOS before using the edited app.
Its ad hoc signature will fail the original publisher check on subsequent runs.

## Recovery

After a successful exchange, the root-only directory under
`/Library/Application Support/TeamViewer-IDC-…` contains the original
`TeamViewer.app` and any moved settings in `User/` and `System/`.

To undo a successful run, quit TeamViewer and stop its background services.
From the same macOS account, run the restore command with the recovery path
that `--apply` printed.

```sh
sudo python3 -I TeamViewer-15-idc.py --restore "/Library/Application Support/TeamViewer-IDC-…"
```

The script confirms that the backed-up app still has the TeamViewer publisher
signature, lists the files it will move, and asks you to type `RESTORE`. It
returns the original app and preferences, replacing any later TeamViewer update.
Nothing is deleted. The replaced app stays in the recovery directory, and
settings created since the change move to its `Replaced/` folder. If a move
fails, the script attempts to put everything back. Restart macOS and run the
check again.

If the exchange fails, the original app stays installed. The script attempts
to restore the preferences without overwriting newly created files. Follow
any recovery paths printed on errors. In this case the app in the recovery
directory is the prepared copy, so `--restore` will refuse to install it.

## Tests

```sh
python3 -B -m unittest discover -s tests -v
```

Tests use temporary bundles and preferences. They mock external commands and
exercise native file exchanges on macOS without requiring administrator access.
