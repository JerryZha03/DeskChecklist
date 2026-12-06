# Building the EXE

`DeskChecklist.exe` is a thin launcher compiled with the .NET Framework C# compiler that ships with
Windows. It embeds `checklist.ps1` as a resource, extracts it to
`%LOCALAPPDATA%\DesktopChecklist\checklist.ps1` on first run and starts it with
`powershell.exe -STA -WindowStyle Hidden`.

No third-party packer is involved, so nothing here trips AV heuristics the way `ps2exe` output does.

From this directory:

```powershell
copy ..\checklist.ps1 .
csc /nologo /target:winexe /platform:anycpu /optimize+ `
    /out:DeskChecklist.exe `
    /win32icon:..\icon.ico `
    /resource:checklist.ps1,checklist.ps1 `
    /reference:System.dll,System.Windows.Forms.dll `
    Launcher.cs
```

`csc.exe` lives at `C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe` on every Windows install,
so no SDK is required.

Note: the embedded script must be UTF-8 **with BOM**, otherwise the Chinese UI strings break.
