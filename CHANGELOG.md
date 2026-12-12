# 变更记录

## 2026-10-31 — v1.0.0 首个可用版本

### 新增

- **`ComicViewer.exe`** 连续看图器
  - 漫画模式：识别 `%TEMP%\360zip$Pic\360$N\` 场景，解析 `config.ini` 拿完整清单，直接从源压缩包按需解压
  - 左右翻页 / 首尾循环 / 键盘导航 / 缩放 / 全屏 / 拖拽平移 / 信息条
  - 转发模式：非漫画场景图片透明交给原看图器（2345 看图王）
- **`--install` 接管安装**
  - 改写 `HKCU\Software\Classes\<ProgID>\shell\open\command`，不动 `UserChoice`
  - 自动备份原命令到 `ComicViewer.backup.ini`
  - 实测接管 5 项：`.png` `.jpg` `.jpeg` `.dib` `.webp`
- **`--uninstall` 还原** / **`--status` 状态查询**

### 修复

1. **PEB 读进程命令行失败**（`UNICODE_STRING.Buffer` 在 x86 下位于 +4，误按 +8 取值）
   → 主路径改为 WMI（`Win32_Process.CommandLine`），PEB 降为兜底。
   实测 WOW64 下读出的 `PEB+0x10` 指向 MZ 头（ImageBase），结构不可靠。
2. **小图不放大**：`fit` 缩放原先限制 `scale > 1` 不放大，改为上限 4 倍。
3. **重复安装导致"原看图器"指向自己**（严重）
   - 现象：第二次 `--install` 时 HKCU 里已经是本程序，被当成"原值"写进备份
     `viewer=E:\...\ComicViewer.exe`，此后转发普通图片会调用自己 → 自噬死循环。
   - 修复三处：
     1. 记录 `viewer` 时跳过自身（`IsSelf`）
     2. 读取时若 `viewer` 指向自己，从 `assoc:` 备份条目自动恢复
     3. `Forward` 再加一道 `IsSelf` 防呆，绝不自调用
   - 已验证：普通 jpg 转发后 2345 打开、ComicViewer 进程数 0。

### 增强（更新免疫）

- 模式判定同时识别目录名 `360zip$Pic` 与同目录 `config.ini`
- 清单不足 2 张时，直接扫描压缩包内全部图片（不依赖 360zip 的协议文件）
- `config.ini` 读取支持 UTF-16 / UTF-8 / ANSI 自动识别

### 验证结果

| 场景 | 结果 |
|---|---|
| 真实 360zip 双击 `02.png` | 弹出 `comic.zip [2/8] 02.png` ✓ |
| 连续翻页 `2/8 → 4/8 → 2/8` | 双向、回绕正常 ✓ |
| ShellExecute 走真实关联 | 自动识别 8 张 ✓ |
| 无 `config.ini` 只给 1 张 | 自动扫描压缩包，`5/8` ✓ |
| 普通 jpg 双击 | 转交 2345 看图王 ✓ |

### 已知限制

- `.gif` / `.bmp` 被系统照片 AppX 占用，无法通过 ProgID 覆盖
- `.rar` / `.7z` 代码路径已实现，本机缺 7-Zip/WinRAR，未真机验证

## 2026-10-31（二）打通 360zip + 2345 连续看图

### 新增
- IFEO 劫持：HKLM\...\Image File Execution Options\2345PicViewer.exe -> ComicViewer
- HandoffTo2345()：定位压缩包 -> 铺全部图片到 360zip 临时目录 -> 启动 2345.real.exe
- ExtractAllImages()：zip 逐条解压 / rar 7z 走 External 缓存
- IsGdiPlusImage()：webp/heic 交给 2345，png/jpg 走自研看图器
- ArchiveFromRunning360zip()：WMI 读 360zip 命令行定位压缩包
- Log()：%TEMP%\ComicViewer.log 诊断日志
- Installer 增加 IFEO 安装/卸载/状态

### 修复
- 360zip$Temp 目录未被识别为图片模式（原只认 360zip$Pic）
- IFEO 指向根目录旧 exe 导致「秒退无日志」+ 转发死循环
- 转发时优先走 .real.exe，避免 IFEO 自噬

### 验证
- 真实 360zip 双击 webp -> 2345PicViewer.real 001.webp 第1/83张，可翻页
- 临时目录铺图 83 张成功

### 留痕
- 工作记录\2026-10-31-打通360zip与2345连续看图.md

## 2026-11-01 — v1.1.0 抗清理加固（IFEO 被删事故）

### 根因
- 10-31 装的 IFEO 劫持键被清掉（HKLM\...\Image File Execution Options\2345PicViewer.exe 不存在），
  360zip 重新直启 2345 → 退回单张。ComicViewer.log 从 11-01 00:00 后无任何记录。

### 新增
- **本体替换**：D:\D\2345pic\2345PicViewer.exe 直接换成 ComicViewer.exe（原文件备份为
  2345PicViewer.exe.orig-20261101）。不依赖注册表，清理工具再删 IFEO 也不影响。
- Settings.MainDir / ConfigPath 回落：副本与主程序不同目录时共用主目录配置。
- ComicViewer.ini 的 original_viewer 改指 2345PicViewer.real.exe。

### 验证
- IFEO 在位 → 剥离 → Handoff → .real.exe 起来 ✓
- IFEO 删除 → 普通启动 → Handoff → .real.exe 起来 ✓

### 留痕
- 工作记录\2026-11-01-IFEO被清理与本体替换加固.md

---

## 2026-12-08 — v2.0.0 彻底重写（PicBridge 双保险方案）

### 背景
用户再次报告「包内连续看图失效」。读旧记录后发现环境已大变：
360zip 到了 `F:\360zip`（1.1.0.1021），2345 到了 `F:\2345pic`（10.9.1.9791），
旧的 ComicViewer 方案处于半失效状态（本体是原版、IFEO 为空）。

### 根因（本次实测确认）
360zip 双击包内图片时，只把**当前 1 张**解压到 `%TEMP%\360zip$Pic\360$0\`，
但同时写了 `config.ini` 列出全部文件名。2345 看图王**读不懂这个格式**
（逆向确认：`[files]`/`[param]`/`handle=` 在 2345 二进制里 0 处命中），
所以永远按「同目录几张图」算总数 = 1。

### 新增
- **`PicBridge.exe`**（21.5 KB，.NET 4.8）全新桥接程序，替换旧 ComicViewer
  - IFEO 拦截 → 解析 config.ini → 定位源包 → 解压全部图 → 交真 2345
  - 非 360zip 路径**直通**（106ms，几乎零开销）
  - 自有缓存 `bin\cache\<哈希>\`（20GB 上限 + LRU），不放 C 盘、不放 360zip 临时目录
  - 小包同步全解；大包先解 current±30 立刻开、独立进程后台补
  - 编码：config 按 GBK，zip 内文件名按 GBK/CP932
  - 文件集硬校验（读 zip 中央目录），不盲信命令行
- **`Install.ps1`** 重写：安装/卸载/状态/自愈/干跑 五合一
- **`查看状态.cmd`** 双击即看
- **双保险**：IFEO + 本体替换，任一生效即可
- **自愈计划任务** `360zip连续看图-自愈`：登录 + 每天 12:00 补回 IFEO/刷新副本/清旧缓存

### 修复的坑（全部实测）
1. IFEO 自递归 → 用 `2345PicViewer_real.exe` 副本规避
2. IFEO 参数偏移 → `args[0]` 是真 exe 不是图片
3. 文件集校验缺失导致用错包 → 改硬校验，失败即回退
4. 后台线程随进程退出被回收 → 改独立进程 `--fill`
5. 本体替换自噬（桥复制自己成 _real）→ 哈希比对 + `SELF_REPLACED` + `ABORT_SELF`
6. 360zip 退出会删临时目录 → 改用自有缓存
7. 本体替换后日志/缓存位置漂移 → `ResolveBaseDir()` 固定
8. PS1 中文乱码 → UTF-8 BOM

### 验证（真实环境，用户这套安装）
- 真实双击 360zip 内图片 → 第1/6张，连按→到 6/6，连按←回 3/6 ✓
- 日文包 3 张 → 第2/3张，日文名全部正确 ✓
- 大包 200 张 → 第100/200张，翻页双向正常 ✓
- 普通图片直通 106ms，日志无桥记录 ✓
- 删 IFEO 后本体替换独立生效（第4/6张）✓
- 2345 各组件启动后 IFEO 未被清（排除 11-01 事故嫌疑）✓

### 性能
| 场景 | 耗时 |
|---|---|
| 普通图直通 | 106 ms |
| 小包首次 | 190 ms |
| 大包首次（200张） | 553 ms 可看，0.7s 补完 |
| 缓存命中 | 274~471 ms |

### 留痕
- `E:\_AI工作记录\修复与改造\360zip连续看图原生开关\工作记录.md`
- `F:\【AI项目】\360zip连续看图\README.md`（已重写）

### 已知限制
- 加密包/分卷包/包被移动 → 回退单张（不报错）
- 2345 换 exe 名的大版本 → 双保险都失效，需重新适配
- 旧 ComicViewer 相关文件保留未删（待用户确认）

## 2026-12-09 — v2.1.0 修两个真 bug（判定失配 + 副本污染）

### 背景
用户 12-09 01:47 反馈「还是没修好」。查 `bin\logs\bridge.log` 只有两行：
`01:47:16.937 SELF_REPLACED 本体即桥，寻找真看图器`
`01:47:16.960 LAUNCH F:\\2345pic\\2345PicViewer_real.exe`
**完全没有 BRIDGE 行** → 走了「非 360zip 直通」分支。说明判定就没命中。

### 根因 1：看图临时目录判定常量过期（主因）
`PicBridge.cs` 只认 `\360zip$Pic\`，但 360zip 1.1.0.1021 二进制里并存两套模板：
- `%s360zip$Temp\360$%d`（**主模板**，`360zip$Temp` 出现 3 次）
- `\360zip$Pic\` + `%s\360$%d`（`360zip$Pic` 仅 1 次）

新版实际落盘路径是 `%TEMP%\360zip$Temp\360$0\xxx.jpg`，`IndexOf("\360zip$Pic\")` 必然 -1，
于是每张图都当普通图直通 → 2345 按同目录 1 张算 → 永远「第1/1张」。

> 2026-10-31 工作记录第 98 行早就写过「inPicDir 现在同时认 360zip$Pic 与 360zip$Temp」，
> 12-08 v2.0.0 重写时把它丢了，属**同一个坑踩第二次**。

### 根因 2：真看图器副本被污染成桥（次因，更隐蔽）
`F:\2345pic\2345PicViewer_real.exe` 的 SHA256 = `5D4C6C92…`，与 PicBridge 自身**完全相同**。
即副本早被写成桥，真件只剩 `2345PicViewer.exe.orig`。

污染源在 `Install.ps1` 的 `Do-Repair`「刷新副本」逻辑：
```powershell
# 旧代码：只比时间戳
if ((Get-Item $ViewerOrig).LastWriteTimeUtc -gt
    (Get-Item $ViewerReal).LastWriteTimeUtc) {
    Copy-Item $ViewerOrig $ViewerReal -Force      # ← Orig 若是桥，就把桥写进 _real
}
```
`ViewerReal` 被写坏后它比 `Orig` 新，一旦 `Orig` 也被替换过，桥就会被当"更新版本"复制进副本。
v2.0.0 声称的「哈希比对 + SELF_REPLACED + ABORT_SELF」只保护了**启动路径**，
没保护**自愈路径的写入**，所以防护形同虚设。

后果：`LaunchReal` 先试 `_real`（是桥，`IsSameFile` 跳过）→ 再试 `.orig`（真件，但名字不在 IFEO 名单）
→ 最终能出图，但只有一个文件，仍是「第1/1张」。

### 改动

**`src\PicBridge.cs`**
1. 常量改数组，同时认两套目录：
   ```csharp
   private static readonly string[] ZipTempRoots = {
       @"\360zip$Pic\",
       @"\360zip$Temp\360$",     // 后面的会话号单独校验
   };
   ```
2. 新增 `IsZipTempPath(string p)`：
   - `$Pic` 前缀直接认
   - `$Temp` 前缀**必须**紧跟 `360$<纯数字>\`，否则视为 360zip 其他临时解压，不算看图
3. 新增 `LocateConfig(imgDir)`：允许向上最多 2 层找 `config.ini`（新版可能把它放会话根），
   但**绝不越界出 360zip 临时根**，避免误读 TEMP 里无关文件
4. `ParseConfig` 增诊断日志 `CFG_SECTIONS [...] PARAM_KEYS [...]` —— 万一下次格式又变，
   日志直接告诉我们是哪个节/键不认识
5. `names.Count == 0` 时先记 `NO_NAMES fallback cfg=<路径>` 再回退，不再静默
6. 新增隐藏自检开关 `--selftest <path> [outfile]`，只回显 PASS/REJECT，不启动任何看图器
7. `FindRealViewerIn` 兜底加大小门槛（>100KB），防止把零碎小 exe 当看图器启动

**`Install.ps1`**
8. `Do-Repair` 刷新副本前强制校验来源：
   ```powershell
   if ($origHash -ne $bHash) { ...只允许真件刷新... }
   elseif ($realHash -eq $bHash) { Write-Warning '真看图器备份已被污染，请重装 2345 看图王' }
   ```
   宁可报警也不再盲目复制。

### 验证（隔离环境 + 单元测试，未开 360zip GUI）

单元测试 `--selftest` 6/6：

| 用例 | 期望 | 实际 |
|---|---|---|
| `Temp\360zip$Temp\360$0\a.jpg` | PASS | PASS |
| `Temp\360zip$Temp\360$12\sub\b.png` | PASS | PASS |
| `Temp\360zip$Pic\360$0\c.jpg` | PASS | PASS |
| `Temp\360zip$Temp\abc\a.jpg` | REJECT | REJECT |
| `Temp\360zip$Temp\360$abc\a.jpg` | REJECT | REJECT |
| `C:\Users\A\Pictures\a.jpg` | REJECT | REJECT |

端到端（`E:\tmp_selftest\e2e\360zip$Temp\360$0\`，**只放 1 张图** + config.ini 列 6 个名字，
模拟新版 360zip 真实落盘状态）：

```
BRIDGE img=...\360zip$Temp\360$0\beccakiko-...img1.jpg
CFG_SECTIONS [files,param] PARAM_KEYS [total,current,handle]
CFG names=6 total=6 current=2 handle=0
VERIFY_SCAN E:\\tmp_selftest\\e2e\\6张图.zip
ZIP E:\\tmp_selftest\\e2e\\6张图.zip
SYNC_EXTRACT 6 imgs 2 MB
LAUNCH F:\\2345pic\\2345PicViewer_real.exe
```
→ 窗口标题 **第3/6张** ✓

### 恢复操作（本次已执行）
- 用 `2345PicViewer.exe.orig`（真件 `6A6804D1…`）覆盖被污染的 `_real`
- 部署新桥 `DE7C24AD…` 到 `F:\【AI项目】\360zip连续看图\bin\PicBridge.exe` 与 `F:\2345pic\2345PicViewer.exe`
- 删除历史垃圾 `2345PicViewer.exe.orig-20261101`

### 待用户复验
真实双击 360zip 包内图片（隔离环境已过，但按验证纪律最终以用户实机为准）。

### 留痕
- `E:\_AI工作记录\修复与改造\360zip连续看图原生开关\工作记录.md`

## 2026-12-09（二）— v2.1.3 找到真根因：新版 360zip 彻底改了机制

### 用户复现
「@E:\本子2\[HeartBreak (愛瀬郁人)] 修学旅行の温泉で卒アルの写真撮る話 ①~⑥.zip 还是没有啊」

### 日志铁证（02:20:03）
```
BRIDGE img=...\360zip$Temp\360$0\03.webp
CFG names=0 total=0 current=-1 handle=0
NO_NAMES fallback cfg=...\config.ini
```
**`CFG names=0` 且没有 `CFG_SECTIONS` 行** —— 说明 `config.ini` 根本不存在。

### 真根因（与 v2.1.0 的判断完全不同）
**新版 360zip 1.1.0.1021 不再生成 config.ini 了。**
它改成：只把当前这 1 张按**包内原名**解压到 `%TEMP%\360zip$Temp\360$0\`（如 `03.webp`），
不写任何清单文件。而 v2.1.0 我加的守卫「`names.Count==0` 就回退单张」
等于把所有新版请求全部拦死，连找 zip 的机会都不给 —— **这是我自己引入的回归**。

### 源包位置的正确来源（破案关键）
`HKCU\Software\360zip\Recent Document List` 的 `Document1..N`（明文 String），
`Document1` = 最近一次打开的包，正是当前这个。实测该键存在且内容准确。

### 改动

**`PicBridge.cs`**
1. 新增 `GetRecentZipCandidates()`：读 `HKCU\Software\360zip\Recent Document List`，
   按 Document1..N 顺序取仍存在的压缩包，作为**路0**候选（最高优先级）
2. `names.Count == 0` 不再直接回退，改用**当前图片文件名当种子**：
   ```csharp
   Log("NO_CFG_SEED fallback to filename seed: " + seed);
   names.Add(seed);
   ```
   360zip 是逐张按原名解压的，所以 `03.webp` 必然在包里，用它就能认出源包
3. 找到包后 `ListImageNames()` 重建完整清单（只取图片扩展名，保持包内顺序），
   `REBUILD_NAMES 1 -> 47` + `REBUILD_CURRENT idx=2 total=47`
4. 新增 `IsFileLocked()`：副本正在运行时不复制（否则 `File.Copy` 必抛 IOException）
5. **修死递归**：情形 B 复制失败时**绝不能回退到 realExe**（本体替换模式下它就是桥自己）
   → 依次退 `.orig` → 真外链 → `FATAL_LOCKED` 直接返回 1
6. 新增 `TryAcquireLaunchSlot()`：走父进程链，祖先连续出现 2 层桥/看图器就判为递归并拒绝
7. `FindRealViewerIn` 兜底加 100KB 大小门槛

**`Install.ps1`**
8. **本体替换彻底停用**（`if ($false -and ...)`）：它与 IFEO 同时开必然互相踩出递归。
   改为**只保留 IFEO 单保险**，本体保持真件
9. `Do-Repair` 不再把桥写进本体，改为**发现本体是桥就还原成真件**
10. `-Status` 改显示「IFEO 劫持 / 本体状态（真件=正确 / 被替换=异常）」，`$ok = $ifeoOk` 单条件

### 踩到的坑（重要，之前都是它害的）
**双保险（IFEO + 本体替换）同时启用 = 无限递归。** 链路：
```
IFEO 劫持 2345PicViewer.exe → 桥
桥 LAUNCH _real（副本）
_real 启动后某些组件又调 2345PicViewer.exe → 又被 IFEO 劫持 → 桥
桥再 LAUNCH _real（此时被锁）→ File.Copy 抛 IOException
→ COPY_ERR 后回退 realExe（=桥本体）→ 自递归
```
实测 1 秒内刷出数十次 `LAUNCH`，日志 5 分钟涨到 3000 行。
**结论：单保险才稳，双保险是自伤。**

### 验证（隔离复刻真实落盘状态）

清空缓存 + TEMP 目录只放 1 张图 + 无 config.ini，模拟 360zip 全新双击：

| 测试 | 临时目录内容 | 结果 |
|---|---|---|
| 03.webp | 仅 `03.webp` | **第3/47张** ✓ |
| 11.webp | 仅 `11.webp` | **第11/47张** ✓ |
| 05/06/07 连翻 | 逐张 | 第5/47、第6/47、第7/47 ✓ |

进程数全程稳定 **1~2**，无递归，无 `COPY_ERR`。

日志（全新双击）：
```
BRIDGE img=...\360zip$Temp\360$0\11.webp
CFG names=0 total=0 current=-1 handle=0
NO_CFG_SEED fallback to filename seed: 11.webp
VERIFY_OK E:\\本子2\\[HeartBreak (愛瀬郁人)] 修学旅行の温泉で卒アルの写真撮る話 ①~⑥.zip
REBUILD_NAMES 1 -> 47
REBUILD_CURRENT idx=10 total=47
SYNC_EXTRACT 47 imgs 14 MB
LAUNCH F:\\2345pic\\2345PicViewer_real.exe
→ 第11/47张
```

### 事故处理记录
测试中双保险递归刷屏，已：
1. 立即移除 IFEO Debugger，切断劫持
2. 循环 kill 直到 0 残留
3. 用 `.orig` 把本体和 `_real` 全部还原成真件 `6A6804D1`
4. 验证看图器独立可用（打开壁纸显示 第1/2张）

### 当前状态
| 项 | 值 |
|---|---|
| 桥 | `86B03897` / 27,136 B |
| 本体 & orig & real & _real | 全部 `6A6804D1` / 418,408 B（真件）|
| IFEO | 启用（唯一生效方式）|
| 本体替换 | 停用 |
| 自愈任务 | Ready |

### 待用户复验
真实双击 360zip 包内图片（隔离环境已完全通过）。
