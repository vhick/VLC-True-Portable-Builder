# Exercise the real compiled launcher with a harmless stand-in for the player.
# No test data goes into the package or an installed VLC profile.
$ErrorActionPreference = 'Stop'
$testRoot = Join-Path $env:RUNNER_TEMP ("VLC check " + [guid]::NewGuid().ToString('N'))
$player = Join-Path $testRoot 'App\VLC'
New-Item -Path $player -ItemType Directory -Force | Out-Null
Copy-Item 'out\VLCPortable.vl\VLCPortable.exe' $testRoot
& cl.exe /nologo /EHsc /MT "/Fo$testRoot\probe.obj" "/Fe:$player\vlc.exe" tests\probe.cpp
if ($LASTEXITCODE -ne 0) { throw 'Could not build the profile test program' }
$profileFile = Join-Path $testRoot 'Data\VLC\probe.txt'
foreach ($pass in 1,2) {
    $p = Start-Process -FilePath "$testRoot\VLCPortable.exe" -WorkingDirectory $testRoot -PassThru
    if (-not $p.WaitForExit(30000)) {
        $p.Kill($true)
        throw 'Launcher check timed out'
    }
    if ($p.ExitCode -ne 0) { throw "Launcher check failed with code $($p.ExitCode)" }
    if (Test-Path -LiteralPath "$player\portable") { throw 'Profile link or folder left inside App' }
    $lines = @(Get-Content -LiteralPath $profileFile)
    if ($lines.Count -ne $pass -or $lines[-1].Trim() -ne 'saved') {
        throw 'Portable settings did not persist across launches'
    }
}
Write-Host 'Launcher stored both test writes in Data and cleared the temporary path.'
