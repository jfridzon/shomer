<#
  Remove Shomer from Windows. In PowerShell as administrator:
    & "C:\Program Files\Shomer\scripts\uninstall-windows.ps1"      (or Settings > Apps > Shomer)
  -KeepData   keep settings and history in C:\ProgramData\Shomer
  With a commitment on, ask for it first in Settings > Uninstall. It waits like any other loosening.
#>
#Requires -RunAsAdministrator
param([switch]$KeepData)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Code = Join-Path $env:ProgramFiles 'Shomer'
$Data = Join-Path $env:ProgramData 'Shomer'
$Port = 47321
$NodeExe = Join-Path $Code 'node.exe'
$notYet = "Not yet. Your commitment is on, so removing Shomer waits like any other loosening.`nOpen Shomer > Settings > Uninstall > Allow, then run this again when it says Allowed."

if (-not (Test-Path $Code) -and -not (Get-ScheduledTask -TaskPath '\Shomer\' -ErrorAction SilentlyContinue)) { Write-Host "Shomer isn't installed."; exit 0 }

# ---- ask the service; if it's down, apply the same rule to the saved settings
$token = $null
try { $token = (Get-Content (Join-Path $Data 'token') -Raw).Trim() } catch {}
$answer = $null
if ($token) {
  try { $answer = Invoke-RestMethod "http://127.0.0.1:$Port/api/uninstall" -Headers @{ Authorization = "Bearer $token" } -TimeoutSec 5 } catch {}
}
if ($answer) {
  if (-not $answer.allowed) { Write-Host $notYet -ForegroundColor Red; exit 1 }
} elseif ((Test-Path (Join-Path $Data 'config.json')) -and (Test-Path $NodeExe)) {
  # single quotes only: Windows PowerShell 5 mangles double quotes inside native arguments
  & $NodeExe -e 'const c = JSON.parse(require(''fs'').readFileSync(process.argv[1], ''utf8'')); const l = (c.commitment && c.commitment.level) || ''off''; process.exit(l === ''off'' || (c.uninstallUntil || 0) > Date.now() ? 0 : 1)' (Join-Path $Data 'config.json')
  if ($LASTEXITCODE -ne 0) { Write-Host $notYet -ForegroundColor Red; exit 1 }
}

Write-Host 'Removing Shomer'
Set-Location $env:TEMP
foreach ($t in 'Shomer Service', 'Shomer Agent') {
  Stop-ScheduledTask -TaskPath '\Shomer\' -TaskName $t -ErrorAction SilentlyContinue
  Unregister-ScheduledTask -TaskPath '\Shomer\' -TaskName $t -Confirm:$false -ErrorAction SilentlyContinue
}
Get-Process Shomer -ErrorAction SilentlyContinue | Stop-Process -Force
Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object { $_.CommandLine -like "*$Code*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 800

# hosts lines and browser policies go back to how they were
if (Test-Path $NodeExe) { & $NodeExe (Join-Path $Code 'src\service\clear.js') }

Get-NetFirewallRule -Group 'Shomer' -ErrorAction SilentlyContinue | Remove-NetFirewallRule
Remove-Item (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Shomer.lnk') -Force -ErrorAction SilentlyContinue
Remove-Item 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Shomer' -Recurse -Force -ErrorAction SilentlyContinue
$path = [Environment]::GetEnvironmentVariable('Path', 'Machine')
[Environment]::SetEnvironmentVariable('Path', (($path -split ';') | Where-Object { $_ -and $_ -ne $Code }) -join ';', 'Machine')
for ($i = 0; $i -lt 5 -and (Test-Path $Code); $i++) { Remove-Item $Code -Recurse -Force -ErrorAction SilentlyContinue; if (Test-Path $Code) { Start-Sleep 1 } }
if ($KeepData) { Write-Host "Kept your settings in $Data" } else { Remove-Item $Data -Recurse -Force -ErrorAction SilentlyContinue }
Write-Host 'Shomer is removed.'
