# Rudi's desk buddy - PC agent.
# Streams this PC's stats to the Pico's 16x2 LCD over USB serial and lets you flip
# screens with F1. Pure Windows PowerShell 5.1 + .NET:
# nothing to install, nothing downloaded at runtime.
#
#   Run now:     powershell -ExecutionPolicy Bypass -File host\deskbuddy.ps1
#   Auto-start:  host\install.ps1   (adds a hidden shortcut to your Startup folder)
#
# Keys (global while this runs):
#   F1            next screen
#   Ctrl+Alt+F12  force the Pico back into BOOTSEL  (virtual BOOTSEL, no cable fiddling)
#
# Add or reorder screens: edit the $Views list near the bottom. Each view is a
# scriptblock returning two strings (top line, bottom line), each <=16 chars.
#
#   Self-test (no device):  powershell -ExecutionPolicy Bypass -File host\deskbuddy.ps1 -SelfTest
param([switch]$SelfTest)

$ErrorActionPreference = 'Continue'
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture  # '1.80' not '1,80'

# ---- key codes (change HotkeyNextVk if F1 clashes with something you use) ----
$HotkeyNextVk    = 0x70                 # VK_F1
$HotkeyBootselVk = 0x7B                 # VK_F12
$MOD_ALT = 0x1; $MOD_CTRL = 0x2; $WM_HOTKEY = 0x0312

Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class Hk {
  [DllImport("user32.dll")] public static extern bool RegisterHotKey(IntPtr h,int id,uint mod,uint vk);
  [DllImport("user32.dll")] public static extern bool PeekMessage(out MSG m,IntPtr h,uint a,uint b,uint r);
  [StructLayout(LayoutKind.Sequential)] public struct MSG {
    public IntPtr hwnd; public uint message; public IntPtr w; public IntPtr l; public uint time; public int x; public int y;
  }
}
"@

if (-not $SelfTest) {
    [void][Hk]::RegisterHotKey([IntPtr]::Zero, 1, 0, $HotkeyNextVk)                       # next screen
    [void][Hk]::RegisterHotKey([IntPtr]::Zero, 2, ($MOD_CTRL -bor $MOD_ALT), $HotkeyBootselVk)  # bootsel
}

# ---------- find & open the Pico's serial port ----------
function Find-PicoPort {
    $ports = Get-CimInstance Win32_PnPEntity -ErrorAction SilentlyContinue |
        Where-Object { $_.PNPDeviceID -match 'VID_2E8A' -and $_.Name -match '\(COM(\d+)\)' }
    foreach ($p in $ports) { if ($p.Name -match '\(COM(\d+)\)') { return 'COM' + $matches[1] } }
    $names = [System.IO.Ports.SerialPort]::GetPortNames()   # fallback: the only COM port
    if ($names.Count -eq 1) { return $names[0] }
    return $null
}

function Open-Pico {
    $name = Find-PicoPort
    if (-not $name) { return $null }
    try {
        $sp = New-Object System.IO.Ports.SerialPort $name, 115200
        $sp.ReadTimeout = 50; $sp.WriteTimeout = 200; $sp.NewLine = "`n"
        $sp.Open()
        return $sp
    } catch { return $null }
}

# ---------- state the views read ----------
$script:netRx = $script:netTx = 0; $script:netAt = $null
$script:alErr = $script:alWarn = 0; $script:alAt = $null
$script:exIdx = 0; $script:exAt = $null
$Excuses = @(
    @('It works on','my machine'),      @('DNS. Its always','DNS.'),
    @('Cosmic ray','flipped a bit'),    @('Not a bug, its','a feature'),
    @('Layer 8 issue','(the user)'),    @('Turn it off and','on again'),
    @('Ticket closed:','cant reproduce'),@('Rudi pushed to','main on Friday'),
    @('Someone tripped','over the cable'),@('Solar flares.','Obviously.'),
    @('Firewall said','no.'),           @('PEBKAC','confirmed')
)

function Get-Temp {
    try {
        $t = Get-CimInstance -Namespace root/wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop
        $c = [math]::Round(($t[0].CurrentTemperature / 10) - 273.15)
        if ($c -gt 0 -and $c -lt 125) { return "$c C" }
    } catch {}
    return 'n/a (no WMI)'
}

function Get-NetRate {
    $rx = 0; $tx = 0
    foreach ($i in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ($i.OperationalStatus -eq 'Up' -and $i.NetworkInterfaceType -ne 'Loopback') {
            $s = $i.GetIPv4Statistics(); $rx += $s.BytesReceived; $tx += $s.BytesSent
        }
    }
    $now = Get-Date; $d = 0; $u = 0
    if ($script:netAt) {
        $dt = ($now - $script:netAt).TotalSeconds; if ($dt -le 0) { $dt = 1 }
        $d = [int](($rx - $script:netRx) / 1KB / $dt); $u = [int](($tx - $script:netTx) / 1KB / $dt)
    }
    $script:netRx = $rx; $script:netTx = $tx; $script:netAt = $now
    return "v$d ^$u"
}

function Get-Alerts {
    if (-not $script:alAt -or ((Get-Date) - $script:alAt).TotalSeconds -gt 60) {
        try {
            $ev = Get-WinEvent -FilterHashtable @{LogName='System'; Level=1,2,3; StartTime=(Get-Date).AddHours(-24)} -ErrorAction Stop
            $script:alErr  = @($ev | Where-Object { $_.Level -le 2 }).Count
            $script:alWarn = @($ev | Where-Object { $_.Level -eq 3 }).Count
        } catch { $script:alErr = 0; $script:alWarn = 0 }
        $script:alAt = Get-Date
    }
    return "$($script:alErr)E $($script:alWarn)W"
}

