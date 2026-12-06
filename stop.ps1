# 停掉桌面清单（不删除自启项，下次登录仍会自动启动）
#   powershell -ExecutionPolicy Bypass -File stop.ps1
# 彻底移除（含自启项与兜底任务）：
#   powershell -ExecutionPolicy Bypass -File service-install.ps1 -Uninstall
$ErrorActionPreference = 'Continue'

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

# 先停守护启动器，否则它会立刻把主程序拉回来
Get-Process wscript -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 400

$pids = [W]::ByTitle('DeskChecklist')
foreach ($p in $pids) { Stop-Process -Id $p -Force -ErrorAction SilentlyContinue }

# 兜底计划任务每 2 分钟会再拉起，这里先撤掉（下次跑 service-install.ps1 会重建）
schtasks /Delete /TN DesktopChecklist_KeepAlive /F 2>$null | Out-Null

if ($pids.Count -gt 0) { "已停止桌面清单（$($pids.Count) 个进程）" } else { "桌面清单没有在运行" }
"要恢复常驻：powershell -ExecutionPolicy Bypass -File service-install.ps1"
