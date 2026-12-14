# SPDX-License-Identifier: GPL-2.0-only
param([switch]$Test, [ValidateSet('All','Build','Dependencies','Compile','Package','Firmware','Media','Playback')][string]$Stage = 'All')
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)
$build = Join-Path $PWD 'build'
$dist = Join-Path $build 'Antenna-Windows-x64'
$dep = Join-Path $build 'deps'
New-Item -ItemType Directory -Force $dist,$dep | Out-Null
if (Get-Variable PSNativeCommandUseErrorActionPreference -ErrorAction SilentlyContinue) {
    $PSNativeCommandUseErrorActionPreference = $false
}
function Assert-Exit([string]$step) {
    if ($LASTEXITCODE -ne 0) { throw "$step failed ($LASTEXITCODE)" }
}
function Get-Verified([string]$url,[string]$path,[string]$sha) {
    if (!(Test-Path $path)) {
        Write-Host "Downloading $url"
        & curl.exe -fsSL --connect-timeout 15 --max-time 150 --retry 1 $url -o "$path.part"
        Assert-Exit "Download $url"
        Move-Item "$path.part" $path -Force
    }
    if ((Get-FileHash $path -Algorithm SHA256).Hash -ne $sha) { throw "SHA-256 mismatch for $path" }
}

