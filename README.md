# 极光开机动画 AuroraBootAnim

**4 套自制开机动画 + 可回滚模块 + 预览视频 + 预览 APK + 临时 root/软重启即时预览通道。**
全部帧由 `tools/gen_frames.py` 用 Python 确定性绘制（相位只依赖帧序号，无随机源），
无外部素材、无联网、无恶意代码。PNG 编码字节随 Pillow 版本略有差异，发布以 CI 的
`SHA256SUMS.txt` 为准。

## ⚠️ 刷哪个文件（先看这里）

| 文件 | 能不能刷 |
|---|---|
| **`FLASH-THIS-AuroraBootAnim-v1.4.1.zip`** | ✅ **唯一可刷**，且**不要解压** |
| `NOT-A-MODULE-*-bundle.zip` | ❌ 取文件用的全集包 |
| `NOT-A-MODULE-bootanimation-*.zip` | ❌ 动画素材，不是模块 |
| `AuroraBootAnim-v1.4.1-preview.mp4` / `.apk` | ❌ 视频与预览器 |
| 解压后得到的文件夹 | ❌ KSU 不支持文件夹 |

在管理器里点 ⊕ → 从本地安装 → **直接选 `FLASH-THIS-...zip` 这个文件**，重启生效。
自检：`sh verify_module.sh <zip>` 会按官方规范逐项告诉你能不能刷。

### 「Error: specified file not found in archive」根因

ksud 的 `_install_module` 第一步就按**精确名字**从 ZIP 根目录取 `module.prop`，
取不到即报这个错并 `Error code: 1`。 官方 issue 里维护者的回复也是「该模块不符合规范，
缺少必要的描述文件以及脚本」。 所以：**被刷的一定不是合规模块 zip**——
最常见是解压后选了文件夹、选了 `presets/` 里的动画包，或选了「全集包」。

KernelSU 官方模块规范：根目录 `module.prop`（六个必需字段、每个键只出现一次、
LF、Java properties 语法）、`id` 匹配 `^[a-zA-Z][a-zA-Z0-9._-]+$`、
`versionCode` 十进制整数 1..2147483647、ZIP ≤100 MiB / ≤20000 条目、
条目路径无绝对路径 / `..` / 反斜杠、不用加密、只用 KernelSU 能解压的压缩方式
（stored / deflate / deflate64 / LZMA / XZ）、无重复解压路径。 
`system/` 挂载在 KSU 3.x 需要 metamodule；模块不支持在自定义 Recovery 中安装。 

本仓库 `tools/pack_module.py` 的 `selfcheck()` 与 `check_safety.py` 按上述规则逐项断言，
并额外保证包内 `HOW_TO_FLASH.txt` 存在、四套预设**不含** `module.prop`（不会被误刷）。

## 交付物

| 文件 | 说明 |
|---|---|
| `AuroraBootAnim-v1.4.1-preview.mp4` | 预览视频：H.264 / 360×800 / 30fps / 13.3s，四套连播带转场，无声 |
| `FLASH-THIS-AuroraBootAnim-v1.4.1.zip` | 唯一刷入包（KSU/APatch 规范） |
| `AuroraBootAnim-v1.4.1-preview.apk` | 手机上实时预览 + 临时 root 即时预览控制，零权限零联网 |
| `NOT-A-MODULE-*-bundle.zip` | 其余文件合集（4 套动画包、脚本、说明；≤100MB 可进 raw 备用通道） |
| `MAGISK-ONLY-AuroraBootAnim-v1.4.1.zip` | Magisk / APatch 专用兼容包，单独发；KSU 管理器**不要刷它** |
| `aurora-preview.sh` | 独立临时 root 脚本，不刷模块也能软重启后播放 |
| `verify_module.sh` | 刷入前官方规范自检 |
| `update.json` | 管理器「更新」按钮的检查入口（`module.prop` 的 `updateJson` 指向它） |

