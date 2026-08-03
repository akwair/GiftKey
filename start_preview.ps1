[CmdletBinding()]
param(
  [int]$WarmupSeconds = 45
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$appDir = Join-Path $repoRoot 'app'
$flutterExe = Join-Path $repoRoot '.tools\flutter\bin\flutter.bat'
$helperVsix = Join-Path $repoRoot 'scripts\giftkey-preview-helper.vsix'
$previewUrl = 'http://127.0.0.1:8081'
$helperId = 'giftkey.preview-helper'
$codeCommand = Get-Command code.cmd -ErrorAction SilentlyContinue

if (-not (Test-Path -LiteralPath $flutterExe)) { throw "Flutter not found: $flutterExe" }
if (-not (Test-Path -LiteralPath (Join-Path $appDir 'pubspec.yaml'))) { throw "Flutter app not found: $appDir" }
if (-not (Test-Path -LiteralPath $helperVsix)) { throw "Simple Browser helper not found: $helperVsix" }
if (-not $codeCommand) { throw 'code.cmd was not found in PATH.' }

function Test-PreviewServer {
  try {
    $response = Invoke-WebRequest -Uri $previewUrl -UseBasicParsing -TimeoutSec 2
    return $response.StatusCode -eq 200
  } catch {
    return $false
  }
}

$started = $false
if (-not (Test-PreviewServer)) {
  $started = $true
  $command = "Set-Location -LiteralPath '$appDir'; & '$flutterExe' run -d web-server --web-hostname 127.0.0.1 --web-port 8081"
  $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
  Start-Process -FilePath powershell.exe -ArgumentList @(
    '-NoExit', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $encoded
  ) | Out-Null
  Write-Host 'Starting Flutter web-server...' -ForegroundColor Cyan
}

$deadline = [DateTime]::UtcNow.AddSeconds(90)
while (-not (Test-PreviewServer)) {
  if ([DateTime]::UtcNow -ge $deadline) { throw "Timed out waiting for $previewUrl" }
  Start-Sleep -Milliseconds 500
}

# The web-server returns index.html before DDC has finished loading its modules.
# Give the debug compiler time to publish the Flutter view before opening the panel.
$waitSeconds = if ($started) { [Math]::Max(0, $WarmupSeconds) } else { 5 }
Write-Host "Waiting $waitSeconds seconds for Flutter debug initialization..." -ForegroundColor DarkGray
Start-Sleep -Seconds $waitSeconds

$installed = @(& $codeCommand.Source --list-extensions)
if ($installed -notcontains $helperId) {
  Write-Host 'Installing GiftKey Simple Browser helper...' -ForegroundColor Cyan
  & $codeCommand.Source --install-extension $helperVsix --force | Out-Host
  if ($LASTEXITCODE -ne 0) { throw 'VS Code helper installation failed.' }
  Start-Sleep -Seconds 2
}

& $codeCommand.Source --reuse-window --open-url 'vscode://giftkey.preview-helper/open'
if ($LASTEXITCODE -ne 0) { throw 'VS Code could not open Simple Browser.' }
Write-Host 'Simple Browser opened. Use r in the Flutter terminal for hot reload.' -ForegroundColor Green
