**English** | [简体中文](README.zh-CN.md)

# DeskChecklist

A to-do checklist that lives **on the Windows desktop**: a rounded, semi-transparent card pinned to
the wallpaper layer. It is hidden behind every other window and is simply *there* the moment you
return to the desktop — no taskbar button, no desktop icon, no window chrome.

It auto-starts at logon, restarts itself if it crashes, and stores everything in a plain JSON file.

![preview](screenshot-en.jpg)

---

## Why another to-do app?

Because every "desktop widget" for Windows either floats above your work all day (annoying) or is a
full Electron app you have to keep open (heavy). This one is a single PowerShell script:

- **one file, no runtime** — `checklist.ps1` + Windows PowerShell 5.1 (already on every Windows box)
- **no install, no admin** — everything lives in `%LOCALAPPDATA%`, the only OS integration is one
  HKCU `Run` value
- **behaves like part of the wallpaper** — covered by windows, revealed by `Win+D`, clickable when
  you are on the desktop

## Features

- **Truly on the desktop layer** — a background thread re-inserts the window directly above the
  desktop window every 150 ms; after `Win+D` it is back within ~0.2 s
- **Always resident** — logon auto-start + watchdog loop (relaunch 5 s after an unexpected exit) +
  a fallback scheduled task every 2 minutes; a named mutex keeps it single-instance
- **Fast, native interaction**
  - click the circle **or anywhere on the row** to toggle; completed rows animate down to the bottom,
    unchecking animates them back
  - the red `✕` deletes a row only — it never toggles it by accident
  - gradient progress bar and today's date in the header
- **Cheap to run** — idle CPU 0 %, ~0.14 s of CPU time per slide animation, no GPU dependency

## Requirements

| | |
| --- | --- |
| OS | Windows 10 / 11 (x64 or ARM64) |
| Shell | Windows PowerShell 5.1 (built in — nothing to install) |
| Rights | none; no admin, no network access |

## Install

```powershell
git clone https://github.com/JerryZha03/DeskChecklist.git
cd DeskChecklist
powershell -ExecutionPolicy Bypass -File .\service-install.ps1
```

The installer:

1. copies the app to `%LOCALAPPDATA%\DesktopChecklist`
2. writes the logon auto-start value
   `HKCU\Software\Microsoft\Windows\CurrentVersion\Run\DesktopChecklist`
3. registers the fallback scheduled task `DesktopChecklist_KeepAlive` (silently skipped if you lack
   the rights)
4. starts it once

Nothing is created on your desktop. Pass `-WithShortcut` if you want a shortcut anyway.

## Usage

| Action | Result |
| --- | --- |
| Click the circle, or click the row text | Toggle done; the row animates to the bottom |
| Click `✕` on the right | Delete that row |
| Type in `＋ Add a task…` and press Enter | Add a task at the top |

There are no buttons and no context menu — the card stays a widget.

## Manage

```powershell
# stop for now (auto-start stays, it returns at the next logon)
powershell -ExecutionPolicy Bypass -File .\stop.ps1

# uninstall (stop + remove auto-start + remove scheduled task; data.json is kept)
powershell -ExecutionPolicy Bypass -File .\service-install.ps1 -Uninstall

# update after editing the script
powershell -ExecutionPolicy Bypass -File .\service-install.ps1
```

## UI language

There **is** a language switch: the small `EN` / `中` label at the top-right corner of the card.
Clicking it flips the whole interface — title, input placeholder, empty-state text and the date
format — between Chinese and English instantly, no restart needed. The choice is stored as
`"lang": "zh"` or `"lang": "en"` in `data.json`.

The strings themselves live in `$script:Str` near the top of `checklist.ps1`, so adding a third
language is a matter of adding one hashtable and one line in the toggle handler.

| Key | Chinese | English |
| --- | --- | --- |
| `title` | 清单待办 | To-do |
| `add` | 添加一条… | Add a task… |
| `empty` | 还没有任务，下面输入后回车 | No tasks yet — type below and press Enter |
| `dateFmt` | M月d日 dddd | dddd, MMM d |