模块内置 `actionIcon=icons/action.png` / `webuiIcon=icons/webui.png` 两个纯代码生成的按钮图标。

## 动画规格（v1.4.1 炫酷重做）

- `360 800 30`，`p 1 0 part0` 进场 36 帧 + `p 0 0 part1` **无缝循环 60 帧** = 96 帧 / 套
- 相位只用 2π 整数倍周期函数 ⇒ 循环首尾严格连续；进场 easeOutCubic + 能量汇聚 + 光爆
- 分层渲染：numpy 径向辉光底 → 低分辨率光效层（放大+模糊）→ 全分辨率 HUD 细线层 → 逐字符字距标题
- 四套共用电影级管线：同心冲击波、52 粒子能量流与拖尾、变形镜头炫光、高亮核心、
  36 刻度环、扫描进度弧、四角角标、底部进度条与刻度
- 母题：`aurora` 双螺旋能量流 / 六边晶核；`abyss` 心跳破碎环 / 血月裂隙 / 心电波形；
  `minimal` 24 道射线星爆 / 同心环 / 扫描光带；`nebula` 三条对数螺旋臂 / 涡旋吸积环 / 46 星团闪烁
- v1.4.1 提亮：底色抬升、暗角收浅、中心辉光加强、模糊半径 1.15→0.95
- PNG 为 **RGB 24 位**、帧名 `00000.png` 连续、尺寸与 desc.txt 一致
- zip 全部 **ZIP_STORED**、desc.txt 为 LF、FPS 30（社区上限）；单套 11~12.5MB

## 模块原生能力（对齐管理器里的「执行 / 打开 / 更新」）

官方 `module.prop` 支持 `updateJson`、`action.sh`、`webroot/index.html` 与模块脚本，
且**模块脚本无需 metamodule 即可工作**。 本版把这些能力全部做进模块：

| 入口 | 做什么 |
|---|---|
| `<> 打开`（WebUI） | 四套动画卡片任选：**设为开机动画 / 立即预览 / 软重启并播放**；下拉自定义「▶执行」动作（15 种）、立即执行一次、预览时长 3/5/8/12 秒、守护三档、刷新状态、校验、还原、一键诊断。用官方 `ksu.exec` 调本模块脚本，纯本地无联网 |
| `▶ 执行`（action.sh） | 默认轮换到下一套并预览 5 秒（aurora→abyss→minimal→nebula→aurora）。WebUI 下拉或 `/data/adb/aurora_bootanim/action.conf` 的 `ACTION=` 可固定动作：`cycle` / `apply:abyss` / `preview:nebula:8` / `softboot:nebula` / `status` / `diag` |
| `更新`（updateJson） | `update.json` 给出 versionCode 与唯一可刷包直链，管理器自动比对并显示更新 |
| `service.sh` | 开机阶段设置 `debug.bootanimation.path` 作兜底；双信号（zygote pid 变化 / 服务状态恢复）监听软重启并自动播一次（每 3 秒一次 `getprop`，25s 冷却防重复） |
| `boot-completed.sh` | 官方标准开机完成钩子：补一次属性对齐并写 `boot.state` |
| WebUI「一键诊断」 | 走 `bin/diag.sh`，一次列全挂载、调试属性、zygote、pid、metamodule、守护心跳、开机完成钩子与判定结论；终端也能直接 `sh bin/diag.sh` |

## 软重启还是原厂动画：真因与修复

**第一屏的 iQOO 字样是厂商 bootloader / splash 分区画面，任何模块都改不了**；
本模块只换第二屏 `bootanimation`。之前"还是原来的动画"是两条原因叠加：

1. KSU 3.x 的 `system/` 挂载依赖 metamodule，没装或 `/system/media` 是软链时
   systemless 覆盖不生效 → 本版 `service.sh` 用官方允许的脚本通道设置
   `debug.bootanimation.path` 指向模块内预设，**不依赖挂载也能生效**。
