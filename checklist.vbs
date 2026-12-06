Option Explicit
' Watchdog launcher for checklist.ps1
' - runs the widget, restarts it 5 seconds after an unexpected exit
' - if the widget reports "already running" (exit code 3) this launcher exits
' - right-click Quit in the widget writes stop.flag, so it is not restarted
Dim fso, sh, here, ps, flag, rc
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh  = CreateObject("WScript.Shell")
here = fso.GetParentFolderName(WScript.ScriptFullName)
ps   = here & "\checklist.ps1"
flag = here & "\stop.flag"

Do
    rc = sh.Run("powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & ps & """", 0, True)
    If fso.FileExists(flag) Then
        fso.DeleteFile flag, True
        Exit Do
    End If
    If rc = 3 Then Exit Do
    WScript.Sleep 5000
Loop
