param([Parameter(Mandatory)][string]$Godot)
$ErrorActionPreference = 'Stop'
$Godot = (Get-Command $Godot).Source
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$vs) { throw 'Install MSVC x64 and the Windows SDK with GameInput.h.' }
$build = Join-Path $env:TEMP 'hrc-timing-build'
New-Item -ItemType Directory -Force -Path $build | Out-Null
Push-Location $build
try {
    & "$vs\Common7\Tools\Launch-VsDevShell.ps1" -Arch amd64 -HostArch amd64 -SkipAutomaticLocation
    & $Godot --headless --dump-gdextension-interface --log-file "$build\header.log" | Out-Host
    if ($LASTEXITCODE) { throw 'Godot interface generation failed' }
    cl.exe /nologo /std:c++17 /O1 /MD /c /I. "$PSScriptRoot\bridge.cpp" /Fobridge.obj
    if ($LASTEXITCODE) { throw 'Bridge build failed' }
    rustc --edition=2021 --test "$PSScriptRoot\timing.rs" -o timing_tests.exe
    if ($LASTEXITCODE) { throw 'Test compilation failed' }
    & .\timing_tests.exe
    if ($LASTEXITCODE) { throw 'Timing tests failed' }
    rustc --edition=2021 --crate-type cdylib -C opt-level=s -C panic=abort -C strip=symbols -C link-arg=bridge.obj -l ole32 -l user32 "$PSScriptRoot\timing.rs" -o hrc_timing.dll
    if ($LASTEXITCODE) { throw 'Rust build failed' }
    Copy-Item -LiteralPath .\hrc_timing.dll -Destination $PSScriptRoot -Force
} finally { Pop-Location }
