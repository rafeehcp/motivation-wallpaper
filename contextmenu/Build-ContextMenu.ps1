# Builds and installs the "New wallpaper" Windows 11 desktop menu command.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File .\Build-ContextMenu.ps1 [-Uninstall]
param([switch]$Uninstall)
$ErrorActionPreference = 'Stop'
$src = $PSScriptRoot
$target = Join-Path $env:LOCALAPPDATA 'MotivationWallpaperMenu'
$packageName = 'MotivationWallpaper.ContextMenu'
$subject = 'CN=MotivationWallpaperMenu'

$existing = Get-AppxPackage -Name $packageName
if ($existing) { Remove-AppxPackage -Package $existing.PackageFullName }
if ($Uninstall) {
    if (Test-Path $target) { Remove-Item $target -Recurse -Force }
    Write-Host 'Context menu package removed.'
    return
}

# Toolchain
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
$vcvars = Join-Path $vs 'VC\Auxiliary\Build\vcvars64.bat'
$sdkBin = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\10.*\x64\makeappx.exe" | Sort-Object FullName | Select-Object -Last 1
$makeappx = $sdkBin.FullName
$signtool = Join-Path $sdkBin.DirectoryName 'signtool.exe'

# Build
$build = Join-Path $env:TEMP 'MotivationWallpaperMenuBuild'
if (Test-Path $build) { Remove-Item $build -Recurse -Force }
New-Item -ItemType Directory $build | Out-Null
$compile = @"
@echo off
call "$vcvars" >nul
cd /d "$build"
cl /nologo /O2 /EHsc /MT /std:c++17 /DUNICODE /D_UNICODE /LD "$src\MenuCommand.cpp" /Fe:MotivationWallpaperMenu.dll /link runtimeobject.lib shlwapi.lib shell32.lib ole32.lib /EXPORT:DllGetClassObject,PRIVATE /EXPORT:DllCanUnloadNow,PRIVATE || exit /b 1
cl /nologo /O2 /EHsc /MT /std:c++17 /DUNICODE /D_UNICODE "$src\NewWallpaper.cpp" /Fe:NewWallpaper.exe /link /SUBSYSTEM:WINDOWS || exit /b 1
"@
Set-Content (Join-Path $build 'build.cmd') $compile -Encoding ASCII
cmd /c (Join-Path $build 'build.cmd')
if ($LASTEXITCODE) { throw 'Compilation failed.' }

# Install external content
New-Item -ItemType Directory $target -Force | Out-Null
Copy-Item (Join-Path $build 'MotivationWallpaperMenu.dll'), (Join-Path $build 'NewWallpaper.exe') $target -Force
$icon = Join-Path $env:LOCALAPPDATA 'MotivationWallpaper\MotivationWallpaper.ico'
Copy-Item $icon $target -Force

# Package layout: manifest + logo only (sparse package)
$pkg = Join-Path $build 'pkg'
New-Item -ItemType Directory $pkg | Out-Null
Copy-Item (Join-Path $src 'AppxManifest.xml') $pkg
Add-Type -AssemblyName System.Drawing
$bmp = (New-Object System.Drawing.Icon($icon, 256, 256)).ToBitmap()
$bmp.Save((Join-Path $pkg 'logo.png'), [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
$msix = Join-Path $build 'MotivationWallpaperMenu.msix'
& $makeappx pack /o /nv /d $pkg /p $msix | Out-Null
if ($LASTEXITCODE) { throw 'makeappx failed.' }

# Signing certificate (created once, reused)
$cert = Get-ChildItem Cert:\CurrentUser\My | Where-Object { $_.Subject -eq $subject -and $_.NotAfter -gt (Get-Date) } | Select-Object -First 1
if (-not $cert) {
    $cert = New-SelfSignedCertificate -Type Custom -Subject $subject -KeyUsage DigitalSignature -FriendlyName 'Motivation Wallpaper Menu' `
        -CertStoreLocation Cert:\CurrentUser\My -NotAfter (Get-Date).AddYears(10) `
        -TextExtension @('2.5.29.37={text}1.3.6.1.5.5.7.3.3', '2.5.29.19={text}')
}
& $signtool sign /q /fd SHA256 /sha1 $cert.Thumbprint /s My $msix
if ($LASTEXITCODE) { throw 'signtool failed.' }

# Trust the certificate machine-wide (one UAC prompt, only the first time)
$trusted = Get-ChildItem Cert:\LocalMachine\TrustedPeople | Where-Object Thumbprint -eq $cert.Thumbprint
if (-not $trusted) {
    $cer = Join-Path $build 'MotivationWallpaperMenu.cer'
    Export-Certificate -Cert $cert -FilePath $cer | Out-Null
    $p = Start-Process certutil.exe -ArgumentList "-addstore TrustedPeople `"$cer`"" -Verb RunAs -Wait -PassThru -WindowStyle Hidden
    if ($p.ExitCode) { throw 'Could not trust the signing certificate.' }
}

Add-AppxPackage -Path $msix -ExternalLocation $target
Write-Host "Installed $packageName with content in $target"
