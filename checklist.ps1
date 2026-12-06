#requires -Version 5.1
# 桌面清单 · 壁纸挂件（常驻）
# 圆角渐变卡片，贴在桌面层：被所有窗口盖住，回到桌面就看见。
# 右键 -> 退出清单 / 回到右上角。位置与任务存在同目录 data.json。

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

Add-Type -TypeDefinition @'
using System;
using System.Threading;
using System.Runtime.InteropServices;

public static class DeskWin {
    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")]
    public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern IntPtr FindWindow(string cls, string win);
    [DllImport("user32.dll")]
    public static extern IntPtr GetWindow(IntPtr h, uint cmd);
    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")]
    public static extern IntPtr GetForegroundWindow();

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }

    public const uint SWP_NOSIZE     = 0x0001;
    public const uint SWP_NOMOVE     = 0x0002;
    public const uint SWP_NOZORDER   = 0x0004;
    public const uint SWP_NOACTIVATE = 0x0010;

    public static readonly IntPtr HWND_BOTTOM = new IntPtr(1);

    [StructLayout(LayoutKind.Sequential)]
    struct AccentPolicy { public int AccentState; public int AccentFlags; public int GradientColor; public int AnimationId; }
    [StructLayout(LayoutKind.Sequential)]
    struct CompositionData { public int Attribute; public IntPtr Data; public int SizeOfData; }
    [DllImport("user32.dll")]
    static extern int SetWindowCompositionAttribute(IntPtr hwnd, ref CompositionData data);

    // 亚克力模糊：让卡片后面的壁纸真的糊掉，才有"玻璃"感
    public static bool EnableAcrylic(IntPtr hwnd, int tintArgb) {
        try {
            AccentPolicy accent = new AccentPolicy();
            accent.AccentState = 3;      // ACCENT_ENABLE_BLURBEHIND
            accent.AccentFlags = 2;
            accent.GradientColor = tintArgb;
            int size = Marshal.SizeOf(accent);
            IntPtr ptr = Marshal.AllocHGlobal(size);
            Marshal.StructureToPtr(accent, ptr, false);
            CompositionData data = new CompositionData();
            data.Attribute = 19;         // WCA_ACCENT_POLICY
            data.Data = ptr;
            data.SizeOfData = size;
            int hr = SetWindowCompositionAttribute(hwnd, ref data);
            Marshal.FreeHGlobal(ptr);
            return hr != 0;
        } catch { return false; }
    }

    static IntPtr target = IntPtr.Zero;
    static bool running = false;

    // 后台常驻线程：60ms 一次，Win+D 之后几乎瞬间贴回来
    public static void KeepAliveStart(IntPtr hwnd) {
        if (running || hwnd == IntPtr.Zero) return;
        target = hwnd;
        running = true;
        Thread t = new Thread(delegate() {
            while (running) {
                try {
                    IntPtr h = target;
                    if (h != IntPtr.Zero) {
                        ShowWindow(h, 4);                                   // 抵掉"显示桌面"的隐藏
                        if (GetForegroundWindow() != h) SinkToDesktop(h);   // 贴回桌面正上方
                    }
                } catch { }
                Thread.Sleep(150);
            }
        });
        t.IsBackground = true;
        t.Start();
    }

    public static void KeepVisible(IntPtr hwnd) {
        if (hwnd == IntPtr.Zero) return;
        ShowWindow(hwnd, 4);   // SW_SHOWNOACTIVATE：抵掉 Win+D 的隐藏
    }

    // 插到桌面窗口(Progman)正上方：被一切普通窗口遮住，回到桌面可见
    public static void SinkToDesktop(IntPtr hwnd) {
        if (hwnd == IntPtr.Zero) return;
        uint flags = SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE;
        IntPtr prog = FindWindow("Progman", null);
        if (prog != IntPtr.Zero) {
            IntPtr prev = GetWindow(prog, 3);   // GW_HWNDPREV
            if (prev == hwnd) return;
            if (prev != IntPtr.Zero) { SetWindowPos(hwnd, prev, 0, 0, 0, 0, flags); return; }
        }
        SetWindowPos(hwnd, HWND_BOTTOM, 0, 0, 0, 0, flags);
    }
}
'@

