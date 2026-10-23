$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$version = $env:VLC_VERSION
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw "Unsupported VLC version: $version" }
$root = (Resolve-Path '.').Path
$build = Join-Path $root 'build'
$out = Join-Path $root 'out\VLCPortable'
New-Item -ItemType Directory -Force -Path $build,$out,"$out\App\VLC","$out\App\AppInfo","$out\Data\VLC","$out\Data\TraceGuard","$out\Other\Source" | Out-Null
$filename = "vlc-$version-win64.7z"
$base = "https://download.videolan.org/pub/videolan/vlc/$version/win64"
$archive = Join-Path $build $filename
Write-Host "Downloading official VideoLAN $filename"
Invoke-WebRequest -Uri "$base/$filename" -OutFile $archive -MaximumRedirection 10
Invoke-WebRequest -Uri "$base/$filename.sha256" -OutFile "$archive.sha256" -MaximumRedirection 10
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
Invoke-WebRequest 'https://raw.githubusercontent.com/videolan/vlc/master/share/icons/vlc.ico' -OutFile $icon
if ((Get-Item $icon).Length -lt 10000) { throw 'Original VLC icon download failed.' }
Copy-Item $icon "$out\App\AppInfo\appicon.ico"
Add-Type -AssemblyName System.Drawing
foreach ($size in @(16,32)) {
    $ico = New-Object System.Drawing.Icon($icon,$size,$size)
    $bitmap = $ico.ToBitmap()
    $bitmap.Save("$out\App\AppInfo\appicon_$size.png",[System.Drawing.Imaging.ImageFormat]::Png)
    $bitmap.Dispose();$ico.Dispose()
}
Push-Location "$root\launcher"
try {
    & rc.exe /nologo "/fo$build\launcher.res" 'vlc.rc'
    if ($LASTEXITCODE -ne 0) { throw 'Icon resource compilation failed.' }
    & cl.exe /nologo /std:c++17 /EHsc /O2 /MT /DUNICODE /D_UNICODE "/Fe:$out\VLCPortable.exe" 'launcher.cpp' "$build\launcher.res" shell32.lib user32.lib advapi32.lib /link /SUBSYSTEM:WINDOWS
    if ($LASTEXITCODE -ne 0) { throw 'Native launcher build failed.' }
} finally { Pop-Location }
@"
[Format]
Type=PortableApps.com
Version=3.8

[Details]
Name=VLC Media Player Portable
AppID=VLCPortable
Publisher=VideoLAN & VLC Portable Builder
Homepage=https://www.videolan.org/vlc/
Category=Music & Video
Description=VLC media player - launcher uses native portable profile stored in Data
Language=Multilingual
Trademarks=VLC and VideoLAN are trademarks of VideoLAN

[License]
Shareable=true
OpenSource=true
Freeware=true
CommercialUse=true
EULAVersion=1

[Version]
PackageVersion=$version.0
DisplayVersion=$version

[Control]
Icons=1
Start=VLCPortable.exe
"@ | Set-Content "$out\App\AppInfo\appinfo.ini" -Encoding UTF8
if (Test-Path "$vlcDir\COPYING.txt") { Copy-Item "$vlcDir\COPYING.txt" "$out\Other\Source\VLC-COPYING.txt" }
elseif (Test-Path "$vlcDir\COPYING") { Copy-Item "$vlcDir\COPYING" "$out\Other\Source\VLC-COPYING.txt" }
Copy-Item "$root\README.md" "$out\Other\README-Builder.md"
foreach ($p in @('VLCPortable.exe','App\VLC\vlc.exe','App\VLC\libvlc.dll','App\VLC\plugins','App\AppInfo\appinfo.ini','App\AppInfo\appicon.ico','Data\VLC','Data\TraceGuard')) {
    if(-not (Test-Path (Join-Path $out $p))) {throw "PACKAGE CHECK FAILED: $p"}
}
if ((Get-Item "$out\VLCPortable.exe").Length -lt 10000) {throw 'Launcher is suspiciously small.'}
Write-Host 'PACKAGE VALIDATION OK.'
$zip = "$root\out\VLCPortable-v$version-win64.zip"
Compress-Archive -Path $out -DestinationPath $zip -CompressionLevel Optimal -Force
if ((Get-Item $zip).Length -lt 10000000) { throw 'Portable ZIP is unusually small.' }
Write-Host "PACKAGED: $zip"
