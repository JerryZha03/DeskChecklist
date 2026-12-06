[简体中文](README.md) | **English**

# DeskChecklist

A to-do checklist widget that lives on the Windows desktop: a rounded, semi-transparent card
that sits on the wallpaper layer — hidden behind every window, right there the moment you
return to the desktop. No taskbar entry, no desktop icons, auto-start at logon, auto-restart on crash.

![screenshot](screenshot.png)

---

## Features

- **Really on the desktop**: covered by normal windows, and back on screen within ~0.2 s after
  `Win+D` / "Show desktop"
- **Always resident**: logon auto-start (HKCU `Run`) + watchdog loop (restarts 5 s after an
  unexpected exit) + a fallback scheduled task every 2 minutes
- **Zero dependencies**: one PowerShell script + WPF. No .NET SDK, no network, no admin rights
- **Nice interactions**:
  - Click the circle **or anywhere on the row text** to toggle; completed items animate down to
    the bottom, unchecking animates them back
  - Red `✕` deletes a row only — it never toggles the item by accident
  - Gradient progress bar under the header, today's date below the title
- **Local data**: `%LOCALAPPDATA%\DesktopChecklist\data.json` — plain JSON, readable and editable

## Requirements

- Windows 10 / 11
- Windows PowerShell 5.1 (built in)

## Install

```powershell
git clone https://github.com/JerryZha03/DeskChecklist.git
cd DeskChecklist
powershell -ExecutionPolicy Bypass -File .\service-install.ps1
```

The installer:

1. copies the app to `%LOCALAPPDATA%\DesktopChecklist`
2. registers logon auto-start at `HKCU\Software\Microsoft\Windows\CurrentVersion\Run\DeskChecklist`
3. registers the fallback scheduled task `DesktopChecklist_KeepAlive` (skipped if you lack rights)
4. launches it once

> Nothing is placed on your desktop. Add `-WithShortcut` if you want a shortcut anyway.

## Usage

| Action | Result |
| --- | --- |
| Click the circle / click the row text | Toggle done state (animated, done items sink to the bottom) |
| Click `✕` on the right | Delete that row |
| Type in `＋ Add a task…` and press Enter | Add a task at the top |

No buttons, no context menu — it stays a widget.

## Manage

```powershell
# stop for now (auto-start stays, it will come back at next logon)
powershell -ExecutionPolicy Bypass -File .\stop.ps1

# uninstall (stop process + remove auto-start + remove scheduled task; data.json is kept)
powershell -ExecutionPolicy Bypass -File .\service-install.ps1 -Uninstall

# update after editing the script
powershell -ExecutionPolicy Bypass -File .\service-install.ps1
```

## Customize

Edit the XAML at the top of `checklist.ps1`:

| What | Where |
| --- | --- |
| Size | `Width="540"`, `Padding="32,28,32,26"`, `CornerRadius="28"` |
| Font sizes | title `FontSize="21"`, rows `$txt.FontSize = 16.5` |
| Opacity | the alpha prefix of the three `GradientStop`s: `#EE/#E8/#E6` (≈90 %); more transparent → `#DD/#D6/#CF` |
| Colors | `#FF62A2FF` (blue) and `#FF3ECFC4` (teal) in the gradients; the delete cross is `#99E11D48` |
| Position | `x` / `y` in `data.json` (physical pixels); delete the file to reset to the top-right corner |
| Animation | `[TimeSpan]::FromMilliseconds(360)` |

## Implementation notes (the hard-won bits)

**Why not a real wallpaper child window?**
The classic trick is `SetParent`-ing the window into `Progman` / `WorkerW`. That no longer works on
Windows 11 24H2+ (verified on build 26200 / 25H2): WPF transparent, WPF opaque and WinForms child
windows can all be created and `PrintWindow` shows content, but the screen never composites them.
Pushing the window to the bottom of the z-order (`HWND_BOTTOM`) drops it *below* the desktop window,
so it is invisible too.

This project instead inserts the window **directly above the desktop window** every 150 ms
(`SetWindowPos` with `Progman`'s `GW_HWNDPREV`). Behaviour matches a wallpaper layer: hidden behind
every normal window, visible on the desktop, and still clickable/typable.

**Why does `Win+D` need special handling?**
"Show desktop" hides all top-level windows, including this one. The background thread therefore also
calls `ShowWindow(SW_SHOWNOACTIVATE)` to re-show it without focus, and decides whether to sink it back
using `GetForegroundWindow()` rather than WPF's `IsActive` — it only stays up while it is the
foreground window (i.e. you are typing in it).

**Why a FLIP animation?**
The list is rebuilt on every change, so rows would jump. We record each row's Y by task `id` before
rebuilding, measure again afterwards, and use the delta as the starting `RenderTransform` offset,
animating it to 0 — which reads as a slide. Gotcha: record positions **before**
`ItemsPanel.Children.Clear()`, otherwise the map is always empty and every row takes the
"new item, fade in" branch, which looks like teleporting.

**Why is there no drop shadow?**
`DropShadowEffect` is a WPF bitmap effect that is re-computed every frame. This is an
`AllowsTransparency` layered window (software composition), so a large blur each frame is very
expensive and the slide stutters. Removing it and putting a `BitmapCache` on each row (so the slide
just translates a cached bitmap) fixed it: idle CPU 0 %, one slide (0.36 s) ≈ 0.14 s of CPU time.

## Known limitations

- Requires an interactive desktop session (it runs inside the user session, not as a Windows service —
  Session 0 services cannot draw UI)
- Layered windows use software composition; very large cards increase animation cost
- Multi-monitor: positioning is based on the primary display's work area

## License

[MIT](LICENSE)
