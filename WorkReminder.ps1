# WorkReminder.ps1 - 桌面工作任务提醒（中文界面）
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$script:AppName  = "工作提醒"
$script:DataFile = Join-Path $PSScriptRoot "reminders.json"
$script:Data     = $null
$script:Exiting  = $false

# 单实例：避免重复启动导致重复弹窗和写文件冲突
$script:Mutex = New-Object System.Threading.Mutex($false, "WorkReminder_SingleInstance")
if (-not $script:Mutex.WaitOne(0, $false)) {
    [System.Windows.Forms.MessageBox]::Show("工作提醒已经在运行了，请查看右下角托盘图标。", $script:AppName)
    exit
}

# ---------- 数据 ----------
function Read-Data {
    if (Test-Path $script:DataFile) {
        try {
            $raw = Get-Content -Path $script:DataFile -Raw -Encoding UTF8
            $obj = $raw | ConvertFrom-Json
            if ($null -ne $obj -and $null -ne $obj.reminders) { return $obj }
        } catch { }
        # 读取失败时先备份原文件，避免后续写入把损坏的数据覆盖掉
        try { Copy-Item -Path $script:DataFile -Destination ($script:DataFile + ".bak") -Force } catch { }
    }
    return [pscustomobject]@{ reminders = @() }
}

function Write-Data {
    try { $script:Data | ConvertTo-Json -Depth 6 | Set-Content -Path $script:DataFile -Encoding UTF8 }
    catch { }
}

function New-List {
    if ($null -eq $script:Data) { $script:Data = [pscustomobject]@{ reminders = @() } }
    if ($null -eq $script:Data.reminders) { $script:Data | Add-Member -NotePropertyName reminders -NotePropertyValue @() -Force }
    if (-not ($script:Data.reminders -is [System.Array])) {
        if ($script:Data.reminders -is [string]) { $script:Data.reminders = @() }
        else { $script:Data.reminders = @($script:Data.reminders) }
    }
}

# 兼容旧版本数据：补齐字段，并把旧的 repeat 迁移为 mode
function Normalize-Data {
    $changed = $false
    foreach ($r in $script:Data.reminders) {
        if (-not ($r.PSObject.Properties.Name -contains "createdAt") -or -not $r.createdAt) {
            $r | Add-Member -NotePropertyName createdAt -NotePropertyValue ([string]$r.time) -Force
            $changed = $true
        }
        if (-not ($r.PSObject.Properties.Name -contains "status") -or -not $r.status) {
            $r | Add-Member -NotePropertyName status -NotePropertyValue "Pending" -Force
            $changed = $true
        }
        if (-not ($r.PSObject.Properties.Name -contains "mode") -or -not $r.mode) {
            $old = "once"
            if ($r.PSObject.Properties.Name -contains "repeat" -and $r.repeat) { $old = [string]$r.repeat }
            $m = "single"
            if ($old -eq "daily" -or $old -eq "weekday") { $m = "normal" }
            $r | Add-Member -NotePropertyName mode -NotePropertyValue $m -Force
            $changed = $true
        }
        if (-not ($r.PSObject.Properties.Name -contains "firedOffsets") -or $null -eq $r.firedOffsets) {
            $fo = @()
            if ($r.PSObject.Properties.Name -contains "fired" -and $r.fired) { $fo = @(0) }
            $r | Add-Member -NotePropertyName firedOffsets -NotePropertyValue $fo -Force
            $changed = $true
        }
    }
    if ($changed) { Write-Data }
}

# ---------- 辅助函数 ----------
function Mode-Label([string]$m) {
    switch ($m) {
        "normal"    { return "一般" }
        "important" { return "重要" }
        default     { return "单次" }
    }
}

# 各提醒模式相对设定时间 T 的触发偏移（分钟）
function Get-ModeOffsets([string]$m) {
    switch ($m) {
        "normal"    { return @(-10, 0, 10) }
        "important" { return @(-60, -10, 0, 10, 60, 120, 180) }
        default     { return @(0) }
    }
}

function Status-Label([string]$s) {
    if ($s -eq "Done") { return "已完成" }
    return "未完成"
}

function Format-DisplayTime([string]$t) {
    try {
        $d = [datetime]::Parse($t)
        return $d.ToString("yyyy-MM-dd ddd HH:mm")
    } catch { return $t }
}

