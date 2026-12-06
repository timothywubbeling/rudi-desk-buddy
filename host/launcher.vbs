' Starts the desk buddy agent with no visible console window (the "0" = hidden).
' Used by the Startup shortcut that install.ps1 creates. Path-relative, so it works
' wherever this folder lives.
Dim fso : Set fso = CreateObject("Scripting.FileSystemObject")
Dim here : here = fso.GetParentFolderName(WScript.ScriptFullName)
CreateObject("WScript.Shell").Run _
  "powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & here & "\deskbuddy.ps1""", 0, False
