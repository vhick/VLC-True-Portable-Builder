$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$version = $env:VLC_VERSION
if ($version -notmatch '^[0-9]{1,5}\.[0-9]{1,5}\.[0-9]{1,5}\z') { throw "Unsupported VLC version: $version" }
$root = (Resolve-Path '.').Path
$build = Join-Path $root 'build'
$out = Join-Path $root 'out\VLCPortable.vl'
if ((Test-Path $out) -or (Test-Path "$build\extracted") -or (Test-Path "$root\dist")) {
    throw 'Use a fresh build directory to avoid including old files or settings.'
}
New-Item -ItemType Directory -Force -Path $build,$out,"$out\App\VLC","$out\App\AppInfo","$out\Data\VLC","$out\Data\TraceGuard","$out\Other\Source" | Out-Null
$filename = "vlc-$version-win64.7z"
$base = "https://download.videolan.org/pub/videolan/vlc/$version/win64"
$archive = Join-Path $build $filename
Write-Host "Downloading official VideoLAN $filename"
Invoke-WebRequest -MaximumRetryCount 2 -Uri "$base/$filename" -OutFile $archive -MaximumRedirection 10
Invoke-WebRequest -MaximumRetryCount 2 -Uri "$base/$filename.sha256" -OutFile "$archive.sha256" -MaximumRedirection 10
$expected = (Get-Content -Raw "$archive.sha256" | Select-String -Pattern '[A-Fa-f0-9]{64}').Matches[0].Value
$actual = (Get-FileHash -Algorithm SHA256 -Path $archive).Hash
if ($expected.ToUpperInvariant() -ne $actual.ToUpperInvariant()) { throw 'Downloaded VLC checksum does not match official SHA256.' }
$seven = Join-Path $env:ProgramFiles '7-Zip\7z.exe'
if (-not (Test-Path $seven)) { throw '7-Zip is not installed on this GitHub runner.' }
& $seven x $archive "-o$build\extracted" -y | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Extracting VideoLAN archive failed.' }
$vlcExe = Get-ChildItem "$build\extracted" -Recurse -File -Filter vlc.exe | Select-Object -First 1
if (-not $vlcExe) { throw 'vlc.exe was missing from the official archive.' }
$vlcDir = $vlcExe.Directory.FullName
Copy-Item -Path "$vlcDir\*" -Destination "$out\App\VLC" -Recurse -Force
if (-not (Test-Path "$out\App\VLC\plugins")) { throw 'VLC plugins directory was missing.' }
$icon = Join-Path $root 'launcher\vlc.ico'
try {
    Invoke-WebRequest -TimeoutSec 30 'https://raw.githubusercontent.com/videolan/vlc/master/share/icons/vlc.ico' -OutFile $icon
    if ((Get-Item $icon).Length -lt 10000) { throw 'Incomplete icon.' }
} catch {
    Write-Warning 'Using the embedded icon from the verified VLC executable.'
    Add-Type -AssemblyName System.Drawing
    $embedded = [System.Drawing.Icon]::ExtractAssociatedIcon($vlcExe.FullName)
    $stream = [IO.File]::Create($icon)
    try { $embedded.Save($stream) } finally { $stream.Dispose(); $embedded.Dispose() }
}
Copy-Item $icon "$out\App\AppInfo\appicon.ico"
Add-Type -AssemblyName System.Drawing
foreach ($size in @(16,32)) {
    $ico = [System.Drawing.Icon]::new($icon,$size,$size)
    $bitmap = $ico.ToBitmap()
    $bitmap.Save("$out\App\AppInfo\appicon_$size.png",[System.Drawing.Imaging.ImageFormat]::Png)
    $bitmap.Dispose();$ico.Dispose()
}
Push-Location "$root\launcher"
try {
    & rc.exe /nologo "/fo$build\launcher.res" 'vlc.rc'
    if ($LASTEXITCODE -ne 0) { throw 'Icon resource compilation failed.' }
    & cl.exe /nologo /std:c++17 /EHsc /O2 /MT "/Fe:$out\VLCPortable.exe" 'launcher.cpp' "$build\launcher.res" shell32.lib user32.lib advapi32.lib /link /SUBSYSTEM:WINDOWS
    if ($LASTEXITCODE -ne 0) { throw 'Native launcher build failed.' }
} finally { Pop-Location }
if (Test-Path "$vlcDir\COPYING.txt") { Copy-Item "$vlcDir\COPYING.txt" "$out\Other\Source\VLC-COPYING.txt" }
elseif (Test-Path "$vlcDir\COPYING") { Copy-Item "$vlcDir\COPYING" "$out\Other\Source\VLC-COPYING.txt" }
Copy-Item "$root\README.md" "$out\Other\README-Builder.md"
Copy-Item "$root\launcher\launcher.cpp","$root\launcher\vlc.rc",$icon -Destination "$out\Other\Source"
Copy-Item "$root\scripts\help.html" -Destination $out
Copy-Item "$root\scripts\installer.ini" -Destination "$out\Other\Source"
Write-Host "VideoLAN SHA256 verified: $actual"
python scripts/bundle.py zip
if ($LASTEXITCODE -ne 0) { throw 'Portable ZIP build or validation failed.' }