# ---------- 排序 ----------
# 列索引：0 添加时间 / 1 任务内容 / 2 提醒时间 / 3 模式 / 4 状态
function Get-SortKey($r, [int]$col) {
    switch ($col) {
        0 {
            if ($r.PSObject.Properties.Name -contains "createdAt" -and $r.createdAt) { return [string]$r.createdAt }
            return [string]$r.time
        }
        1 { return [string]$r.content }
        2 { return [string]$r.time }
        3 {
            $m = "single"
            if ($r.PSObject.Properties.Name -contains "mode" -and $r.mode) { $m = [string]$r.mode }
            return (Mode-Label $m)
        }
        4 {
            $s = ""
            if ($r.PSObject.Properties.Name -contains "status") { $s = [string]$r.status }
            return (Status-Label $s)
        }
    }
    return [string]$r.time
}

function Update-Header {
    for ($i = 0; $i -lt $script:lst.Columns.Count; $i++) {
        $name = $script:colNames[$i]
        if ($i -eq $script:sortCol) {
            if ($script:sortAsc) { $name = $name + " ▲" } else { $name = $name + " ▼" }
        }
        $script:lst.Columns[$i].Text = $name
    }
}

function Update-DateButton {
    if ($null -ne $script:btnDate) {
        $script:btnDate.Text = $script:selectedDate.ToString("yyyy-MM-dd dddd")
    }
}

function Update-TimeButton {
    if ($null -ne $script:btnTime) {
        $script:btnTime.Text = [string]$script:selectedTime
    }
}

# 点击日期按钮 -> 弹出日历
function Show-DatePicker {
    if ($null -ne $script:datePopup -and $script:datePopup.Visible) { $script:datePopup.Close(); return }
    $pop = New-Object System.Windows.Forms.Form
    $pop.FormBorderStyle = "FixedSingle"
    $pop.StartPosition = "Manual"
    $pop.ShowInTaskbar = $false
    $pop.TopMost = $true
    $pop.AutoSize = $true
    $pop.AutoSizeMode = "GrowAndShrink"

    $cal = New-Object System.Windows.Forms.MonthCalendar
    $cal.MaxSelectionCount = 1
    $cal.SetDate($script:selectedDate)
    $cal.Add_DateSelected({
        $script:selectedDate = $_.Start.Date
        Update-DateButton
        $script:datePopup.Close()
    })
    $pop.Controls.Add($cal)
    $pop.Add_Deactivate({ $script:datePopup.Close() })
    $script:datePopup = $pop

    $pop.Show($form)
    $pt = $script:btnDate.PointToScreen((New-Object System.Drawing.Point(0, $script:btnDate.Height)))
    $pop.Location = $pt
}

# 点击时间按钮 -> 弹出当天 9:00-22:00 全部时段列表
function Show-TimePicker {
    if ($null -ne $script:timePopup -and $script:timePopup.Visible) { $script:timePopup.Close(); return }
    $pop = New-Object System.Windows.Forms.Form
    $pop.FormBorderStyle = "FixedSingle"
    $pop.StartPosition = "Manual"
    $pop.ShowInTaskbar = $false
    $pop.TopMost = $true
    $pop.ClientSize = New-Object System.Drawing.Size(232, 418)

    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = "选择时间（9:00 - 22:00）"
    $lbl.Location = New-Object System.Drawing.Point(8, 6)
    $lbl.Size = New-Object System.Drawing.Size(216, 20)
    $pop.Controls.Add($lbl)

    $slots = @()
    for ($h = 9; $h -le 22; $h++) {
        $slots += ("{0:00}:00" -f $h)
        if ($h -lt 22) { $slots += ("{0:00}:30" -f $h) }
    }
    $perCol = 14
    for ($i = 0; $i -lt $slots.Count; $i++) {
        $col = [math]::Floor($i / $perCol)
        $row = $i % $perCol
        $b = New-Object System.Windows.Forms.Button
        $b.Text = $slots[$i]
        $b.Location = New-Object System.Drawing.Point((8 + $col * 108), (30 + $row * 27))
        $b.Size = New-Object System.Drawing.Size(102, 24)
        $b.Add_Click({
            $script:selectedTime = [string]$this.Text
            Update-TimeButton
            $script:timePopup.Close()
        })
        $pop.Controls.Add($b)
    }
    $pop.Add_Deactivate({ $script:timePopup.Close() })
    $script:timePopup = $pop

    $pop.Show($form)
    $pt = $script:btnTime.PointToScreen((New-Object System.Drawing.Point(0, $script:btnTime.Height)))
    $pop.Location = $pt
}

