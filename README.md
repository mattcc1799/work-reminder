# 工作提醒 WorkReminder

一个轻量的 Windows 桌面托盘任务提醒小工具：自己添加「任务内容 + 提醒时间」，到点后在桌面右下角弹气泡提醒。纯 PowerShell + WinForms 实现，不依赖任何第三方库，Win10 / Win11 开箱即用。

## 下载

前往 [Releases](https://github.com/mattcc1799/work-reminder/releases) 下载 `WorkReminder-v1.0-portable.zip`，解压后双击 `StartReminder.vbs` 即可使用。

## 功能

- **托盘常驻**：程序缩在右下角托盘区，不占任务栏，不打扰工作。
- **自定义任务**：自由填写任务内容，日期用日历弹窗选，时间用 9:00–22:00 时段列表点选（每半小时一档）。
- **三种提醒模式**（相对设定时间 T）：
  - **单次**：T 弹 1 次
  - **一般**：T-10 分、T、T+10 分，共 3 次
  - **重要**：T-60 分、T-10 分、T、T+10 分、T+60 分、T+120 分、T+180 分，共 7 次
- **任务清单**：添加时间 | 任务内容 | 提醒时间 | 模式 | 状态，五列一目了然。
- **手动完成状态**：未完成 / 已完成，可标记、可筛选。
- **排序**：点击列标题排序，默认按提醒时间升序，再点一次切换降序。
- **本地存储**：任务保存在同目录的 `reminders.json`，关掉程序不丢数据。
- **单实例保护**：重复启动只保留一个实例，不会重复弹窗。

## 文件说明

| 文件 | 说明 |
| --- | --- |
| `StartReminder.vbs` | 启动器（无黑窗），双击这个启动 |
| `WorkReminder.ps1` | 主程序 |
| `设为开机自启.vbs` / `取消开机自启.vbs` | 一键设置 / 取消开机自启 |
| `reminders.json` | 任务数据（首次添加任务时自动生成，不纳入版本管理） |

## 使用方法

1. 双击 `StartReminder.vbs` 启动（开机也会自动启动）。**不要直接双击 `WorkReminder.ps1`**（会被 Windows 执行策略拦截）。
2. 程序在托盘区运行（右下角，蓝色图标）。双击托盘图标或右键 → **打开** 打开窗口。
3. 上部填**任务内容**、选**提醒时间**和**提醒模式**，点 **添加任务**。
   - **日期**：点击日期按钮弹出日历，直接点选，显示如 `2026-12-19 星期六`。
   - **时间**：点击时间按钮弹出当天完整时段列表（**9:00 - 22:00**，每半小时一档，共 27 个），直接点选；默认自动选下一个半小时节点（超过 22:00 默认次日 9:00）。
4. 到点后右下角弹气泡显示任务内容。
5. 右键托盘图标 → **退出**（退出后不再提醒，下次登录自动恢复）。

### 任务清单

- 状态只有两种：**未完成**、**已完成**，由你手动标记；选中一条任务，点 **标为已完成** 或 **标为未完成** 切换状态。
- 用 **筛选** 下拉框：**全部 / 未完成 / 已完成**。
- **排序**：点击列标题按该列排序，默认按「提醒时间」升序；标题带 `▲` 表示升序、`▼` 表示降序，再次点击同一标题切换升序/降序。
- 选中任务点 **删除** 移除。
- 任务标记「已完成」后，后续到点不再弹窗。

## 移植到另一台电脑

1. 把整个文件夹复制到对方电脑任意目录。
2. 双击 `StartReminder.vbs` 即可使用，无需安装任何东西（依赖系统自带的 Windows PowerShell 5.1 和 .NET WinForms）。
3. 需要开机自启时，双击 `设为开机自启.vbs`；取消则双击 `取消开机自启.vbs`。
4. 若文件是从网上下载/聊天工具传过来的，可能带「锁定」标记导致 VBS 被拦截：右键压缩包 → 属性 → 勾选「解除锁定」后再解压即可。
5. 想把当前电脑的任务带过去：把 `reminders.json` 一并复制到对方同目录。

## 提醒模式（相对设定时间 T）

- **单次**：只在设定时间点弹 1 次。
- **一般**：T-10 分钟、T、T+10 分钟，共 3 次。
- **重要**：T-60 分钟、T-10 分钟、T、T+10 分钟、T+60 分钟、T+120 分钟、T+180 分钟，共 7 次。
- 每个时间点只弹一次；如果程序当时没开，重新打开后只补弹最近到点的那一次，不会连弹多个。

## 健壮性说明

- 重复启动只保留一个实例，第二个会提示「工作提醒已经在运行了」，不会重复弹窗。
- 如果 `reminders.json` 损坏读不出来，会先备份为 `reminders.json.bak`，不会直接覆盖丢失。
- 标记状态后清单会保持当前选中行，不会跳走。

## 取消开机自启

双击 `取消开机自启.vbs`，或删除 `%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\WorkReminder.vbs`。

## English

**WorkReminder** is a lightweight Windows tray reminder app written in PowerShell + WinForms — no third-party dependencies, works out of the box on Windows 10/11.

- Add tasks with content, date (calendar picker) and time (9:00–22:00, half-hour slots).
- Three reminder modes relative to the scheduled time T: **Single** (T), **Normal** (T-10m, T, T+10m), **Important** (T-60m, T-10m, T, T+10m, T+60m, T+120m, T+180m).
- Task list with manual Done/Pending status, filtering and click-to-sort column headers.
- Data is stored locally in `reminders.json`; single-instance protection; corrupted data is backed up before being overwritten.

**Usage**: double-click `StartReminder.vbs` (do not run `WorkReminder.ps1` directly — it may be blocked by the PowerShell execution policy). The app lives in the system tray; double-click the tray icon to open the task window. Run `设为开机自启.vbs` to enable auto-start on login, or `取消开机自启.vbs` to disable it.

## 许可证

[MIT License](LICENSE) © 2026 Mattcc