2. 软重启（`ctl.restart zygote`）不重走开机流程，`bootanim` 服务不会自动拉起 →
   守护用双信号（zygote pid 变化 / `init.svc.zygote` 恢复）检测后手动 `ctl.start bootanim` 播一次（25s 冷却防重复）；
   也可在 WebUI 点「软重启并播放」或执行 `bin/softboot.sh`（一次性后台任务）。

AOSP 标准调试通道 `debug.bootanimation.path` + `ctl.start bootanim` +
`service.bootanim.exit` 只需**一次性临时 root**，不刷模块、不改系统分区、不硬重启。

```sh
sh /data/adb/modules/aurora_bootanim/bin/preview.sh aurora 5
sh /data/adb/modules/aurora_bootanim/bin/preview.sh --softreboot minimal 5
sh /data/adb/modules/aurora_bootanim/bin/preview.sh --status
sh aurora-preview.sh /sdcard/Download/bootanimation-aurora.zip 5   # 未刷模块也可
sh /data/adb/modules/aurora_bootanim/bin/softboot.sh nebula      # 软重启并播放
```

模块切换：`sh /data/adb/modules/aurora_bootanim/bin/bootanim.sh apply abyss`（重启生效），
另有 `status` / `verify` / `revert` / `preview`。配置在
`/data/adb/aurora_bootanim/bootanim.conf`，原动画备份在 `.../backup/`。

## v1.4.1 完善点

- **修了备用通道同步失败**：全集包原来 117MB，超过 GitHub 仓库单文件 100MB 上限，push 被拒。
  现在 Magisk 兼容包独立成 `MAGISK-ONLY-*.zip`，全集包降到 ~54MB；同步工作流另加
  「>95MB 资产只留 Release、不进 raw 通道」的兜底与 `RAW_CHANNEL.txt` 说明。
- **预览 APK 补齐第四套**：v1.4.0 加了 `nebula` 动画但 APK 仍是 3 套，现为 4 套（含星云涡旋
  螺旋臂 / 吸积环 / 46 星团），修正了帧数文案，状态查看加守护心跳。
- **一键诊断抽成 `bin/diag.sh`**：WebUI 的长内联命令改为调用模块脚本，终端可直接跑，
  诊断项补上 `boot.state`、当前 `ACTION=` 与两条通道判定。
- **执行动作可自定义**：WebUI 下拉 15 种动作 + 「立即执行一次」；预览时长可选 3/5/8/12 秒。
- 修 `verify_module.sh` 的 `$'\r'` bash 写法（Android sh 下不稳），改 POSIX `tr -cd`；
  `action.sh` 的错误补上 nebula 并新增 `diag` 动作；门禁与 CI 加了全部新能力的断言。

## 构建

```bash
python3 -m pip install pillow numpy
bash build.sh     # 需要 Android SDK build-tools 34 + platforms/android-34 + ffmpeg
```

## 边界与故障恢复

- **只替换第二屏开机动画**，第一屏 splash 不动；不刷 boot、不改系统分区。
- KSU 3.x 的 `system/` 挂载依赖 metamodule（社区推荐 Hybrid Mount）；
  `/system/media` 在部分机型是 `/product/media` 软链，覆盖不到就「没效果」——
  **本版已由 `service.sh` 调试属性通道兜底**，临时 root 即时预览也不依赖挂载。
- vivo/OriginOS、新版 HyperOS/ColorOS 有系统校验，可能把替换还原或卡开机。
- **OTA 升级前先卸载本模块**；卡开机时进 KSU/Magisk 安全模式或
  `adb shell su -c 'touch /data/adb/modules/aurora_bootanim/disable'` 后重启卸载。
- 守护三档：`SOFTBOOT_GUARD=1` 常驻（默认）/ `2` 限时 10 分钟 / `0` 关闭；心跳写 `guard.state`。
- 未在真机验证刷入、挂载、软重启与开机播放效果；SHA-256 只证明与本次 CI 构建一致。