function Filter-ToInternal([string]$label) {
    switch ($label) {
        "未完成" { return "Pending" }
        "已完成" { return "Done" }
        default  { return "All" }
    }
}

function Find-Reminder([string]$id) {
    foreach ($r in $script:Data.reminders) {
        if ([string]$r.id -eq $id) { return $r }
    }
    return $null
}

function Get-SelectedReminder {
    if ($null -eq $script:lst -or $script:lst.SelectedItems.Count -eq 0) { return $null }
    return Find-Reminder ([string]$script:lst.SelectedItems[0].Tag)
}

function Refresh-List {
    $selectedId = $null
    if ($null -ne $script:lst -and $script:lst.SelectedItems.Count -gt 0) {
        $selectedId = [string]$script:lst.SelectedItems[0].Tag
    }
    $script:lst.Items.Clear()
    $filter = "All"
    if ($null -ne $script:cmbFilter -and $null -ne $script:cmbFilter.SelectedItem) {
        $filter = Filter-ToInternal ([string]$script:cmbFilter.SelectedItem)
    }
    $rows = @()
    foreach ($r in $script:Data.reminders) {
        $rawStatus = [string]$r.status
        if ($filter -eq "Pending" -and $rawStatus -ne "Pending") { continue }
        if ($filter -eq "Done" -and $rawStatus -ne "Done") { continue }
        $rows += $r
    }
    # 按当前排序列排序（字符串时间格式固定为 yyyy-MM-dd HH:mm，字典序即时间序）
    if ($script:sortCol -ge 0) {
        $sc = $script:sortCol
        if ($script:sortAsc) {
            $rows = @($rows | Sort-Object -Property @{ Expression = { Get-SortKey $_ $sc } }, @{ Expression = { [string]$_.time } })
        } else {
            $rows = @($rows | Sort-Object -Property @{ Expression = { Get-SortKey $_ $sc }; Descending = $true }, @{ Expression = { [string]$_.time }; Descending = $true })
        }
    }
    foreach ($r in $rows) {
        $rawStatus = [string]$r.status
        $st = Status-Label $rawStatus
        $created = if ($r.PSObject.Properties.Name -contains "createdAt" -and $r.createdAt) { [string]$r.createdAt } else { [string]$r.time }
        $mode = "single"
        if ($r.PSObject.Properties.Name -contains "mode" -and $r.mode) { $mode = [string]$r.mode }
        $item = New-Object System.Windows.Forms.ListViewItem
        $item.Text = $created
        [void]$item.SubItems.Add([string]$r.content)
        [void]$item.SubItems.Add((Format-DisplayTime ([string]$r.time)))
        [void]$item.SubItems.Add((Mode-Label $mode))
        [void]$item.SubItems.Add($st)
        $item.Tag = [string]$r.id
        [void]$script:lst.Items.Add($item)
    }
    # 刷新后恢复原来选中的行
    if ($null -ne $selectedId) {
        foreach ($it in $script:lst.Items) {
            if ([string]$it.Tag -eq $selectedId) { $it.Selected = $true; $it.EnsureVisible(); break }
        }
    }
}

function Set-SelectedStatus([string]$newStatus) {
    $r = Get-SelectedReminder
    if ($null -eq $r) {
        [System.Windows.Forms.MessageBox]::Show("请先在清单中选中一条任务。", $script:AppName)
        return
    }
    $r.status = $newStatus
    Write-Data
    Refresh-List
}

function Show-Popup([string]$title, [string]$text) {
    try { $script:Tray.ShowBalloonTip(15000, $title, $text, [System.Windows.Forms.ToolTipIcon]::Info) }
    catch { }
}

# 返回该任务当前已到点、但尚未触发过的偏移列表（分钟）
function Get-DueOffsets($r, [datetime]$now) {
    $t = [datetime]::Parse($r.time)
    $mode = "single"
    if ($r.PSObject.Properties.Name -contains "mode" -and $r.mode) { $mode = [string]$r.mode }
    $offsets = Get-ModeOffsets $mode
    $fired = @()
    if ($r.PSObject.Properties.Name -contains "firedOffsets" -and $null -ne $r.firedOffsets) {
        foreach ($x in @($r.firedOffsets)) { $fired += [int]$x }
    }
    $due = @()
    foreach ($off in $offsets) {
        $o = [int]$off
        if ($now -ge $t.AddMinutes($o) -and ($fired -notcontains $o)) { $due += $o }
    }
    return $due
}