$compiler = (Get-Command gcc.exe).Source
$driver = (Get-ChildItem driver/*.c).FullName
$common = @('-std=gnu11','-O2','-Wall','-static-libgcc','-D_WIN32_WINNT=0x0A00',"-I$dep/usb/include")
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$csc = (& $vswhere -latest -products '*' -find 'MSBuild\**\Bin\Roslyn\csc.exe' | Select-Object -First 1)
if (!$csc) { throw 'Install Visual Studio Build Tools with .NET desktop tools.' }
$src = (Get-ChildItem windows/*.cs).FullName
$flags = @('/nologo','/platform:x64','/optimize+','/codepage:65001','/r:System.Windows.Forms.dll','/r:System.Drawing.dll','/r:System.Core.dll')
if ($Stage -in 'All','Build','Dependencies') {
    $base = 'https://github.com/libusb/libusb/releases/download/v1.0.29'
    Get-Verified "$base/libusb-1.0.29.7z" "$dep/usb.7z" '964a38152ca9a104cd00ec8d2f0617b89cd814f9b635e29763c68563d951521d'
    Get-Verified "$base/libusb-1.0.29.tar.bz2" "$dist/libusb-1.0.29.tar.bz2" '5977fc950f8d1395ccea9bd48c06b3f808fd3c2c961b44b0c2e6e29fc3a70a85'
    Write-Host "Extracting USB binaries"
    & 7z.exe x -y -bd "-o$dep/usb" "$dep/usb.7z"
    Assert-Exit 'libusb'
    & 7z.exe x -y -bd "-o$dep" "$dist/libusb-1.0.29.tar.bz2"
    Assert-Exit 'libusb sources'
    & 7z.exe x -y -bd "-o$dep" "$dep/libusb-1.0.29.tar" libusb-1.0.29/COPYING
    Assert-Exit 'LGPL'
    Copy-Item "$dep/libusb-1.0.29/COPYING" "$dist/COPYING.libusb.txt"
    Copy-Item "$dep/usb/MinGW64/dll/libusb-1.0.dll" $dist
    Copy-Item LICENSE,NOTICE.txt,README.md $dist
}
if ($Stage -in 'All','Build','Compile') {
    Write-Host "Native compiler $compiler"
    & $compiler --version
    & $compiler @common @driver "$dep/usb/MinGW64/static/libusb-1.0.dll.a" -lbcrypt -o "$dist/tuner.exe"
    Assert-Exit 'tuner.exe'
    Write-Host "WinForms compiler $csc"
    & $csc @flags /target:winexe /win32icon:windows/Antenna.ico "/out:$dist/Antenna.exe" @src
    Assert-Exit 'Antenna.exe'
}
if ($Stage -in 'All','Build','Package') {
    Write-Host 'Packaging Windows release'
    $names = @('Antenna.exe','tuner.exe','libusb-1.0.dll','libusb-1.0.29.tar.bz2','LICENSE','NOTICE.txt','README.md','COPYING.libusb.txt')
    $files = $names | ForEach-Object {Join-Path $dist $_}
    Compress-Archive -Path $files -DestinationPath "$build/Antenna-Windows-x64.zip" -Force
    Get-FileHash "$build/Antenna-Windows-x64.zip"
}
if ($Test -and $Stage -in 'All','Firmware') {
    $fw = Join-Path $dep 'firmware'
    New-Item -ItemType Directory -Force $fw | Out-Null
    $env:ANTENNA_FW = $fw
    $base = 'https://raw.githubusercontent.com/LibreELEC/dvb-firmware/90261ae2934329f6ca84dd6c72d10d0777bf4b0e/firmware'
    foreach ($line in Get-Content fw/SHA256SUMS) {
        $hash,$file = $line -split '\s+'
        $name = Split-Path $file -Leaf
        Get-Verified "$base/$name" "$fw/$name" $hash
    }
    & "$dist/tuner.exe" --check-firmware
    Assert-Exit 'Firmware hashes'
    $env:ANTENNA_FW = Join-Path $dep 'missing'
    & "$dist/tuner.exe" --check-firmware
    if ($LASTEXITCODE -ne 1) { throw 'Missing firmware accepted' }
    $env:ANTENNA_FW = $fw
    # Restore a successful native exit code after the intentional negative test.
    & "$dist/tuner.exe" --check-firmware
    Assert-Exit 'Firmware hashes'
}
if ($Test -and $Stage -in 'All','Media') {
    Get-Verified 'https://download.videolan.org/pub/videolan/vlc/3.0.24/win64/vlc-3.0.24-win64.zip' "$dep/vlc.zip" 'fcf30850371ad10c9373cc4f0f4501e7dee49e3e9ae9f20c72fb2661a1ca6323'
    & 7z x -y "-o$dep" "$dep/vlc.zip" | Out-Null
    Assert-Exit 'VLC'
    Get-Verified 'https://files.pythonhosted.org/packages/2c/c6/fa760e12a2483469e2bf5058c5faff664acf66cadb4df2ad6205b016a73d/imageio_ffmpeg-0.6.0-py3-none-win_amd64.whl' "$dep/ffmpeg.zip" '02fa47c83703c37df6bfe4896aab339013f62bf02c5ebf2dce6da56af04ffc0a'
    & 7z x -y "-o$dep" "$dep/ffmpeg.zip" | Out-Null
    Assert-Exit 'FFmpeg'
    $ffmpeg = (Get-ChildItem "$dep/imageio_ffmpeg/binaries/*.exe")[0].FullName
    & $ffmpeg -v error -y -f lavfi -i 'testsrc2=size=320x240:rate=25' -f lavfi -i 'sine=frequency=440:sample_rate=48000' -t 6 -c:v mpeg2video -c:a mp2 -metadata 'service_name=Antenna Test' -mpegts_service_id 101 -f mpegts "$dep/fixture.ts"
    Assert-Exit 'Test stream'
    & $compiler @common -Idriver tests/scan-ts.c driver/scan.c -o "$dep/scan-test.exe"
    Assert-Exit 'DVB parser'
    & "$dep/scan-test.exe" "$dep/fixture.ts" 2> "$dep/services.tsv"
    Assert-Exit 'Channel scan'
    Get-Content "$dep/services.tsv"
}
if ($Test -and $Stage -in 'All','Playback') {
    & $csc @flags /target:exe /main:Antenna.Test "/out:$dep/Tests.exe" @src tests/Windows.cs
    Assert-Exit 'Windows test harness'
    & "$dep/Tests.exe" "$dep/vlc-3.0.24" "$dep/fixture.ts" "$dep/services.tsv"
    Assert-Exit 'Windows playback'
}
