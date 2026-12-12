# 360zip 连续看图 · 安装 / 卸载 / 状态 / 自愈
#
#  安装（需管理员）:
#    powershell -ExecutionPolicy Bypass -File Install.ps1
#  卸载（需管理员）:
#    powershell -ExecutionPolicy Bypass -File Install.ps1 -Uninstall
#  查看状态:
#    powershell -ExecutionPolicy Bypass -File Install.ps1 -Status
#  干跑（不改任何东西）:
#    powershell -ExecutionPolicy Bypass -File Install.ps1 -DryRun
#
# 双保险设计：
#   保险1 = IFEO 注册表劫持（可被系统清理）
#   保险2 = 本体替换（把 2345PicViewer.exe 换成桥）
#   任一生效即可工作；两者都在最稳。
[CmdletBinding()]
param(
    [switch]$Uninstall,
    [switch]$Status,
    [switch]$Repair,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

# ---------- 常量 ----------
$AppDir    = 'F:\【AI项目】\360zip连续看图'
$BridgeExe = Join-Path $AppDir 'bin\PicBridge.exe'
$CacheDir  = Join-Path $AppDir 'bin\cache'
$BackupDir = Join-Path $AppDir 'backup'

$ViewerDir  = 'F:\2345pic'
$ViewerExe  = Join-Path $ViewerDir '2345PicViewer.exe'
$ViewerOrig = Join-Path $ViewerDir '2345PicViewer.exe.orig'
$ViewerReal = Join-Path $ViewerDir '2345PicViewer_real.exe'

$IFEOPath = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\2345PicViewer.exe'
$TaskName = '360zip连续看图-自愈'

# ---------- 工具 ----------
function Test-Admin {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        (New-Object Security.Principal.WindowsPrincipal $id).IsInRole(
            [Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { $false }
}

function Get-FileHashSafe([string]$p) {
    if (-not (Test-Path $p)) { return $null }
    try { (Get-FileHash $p -Algorithm SHA256 -EA Stop).Hash } catch { $null }
}

function Get-CurrentIFEO {
    if (-not (Test-Path $IFEOPath)) { return $null }
    (Get-ItemProperty $IFEOPath -EA SilentlyContinue).Debugger
}

function Test-IFEOInstalled {
    $d = Get-CurrentIFEO
    ($d -and $d -like '*PicBridge.exe*')
}

function Test-BodyReplaced {
    $a = Get-FileHashSafe $ViewerExe
    $b = Get-FileHashSafe $BridgeExe
    ($a -and $b -and ($a -eq $b))
}

# ---------- 状态 ----------
function Show-Status {
    Write-Host ''
    Write-Host '===== 360zip 连续看图 · 当前状态 =====' -ForegroundColor Cyan

    $ifeoOk = Test-IFEOInstalled
    $bodyOk = -not (Test-BodyReplaced)   # 本体是真件才正常
    $ok     = $ifeoOk

    Write-Host ('  桥接程序     : {0}  {1}' -f $BridgeExe,
        $(if (Test-Path $BridgeExe) { '[存在]' } else { '[缺失!]' }))
    Write-Host ('  看图器本体   : {0}' -f $(if (Test-Path $ViewerExe) { '[存在]' } else { '[缺失!]' }))
    Write-Host ('  看图器副本   : {0}' -f $(if (Test-Path $ViewerReal) { '[已建]' } else { '[未建]' }))
    Write-Host ('  原版备份     : {0}' -f $(if (Test-Path $ViewerOrig) { '[已备份]' } else { '[无]' }))

    Write-Host ''
    Write-Host '  ---- 生效方式 ----' -ForegroundColor DarkGray
    Write-Host ('  IFEO 劫持    : {0}' -f $(if ($ifeoOk) { '启用中' } else { '未启用' })) `
        -ForegroundColor $(if ($ifeoOk) { 'Green' } else { 'DarkGray' })
    Write-Host ('  本体状态     : {0}' -f $(if ($bodyOk) { '真件(正确)' } else { '被替换(异常)' })) `
        -ForegroundColor $(if ($bodyOk) { 'Green' } else { 'Red' })

    Write-Host ''
    if ($ok) {
        Write-Host '  >>> 连续看图已启用（任一生效即可）' -ForegroundColor Green
    } else {
        Write-Host '  >>> 未启用：双击包内图仍是「第1/1张」' -ForegroundColor Yellow
    }

    $t = Get-ScheduledTask -TaskName $TaskName -EA SilentlyContinue
    Write-Host ('  自愈任务     : {0}' -f $(if ($t) { $t.State } else { '未创建' }))

    if (Test-Path $CacheDir) {
        $sz  = (Get-ChildItem $CacheDir -Recurse -File -EA SilentlyContinue |
                Measure-Object Length -Sum).Sum
        $cnt = (Get-ChildItem $CacheDir -Directory -EA SilentlyContinue |
                Measure-Object).Count
        if (-not $sz) { $sz = 0 }
        Write-Host ('  缓存         : {0} 个包 / {1:N1} GB' -f $cnt, ($sz / 1GB))
    }

    $log = Join-Path $AppDir 'bin\logs\bridge.log'
    if (Test-Path $log) {
        Write-Host ''
        Write-Host '  最近日志:' -ForegroundColor DarkGray
        Get-Content $log -Tail 5 -Encoding UTF8 -EA SilentlyContinue |
            ForEach-Object { Write-Host ('    ' + $_) -ForegroundColor DarkGray }
    }
    Write-Host ''
}

# ---------- 安装 ----------
function Do-Install {
    if (-not (Test-Admin)) { throw '需要管理员权限（要写 HKLM 和 2345 安装目录）' }
    if (-not (Test-Path $BridgeExe)) { throw "桥接程序不存在: $BridgeExe" }
    if (-not (Test-Path $ViewerExe)) {
        Write-Host ('  跳过本体替换：找不到 ' + $ViewerExe) -ForegroundColor Yellow
    }

    Write-Host ''
    Write-Host '===== 安装 360zip 连续看图 =====' -ForegroundColor Cyan

    # --- 备份 ---
    New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $old = Get-CurrentIFEO
    if ($old) {
        @{ Path = $IFEOPath; Debugger = $old; Time = $stamp } |
            ConvertTo-Json |
            Set-Content (Join-Path $BackupDir "ifeo-$stamp.json") -Encoding UTF8
        Write-Host ('  已备份旧 IFEO: ' + $old)
    }

    # --- 保险1: IFEO ---
    Write-Host ''
    Write-Host '  [保险1] IFEO 注册表劫持' -ForegroundColor Cyan
    if ($DryRun) {
        Write-Host ('    [DryRun] 将写入 Debugger = ' + $BridgeExe) -ForegroundColor Yellow
    } else {
        # 先确认桥能跑起来，避免死链
        $probe = Join-Path $BackupDir 'probe.jpg'
        if (-not (Test-Path $probe)) {
            try {
                Add-Type -AssemblyName System.Drawing
                $bmp = New-Object System.Drawing.Bitmap 60, 40
                $bmp.Save($probe, [System.Drawing.Imaging.ImageFormat]::Jpeg)
                $bmp.Dispose()
            } catch { }
        }
        $p = Start-Process $BridgeExe -ArgumentList "`"$ViewerReal`" `"$probe`"" `
            -PassThru -EA SilentlyContinue
        Start-Sleep -Milliseconds 1200
        Get-Process 2345PicViewer_real -EA SilentlyContinue |
            Stop-Process -Force -EA SilentlyContinue

        New-Item -Path $IFEOPath -Force | Out-Null
        Set-ItemProperty -Path $IFEOPath -Name Debugger -Value "`"$BridgeExe`""
        Write-Host '    已写入 IFEO' -ForegroundColor Green
    }

    # --- 保险2: 本体替换（默认关闭）---
    # 2026-12-09 实测结论：本体替换与 IFEO 同时启用会互相踩，形成无限递归。
    # 只保留 IFEO 单保险，本体保持真件。
    Write-Host ''
    Write-Host '  [保险2] 本体替换（已停用，仅保留 IFEO）' -ForegroundColor DarkGray
    if ($false -and (Test-Path $ViewerExe)) {
        $vHash = Get-FileHashSafe $ViewerExe
        $bHash = Get-FileHashSafe $BridgeExe
        if ($vHash -eq $bHash) {
            Write-Host '    本体已是桥，跳过' -ForegroundColor DarkGray
        } elseif ($DryRun) {
            Write-Host ('    [DryRun] 将把 ' + $ViewerExe + ' 换成桥') -ForegroundColor Yellow
            Write-Host ('    [DryRun] 原版备份到 ' + $ViewerOrig) -ForegroundColor Yellow
        } else {
            # 备份原版（只在原版还没被替换过时备份）
            if (-not (Test-Path $ViewerOrig)) {
                Copy-Item $ViewerExe $ViewerOrig -Force
                Write-Host ('    已备份原版 -> ' + $ViewerOrig) -ForegroundColor Green
            } elseif ((Get-FileHashSafe $ViewerOrig) -ne $bHash) {
                Write-Host '    原版备份已存在' -ForegroundColor DarkGray
            }
            # 确保真看图器副本存在
            if (-not (Test-Path $ViewerReal) -or (Get-FileHashSafe $ViewerReal) -eq $bHash) {
                Copy-Item $ViewerOrig $ViewerReal -Force
                Write-Host ('    已建真看图器副本 -> ' + $ViewerReal) -ForegroundColor Green
            }
            Copy-Item $BridgeExe $ViewerExe -Force
            Write-Host '    本体已替换为桥' -ForegroundColor Green
        }
    }

    # --- 自愈任务 ---
    Write-Host ''
    Write-Host '  [自愈] 计划任务' -ForegroundColor Cyan
    $self = $MyInvocation.MyCommand.Path
    if (-not $self) { $self = Join-Path $AppDir 'Install.ps1' }
    if ($DryRun) {
        Write-Host ('    [DryRun] 将创建任务 ' + $TaskName) -ForegroundColor Yellow
    } else {
        # 2026-12-10：改用 wscript 静默启动器（避免 Windows Terminal 接管后残留空窗）
        # 详见 E:\_AI工作记录\排障与评估\开机PowerShell盘符报错\工作记录-2026-12-10.md
        $launcher = Join-Path $AppDir '_quiet-launch.vbs'
        if (Test-Path $launcher) {
            $action = New-ScheduledTaskAction -Execute 'wscript.exe' `
                -Argument ('//nologo "' + $launcher + '"')
        } else {
            Write-Host '    ! 缺少 _quiet-launch.vbs，回退旧版 powershell 动作（开机可能弹空窗）' -ForegroundColor Yellow
            $action = New-ScheduledTaskAction -Execute 'powershell.exe' `
                -Argument ('-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' +
                           $self + '" -Repair')
        }
        $trig1 = New-ScheduledTaskTrigger -AtLogOn
        try { $trig1.Delay = 'PT45S' } catch { }
        $trig2 = New-ScheduledTaskTrigger -Daily -At '12:00'
        $princ = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" `
            -RunLevel Highest -LogonType Interactive
        $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries `
            -DontStopIfGoingOnBatteries -StartWhenAvailable `
            -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -EA SilentlyContinue
        Register-ScheduledTask -TaskName $TaskName -Action $action `
            -Trigger @($trig1, $trig2) -Principal $princ -Settings $set `
            -Description '自动修复 360zip 连续看图（补回 IFEO / 刷新副本 / 清旧缓存）' |
            Out-Null
        Write-Host ('    已创建任务: ' + $TaskName) -ForegroundColor Green
    }

    Write-Host ''
    Write-Host '安装完成。' -ForegroundColor Green
    Write-Host '测试：用 360zip 打开含多张图的压缩包，双击任一图片，' -ForegroundColor Gray
    Write-Host '      标题应显示「第N/M张」，M = 包内图片总数。' -ForegroundColor Gray
}

# ---------- 自愈 ----------
function Do-Repair {
    if (-not (Test-Admin)) { return }   # 静默失败，任务计划里不弹错
    if (-not (Test-Path $BridgeExe)) { return }

    $bHash = Get-FileHashSafe $BridgeExe

    # 补 IFEO
    if (-not (Test-IFEOInstalled)) {
        try {
            New-Item -Path $IFEOPath -Force | Out-Null
            Set-ItemProperty -Path $IFEOPath -Name Debugger -Value "`"$BridgeExe`""
        } catch { }
    }

    # 补本体：已停用（本体替换会与 IFEO 互相踩出无限递归，2026-12-09 实测）
    # 这里只保证本体是**真件**，绝不再把桥写进去。
    if (Test-Path $ViewerExe) {
        $vHash = Get-FileHashSafe $ViewerExe
        if ($vHash -eq $bHash -and (Test-Path $ViewerOrig)) {
            try {
                Copy-Item $ViewerOrig $ViewerExe -Force
                Write-Host '    已把本体还原成真看图器' -ForegroundColor Green
            } catch { }
        }
    }

    # 刷新副本（2345 升级后）
    # 铁律：来源必须是"非桥"的真件，绝不能仅凭时间戳判定 ——
    # 2026-12-09 实测污染根因：ViewerOrig 被写成桥后，它比 _real 新，
    # 旧逻辑把桥复制进 _real，导致真看图器彻底丢失、只剩 _orig 能开单张。
    if ((Test-Path $ViewerOrig) -and (Test-Path $ViewerReal)) {
        try {
            $origHash = Get-FileHashSafe $ViewerOrig
            $realHash = Get-FileHashSafe $ViewerReal
            if ($origHash -ne $bHash) {
                # 只允许用真件刷新，且仅当副本确实比真件旧
                if ((Get-Item $ViewerOrig).LastWriteTimeUtc -gt
                    (Get-Item $ViewerReal).LastWriteTimeUtc) {
                    Copy-Item $ViewerOrig $ViewerReal -Force
                }
            } elseif ($realHash -eq $bHash) {
                # 最坏情况：备份和副本都是桥 = 真件已丢失，只能报错不可瞎猜
                Write-Warning '  真看图器备份已被污染（orig 与 _real 均为桥），请重装 2345 看图王'
            }
        } catch { }
    }

    # 清 24h 前旧缓存
    if (Test-Path $CacheDir) {
        Get-ChildItem $CacheDir -Directory -EA SilentlyContinue |
            Where-Object { $_.LastAccessTime -lt (Get-Date).AddHours(-24) } |
            ForEach-Object { Remove-Item $_.FullName -Recurse -Force -EA SilentlyContinue }
    }
}

# ---------- 卸载 ----------
function Do-Uninstall {
    if (-not (Test-Admin)) { throw '需要管理员权限' }
    Write-Host ''
    Write-Host '===== 卸载 =====' -ForegroundColor Yellow

    # 移除 IFEO
    if (Test-Path $IFEOPath) {
        if ($DryRun) { Write-Host '  [DryRun] 将删除 IFEO' -ForegroundColor Yellow }
        else {
            Remove-Item $IFEOPath -Recurse -Force
            Write-Host '  已删除 IFEO' -ForegroundColor Green
        }
    }

    # 还原本体
    $bHash = Get-FileHashSafe $BridgeExe
    if ((Test-Path $ViewerExe) -and ((Get-FileHashSafe $ViewerExe) -eq $bHash)) {
        if ($DryRun) { Write-Host ('  [DryRun] 将从 ' + $ViewerOrig + ' 还原本体') -ForegroundColor Yellow }
        else {
            if (Test-Path $ViewerOrig) {
                Copy-Item $ViewerOrig $ViewerExe -Force
                Write-Host '  已从 .orig 还原看图器本体' -ForegroundColor Green
            } elseif (Test-Path $ViewerReal) {
                Copy-Item $ViewerReal $ViewerExe -Force
                Write-Host '  已从 _real 副本还原看图器本体' -ForegroundColor Green
            } else {
                Write-Host '  ! 找不到原版备份，本体仍是桥' -ForegroundColor Red
            }
        }
    }

    # 删副本
    if (Test-Path $ViewerReal) {
        if (-not $DryRun) {
            Remove-Item $ViewerReal -Force
            Write-Host '  已删除看图器副本' -ForegroundColor Green
        }
    }

    # 删任务
    if (Get-ScheduledTask -TaskName $TaskName -EA SilentlyContinue) {
        if ($DryRun) { Write-Host '  [DryRun] 将删除自愈任务' -ForegroundColor Yellow }
        else {
            Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -EA SilentlyContinue
            Write-Host '  已删除自愈任务' -ForegroundColor Green
        }
    }

    Write-Host ''
    Write-Host '已恢复原状：双击 360zip 包内图片回到「第1/1张」。' -ForegroundColor Green
    Write-Host ('缓存与日志保留在 ' + (Join-Path $AppDir 'bin') + '（可手动删整个文件夹）') -ForegroundColor Gray
}

# ---------- 主流程 ----------
if ($Status)    { Show-Status;    return }
if ($Uninstall) { Do-Uninstall;   return }
if ($Repair)    { Do-Repair;      return }
Do-Install
Show-Status