function Add-Reminder {
    $content = $script:txtContent.Text.Trim()
    if (-not $content) {
        [System.Windows.Forms.MessageBox]::Show("请先输入任务内容。", $script:AppName)
        return
    }
    $dt = [datetime]::Parse($script:selectedDate.ToString("yyyy-MM-dd") + " " + $script:selectedTime)
    $modeText = $script:cmbMode.SelectedItem.ToString()
    switch ($modeText) {
        "一般" { $mode = "normal" }
        "重要" { $mode = "important" }
        default { $mode = "single" }
    }
    $item = [pscustomobject]@{
        id           = [guid]::NewGuid().ToString()
        content      = $content
        time         = $dt.ToString("yyyy-MM-dd HH:mm")
        mode         = $mode
        createdAt    = (Get-Date).ToString("yyyy-MM-dd HH:mm")
        status       = "Pending"
        firedOffsets = @()
    }
    $list = @($script:Data.reminders) + @($item)
    $script:Data.reminders = $list
    Write-Data
    $script:txtContent.Clear()
    Refresh-List
    Show-Popup $script:AppName ("已添加：" + $content)
}

function Delete-Selected {
    $r = Get-SelectedReminder
    if ($null -eq $r) {
        [System.Windows.Forms.MessageBox]::Show("请先在清单中选中一条任务。", $script:AppName)
        return
    }
    $list = @($script:Data.reminders)
    $new  = @()
    foreach ($x in $list) { if ([string]$x.id -ne [string]$r.id) { $new += $x } }
    $script:Data.reminders = $new
    Write-Data
    Refresh-List
}

# ---------- 加载 ----------
$script:Data = Read-Data
New-List
Normalize-Data

# ---------- 窗口 ----------
$form = New-Object System.Windows.Forms.Form
$form.Text = $script:AppName
$form.Size = New-Object System.Drawing.Size(720, 560)
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = "FixedDialog"
$form.MaximizeBox = $false
$form.Font = New-Object System.Drawing.Font("Microsoft YaHei", 9)

$lbl1 = New-Object System.Windows.Forms.Label
$lbl1.Text = "任务内容："; $lbl1.Location = New-Object System.Drawing.Point(20, 16); $lbl1.Size = New-Object System.Drawing.Size(250, 20)
$form.Controls.Add($lbl1)

$txt = New-Object System.Windows.Forms.TextBox
$txt.Location = New-Object System.Drawing.Point(20, 40); $txt.Size = New-Object System.Drawing.Size(680, 58)
$txt.Multiline = $true; $txt.ScrollBars = "Vertical"
$form.Controls.Add($txt)
$script:txtContent = $txt

$lbl2 = New-Object System.Windows.Forms.Label
$lbl2.Text = "提醒时间："; $lbl2.Location = New-Object System.Drawing.Point(20, 110); $lbl2.Size = New-Object System.Drawing.Size(100, 20)
$form.Controls.Add($lbl2)

# 默认选下一个半小时节点（9:00 - 22:00），超出则次日 9:00
$now = Get-Date
$next = $now.AddMinutes(30 - ($now.Minute % 30))
if ($next.TimeOfDay -lt [timespan]"09:00") { $next = $next.Date.AddHours(9) }
if ($next.TimeOfDay -gt [timespan]"22:00") { $next = $next.Date.AddDays(1).AddHours(9) }
$script:selectedDate = $next.Date
$script:selectedTime = $next.ToString("HH:mm")
$script:datePopup = $null
$script:timePopup = $null

$btnDate = New-Object System.Windows.Forms.Button
$btnDate.Location = New-Object System.Drawing.Point(115, 106); $btnDate.Size = New-Object System.Drawing.Size(190, 26)
$btnDate.TextAlign = "MiddleLeft"
$btnDate.Text = $script:selectedDate.ToString("yyyy-MM-dd dddd")
$btnDate.Add_Click({ Show-DatePicker })
$form.Controls.Add($btnDate)
$script:btnDate = $btnDate

$btnTime = New-Object System.Windows.Forms.Button
$btnTime.Location = New-Object System.Drawing.Point(310, 106); $btnTime.Size = New-Object System.Drawing.Size(85, 26)
$btnTime.Text = $script:selectedTime
$btnTime.Add_Click({ Show-TimePicker })
$form.Controls.Add($btnTime)
$script:btnTime = $btnTime

$lbl3 = New-Object System.Windows.Forms.Label
$lbl3.Text = "提醒模式："; $lbl3.Location = New-Object System.Drawing.Point(405, 110); $lbl3.Size = New-Object System.Drawing.Size(75, 20)
$form.Controls.Add($lbl3)

