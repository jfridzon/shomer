# What is in front on Windows, answered one line at a time for the Shomer agent.
# Reads commands on stdin ("sample", "redirect <url>", "notify <text>") and writes one JSON line per "sample".
# Uses UI Automation to read the browser's address bar, the same API screen readers use.

$ErrorActionPreference = 'SilentlyContinue'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class ShomerWin {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
  [StructLayout(LayoutKind.Sequential)] public struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
  [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LASTINPUTINFO plii);
  public static double IdleSeconds() {
    LASTINPUTINFO l = new LASTINPUTINFO(); l.cbSize = (uint)Marshal.SizeOf(l);
    if (!GetLastInputInfo(ref l)) return 0;
    return unchecked((uint)Environment.TickCount - l.dwTime) / 1000.0;
  }
}
"@

$AE = [System.Windows.Automation.AutomationElement]
$Browsers = @{ chrome = 'Google Chrome'; msedge = 'Microsoft Edge'; brave = 'Brave'; firefox = 'Firefox'; opera = 'Opera'; vivaldi = 'Vivaldi'; chromium = 'Chromium'; arc = 'Arc' }
$Bars = @{}
$Last = $null

function Find-Bar([IntPtr]$hwnd, [string]$proc) {
  $key = [string]$hwnd
  if ($Bars.ContainsKey($key)) {
    try { $null = $Bars[$key].Current.ControlType; return $Bars[$key] } catch { $Bars.Remove($key) }
  }
  $root = $AE::FromHandle($hwnd)
  if (-not $root) { return $null }
  if ($proc -eq 'firefox') {
    $cond = New-Object System.Windows.Automation.PropertyCondition($AE::AutomationIdProperty, 'urlbar-input')
  } else {
    $cond = New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, [System.Windows.Automation.ControlType]::Edit)
  }
  $bar = $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $cond)
  if ($bar) { $Bars[$key] = $bar }
  return $bar
}

function Get-Sample {
  $hwnd = [ShomerWin]::GetForegroundWindow()
  $procId = 0
  [void][ShomerWin]::GetWindowThreadProcessId($hwnd, [ref]$procId)
  $p = Get-Process -Id $procId
  $name = if ($p) { $p.ProcessName.ToLower() } else { '' }
  $url = $null
  $script:Last = $null
  if ($Browsers.ContainsKey($name)) {
    $bar = Find-Bar $hwnd $name
    if ($bar) {
      $vp = $null
      if ($bar.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$vp)) { $url = $vp.Current.Value }
      $script:Last = $bar
    }
  }
  $app = if ($Browsers.ContainsKey($name)) { $Browsers[$name] } elseif ($p) { $p.ProcessName } else { $null }
  [pscustomobject]@{ app = $app; proc = $name; browser = $Browsers.ContainsKey($name); url = $url; idle = [ShomerWin]::IdleSeconds() } | ConvertTo-Json -Compress
}

function Send-Redirect([string]$to) {
  if (-not $script:Last) { return }
  $vp = $null
  if ($script:Last.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$vp)) {
    $script:Last.SetFocus()
    $vp.SetValue($to)
    [System.Windows.Forms.SendKeys]::SendWait('{ENTER}')
  }
}

function Show-Note([string]$text) {
  try {
    [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
    $xml = [Windows.UI.Notifications.ToastNotificationManager]::GetTemplateContent([Windows.UI.Notifications.ToastTemplateType]::ToastText02)
    $t = $xml.GetElementsByTagName('text')
    [void]$t.Item(0).AppendChild($xml.CreateTextNode('Shomer'))
    [void]$t.Item(1).AppendChild($xml.CreateTextNode($text))
    $app = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
    [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($app).Show([Windows.UI.Notifications.ToastNotification]::new($xml))
  } catch {}
}

while ($true) {
  $line = [Console]::In.ReadLine()
  if ($null -eq $line) { break }
  if ($line -eq 'sample') { [Console]::Out.WriteLine((Get-Sample)) }
  elseif ($line.StartsWith('redirect ')) { Send-Redirect $line.Substring(9); [Console]::Out.WriteLine('{"ok":true}') }
  elseif ($line.StartsWith('notify ')) { Show-Note $line.Substring(7); [Console]::Out.WriteLine('{"ok":true}') }
  else { [Console]::Out.WriteLine('{"error":"unknown"}') }
  [Console]::Out.Flush()
}
