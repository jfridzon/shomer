<#
  Install Shomer on Windows 10 or 11. In PowerShell as administrator, from the repo folder:
    powershell -ExecutionPolicy Bypass -File scripts\install-windows.ps1
  -Node <path>   use this node.exe (22 or newer) instead of the one on PATH
  -NoOpen        don't open the window at the end (CI)
  Running it again updates Shomer in place and keeps your settings.
#>
#Requires -RunAsAdministrator
param([string]$Node, [switch]$NoOpen)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Repo = Split-Path -Parent $PSScriptRoot
$Code = Join-Path $env:ProgramFiles 'Shomer'
$Data = Join-Path $env:ProgramData 'Shomer'
$Port = 47321
$LanPort = 47322
$Version = (Get-Content (Join-Path $Repo 'package.json') -Raw | ConvertFrom-Json).version
function Say($m) { Write-Host $m -ForegroundColor Cyan }

# ---- Node
if (-not $Node) { $c = Get-Command node -ErrorAction SilentlyContinue; if ($c) { $Node = $c.Source } }
if (-not $Node -or -not (Test-Path $Node)) { throw 'Shomer needs Node.js 22 or newer. Get it from https://nodejs.org, then run this again.' }
$major = [int](& $Node -p "process.versions.node.split('.')[0]")
if ($major -lt 22) { throw "Shomer needs Node.js 22 or newer (found $(& $Node -v))." }
Say "Installing Shomer $Version (Node $(& $Node -v))"