$cmb = New-Object System.Windows.Forms.ComboBox
$cmb.Location = New-Object System.Drawing.Point(480, 106); $cmb.Size = New-Object System.Drawing.Size(95, 26)
$cmb.DropDownStyle = "DropDownList"
[void]$cmb.Items.Add("单次"); [void]$cmb.Items.Add("一般"); [void]$cmb.Items.Add("重要")
$cmb.SelectedIndex = 0
$form.Controls.Add($cmb)
$script:cmbMode = $cmb

$tip = New-Object System.Windows.Forms.ToolTip
$tip.SetToolTip($cmb, "单次：设定时间点提醒 1 次`n一般：提前10分钟 + 设定时间点 + 推后10分钟，共 3 次`n重要：提前1小时 + 一般3次 + 之后每小时1次，共 7 次")

$btnAdd = New-Object System.Windows.Forms.Button
$btnAdd.Text = "添加任务"; $btnAdd.Location = New-Object System.Drawing.Point(585, 105); $btnAdd.Size = New-Object System.Drawing.Size(75, 28)
$btnAdd.Add_Click({ Add-Reminder })
$form.Controls.Add($btnAdd)

$lbl4 = New-Object System.Windows.Forms.Label
$lbl4.Text = "任务清单："; $lbl4.Location = New-Object System.Drawing.Point(20, 146); $lbl4.Size = New-Object System.Drawing.Size(250, 20)
$form.Controls.Add($lbl4)

$lst = New-Object System.Windows.Forms.ListView
$lst.Location = New-Object System.Drawing.Point(20, 170); $lst.Size = New-Object System.Drawing.Size(680, 240)
$lst.View = [System.Windows.Forms.View]::Details
$lst.FullRowSelect = $true
$lst.MultiSelect = $false
$lst.GridLines = $true
# 排序状态：默认按「提醒时间」升序
$script:sortCol  = 2
$script:sortAsc  = $true
$script:colNames = @("添加时间", "任务内容", "提醒时间", "模式", "状态")
$c1 = New-Object System.Windows.Forms.ColumnHeader
$c1.Text = "添加时间"; $c1.Width = 130
[void]$lst.Columns.Add($c1)
$c2 = New-Object System.Windows.Forms.ColumnHeader
$c2.Text = "任务内容"; $c2.Width = 200
[void]$lst.Columns.Add($c2)
$c3 = New-Object System.Windows.Forms.ColumnHeader
$c3.Text = "提醒时间"; $c3.Width = 170
[void]$lst.Columns.Add($c3)
$c4 = New-Object System.Windows.Forms.ColumnHeader
$c4.Text = "模式"; $c4.Width = 70
[void]$lst.Columns.Add($c4)
$c5 = New-Object System.Windows.Forms.ColumnHeader
$c5.Text = "状态"; $c5.Width = 75
[void]$lst.Columns.Add($c5)
# 点击列标题排序：同一列再次点击切换升序 / 降序
$lst.Add_ColumnClick({
    $col = [int]$_.Column
    if ($script:sortCol -eq $col) { $script:sortAsc = -not $script:sortAsc }
    else { $script:sortCol = $col; $script:sortAsc = $true }
    Update-Header
    Refresh-List
})
$form.Controls.Add($lst)
$script:lst = $lst
$lstTip = New-Object System.Windows.Forms.ToolTip
$lstTip.SetToolTip($lst, "点击列标题可按该列排序，再次点击切换升序 / 降序")

$lbl5 = New-Object System.Windows.Forms.Label
$lbl5.Text = "筛选："; $lbl5.Location = New-Object System.Drawing.Point(20, 422); $lbl5.Size = New-Object System.Drawing.Size(45, 24)
$form.Controls.Add($lbl5)

$cmbFilter = New-Object System.Windows.Forms.ComboBox
$cmbFilter.Location = New-Object System.Drawing.Point(62, 419); $cmbFilter.Size = New-Object System.Drawing.Size(100, 26)
$cmbFilter.DropDownStyle = "DropDownList"
[void]$cmbFilter.Items.Add("全部"); [void]$cmbFilter.Items.Add("未完成"); [void]$cmbFilter.Items.Add("已完成")
$cmbFilter.SelectedIndex = 0
$form.Controls.Add($cmbFilter)
$script:cmbFilter = $cmbFilter

