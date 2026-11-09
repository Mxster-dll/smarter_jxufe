#requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$FlutterRoot,
    [string]$DevEcoHome = $env:TOOL_HOME,
    [ValidateSet('debug', 'profile', 'release')][string]$Mode = 'release',
    [ValidateSet('ohos-arm64', 'ohos-x64')][string]$TargetPlatform = 'ohos-arm64',
    [switch]$Check,
    [switch]$Signed
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path $PSScriptRoot -Parent
$issues = [System.Collections.Generic.List[string]]::new()
$dart = Join-Path $FlutterRoot 'bin/cache/dart-sdk/bin/dart.exe'
$snapshot = Join-Path $FlutterRoot 'bin/cache/flutter_tools.snapshot'
$versionFile = Join-Path $FlutterRoot 'bin/cache/flutter.version.json'

if (!(Test-Path $dart) -or !(Test-Path $snapshot) -or !(Test-Path $versionFile)) {
    $issues.Add('Flutter SDK 缓存不完整：需要 dart.exe、flutter_tools.snapshot 和 flutter.version.json。')
} else {
    $info = Get-Content $versionFile -Raw | ConvertFrom-Json
    Write-Host "Flutter: $($info.frameworkVersion); Dart: $($info.dartSdkVersion)"
    $dartVersion = [regex]::Match([string]$info.dartSdkVersion, '^\d+\.\d+\.\d+')
    $flutterVersion = [regex]::Match([string]$info.frameworkVersion, '^\d+\.\d+\.\d+')
    if (!$dartVersion.Success -or [version]$dartVersion.Value -lt [version]'3.10.3') {
        $issues.Add('本项目锁文件要求 Dart >=3.10.3；请使用匹配的新版 Flutter OH SDK。')
    }
    if (!$flutterVersion.Success -or [version]$flutterVersion.Value -lt [version]'3.38.4') {
        $issues.Add('本项目锁文件要求 Flutter >=3.38.4；旧版鸿蒙 SDK 无法构建当前依赖。')
    }
    $platformSource = Join-Path $FlutterRoot 'packages/flutter/lib/src/foundation/platform.dart'
    if (!(Test-Path $platformSource) -or !(Select-String -Path $platformSource -Pattern '^\s*ohos\s*,' -Quiet)) {
        $issues.Add('指定 SDK 未声明 ohos 平台，请使用 Flutter OH 适配 SDK。')
    }
}

if (!$DevEcoHome -or !(Test-Path (Join-Path $DevEcoHome 'sdk'))) {
    $issues.Add('未找到 DevEco SDK；请传入 -DevEcoHome 或设置当前进程 TOOL_HOME。')
} else {
    foreach ($relative in @('tools/ohpm/bin', 'tools/hvigor/bin', 'tools/node')) {
        if (!(Test-Path (Join-Path $DevEcoHome $relative))) {
            $issues.Add("DevEco 组件缺失：$relative")
        }
    }
}
if (!(Get-Command java -ErrorAction SilentlyContinue)) {
    $issues.Add('未找到 Java；需要与 DevEco 配套的 JDK。')
}

if ($issues.Count -gt 0) {
    foreach ($issue in $issues) { Write-Host "[缺项] $issue" -ForegroundColor Yellow }
    exit 2
}
Write-Host '基础工具检查通过；插件 API、签名及真机行为仍需独立验收。'
if ($Check) { exit 0 }

# 仅影响此脚本进程，不改系统 PATH 或替换现有 Flutter SDK。
$env:FLUTTER_ROOT = (Resolve-Path $FlutterRoot).Path
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
$env:FLUTTER_ALREADY_LOCKED = 'true'
$env:DEVECO_SDK_HOME = Join-Path $DevEcoHome 'sdk'
$env:Path = @(
    (Join-Path $DevEcoHome 'tools/ohpm/bin'),
    (Join-Path $DevEcoHome 'tools/hvigor/bin'),
    (Join-Path $DevEcoHome 'tools/node'),
    $env:Path
) -join [IO.Path]::PathSeparator

Push-Location $repoRoot
try {
    $pubspec = Get-Content 'pubspec.yaml' -Raw
    $match = [regex]::Match($pubspec, '(?m)^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$')
    if (!$match.Success) { throw '无法从 pubspec.yaml 解析版本号。' }
    $buildArgs = @(
        $snapshot, 'build', 'hap', "--$Mode", '--target-platform', $TargetPlatform,
        "--build-name=$($match.Groups[1].Value)", "--build-number=$($match.Groups[2].Value)"
    )
    if (!$Signed) { $buildArgs += '--no-codesign' }
    & $dart @buildArgs
    $buildExitCode = $LASTEXITCODE
} finally {
    Pop-Location
}
exit $buildExitCode
