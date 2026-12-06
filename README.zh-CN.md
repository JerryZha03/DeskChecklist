[English](README.md) | **简体中文**

# DeskChecklist · 桌面清单

贴在 Windows 桌面上的待办清单小挂件：一块圆角半透明卡片，被所有窗口盖住，回到桌面就看见。
不占任务栏、桌面零图标、登录自动启动、进程挂了自动拉起。

![preview](screenshot.png)

---

## 特性

- **真的在桌面层**：被普通窗口遮挡，`Win+D` / 显示桌面后 0.2 秒内出现在桌面右上角
- **常驻**：登录自启（HKCU Run）+ 守护循环（异常退出 5 秒拉起）+ 兜底计划任务（每 2 分钟）
- **零依赖零安装**：单文件 PowerShell + WPF，不用装 .NET SDK、不联网、不需要管理员权限
- **好用的交互**：
  - 点圆圈**或整行文字**都能切换完成，勾选后带动画滑到列表底部，取消勾选滑回原位
  - `✕` 红色删除键（只删除，不会误触发勾选）
  - 顶部渐变进度条随完成度增长，标题下显示当天日期
- **数据本地**：`%LOCALAPPDATA%\DesktopChecklist\data.json`，纯文本，随时可读可改

## 环境要求

- Windows 10 / 11
- Windows PowerShell 5.1（系统自带）

## 安装

```powershell
git clone https://github.com/JerryZha03/DeskChecklist.git
cd DeskChecklist
powershell -ExecutionPolicy Bypass -File .\service-install.ps1
```

安装脚本会：

1. 把程序复制到 `%LOCALAPPDATA%\DesktopChecklist`
2. 写入登录自启项 `HKCU\Software\Microsoft\Windows\CurrentVersion\Run\DeskChecklist`
3. 注册兜底计划任务 `DesktopChecklist_KeepAlive`（权限不足会自动跳过）
4. 立即启动一次

> 不会在桌面放任何图标。想要桌面快捷方式就加 `-WithShortcut`。

## 使用

| 操作 | 效果 |
| --- | --- |
| 点圆圈 / 点整行文字 | 切换完成状态（带位移动画，已完成自动沉底） |
| 点右侧 `✕` | 删除该条 |
| 底部 `＋ 添加一条…` 回车 | 新增任务，排在最上面 |

没有按钮、没有右键菜单，保持挂件观感。

## 管理

```powershell
# 临时停止（保留自启，下次登录仍会启动）
powershell -ExecutionPolicy Bypass -File .\stop.ps1

# 彻底卸载（停进程 + 删自启项 + 删兜底任务，任务数据保留）
powershell -ExecutionPolicy Bypass -File .\service-install.ps1 -Uninstall

# 改完代码后更新
powershell -ExecutionPolicy Bypass -File .\service-install.ps1
```

## 界面语言

右上角有个 **`EN` / `中`** 小标签，点一下整个界面即时切换——标题、输入框提示、空状态文案、
日期格式全部跟着变，不用重启。选择会写进 `data.json` 的 `"lang": "zh"` / `"lang": "en"`。

文案都在 `checklist.ps1` 顶部的 `$script:Str` 里，加第三种语言只需再加一张表 + 切换处多一个分支。

| 键 | 中文 | English |
| --- | --- | --- |
| `title` | 清单待办 | To-do |
| `add` | 添加一条… | Add a task… |
| `empty` | 还没有任务，下面输入后回车 | No tasks yet — type below and press Enter |
| `dateFmt` | M月d日 dddd | dddd, MMM d |

## 自定义

直接改 `checklist.ps1` 里的 XAML：

| 想改什么 | 改哪里 |
| --- | --- |
| 尺寸 | `Width="540"`、`Padding="32,28,32,26"`、`CornerRadius="28"` |
| 字号 | 标题 `FontSize="21"`、条目在代码里 `$txt.FontSize = 16.5` |
| 通透度 | 三个 `GradientStop` 的透明度前缀，`#EE/#E8/#E6`（当前 90%），越透改 `#DD/#D6/#CF` |
| 配色 | 渐变里的 `#FF62A2FF`（蓝）与 `#FF3ECFC4`（青），图标 / 进度条 / 勾选会一起变；删除叉是代码里的 `#99E11D48` |
| 位置 | `data.json` 里的 `x` / `y`（物理像素）；删掉该文件重启即回右上角默认位 |
| 动画时长 | `[TimeSpan]::FromMilliseconds(360)` |

## 实现说明（踩过的坑）

**为什么不是真正的壁纸子窗口？**
经典做法是把窗口 `SetParent` 到 `Progman` / `WorkerW` 当壁纸层。Windows 11 24H2 以后（实测 build 26200 / 25H2）这条路已经失效：WPF 半透明、WPF 不透明、WinForms 三种子窗口都能创建成功，`PrintWindow` 也能抓到内容，但屏幕上就是不合成；而把窗口压到 z 序最底（`HWND_BOTTOM`）会掉到桌面窗口之下，同样不可见。

所以这里用等价实现：**每 150ms 把窗口插到桌面窗口正上方**（`SetWindowPos` 到 `Progman` 的 `GW_HWNDPREV`），效果与壁纸层一致——被一切普通窗口遮住、回到桌面可见，同时点击输入正常。

**`Win+D` 为什么需要特殊处理？**
"显示桌面"会把普通顶层窗口一起藏掉。因此后台线程每次还会 `ShowWindow(SW_SHOWNOACTIVATE)` 把窗口无焦点地重新显示，判断依据用 `GetForegroundWindow()` 而不是 WPF 的 `IsActive`——只有前台就是它自己（正在输入）时才不压回底层。

**动画为什么用 FLIP？**
列表每次重建，条目会瞬间换位。做法是重建前按任务 `id` 记录每条纵坐标，重建后再量一次，差值作为 `RenderTransform` 起始偏移再动画到 0，视觉上就是"滑过去"。踩过的坑：记录坐标必须放在 `ItemsPanel.Children.Clear()` **之前**，否则永远读到空表，所有条目都走"新条目淡入"分支，看起来就是瞬移。

**为什么去掉投影？**
`DropShadowEffect` 是 WPF 位图效果，每一帧都要重算模糊；而这个窗口是 `AllowsTransparency` 分层窗口（软件合成），等于每帧在 CPU 上做大范围高斯模糊，滑动必卡。去掉后给每个条目加 `BitmapCache`，滑动时只平移缓存位图。实测空闲 CPU 0%，一次滑动（0.36s）约 0.14s CPU 时间。

## 已知限制

- 需要保持登录会话（运行在用户会话内，不是 Windows 服务；Session 0 的服务画不出界面）
- 分层窗口为软件合成，卡片很大时动画开销会上升
- 多显示器：位置按主显示器工作区计算

## License

[MIT](LICENSE)