$btnDone = New-Object System.Windows.Forms.Button
$btnDone.Text = "标为已完成"; $btnDone.Location = New-Object System.Drawing.Point(172, 418); $btnDone.Size = New-Object System.Drawing.Size(92, 28)
$btnDone.Add_Click({ Set-SelectedStatus "Done" })
$form.Controls.Add($btnDone)

$btnPending = New-Object System.Windows.Forms.Button
$btnPending.Text = "标为未完成"; $btnPending.Location = New-Object System.Drawing.Point(270, 418); $btnPending.Size = New-Object System.Drawing.Size(100, 28)
$btnPending.Add_Click({ Set-SelectedStatus "Pending" })
$form.Controls.Add($btnPending)

$btnDel = New-Object System.Windows.Forms.Button
$btnDel.Text = "删除"; $btnDel.Location = New-Object System.Drawing.Point(376, 418); $btnDel.Size = New-Object System.Drawing.Size(85, 28)
$btnDel.Add_Click({ Delete-Selected })
$form.Controls.Add($btnDel)

$btnHide = New-Object System.Windows.Forms.Button
$btnHide.Text = "最小化到托盘"; $btnHide.Location = New-Object System.Drawing.Point(467, 418); $btnHide.Size = New-Object System.Drawing.Size(98, 28)
$btnHide.Add_Click({ $form.Hide() })
$form.Controls.Add($btnHide)

$btnExit = New-Object System.Windows.Forms.Button
$btnExit.Text = "退出"; $btnExit.Location = New-Object System.Drawing.Point(20, 462); $btnExit.Size = New-Object System.Drawing.Size(80, 28)
$btnExit.Add_Click({ $script:Exiting = $true; $script:Tray.Visible = $false; [System.Windows.Forms.Application]::Exit() })
$form.Controls.Add($btnExit)

$cmbFilter.Add_SelectedIndexChanged({ Refresh-List })
Update-Header
Refresh-List

# ---------- 托盘图标 ----------
$bmp = New-Object System.Drawing.Bitmap 32, 32
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.Clear([System.Drawing.Color]::FromArgb(40, 110, 200))
$g.Dispose()
$ico = [System.Drawing.Icon]::FromHandle($bmp.GetHicon())

$tray = New-Object System.Windows.Forms.NotifyIcon
$tray.Icon = $ico
$tray.Text = $script:AppName
$tray.Visible = $true
$script:Tray = $tray

$menu = New-Object System.Windows.Forms.ContextMenu
$mShow = New-Object System.Windows.Forms.MenuItem
$mShow.Text = "打开"
$mShow.Add_Click({ $form.Show(); $form.BringToFront() })
$mExit = New-Object System.Windows.Forms.MenuItem
$mExit.Text = "退出"
$mExit.Add_Click({ $script:Exiting = $true; $script:Tray.Visible = $false; [System.Windows.Forms.Application]::Exit() })
[void]$menu.MenuItems.Add($mShow)
[void]$menu.MenuItems.Add($mExit)
$tray.ContextMenu = $menu
$tray.Add_DoubleClick({ $form.Show(); $form.BringToFront() })

# ---------- 定时器 ----------
function Invoke-CheckDue {
    $now = Get-Date
    $changed = $false
    foreach ($r in $script:Data.reminders) {
        $st = ""
        if ($r.PSObject.Properties.Name -contains "status") { $st = [string]$r.status }
        # 已手动标记完成的任务不再弹窗
        if ($st -eq "Done") { continue }
        $due = @(Get-DueOffsets $r $now)
        if ($due.Count -gt 0) {
            $fired = @()
            if ($r.PSObject.Properties.Name -contains "firedOffsets" -and $null -ne $r.firedOffsets) {
                foreach ($x in @($r.firedOffsets)) { $fired += [int]$x }
            }
            foreach ($d in $due) { $fired += [int]$d }
            $r.firedOffsets = @($fired | Sort-Object -Unique)
            $mode = "single"
            if ($r.PSObject.Properties.Name -contains "mode" -and $r.mode) { $mode = [string]$r.mode }
            Show-Popup ($script:AppName + " · " + (Mode-Label $mode)) $r.content
            $changed = $true
        }
    }
    if ($changed) { Write-Data; Refresh-List }
}

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 20000
$timer.Add_Tick({ Invoke-CheckDue })
$timer.Start()

$form.Add_FormClosing({
    if (-not $script:Exiting) { $_.Cancel = $true; $form.Hide() }
})

[System.Windows.Forms.Application]::Run($form)