## Customize

Everything visual is XAML at the top of `checklist.ps1`:

| What | Where |
| --- | --- |
| Size | `Width="540"`, `Padding="32,28,32,26"`, `CornerRadius="28"` |
| Font sizes | title `FontSize="21"`, rows `$txt.FontSize = 16.5` |
| Opacity | alpha prefix of the three `GradientStop`s — `#EE/#E8/#E6` (≈90 %); more transparent → `#DD/#D6/#CF` |
| Colors | `#FF62A2FF` (blue) and `#FF3ECFC4` (teal) in the gradients; the delete cross is `#99E11D48` |
| Position | `x` / `y` in `data.json` (physical pixels); delete the file to reset to the top-right corner |
| Animation | `[TimeSpan]::FromMilliseconds(360)` |

## Data

`%LOCALAPPDATA%\DesktopChecklist\data.json`

```json
{
  "version": 6,
  "x": 1832,
  "y": 40,
  "tasks": [
    { "id": 1, "text": "Send the weekly report", "done": false },
    { "id": 2, "text": "Book a check-up",        "done": true  }
  ]
}
```

`x`/`y` are physical pixels within the desktop. `id` is stable and only used to drive the move
animation, so reordering by hand is safe.

## Implementation notes (the hard-won bits)

**Why not a real wallpaper child window?**
The classic trick is `SetParent`-ing the window into `Progman` / `WorkerW`. That no longer works on
Windows 11 24H2+ (verified on build 26200 / 25H2): WPF transparent, WPF opaque and WinForms child
windows can all be created and `PrintWindow` renders them, but the screen never composites them.
Pushing the window to the bottom of the z-order (`HWND_BOTTOM`) drops it *below* the desktop window,
so it is invisible too.

This project instead inserts the window **directly above the desktop window** every 150 ms
(`SetWindowPos` with `Progman`'s `GW_HWNDPREV`). Behaviour matches a wallpaper layer: hidden behind
every normal window, visible on the desktop, still clickable and typable.

**Why does `Win+D` need special handling?**
"Show desktop" hides all top-level windows, including this one. The background thread therefore also
calls `ShowWindow(SW_SHOWNOACTIVATE)` to re-show it without stealing focus, and decides whether to
sink it back using `GetForegroundWindow()` rather than WPF's `IsActive` — it only stays up while it
is the foreground window (i.e. you are typing in it).

**Why a FLIP animation?**
The list is rebuilt on every change, so rows would jump. Each row's Y is recorded by task `id` before
the rebuild, measured again afterwards, and the delta is used as the starting `RenderTransform`
offset, animated to 0 — which reads as a slide. Gotcha: positions must be recorded **before**
`ItemsPanel.Children.Clear()`, otherwise the map is always empty, every row takes the "new item, fade
in" branch, and the result looks like teleporting.

**Why is there no drop shadow?**
`DropShadowEffect` is a WPF bitmap effect re-computed every frame. This is an `AllowsTransparency`
layered window (software composition), so a large blur each frame is expensive and the slide stutters.
Removing it and putting a `BitmapCache` on each row (so the slide just translates a cached bitmap)
fixed it: idle CPU 0 %, one slide (0.36 s) ≈ 0.14 s CPU time.

## Known limitations

- Needs an interactive desktop session — it runs inside the user session, not as a Windows service
  (Session 0 services cannot draw UI)
- Layered windows use software composition; a very large card increases animation cost
- Multi-monitor: positioning is computed from the primary display's work area
- Not code-signed, so SmartScreen may warn on first run of the `.ps1` (it is only a script; read it)

## Contributing

Issues and PRs are welcome. The whole app is ~700 lines in one file; keep it dependency-free and
PowerShell 5.1-compatible, and test on a real desktop session (the desktop-layer behaviour cannot be
verified headless).

## License

[MIT](LICENSE)
