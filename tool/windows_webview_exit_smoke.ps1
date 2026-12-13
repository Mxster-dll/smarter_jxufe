#Requires -Version 7.4
param(
  [Parameter(Mandatory)][string] $FlutterRoot,
  [Parameter(Mandatory)][string] $ScratchRoot
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$repo = Split-Path $PSScriptRoot
$run = Join-Path (Resolve-Path -LiteralPath $ScratchRoot).Path "webview-exit-$([Guid]::NewGuid().ToString('N'))"
$data = New-Item -ItemType Directory -Path (Join-Path $run 'data')
$ipc = New-Item -ItemType Directory -Path (Join-Path $run 'local-app-data')
$flutterConfig = New-Item -ItemType Directory -Path (Join-Path $run 'app-data')
$cli = Join-Path $run 'sjxufe.dill'
$env:FLUTTER_ROOT = (Resolve-Path -LiteralPath $FlutterRoot).Path
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
$env:FLUTTER_ALREADY_LOCKED = 'true'
$dart = Join-Path $env:FLUTTER_ROOT 'bin/cache/dart-sdk/bin/dart.exe'
$snapshot = Join-Path $env:FLUTTER_ROOT 'bin/cache/flutter_tools.snapshot'
$runner = Join-Path $repo 'build/windows/x64/runner/Debug/smarter_jxufe.exe'

function Invoke-Settings([string[]] $arguments) {
  $raw = & $dart $cli settings @arguments --data-dir $data.FullName --json
  if ($LASTEXITCODE -ne 0) { throw "settings $arguments failed: $raw" }
  return ($raw | ConvertFrom-Json).data
}

function Wait-Until($app, [scriptblock] $condition, [string] $description) {
  $watch = [Diagnostics.Stopwatch]::StartNew()
  do {
    if ($app.HasExited) { throw "Runner exited before $description (exit code $($app.ExitCode))" }
    if (& $condition) { return }
    Start-Sleep -Milliseconds 250
  } while ($watch.Elapsed.TotalSeconds -lt 30)
  throw "Timed out waiting for $description"
}

Push-Location -LiteralPath $repo
$originalAppData = $env:APPDATA
$originalLocalAppData = $env:LOCALAPPDATA
try {
  # Do not read or replace the user's Flutter build-dir configuration.
  $env:APPDATA = $flutterConfig.FullName
  & $dart $snapshot build windows --debug --no-pub --target tool/windows_webview_exit_probe.dart "--dart-define=DATA_DIR=$($data.FullName)"
  if ($LASTEXITCODE -ne 0) { throw 'Could not build the WebView probe runner.' }
  & $dart compile kernel -o $cli bin/sjxufe.dart
  if ($LASTEXITCODE -ne 0) { throw 'Could not compile the CLI.' }

  $env:LOCALAPPDATA = $ipc.FullName
  foreach ($scenario in 'quit', 'tray-then-quit', 'cli-close', 'native-close') {
    $marker = Join-Path $run "$scenario.txt"
    $app = Start-Process -FilePath $runner -WorkingDirectory (Split-Path $runner) -PassThru -WindowStyle Hidden -Environment @{ SJXUFE_WEBVIEW_EXIT_MARKER = $marker }
    try {
      Wait-Until $app {
        $null = & $dart $cli settings window status --data-dir $data.FullName --json 2>$null
        $LASTEXITCODE -eq 0
      } 'the CLI mailbox'
      if ((Invoke-Settings @('window', 'show')).visible -ne $true) { throw 'Could not show the probe window.' }
      Wait-Until $app {
        (Get-Content -LiteralPath $marker -Raw -ErrorAction SilentlyContinue) -ceq 'webview-dom-value'
      } 'the WebView DOM round-trip'

      $toTray = $scenario -in 'quit', 'tray-then-quit'
      if ((Invoke-Settings @('set', 'window_close_to_tray', "$toTray".ToLowerInvariant())).windowBar.closeToTray -ne $toTray) {
        throw 'Could not set close-to-tray for the scenario.'
      }
      if ($scenario -eq 'tray-then-quit') {
        $hide = Invoke-Settings @('window', 'close')
        if ($hide.accepted -ne $true -or $hide.executionConfirmed -ne $false) {
          throw 'Close-to-tray needs a queue receipt, not an execution guarantee.'
        }
        Wait-Until $app {
          (Invoke-Settings @('window', 'status')).visible -eq $false
        } 'the window to hide to the tray'
      }
      if ($scenario -eq 'native-close') {
        $app.Refresh()
        if (!$app.CloseMainWindow()) { throw 'Could not close the native probe window.' }
      } else {
        $receipt = if ($toTray) {
          Invoke-Settings @('window', 'quit', '--force')
        } else {
          Invoke-Settings @('window', 'close')
        }
        if ($receipt.accepted -ne $true -or $receipt.executionConfirmed -ne $false) {
          throw 'Expected a queue receipt before independently checking process exit.'
        }
      }
      if (!$app.WaitForExit(15000)) { throw "Runner did not exit after $scenario" }
      if ($app.ExitCode -ne 0) { throw "Runner exited with code $($app.ExitCode) after $scenario" }
      Write-Output "PASS: $scenario exited with code 0 after reading and writing the WebView DOM."
    } finally {
      if (!$app.HasExited) { Stop-Process -InputObject $app }
      $app.Dispose()
    }
  }
} finally {
  $env:APPDATA = $originalAppData
  $env:LOCALAPPDATA = $originalLocalAppData
  Pop-Location
}