# ---- stop a running copy (update)
foreach ($t in 'Shomer Service', 'Shomer Agent') { Stop-ScheduledTask -TaskPath '\Shomer\' -TaskName $t -ErrorAction SilentlyContinue }
Get-Process Shomer -ErrorAction SilentlyContinue | Stop-Process -Force
Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object { $_.CommandLine -like "*$Code*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 500

# ---- code in Program Files (only administrators can change it), with its own copy of Node
New-Item -ItemType Directory -Force $Code | Out-Null
foreach ($d in 'src', 'bin', 'scripts') {
  robocopy (Join-Path $Repo $d) (Join-Path $Code $d) /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "Could not copy $d" }
}
Copy-Item (Join-Path $Repo 'package.json') $Code -Force
if (Test-Path (Join-Path $Repo 'LICENSE')) { Copy-Item (Join-Path $Repo 'LICENSE') $Code -Force }
Copy-Item (Join-Path $Repo 'windows\shomer.ico') $Code -Force
Copy-Item $Node (Join-Path $Code 'node.exe') -Force
$NodeExe = Join-Path $Code 'node.exe'
Set-Content -Path (Join-Path $Code 'shomer.cmd') -Value '@"%~dp0node.exe" "%~dp0bin\shomer.js" %*' -Encoding ASCII

# ---- Shomer.exe, compiled here with the C# compiler that comes with Windows
Say 'Building Shomer.exe'
$csc = @("$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe", "$env:WINDIR\Microsoft.NET\Framework\v4.0.30319\csc.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $csc) { throw 'The .NET Framework 4 C# compiler is missing (it ships with Windows 10 and 11).' }
$out = & $csc /nologo /optimize+ /target:winexe "/out:$Code\Shomer.exe" "/win32icon:$Repo\windows\shomer.ico" `
  /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.Web.Extensions.dll "$Repo\windows\Shomer.cs" 2>&1
if ($LASTEXITCODE -ne 0) { $out | Write-Host; throw 'Could not build Shomer.exe' }

# ---- data: SYSTEM and administrators only; everyone may read the local access token
New-Item -ItemType Directory -Force $Data | Out-Null
icacls $Data /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' /Q | Out-Null
$tokenFile = Join-Path $Data 'token'
if (-not (Test-Path $tokenFile)) {
  $b = New-Object byte[] 32
  [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
  $t = [Convert]::ToBase64String($b).TrimEnd('=').Replace('+', '-').Replace('/', '_')
  [IO.File]::WriteAllText($tokenFile, $t)
}
icacls $tokenFile /grant '*S-1-5-32-545:R' /Q | Out-Null

# ---- scheduled tasks: the service as SYSTEM at startup, the helper for each user at sign-in.
# Both also re-run every 5 minutes, so a stopped one comes back.
function Every5($trigger) {
  $trigger.Repetition = (New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 5)).Repetition
  $trigger
}
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
  -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew
$svc = New-ScheduledTaskAction -Execute $NodeExe -Argument "`"$Code\src\service\main.js`"" -WorkingDirectory $Code
Register-ScheduledTask -TaskPath '\Shomer\' -TaskName 'Shomer Service' -Action $svc -Settings $settings `
  -Trigger @((New-ScheduledTaskTrigger -AtStartup), (Every5 (New-ScheduledTaskTrigger -Once -At (Get-Date)))) `
  -Principal (New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest) `
  -Description 'Shomer: limits, blocking and the adult filter.' -Force | Out-Null
$agent = New-ScheduledTaskAction -Execute "$Code\Shomer.exe" -Argument '--background' -WorkingDirectory $Code
Register-ScheduledTask -TaskPath '\Shomer\' -TaskName 'Shomer Agent' -Action $agent -Settings $settings `
  -Trigger (Every5 (New-ScheduledTaskTrigger -AtLogOn)) `
  -Principal (New-ScheduledTaskPrincipal -GroupId 'S-1-5-32-545' -RunLevel Limited) `
  -Description 'Shomer: counts time on limited sites for the signed-in user.' -Force | Out-Null

# ---- phone over Wi-Fi: only Shomer's port, only on private networks. Shomer answers there only once you turn it on.
Get-NetFirewallRule -Group 'Shomer' -ErrorAction SilentlyContinue | Remove-NetFirewallRule
New-NetFirewallRule -DisplayName 'Shomer phone (Wi-Fi)' -Group 'Shomer' -Direction Inbound -Action Allow -Protocol TCP `
  -LocalPort $LanPort -Program $NodeExe -Profile Private | Out-Null

# ---- Start menu, command line, Apps & features
$ws = New-Object -ComObject WScript.Shell
$lnk = $ws.CreateShortcut((Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Shomer.lnk'))
$lnk.TargetPath = "$Code\Shomer.exe"; $lnk.IconLocation = "$Code\Shomer.exe,0"; $lnk.Description = 'Shomer'; $lnk.Save()
$path = [Environment]::GetEnvironmentVariable('Path', 'Machine')
if (($path -split ';') -notcontains $Code) { [Environment]::SetEnvironmentVariable('Path', "$path;$Code", 'Machine') }
$un = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Shomer'
New-Item -Path $un -Force | Out-Null
$props = @{ DisplayName = 'Shomer'; DisplayVersion = $Version; Publisher = 'Shomer'; DisplayIcon = "$Code\Shomer.exe"
  InstallLocation = $Code; URLInfoAbout = 'https://github.com/jfridzon/shomer'; NoModify = 1; NoRepair = 1
  UninstallString = "powershell.exe -ExecutionPolicy Bypass -File `"$Code\scripts\uninstall-windows.ps1`"" }
foreach ($k in $props.Keys) { New-ItemProperty -Path $un -Name $k -Value $props[$k] -PropertyType ($(if ($props[$k] -is [int]) { 'DWord' } else { 'String' })) -Force | Out-Null }

# ---- start
Say 'Starting the service'
Start-ScheduledTask -TaskPath '\Shomer\' -TaskName 'Shomer Service'
$up = $false
for ($i = 0; $i -lt 40 -and -not $up; $i++) {
  try { Invoke-WebRequest "http://127.0.0.1:$Port/app/" -UseBasicParsing -TimeoutSec 2 | Out-Null; $up = $true } catch { Start-Sleep -Milliseconds 500 }
}
if (-not $up) { throw "The service didn't start. See $Data\shomer.log" }
Start-ScheduledTask -TaskPath '\Shomer\' -TaskName 'Shomer Agent' -ErrorAction SilentlyContinue
# open as the signed-in user, not as administrator
if (-not $NoOpen) { Start-Process explorer.exe "$Code\Shomer.exe" }

Say 'Shomer is installed.'
Write-Host '  Open it:    Shomer in the Start menu'
Write-Host '  Check it:   shomer doctor      (in a new terminal)'
Write-Host '  Remove it:  Settings > Apps > Shomer, or scripts\uninstall-windows.ps1'
