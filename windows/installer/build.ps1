$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '../..')
$release = Join-Path $root 'build/windows/x64/runner/Release'
$manifest = Get-Content -Raw (Join-Path $root 'pubspec.yaml')
if ($manifest -notmatch '(?m)^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$') { throw 'Invalid pubspec version' }
$version = $Matches[1]
$number = $Matches[2]
foreach ($file in 'wepseed.exe','flutter_windows.dll','data/app.so','just_audio_windows_plugin.dll','video_player_win_plugin.dll','sqlite3.dll','WebView2Loader.dll') {
    if (!(Test-Path (Join-Path $release $file))) { throw "Missing release file: $file" }
}
$info = (Get-Item (Join-Path $release 'wepseed.exe')).VersionInfo
$actual = "$($info.FileMajorPart).$($info.FileMinorPart).$($info.FileBuildPart).$($info.FilePrivatePart)"
if ($actual -ne "$version.$number") { throw "Unexpected binary version $actual" }

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
$crt = Get-ChildItem "$vs\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT" -Directory |
    Where-Object { Test-Path (Join-Path $_.FullName 'vcruntime140.dll') } |
    Sort-Object FullName -Descending | Select-Object -First 1
if (!$crt) { throw 'Visual C++ x64 redistributable not found' }

$iscc = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
if (!(Test-Path $iscc)) { throw 'Inno Setup 6 required' }
& $iscc /Qp "/DAppVersion=$version" "/DRuntimeDir=$($crt.FullName)" "$PSScriptRoot\wepseed.iss"
if ($LASTEXITCODE -ne 0) { throw 'Inno Setup compilation failed' }
