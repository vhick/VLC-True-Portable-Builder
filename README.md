# VLC True Portable Builder b1r2

This kit updates the v1.0 builder for Windows x64. It gives your build its own PortableApps identity and keeps your existing launcher name and profile layout. It includes the GitHub Actions workflow and builder source. GitHub Actions downloads VLC and creates the ready-to-use packages.

| Setting | New value |
| --- | --- |
| AppID and folder | `VLCPortable.vl` |
| Platform menu | VLC Media Player Portable (VL) |
| Launcher | `VLCPortable.exe` |
| Profile | `Data\VLC` |
| Other persistent data | `Data\DVDcss` and `Data\TraceGuard` |
| Package format | `PortableApps.comFormat` version 3.9 |

The v1.0 builder used `VLCPortable` as its AppID and directory. That collides with the official VLC package. Renaming a folder alone leaves the old AppID in the metadata. This revision changes both. It leaves Platform updates enabled for your other apps.

## Build with GitHub Desktop

1. Extract the builder ZIP outside your PortableApps folder. In GitHub Desktop, open your existing builder repository and select **Repository > Show in Explorer**.
2. Copy the extracted contents into the repository root, including `.github`, `launcher`, `scripts`, `tests`, `.gitignore` and this README. Replace matching files. The workflow must be at `.github/workflows/build.yml`. Keep the repository's `.git` folder.
3. Commit and push to your default branch. Open **Actions > Build VLC True Portable > Run workflow**.
4. For the first build, keep **3.0.24** and **custom-nsis**. Leave **Publish** unchecked.
5. Download the artifact from the successful run and extract it. Use either the inner ZIP or one installer. The SHA256SUMS.txt file lists the package hashes. The artifact is retained for seven days.

| Installer choice | Files alongside the ZIP |
| --- | --- |
| `custom-nsis` | Independent .paf.exe installer, the default |
| `official` | .paf.exe built from PortableApps installer source 3.9.26 |
| `both` | Both installers for the same app. Install only one. |
| `zip-only` | No installer. This skips the shared packager. |

The **official** option selects the installer template. All four choices use the same independent VL app identity. None installs the official PortableApps VLC distribution.

## Move your custom v1.0 settings once

1. Close VLC, wait for `VLCPortable.exe` to finish and exit the PortableApps Platform. Decline any pending official VLC update for your custom copy.
2. Locate your old **custom** `PortableApps\VLCPortable` folder. Back up its entire `Data` folder outside the Platform. Check that your settings are in `Data\VLC`. If the official updater already replaced the app, preserve every backup and use your most recent known custom profile.
3. **Stop if your settings are missing or stranded.** In the old build, `App\VLC\portable` can be a junction pointing to `Data\VLC`. A junction is a link, so do not delete its contents. If it is an ordinary folder with settings, back it up separately before changing anything. On an interrupted folder swap, reopen the original custom launcher and exit normally to return the files to Data. If both locations contain different real files, retain both backups and compare them before copying.
4. Move the old custom folder outside the entire `PortableApps` directory, preferably on the same drive. Keep it for rollback. Leaving a renamed backup inside the menu's scan area can leave the old AppID visible. If you also use a separate official VLC copy, leave that one alone.
5. Extract the **inner** ZIP into `PortableApps` or install the new .paf.exe into a fresh `PortableApps\VLCPortable.vl`. Avoid nesting two folders with that name. Before first launch, copy the contents of the backed-up `Data` into the new `Data`. Do not copy the old App folder or launcher.
6. Launch `VLCPortable.vl\VLCPortable.exe`. Confirm your preferences, change one setting, close and reopen. Update shortcuts that still point to the old folder.
7. Restart the Platform and check for updates. Confirm the menu shows **VLC Media Player Portable (VL)**. Inspect `App\AppInfo\appinfo.ini` for `AppID=VLCPortable.vl`. If the Platform still offers an official VLC update, check for another copy with `AppID=VLCPortable` before accepting. An official installation can still receive its own updates.

To roll back, close both programs, move the new folder outside the Platform and restore the old folder with its matching backup. The old AppID will again be susceptible to the official update offer.

## Future VL upgrades

Build the desired VideoLAN version. Always close the launcher and back up Data first. If `App\VLC\portable` remains after closing the new launcher, inspect it as described above before upgrading. Install the matching VL installer into the same `VLCPortable.vl` folder, or extract a fresh ZIP separately and copy your existing Data into it. Keep personal files out of App and Other because installers replace them.

Start VLC through the root launcher. It connects the player's portable directory to Data on NTFS, then removes its own verified link after normal exit. On drives without junction support it temporarily moves the profile into App and returns it on exit. Never disconnect the drive while VLC or its launcher is running. The launcher redirects the DVD cache and records selected host changes in `Data\TraceGuard\TraceGuard.log`. These checks cover selected locations only. Windows may retain its own history.

## Shared tools and release controls

Both shared actions are checked out by tag. Before running a shared action, the workflow checks its commit against the v1.1.1 revisions recorded in the working Double Commander b1r5 builder.

| Tool | Expected commit |
| --- | --- |
| [Portable Package Builder v1.1.1](https://github.com/vhick/Portable-Package-Builder/tree/v1.1.1) | `8bb85bdd4c9f6a75920d626b99a67d77539b509a` |
| [Portable Release Publisher v1.1.1](https://github.com/vhick/portable-release-publisher/tree/v1.1.1) | `cb64f86ac2d8c67506db5832de07f9ff58cbeaeb` |

The build job has read-only repository access. Only selecting **Publish** starts a separate job with release write permission. It downloads the artifact, checks its hashes, previews the release and publishes to the calling repository. Release tags include the version, builder revision, installer choice, run ID and attempt. Old releases are retained. A failed publish leaves the build artifact available. If a shared tag changes, review the commit before updating its expected value.

## Checks and scope

- The workflow verifies the [VideoLAN archive](https://download.videolan.org/pub/videolan/vlc/) against its accompanying SHA-256 file and compiles the launcher with MSVC. It uses the upstream icon or the embedded VLC icon if the download fails.
- Run `python -m unittest discover -s tests -v` with Python 3.12 from the repository root for the nine offline tests. They use synthetic files. The Windows job separately runs the launcher twice with a small test program in a disposable folder to check profile persistence and cleanup.
- The builder rejects unexpected IDs, files under Data, profiles inside App, incorrect installer hashes and incomplete output sets. The ZIP contains the empty profile directories. The installers allow the launcher to create them.
- The Windows build, playback, installer upgrade and live Platform update check require Windows verification. The launcher is unsigned. This is an independent project. VLC and VideoLAN trademarks belong to VideoLAN.
