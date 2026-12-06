# 桌面清单 · 安装 / 更新 / 卸载
#   powershell -ExecutionPolicy Bypass -File service-install.ps1             安装或更新
#   powershell -ExecutionPolicy Bypass -File service-install.ps1 -Uninstall   卸载
#   powershell -ExecutionPolicy Bypass -File service-install.ps1 -WithShortcut  额外建桌面快捷方式（默认不建）
#
# 程序目录：%LOCALAPPDATA%\DesktopChecklist（桌面不留任何图标）
# 常驻机制：
#   1) HKCU\...\Run 登录自启
#   2) checklist.vbs 守护循环，异常退出 5 秒拉起
#   3) 计划任务 DesktopChecklist_KeepAlive 每 2 分钟兜底（权限不足则跳过）
param(
    [switch]$Uninstall,
    [switch]$WithShortcut
)

$ErrorActionPreference = 'Continue'

$dstDir = Join-Path $env:LOCALAPPDATA 'DesktopChecklist'
$vbs    = Join-Path $dstDir 'checklist.vbs'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$runName = 'DesktopChecklist'
$taskKA = 'DesktopChecklist_KeepAlive'

Add-Type -ErrorAction SilentlyContinue -TypeDefinition @'
using System; using System.Text; using System.Collections.Generic; using System.Runtime.InteropServices;
public static class W {
  public delegate bool E(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(E cb, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  public static List<uint> ByTitle(string t) {
    var r = new List<uint>();
    EnumWindows(delegate(IntPtr h, IntPtr l) {
      var sb = new StringBuilder(512); GetWindowTextW(h, sb, 512);
      if (sb.ToString() == t) { uint p; GetWindowThreadProcessId(h, out p); r.Add(p); }
      return true;
    }, IntPtr.Zero);
    return r;
  }
}
'@

function Stop-Widget {
    foreach ($p in [W]::ByTitle('DeskChecklist')) { Stop-Process -Id $p -Force -ErrorAction SilentlyContinue }
    Get-Process wscript -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
}

if ($Uninstall) {
    Remove-ItemProperty -Path $runKey -Name $runName -ErrorAction SilentlyContinue
    schtasks /Delete /TN $taskKA /F 2>$null | Out-Null
    Stop-Widget
    $shortcut = Join-Path ([Environment]::GetFolderPath('Desktop')) '桌面清单.lnk'
    Remove-Item $shortcut -Force -ErrorAction SilentlyContinue
    "已卸载：自启项 / 计划任务 / 快捷方式已移除，进程已停（任务数据保留在 $dstDir\data.json）"
    return
}

# 1) 部署文件（就地运行时跳过自我复制）
$src = $PSScriptRoot
if (-not (Test-Path -LiteralPath $dstDir)) { New-Item -ItemType Directory -Path $dstDir -Force | Out-Null }
if ((Resolve-Path $src).Path -ne (Resolve-Path $dstDir).Path) {
    Copy-Item -LiteralPath (Join-Path $src 'checklist.ps1') -Destination $dstDir -Force
    Copy-Item -LiteralPath (Join-Path $src 'checklist.vbs') -Destination $dstDir -Force
}
Remove-Item (Join-Path $dstDir 'stop.flag') -ErrorAction SilentlyContinue

# 2) 登录自启
New-Item -Path $runKey -Force | Out-Null
Set-ItemProperty -Path $runKey -Name $runName -Value ('wscript.exe "' + $vbs + '"')

# 3) 兜底计划任务
$tr = 'wscript.exe "' + $vbs + '"'
schtasks /Create /TN $taskKA /TR $tr /SC MINUTE /MO 2 /F 2>&1 | Out-Null
$taskOk = ($LASTEXITCODE -eq 0)

# 4) 可选桌面快捷方式
if ($WithShortcut) {
    $shell = New-Object -ComObject WScript.Shell
    $lnk = $shell.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) '桌面清单.lnk'))
    $lnk.TargetPath       = "$env:SystemRoot\System32\wscript.exe"
    $lnk.Arguments        = '"' + $vbs + '"'
    $lnk.WorkingDirectory = $dstDir
    $lnk.IconLocation     = "$env:SystemRoot\System32\shell32.dll,44"
    $lnk.Description      = '桌面清单（壁纸挂件）'
    $lnk.Save()
}

# 5) 启动
Stop-Widget
Start-Sleep -Milliseconds 400
Start-Process wscript.exe -ArgumentList ('"' + $vbs + '"')
Start-Sleep -Seconds 4

"程序目录 : $dstDir"
"登录自启 : $runKey\$runName"
if ($taskOk) { "兜底任务 : $taskKA（每 2 分钟）" } else { "兜底任务 : 创建失败（权限不足，可忽略）" }
"桌面图标 : 无（需要时加 -WithShortcut）"