# 数据目录：编成 exe 后（ps2exe）脚本跑在临时目录，必须用宿主 exe 的位置
$script:AppDir = $null
try {
    $hostExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    $hostName = [System.IO.Path]::GetFileName($hostExe)
    if ($hostName -and $hostName -notmatch '^(powershell|pwsh)(_\w+)?\.exe$') {
        $script:AppDir = Split-Path -Parent $hostExe
    }
} catch { }
if (-not $script:AppDir) {
    if ($PSScriptRoot) { $script:AppDir = $PSScriptRoot }
    else { $script:AppDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
}

# 单实例：守护器/计划任务会反复拉起，已在运行时直接退出（退出码 3 让守护器停手）
$script:created = $false
try {
    $script:mutex = [System.Threading.Mutex]::new($true, 'Global\DeskChecklist_SingleInstance', [ref]$script:created)
} catch { $script:created = $true }
if (-not $script:created) {
    ("{0}  already running, exit" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) |
        Add-Content -LiteralPath (Join-Path $script:AppDir 'app.log') -Encoding UTF8
    exit 3
}

$script:DataFile = Join-Path $script:AppDir 'data.json'
$script:LogFile  = Join-Path $script:AppDir 'app.log'
$script:Tasks    = New-Object 'System.Collections.ArrayList'
$script:NextId   = 1
$script:hwnd     = [IntPtr]::Zero
$script:Lang     = 'zh'
$script:Str = @{
    zh = @{
        title = '清单待办'
        add   = '添加一条…'
        empty = '还没有任务，下面输入后回车'
        toggle= 'EN'
        tip   = 'Switch to English'
        dateFmt = 'M月d日 dddd'
        culture = 'zh-CN'
    }
    en = @{
        title = 'To-do'
        add   = 'Add a task…'
        empty = 'No tasks yet — type below and press Enter'
        toggle= '中'
        tip   = '切换到中文'
        dateFmt = 'dddd, MMM d'
        culture = 'en-US'
    }
}
$script:winX     = $null
$script:winY     = $null

function Write-Log([string]$msg) {
    try { ("{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg) | Add-Content -LiteralPath $script:LogFile -Encoding UTF8 } catch { }
}
$script:BrushCache = @{}
function New-Brush([string]$hex) {
    $b = $script:BrushCache[$hex]
    if ($null -ne $b) { return $b }
    $b = (New-Object System.Windows.Media.BrushConverter).ConvertFromString($hex)
    try { $b.Freeze() } catch { }
    $script:BrushCache[$hex] = $b
    return $b
}

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="DeskChecklist"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        SizeToContent="WidthAndHeight" ResizeMode="NoResize"
        WindowStartupLocation="Manual" ShowInTaskbar="False" Topmost="False"
        FontFamily="Microsoft YaHei UI, Microsoft YaHei, Segoe UI"
        TextOptions.TextFormattingMode="Ideal" TextOptions.TextRenderingMode="ClearType"
        UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Border x:Name="Root" Width="540" CornerRadius="28" Margin="18"
          BorderBrush="#B3FFFFFF" BorderThickness="1" Padding="32,28,32,26">
    <Border.Background>
      <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
        <GradientStop Color="#EEFBFCFF" Offset="0"/>
        <GradientStop Color="#E8EFF4FB" Offset="0.55"/>
        <GradientStop Color="#E6E4ECF7" Offset="1"/>
      </LinearGradientBrush>
    </Border.Background>



    <StackPanel>
      <!-- 标题区 -->
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <StackPanel>
          <StackPanel Orientation="Horizontal">
            <Border Width="28" Height="28" CornerRadius="9" Margin="0,0,12,0" VerticalAlignment="Center">
              <Border.Background>
                <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                  <GradientStop Color="#FF62A2FF" Offset="0"/>
                  <GradientStop Color="#FF3ECFC4" Offset="1"/>
                </LinearGradientBrush>
              </Border.Background>
              <TextBlock Text="✓" Foreground="#FFFFFFFF" FontSize="16" FontWeight="Bold"
                         HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <TextBlock x:Name="TitleText" Text="清单待办" Foreground="#FF172033" FontSize="21" FontWeight="SemiBold" VerticalAlignment="Center"/>
          </StackPanel>
          <TextBlock x:Name="DateText" Text="" Foreground="#8C5A6780" FontSize="13.5" Margin="40,6,0,0"/>
        </StackPanel>
        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Top">
        <Border VerticalAlignment="Top" CornerRadius="12" Padding="13,6" Background="#14000000">
          <TextBlock x:Name="Counter" Text="0/0" Foreground="#CC334155" FontSize="14" FontWeight="SemiBold" VerticalAlignment="Center"/>
        </Border>
        <TextBlock x:Name="BtnLang" Text="EN" FontSize="13" Foreground="#8C7C89A0" Cursor="Hand"
                   VerticalAlignment="Center" Margin="12,0,0,0" ToolTip="Switch language"/>
        </StackPanel>
      </Grid>

      <!-- 进度条 -->
      <Border x:Name="ProgressTrack" Height="6" CornerRadius="3" Background="#1F0B1220" Margin="0,20,0,2" ClipToBounds="True">
        <Border x:Name="ProgressFill" Width="0" CornerRadius="2" HorizontalAlignment="Left">
          <Border.Background>
            <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
              <GradientStop Color="#FF62A2FF" Offset="0"/>
              <GradientStop Color="#FF3ECFC4" Offset="1"/>
            </LinearGradientBrush>
          </Border.Background>
        </Border>
      </Border>

      <!-- 列表 -->
      <StackPanel x:Name="ItemsPanel" Margin="0,10,0,0"/>

      <!-- 分隔 -->
      <Border Height="1" Background="#17000000" Margin="0,12,0,12"/>

      <!-- 输入 -->
      <Border Background="#A6FFFFFF" CornerRadius="14" Padding="16,13" BorderBrush="#26000000" BorderThickness="1">
        <Grid>
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>
          <TextBlock Text="＋" Foreground="#E6407BFF" FontSize="17" VerticalAlignment="Center" Margin="0,0,8,0"/>
          <Grid Grid.Column="1">
            <TextBlock x:Name="InputHint" Text="添加一条…" Foreground="#8C7C89A0" FontSize="16.5" VerticalAlignment="Center" IsHitTestVisible="False"/>
            <TextBox x:Name="InputBox" Background="Transparent" BorderThickness="0" Foreground="#FF172033"
                     FontSize="16.5" CaretBrush="#FF407BFF" VerticalContentAlignment="Center" Padding="0" MaxLength="200"/>
          </Grid>
        </Grid>
      </Border>
    </StackPanel>
  </Border>
</Window>
'@

$script:Win = [System.Windows.Markup.XamlReader]::Parse($xaml)
$Win  = $script:Win
$Root = $Win.FindName('Root')
$Counter = $Win.FindName('Counter')
$DateText = $Win.FindName('DateText')
$ProgressTrack = $Win.FindName('ProgressTrack')
$ProgressFill = $Win.FindName('ProgressFill')
$ItemsPanel = $Win.FindName('ItemsPanel')
$InputBox   = $Win.FindName('InputBox')
$InputHint  = $Win.FindName('InputHint')
$TitleText  = $Win.FindName('TitleText')
$BtnLang    = $Win.FindName('BtnLang')

# ---------- 数据 ----------
function Invoke-Save {
    try {
        $list = @()
        foreach ($t in $script:Tasks) { $list += [pscustomobject]@{ id = [int]$t.id; text = [string]$t.text; done = [bool]$t.done } }
        $obj = [pscustomobject]@{ version = 7; lang = $script:Lang; x = $script:winX; y = $script:winY; tasks = $list }
        [System.IO.File]::WriteAllText($script:DataFile, ($obj | ConvertTo-Json -Depth 5),
            (New-Object System.Text.UTF8Encoding($false)))
    } catch { Write-Log "save: $($_.Exception.Message)" }
}

function Import-Data {
    if (-not (Test-Path -LiteralPath $script:DataFile)) { return }
    try {
        $raw = Get-Content -LiteralPath $script:DataFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($raw.lang) { $script:Lang = [string]$raw.lang }
        if ($null -ne $raw.x) { $script:winX = [int]$raw.x }
        if ($null -ne $raw.y) { $script:winY = [int]$raw.y }
        if ($raw.tasks) {
            foreach ($t in $raw.tasks) {
                if ($null -ne $t -and -not [string]::IsNullOrWhiteSpace([string]$t.text)) {
                    $id = 0
                    if ($null -ne $t.id) { $id = [int]$t.id }
                    if ($id -le 0) { $id = $script:NextId }
                    if ($id -ge $script:NextId) { $script:NextId = $id + 1 }
                    [void]$script:Tasks.Add([pscustomobject]@{ id = $id; text = [string]$t.text; done = [bool]$t.done })
                }
            }
        }
    } catch { Write-Log "load: $($_.Exception.Message)" }
}

# ---------- 语言 ----------
function T([string]$key) { return $script:Str[$script:Lang][$key] }

function Apply-Language {
    try {
        $TitleText.Text   = (T 'title')
        $InputHint.Text   = (T 'add')
        $BtnLang.Text     = (T 'toggle')
        $BtnLang.ToolTip  = (T 'tip')
        Update-View
    } catch { Write-Log "lang: $($_.Exception.Message)" }
}

# ---------- 渲染 ----------
function Update-Progress {
    try {
        $total = $script:Tasks.Count
        $done = 0
        foreach ($t in $script:Tasks) { if ($t.done) { $done++ } }
        $Counter.Text = "$done/$total"
        $avail = $ProgressTrack.ActualWidth
        if ($avail -le 0) { $avail = 430 }
        $target = 0.0
        if ($total -gt 0) { $target = [double]($avail * ($done / $total)) }
        $cur = [double]$ProgressFill.Width
        if ([double]::IsNaN($cur)) { $cur = 0 }
        if ([math]::Abs($target - $cur) -lt 0.5) { return }
        $anim = New-Object System.Windows.Media.Animation.DoubleAnimation($cur, $target, [TimeSpan]::FromMilliseconds(380))
        $anim.EasingFunction = New-Object System.Windows.Media.Animation.CubicEase
        $anim.EasingFunction.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseInOut
        $anim.FillBehavior = [System.Windows.Media.Animation.FillBehavior]::Stop
        $ProgressFill.Width = $target
        $ProgressFill.BeginAnimation([System.Windows.FrameworkElement]::WidthProperty, $anim)
    } catch { }
}

function Update-View {
    try {
        # 记录重建前每个条目的纵坐标（必须在 Clear 之前）
        $prevY = @{}
        foreach ($ch in $ItemsPanel.Children) {
            if ($ch -is [System.Windows.Controls.Border] -and $null -ne $ch.Tag) {
                $py = $ch.TranslatePoint([System.Windows.Point]::new(0, 0), $ItemsPanel).Y
                $prevY[[string]$ch.Tag] = $py
            }
        }
        $ItemsPanel.Children.Clear()
        $total = $script:Tasks.Count
        $DateText.Text = (Get-Date).ToString((T 'dateFmt'), [System.Globalization.CultureInfo]::GetCultureInfo((T 'culture')))

        if ($total -eq 0) {
            $empty = New-Object System.Windows.Controls.TextBlock
            $empty.Text = (T 'empty')
            $empty.FontSize = 15
            $empty.Foreground = New-Brush '#7C8A96AA'
            $empty.Margin = [System.Windows.Thickness]::new(2, 12, 0, 14)
            [void]$ItemsPanel.Children.Add($empty)
            Update-Progress
            return
        }


        # 未完成在上、已完成自动沉底（保持各自原有相对顺序；Tag 仍指向真实数据下标）
        $order = New-Object 'System.Collections.ArrayList'
        for ($k = 0; $k -lt $total; $k++) { if (-not $script:Tasks[$k].done) { [void]$order.Add($k) } }
        for ($k = 0; $k -lt $total; $k++) { if ($script:Tasks[$k].done) { [void]$order.Add($k) } }

        foreach ($i in $order) {
            $task = $script:Tasks[$i]

            $row = New-Object System.Windows.Controls.Border
            $row.CornerRadius = [System.Windows.CornerRadius]::new(11)
            $row.Padding = [System.Windows.Thickness]::new(10, 9, 10, 9)
            $row.Margin = [System.Windows.Thickness]::new(-6, 1, -6, 1)
            $row.Background = New-Brush '#00FFFFFF'
            $row.Add_MouseEnter({ param($s, $e) try { $s.Background = New-Brush '#14000000' } catch { } })
            $row.Add_MouseLeave({ param($s, $e) try { $s.Background = New-Brush '#00FFFFFF' } catch { } })
            # 整行（含文字）都可点击切换完成状态；✕ 的处理器已把 Handled 置真，删除不会误触
            # 位图缓存：滑动时只平移缓存的位图，不再逐帧重排文字（分层窗口是软件合成，这条很关键）
            $row.CacheMode = New-Object System.Windows.Media.BitmapCache
            $row.Cursor = [System.Windows.Input.Cursors]::Hand
            $row.Uid = [string]$i
            $row.Add_MouseLeftButtonUp({
                param($s, $e)
                if ($e.Handled) { return }
                $e.Handled = $true
                Invoke-ToggleTask ([int]$s.Uid)
            })

            $dp = New-Object System.Windows.Controls.DockPanel

            # 勾选圆圈
            $box = New-Object System.Windows.Controls.Border
            $box.Width = 22; $box.Height = 22
            $box.CornerRadius = [System.Windows.CornerRadius]::new(11)
            $box.BorderThickness = [System.Windows.Thickness]::new(1.5)
            $box.VerticalAlignment = 'Center'
            $box.Cursor = [System.Windows.Input.Cursors]::Hand
            $box.Tag = $i
            if ($task.done) {
                $box.Background = New-Brush '#FF14B8A6'
                $box.BorderBrush = New-Brush '#FF14B8A6'
                $tick = New-Object System.Windows.Controls.TextBlock
                $tick.Text = '✔'
                $tick.FontSize = 11.5
                $tick.Foreground = New-Brush '#FFFFFFFF'
                $tick.HorizontalAlignment = 'Center'
                $tick.VerticalAlignment = 'Center'
                $tick.IsHitTestVisible = $false
                $box.Child = $tick
            } else {
                $box.Background = New-Brush '#00FFFFFF'
                $box.BorderBrush = New-Brush '#4D5A6780'
            }
            $box.Add_MouseLeftButtonUp({
                param($s, $e)
                $e.Handled = $true
                Invoke-ToggleTask ([int]$s.Tag)
            })

            $del = New-Object System.Windows.Controls.TextBlock
            $del.Text = '✕'
            $del.FontSize = 13
            $del.Foreground = New-Brush '#99E11D48'
            $del.Cursor = [System.Windows.Input.Cursors]::Hand
            $del.VerticalAlignment = 'Center'
            $del.Margin = [System.Windows.Thickness]::new(10, 0, 2, 0)
            $del.Tag = $i
            $del.Add_MouseEnter({ param($s, $e) try { $s.Foreground = New-Brush '#FFE11D48' } catch { } })
            $del.Add_MouseLeave({ param($s, $e) try { $s.Foreground = New-Brush '#99E11D48' } catch { } })
            $del.Add_MouseLeftButtonUp({
                param($s, $e)
                $e.Handled = $true
                Invoke-RemoveTask ([int]$s.Tag)
            })

            $txt = New-Object System.Windows.Controls.TextBlock
            $txt.Text = $task.text
            $txt.TextWrapping = 'Wrap'
            $txt.FontSize = 16.5
            $txt.Margin = [System.Windows.Thickness]::new(13, 0, 0, 0)
            $txt.VerticalAlignment = 'Center'
            if ($task.done) {
                $txt.Foreground = New-Brush '#8C9AA6BC'
                $txt.TextDecorations = [System.Windows.TextDecorations]::Strikethrough
            } else {
                $txt.Foreground = New-Brush '#FF1B2438'
            }

            [System.Windows.Controls.DockPanel]::SetDock($box, [System.Windows.Controls.Dock]::Left)
            [System.Windows.Controls.DockPanel]::SetDock($del, [System.Windows.Controls.Dock]::Right)
            [void]$dp.Children.Add($box)
            [void]$dp.Children.Add($del)
            [void]$dp.Children.Add($txt)

            $row.Child = $dp
            $row.Tag = [string]$task.id
            [void]$ItemsPanel.Children.Add($row)
        }

        # ---- 位移动画：老条目滑到新位置，新条目淡入 ----
        try {
            $ItemsPanel.UpdateLayout()
            foreach ($ch in $ItemsPanel.Children) {
                if ($ch -isnot [System.Windows.Controls.Border]) { continue }
                if ($null -eq $ch.Tag) { continue }
                $nowY = $ch.TranslatePoint([System.Windows.Point]::new(0, 0), $ItemsPanel).Y
                $key = [string]$ch.Tag
                if ($prevY.ContainsKey($key)) {
                    $delta = [double]$prevY[$key] - [double]$nowY
                    if ([math]::Abs($delta) -gt 0.5) {
                        $tt = New-Object System.Windows.Media.TranslateTransform(0, $delta)
                        $ch.RenderTransform = $tt
                        $anim = New-Object System.Windows.Media.Animation.DoubleAnimation(0, [TimeSpan]::FromMilliseconds(360))
                        $anim.EasingFunction = New-Object System.Windows.Media.Animation.CubicEase
                        $anim.EasingFunction.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseInOut
                        $tt.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $anim)
                    }
                } else {
                    $ch.Opacity = 0
                    $fade = New-Object System.Windows.Media.Animation.DoubleAnimation(0, 1, [TimeSpan]::FromMilliseconds(220))
                    $fade.EasingFunction = New-Object System.Windows.Media.Animation.CubicEase
                    $fade.EasingFunction.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseOut
                    $ch.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $fade)
                }
            }
        } catch { Write-Log "anim: $($_.Exception.Message)" }

        Update-Progress
    } catch { Write-Log "render: $($_.Exception.Message)" }
}

# ---------- 操作 ----------
function Invoke-AddTask([string]$text) {
    try {
        $text = $text.Trim()
        if ([string]::IsNullOrWhiteSpace($text)) { return }
        [void]$script:Tasks.Insert(0, [pscustomobject]@{ id = $script:NextId; text = $text; done = $false })
        $script:NextId++
        Update-View
        Invoke-Save
    } catch { Write-Log "add: $($_.Exception.Message)" }
}

function Invoke-ToggleTask([int]$index) {
    try {
        if ($index -lt 0 -or $index -ge $script:Tasks.Count) { return }
        $t = $script:Tasks[$index]
        $t.done = -not $t.done
        Update-View
        Invoke-Save
    } catch { Write-Log "toggle: $($_.Exception.Message)" }
}

function Invoke-RemoveTask([int]$index) {
    try {
        if ($index -lt 0 -or $index -ge $script:Tasks.Count) { return }
        $script:Tasks.RemoveAt($index)
        Update-View
        Invoke-Save
    } catch { Write-Log "remove: $($_.Exception.Message)" }
}

# ---------- 位置 ----------
function Get-DpiScale {
    try { return [double]([System.Windows.Media.VisualTreeHelper]::GetDpi($script:Win)).DpiScaleX } catch { return 1.0 }
}

function Set-WidgetPosition([int]$x, [int]$y) {
    try {
        $scale = Get-DpiScale
        if ($scale -le 0) { $scale = 1 }
        $script:Win.Left = $x / $scale
        $script:Win.Top  = $y / $scale
        $script:winX = $x
        $script:winY = $y
    } catch { Write-Log "pos: $($_.Exception.Message)" }
}

function Get-DefaultPosition {
    $scale = Get-DpiScale
    $wa = [System.Windows.SystemParameters]::WorkArea
    $w = [int][math]::Round($script:Win.ActualWidth * $scale)
    $h = [int][math]::Round($script:Win.ActualHeight * $scale)
    if ($w -le 0) { $w = 700 }
    if ($h -le 0) { $h = 400 }
    return @{
        X = [int][math]::Round($wa.Right * $scale - $w - 40)
        Y = [int][math]::Round($wa.Top * $scale + 40)
    }
}

function Clamp-Position {
    try {
        $scale = Get-DpiScale
        $wa = [System.Windows.SystemParameters]::WorkArea
        $w = [int][math]::Round($script:Win.ActualWidth * $scale)
        $h = [int][math]::Round($script:Win.ActualHeight * $scale)
        $maxX = [int][math]::Round($wa.Right * $scale) - $w - 8
        $maxY = [int][math]::Round($wa.Bottom * $scale) - $h - 8
        $nx = [int]$script:winX; $ny = [int]$script:winY
        if ($nx -gt $maxX) { $nx = $maxX }
        if ($ny -gt $maxY) { $ny = $maxY }
        if ($nx -lt 8) { $nx = 8 }
        if ($ny -lt 8) { $ny = 8 }
        Set-WidgetPosition $nx $ny
    } catch { }
}

# ---------- 事件 ----------
$BtnLang.Add_MouseLeftButtonUp({
    param($s, $e)
    try {
        $e.Handled = $true
        if ($script:Lang -eq 'zh') { $script:Lang = 'en' } else { $script:Lang = 'zh' }
        Apply-Language
        Invoke-Save
    } catch { Write-Log "langtoggle: $($_.Exception.Message)" }
})

$InputBox.Add_TextChanged({
    param($s, $e)
    if ([string]::IsNullOrEmpty($s.Text)) { $InputHint.Visibility = 'Visible' } else { $InputHint.Visibility = 'Hidden' }
})

$InputBox.Add_KeyDown({
    param($s, $e)
    if ($e.Key -eq 'Return') {
        $e.Handled = $true
        Invoke-AddTask $s.Text
        $s.Text = ''
    }
})




# ---------- 初始化 ----------
Import-Data

$Win.Add_Loaded({
    try {
        $script:hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($script:Win)).Handle
        Write-Log ("hwnd={0}" -f $script:hwnd)


        $script:Win.UpdateLayout() | Out-Null
        if ($null -ne $script:winX -and $null -ne $script:winY) {
            Set-WidgetPosition ([int]$script:winX) ([int]$script:winY)
        } else {
            $p = Get-DefaultPosition
            Set-WidgetPosition $p.X $p.Y
        }
        Clamp-Position
        Apply-Language
        Invoke-Save
        Update-Progress

        [DeskWin]::KeepAliveStart($script:hwnd)

        $script:fix = New-Object System.Windows.Threading.DispatcherTimer
        $script:fix.Interval = [TimeSpan]::FromMilliseconds(600)
        $script:fix.Add_Tick({
            try { $script:fix.Stop(); Clamp-Position; Invoke-Save; Update-Progress } catch { }
        })
        $script:fix.Start()
    } catch { Write-Log "loaded: $($_.Exception.Message)" }
})

$Win.Add_SizeChanged({ Update-Progress })
$Win.Add_Deactivated({ try { [DeskWin]::KeepVisible($script:hwnd); [DeskWin]::SinkToDesktop($script:hwnd) } catch { } })
$Win.Add_Closing({ try { Invoke-Save } catch { } })

Update-View
Write-Log 'start'
[void]$Win.ShowDialog()
Write-Log 'exit'