$Views = @(
    { @("$env:COMPUTERNAME", (Get-Date -Format 'HH:mm:ss')) },
    { $c = (Get-CimInstance Win32_Processor); $mhz = ($c | Select-Object -First 1).CurrentClockSpeed
      $load = [int](($c | Measure-Object LoadPercentage -Average).Average)
      @("CPU $load%", ('{0:N2} GHz' -f ($mhz / 1000))) },
    { $o = Get-CimInstance Win32_OperatingSystem
      $tot = $o.TotalVisibleMemorySize / 1MB; $used = ($o.TotalVisibleMemorySize - $o.FreePhysicalMemory) / 1MB
      @(('RAM {0:N1}/{1:N0}G' -f $used, $tot), ('{0}% used' -f [int]($used / $tot * 100))) },
    { @('CPU temp', (Get-Temp)) },
    { $b = Get-CimInstance Win32_Battery
      if ($b) {
        $st = switch ($b.BatteryStatus) { 1 {'dis'} 2 {'AC'} default {'chg'} }
        $rt = $b.EstimatedRunTime; $tl = if ($rt -and $rt -lt 1000) { '{0}h{1:D2}m' -f [int]($rt/60), ($rt%60) } else { '' }
        @("Batt $($b.EstimatedChargeRemaining)% $st", $tl)
      } else { @('Battery', 'no battery') } },
    { $d = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
      $free = $d.FreeSpace / 1GB; $used = [int](($d.Size - $d.FreeSpace) / $d.Size * 100)
      @("Disk C $used%", ('{0:N0} GB free' -f $free)) },
    { @('Net KB/s', (Get-NetRate)) },
    { $r = $null; try { $r = (Test-Connection 1.1.1.1 -Count 1 -ErrorAction Stop).ResponseTime } catch {}
      @('Ping 1.1.1.1', $(if ($null -ne $r) { "$r ms" } else { 'no reply' })) },
    { $up = (Get-Date) - (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
      @("Up $([int]$up.TotalDays)d", ('{0:D2}:{1:D2}' -f $up.Hours, $up.Minutes)) },
    { $p = Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 1
      @("Top $($p.ProcessName)", ('{0:N1} GB RAM' -f ($p.WorkingSet64 / 1GB))) },
    { @('Alerts 24h', (Get-Alerts)) },
    { if (-not $script:exAt -or ((Get-Date) - $script:exAt).TotalSeconds -gt 5) {
        $script:exIdx = Get-Random -Maximum $Excuses.Count; $script:exAt = Get-Date }
      $Excuses[$script:exIdx] },
    { $prefix = Get-Random -Minimum 20 -Maximum 31; $bits = Get-Random -Maximum 65536
      $mask = [int64]([math]::Pow(2,32) - [math]::Pow(2, 32 - $prefix))
      $ip = ((([int64]10) -shl 24) -bor $bits) -band $mask
      $net = '{0}.{1}.{2}.{3}' -f (($ip -shr 24) -band 255), (($ip -shr 16) -band 255), (($ip -shr 8) -band 255), ($ip -band 255)
      @("$net/$prefix", ('{0} hosts' -f ([int][math]::Pow(2, 32 - $prefix) - 2))) }
)

if ($SelfTest) {
    for ($i = 0; $i -lt $Views.Count; $i++) {
        try {
            $o = & $Views[$i]
            $top = ("$($o[0])" -replace "`t", ' '); $bot = ("$($o[1])" -replace "`t", ' ')
            if ($top.Length -gt 16) { $top = $top.Substring(0,16) }
            if ($bot.Length -gt 16) { $bot = $bot.Substring(0,16) }
            '{0,2}  |{1,-16}|{2,-16}|' -f $i, $top, $bot
        } catch { '{0,2}  ERROR: {1}' -f $i, $_.Exception.Message }
    }
    return
}

# ---------- main loop ----------
$view = 0; $sp = $null; $lastSend = [datetime]::MinValue
$msg = New-Object Hk+MSG

while ($true) {
    # 1) global hotkeys
    while ([Hk]::PeekMessage([ref]$msg, [IntPtr]::Zero, 0, 0, 1)) {
        if ($msg.message -eq $WM_HOTKEY) {
            if ($msg.w -eq [IntPtr]2) { if ($sp) { try { $sp.Write("BOOTSEL`n") } catch {} } }
            else { $view = ($view + 1) % $Views.Count; $lastSend = [datetime]::MinValue }
        }
    }

    # 2) (re)connect
    if (-not $sp -or -not $sp.IsOpen) { if ($sp) { try { $sp.Close() } catch {} }; $sp = Open-Pico }

    if ($sp -and $sp.IsOpen) {
        try {
            # refresh the current screen about once a second
            if (((Get-Date) - $lastSend).TotalMilliseconds -ge 1000) {
                $out = & $Views[$view]
                $top = ("$($out[0])" -replace "`t", ' '); $bot = ("$($out[1])" -replace "`t", ' ')
                if ($top.Length -gt 16) { $top = $top.Substring(0,16) }
                if ($bot.Length -gt 16) { $bot = $bot.Substring(0,16) }
                $sp.Write("$top`t$bot`n")
                $lastSend = Get-Date
            }
        } catch { try { $sp.Close() } catch {}; $sp = $null }  # unplugged -> reconnect next loop
    }

    Start-Sleep -Milliseconds 80   # responsive to buttons/keys without busy-spinning
}
