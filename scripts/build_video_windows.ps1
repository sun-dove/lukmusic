param(
    [Parameter(Mandatory = $true)][string]$FlutterSdk,
    [Parameter(Mandatory = $true)][string]$DependencyDirectory,
    [string]$InnoCompiler = 'C:/Program Files (x86)/Inno Setup 6/ISCC.exe',
    [string]$BuildDirectory,
    [switch]$Compact,
    [string]$SqliteBinaryDirectory,
    [string]$SpatialAudioDll,
    [string]$SpatialAudioSha256,
    [string]$SpatialAudioLicenses,
    [string]$Python = 'python',
    [string[]]$DartDefines = @(),
    [string]$AudioWorker
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
& (Join-Path $PSScriptRoot 'sync_ik_version.ps1') -Check
$version = Get-Content -Raw -LiteralPath (Join-Path $projectRoot 'lukmusic-version.json') | ConvertFrom-Json
$hostOutput = Join-Path $DependencyDirectory 'lx-host'
& (Join-Path $PSScriptRoot 'build_windows_lx_host.ps1') -OutputDirectory $hostOutput -DependencyDirectory $DependencyDirectory -OutputName 'LukMusicSourceHost.exe'
$env:VIDEO_MUSIC_BUILD = '1'
$buildRoot = $projectRoot
if ($Compact) {
    $prepareArguments = @{ FlutterSdk=$FlutterSdk; Platform='windows' }
    if ($BuildDirectory) { $prepareArguments.OutputDirectory=$BuildDirectory }
    $buildRoot = & (Join-Path $PSScriptRoot 'prepare_ik_build.ps1') @prepareArguments
    & (Join-Path $PSScriptRoot 'verify_ik_build_profile.ps1') -BuildDirectory $buildRoot
} elseif ($BuildDirectory) { throw '-BuildDirectory 仅用于 -Compact 隔离构建。' }
if ($SqliteBinaryDirectory) {
    if (-not $Compact) { throw 'SQLite离线配置只能用于 -Compact 隔离副本。' }
    & (Join-Path $PSScriptRoot 'prepare_ik_sqlite_offline.ps1') -BuildDirectory $buildRoot -BinaryDirectory $SqliteBinaryDirectory
}
if ($AudioWorker) { $AudioWorker = (Resolve-Path -LiteralPath $AudioWorker).Path }
$bundle = Join-Path ([IO.Path]::GetTempPath()) ('lm-' + [Guid]::NewGuid().ToString('N'))
$bundleCreated = $false
$buildSucceeded = $false
Push-Location $buildRoot
try {
    $flutter = Join-Path $FlutterSdk 'bin/flutter.bat'
    $dartDefineArguments = @($DartDefines | ForEach-Object { "--dart-define=$_" })
    & $flutter build windows --release --no-pub --target lib/main_video.dart --build-name $version.version --build-number $version.build @dartDefineArguments
    if ($LASTEXITCODE -ne 0) { throw "$($version.name) Windows主程序构建失败。" }
    $compiledBundle = Join-Path $buildRoot 'build/windows/x64/runner/Release'
    New-Item -ItemType Directory -Path $bundle | Out-Null
    $bundleCreated = $true
    foreach ($file in Get-ChildItem -LiteralPath $compiledBundle -File) {
        if ($file.Extension -eq '.dll' -or $file.Name -eq 'lukmusic.exe') { Copy-Item -LiteralPath $file.FullName -Destination $bundle }
    }
    Copy-Item -LiteralPath (Join-Path $compiledBundle 'data') -Destination (Join-Path $bundle 'data') -Recurse
    if ($SpatialAudioDll) {
        . (Join-Path $PSScriptRoot 'ik_install_migration.ps1') -FunctionsOnly
        Assert-IkFileHash $SpatialAudioDll $SpatialAudioSha256
        & (Join-Path $PSScriptRoot 'copy_ik_audio_licenses.ps1') -LicenseDirectory $SpatialAudioLicenses -BundleDirectory $bundle -SpatialAudioSha256 $SpatialAudioSha256
        Copy-Item -LiteralPath $SpatialAudioDll -Destination (Join-Path $bundle 'libmpv-2.dll') -Force
    } elseif ($SpatialAudioSha256 -or $SpatialAudioLicenses) { throw '指定SpatialAudioSha256或SpatialAudioLicenses时必须同时指定SpatialAudioDll。' }
    if ($AudioWorker) {
        Copy-Item -LiteralPath $AudioWorker -Destination (Join-Path $bundle 'lukmusic_audio_worker.exe')
    }
    foreach ($required in @('lukmusic.exe', 'flutter_windows.dll', 'data/flutter_assets/AssetManifest.bin')) {
        if (-not (Test-Path -LiteralPath (Join-Path $bundle $required))) { throw "Windows产物缺少 $required" }
    }
    Copy-Item -LiteralPath (Join-Path $projectRoot 'windows/runner/resources/lukmusic.ico') -Destination (Join-Path $bundle 'lukmusic.ico') -Force
    $hostDestination = Join-Path $bundle 'data/lx-host'
    New-Item -ItemType Directory -Path $hostDestination -Force | Out-Null
    Get-ChildItem -LiteralPath $hostOutput -File | Where-Object { $_.Name -ne 'YueyinLxHost.exe' } | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $hostDestination -Force }
    foreach ($license in @('LICENSE', 'NOTICE.md')) {
        if (Test-Path -LiteralPath (Join-Path $projectRoot $license)) { Copy-Item -LiteralPath (Join-Path $projectRoot $license) -Destination $bundle -Force }
    }
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'ik_install_migration.ps1') -Destination (Join-Path $bundle 'LukMusic-install-migration.ps1')
    foreach ($dll in @('Microsoft.Web.WebView2.Core.dll','Microsoft.Web.WebView2.WinForms.dll','WebView2Loader.dll')) {
        $signature = Get-AuthenticodeSignature -LiteralPath (Join-Path $hostDestination $dll)
        if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'Microsoft Corporation') { throw "WebView2 SDK签名无效：$dll" }
    }
    $release = Join-Path $projectRoot 'build/lukmusic-release'
    New-Item -ItemType Directory -Path $release -Force | Out-Null
    & (Join-Path $PSScriptRoot 'write_ik_bundle_manifest.ps1') -BundleDirectory $bundle -OutputPath (Join-Path $release "$($version.name)-$($version.version)-windows-manifest.json")
    Compress-Archive -Path (Join-Path $bundle '*') -DestinationPath (Join-Path $release "$($version.name)-$($version.version)-windows-x64.zip") -Force
    if (Test-Path -LiteralPath $InnoCompiler) {
        & $InnoCompiler "/DMyAppSourceDir=$bundle" "/DMyOutputDir=$release" (Join-Path $projectRoot 'installer/yueyin.iss')
        if ($LASTEXITCODE -ne 0) { throw "$($version.name) Windows安装器编译失败。" }
    } else { Write-Output '未找到Inno Setup，本次只生成完整便携ZIP。' }
    Get-ChildItem -LiteralPath $release -File | Where-Object { $_.Extension -in @('.zip', '.exe') } | Get-FileHash -Algorithm SHA256 | Select-Object Hash,Path
    $buildSucceeded = $true
} finally {
    Pop-Location
    if ($bundleCreated -and (Test-Path -LiteralPath $bundle)) {
        try {
            $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\', '/')
            $bundlePath = [IO.Path]::GetFullPath($bundle).TrimEnd('\', '/')
            $expectedBundlePath = Join-Path $tempRoot ([IO.Path]::GetFileName($bundle))
            if (-not $bundlePath.Equals($expectedBundlePath, [StringComparison]::OrdinalIgnoreCase) -or
                [IO.Path]::GetFileName($bundle) -notmatch '^lm-[0-9a-f]{32}$') {
                throw '拒绝清理临时 Windows 发行包目录，因为其路径不符合本次构建生成的位置。'
            }
            Remove-Item -LiteralPath $bundlePath -Recurse -Force -ErrorAction Stop
            if (Test-Path -LiteralPath $bundlePath) { throw '未能清理本次构建创建的临时 Windows 发行包目录。' }
        } catch {
            if ($buildSucceeded) { throw }
            Write-Warning "清理 Windows 临时发行包目录失败：$($_.Exception.Message)"
        }
    }
}
