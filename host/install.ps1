# Make the desk buddy agent start automatically at login (hidden).
# Adds a shortcut to your personal Startup folder - user-level, no admin, easy to undo.
#
#   Install:    powershell -ExecutionPolicy Bypass -File host\install.ps1
#   Uninstall:  powershell -ExecutionPolicy Bypass -File host\install.ps1 -Remove
#   Start now:  wscript "host\launcher.vbs"   (or just log out and back in)
param([switch]$Remove)

$lnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'Rudi Desk Buddy.lnk'

if ($Remove) {
    if (Test-Path $lnk) { Remove-Item $lnk; "Removed $lnk" } else { 'Nothing to remove.' }
    return
}

# Files from a downloaded zip carry Windows' "from the internet" mark; clear it so nothing prompts.
Get-ChildItem -LiteralPath $PSScriptRoot -File | Unblock-File

$vbs = Join-Path $PSScriptRoot 'launcher.vbs'
$sh = New-Object -ComObject WScript.Shell
$sc = $sh.CreateShortcut($lnk)
$sc.TargetPath = 'wscript.exe'
$sc.Arguments = '"' + $vbs + '"'
$sc.WorkingDirectory = $PSScriptRoot
$sc.Description = 'Streams PC stats to the Pico desk buddy'
$sc.Save()
"Installed: $lnk"
"Starts automatically at your next login. To start it right now without logging out:"
"  wscript `"$vbs`""
