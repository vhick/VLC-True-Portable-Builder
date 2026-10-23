# VLC True Portable Builder v1.0 (Windows x64)

Standalone GitHub Actions builder. **No fork** of VideoLAN/VLC. Manual trigger, official VideoLAN 7z binaries, ZIP-only output, original VLC icon, and Data-preserving portable launcher.

## Why use official binaries instead of compiling VLC?

The VLC source itself supports portable mode. `src/win32/dirs.c` checks for a folder named `portable` beside `vlc.exe`. The official Windows archive already contains VLC's full playback libraries and plugins. Compiling VLC from scratch involves many external dependencies and is unnecessary just to make the settings portable.

This builder downloads the **official release from VideoLAN**, checks its published SHA256, and packages it without any installation.

## Build with GitHub Desktop (Windows 11)

1. Unzip the builder kit.
2. In GitHub Desktop, choose **File > New repository** named `VLC-True-Portable-Builder`. Do not initialize another README.
3. Select **Repository > Show in Explorer** and copy the **contents** of the extracted kit into that directory. `.github` must be in the repository root.
4. In GitHub Desktop, **Commit to main > Publish repository**.
5. Open GitHub website > repository > **Actions > Build VLC True Portable > Run workflow**.
6. Leave version at **3.0.24**, then run the workflow.
7. Download the artifact. Extract it, then extract the inner `VLCPortable-v3.0.24-win64.zip`.
8. Run `VLCPortable\VLCPortable.exe`. Never run the installer or `App\VLC\vlc.exe` directly.

## Portable folder design

```
VLCPortable/
  VLCPortable.exe             native launcher (original VideoLAN icon)
  App/
    VLC/                     official binaries, plugins, Lua, skins, etc.
    AppInfo/                 PortableApps Menu metadata and icons
  Data/
    VLC/                     saved VLC settings / cache / Qt interface preferences
    DVDcss/                  redirected DVD title-key cache
    TraceGuard/              diagnostic log and link ownership markers
  Other/
    Source/                  copyright/license material when present
```

The launcher links `App\VLC\portable` to `Data\VLC` as a Windows directory junction, so settings are always saved in `Data` on **NTFS**. When the application is moved to a different NTFS path, the launcher recreates its **own** previous junction; it will never replace an unknown junction or ordinary folder.

On filesystems where junctions cannot be created (e.g., exFAT), the launcher uses a conservative folder-swap fallback: it moves `Data\VLC` to `App\VLC\portable` before launch and moves it back after VLC exits. If VLC is terminated abruptly, the data may remain under `App\VLC\portable` and be recovered on next launch; **do not replace App files while it is stranded there**. For maximum reliability and portability, prefer NTFS.

## TraceGuard

After each run, check `Data\TraceGuard\TraceGuard.log` for `NEW HOST TRACE` lines. The launcher checks app-named items in AppData, LocalAppData, ProgramData, Temp, and the known VLC registry paths. It removes only newly created and still-empty VLC-specific directories; it does **not** remove files, non-empty directories, pre-existing data, or registry keys. The DVD title-key cache is redirected into `Data\DVDcss` using the supported `DVDCSS_CACHE` environment variable. These checks are not a complete filesystem/registry audit, and Windows may keep other system-level history (recently opened media, search indexes, firewall prompts, etc.). Avoid claiming zero host remnants until an independent audit on a clean PC.

## Updates

Rerun the workflow with an available official 3.0.x version. Replace `VLCPortable.exe`, `App`, and `Other` from the new build. **Always keep your existing `Data` folder**.

## Limits

- File associations and Explorer integration are not installed.
- A manually installed VLC may coexist; existing system settings must not be deleted.
- The executable is not Authenticode signed, so Windows SmartScreen may warn.
- This builder has not been run on a Windows GitHub runner or tested against VLC itself at authoring time; test first launch and TraceGuard before claiming full portability.
- VideoLAN and VLC trademarks belong to VideoLAN; this is an independent packaging helper.

Upstream sources:
- https://github.com/videolan/vlc
- https://github.com/videolan/vlc/blob/master/src/win32/dirs.c
- https://github.com/videolan/vlc/blob/master/modules/gui/qt/qt.cpp
- https://download.videolan.org/pub/videolan/vlc/
