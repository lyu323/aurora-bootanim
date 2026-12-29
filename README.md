# 极光开机动画 AuroraBootAnim

**3 套自制开机动画 + 可回滚模块 + 预览视频 + 预览 APK + 临时 root/软重启即时预览通道。**
全部帧由 `tools/gen_frames.py` 用 Python 确定性绘制（相位只依赖帧序号，无随机源），
无外部素材、无联网、无恶意代码。PNG 编码字节随 Pillow 版本略有差异，发布以 CI 的
`SHA256SUMS.txt` 为准。

## ⚠️ 刷哪个文件（先看这里）

| 文件 | 能不能刷 |
|---|---|
| **`FLASH-THIS-AuroraBootAnim-v1.2.0.zip`** | ✅ **唯一可刷**，且**不要解压** |
| `NOT-A-MODULE-*-bundle.zip` | ❌ 取文件用的全集包 |
| `NOT-A-MODULE-bootanimation-*.zip` | ❌ 动画素材，不是模块 |
| `AuroraBootAnim-v1.2.0-preview.mp4` / `.apk` | ❌ 视频与预览器 |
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
并额外保证包内 `HOW_TO_FLASH.txt` 存在、三套预设**不含** `module.prop`（不会被误刷）。

## 交付物

| 文件 | 说明 |
|---|---|
| `AuroraBootAnim-v1.2.0-preview.mp4` | 预览视频：H.264 / 360×800 / 30fps / 13.3s，三套连播带转场，无声 |
| `FLASH-THIS-AuroraBootAnim-v1.2.0.zip` | 唯一刷入包（KSU/APatch 规范） |
| `AuroraBootAnim-v1.2.0-preview.apk` | 手机上实时预览 + 临时 root 即时预览控制，零权限零联网 |
| `NOT-A-MODULE-*-bundle.zip` | 其余文件合集（Magisk 兼容包、3 套动画包、脚本、说明） |
| `aurora-preview.sh` | 独立临时 root 脚本，不刷模块也能软重启后播放 |
| `verify_module.sh` | 刷入前官方规范自检 |

## 动画规格（v1.2.0 炫酷重做）

- `360 800 30`，`p 1 0 part0` 进场 36 帧 + `p 0 0 part1` **无缝循环 60 帧** = 96 帧 / 套
- 相位只用 2π 整数倍周期函数 ⇒ 循环首尾严格连续；进场 easeOutCubic + 能量汇聚 + 光爆
- 分层渲染：numpy 径向辉光底 → 低分辨率光效层（放大+模糊）→ 全分辨率 HUD 细线层 → 逐字符字距标题
- 三套共用电影级管线：同心冲击波、52 粒子能量流与拖尾、变形镜头炫光、高亮核心、
  36 刻度环、扫描进度弧、四角角标、底部进度条与刻度
- 母题：`aurora` 双螺旋能量流 / 六边晶核；`abyss` 心跳破碎环 / 血月裂隙 / 心电波形；
  `minimal` 24 道射线星爆 / 同心环 / 扫描光带
- PNG 为 **RGB 24 位**、帧名 `00000.png` 连续、尺寸与 desc.txt 一致
- zip 全部 **ZIP_STORED**、desc.txt 为 LF、FPS 30（社区上限）；单套 11~12.5MB

## 临时 root / 软重启也能用

软重启（`ctl.restart zygote`）不重走开机流程，正常开机动画不会出现。
用 AOSP 标准调试通道 `debug.bootanimation.path` + `ctl.start bootanim` +
`service.bootanim.exit` 手动拉起，**只需一次性临时 root**，不刷模块、不改系统分区、
不硬重启、不依赖 metamodule 挂载。

```sh
sh /data/adb/modules/aurora_bootanim/bin/preview.sh aurora 5
sh /data/adb/modules/aurora_bootanim/bin/preview.sh --softreboot minimal 5
sh /data/adb/modules/aurora_bootanim/bin/preview.sh --status
sh aurora-preview.sh /sdcard/Download/bootanimation-aurora.zip 5   # 未刷模块也可
```

模块切换：`sh /data/adb/modules/aurora_bootanim/bin/bootanim.sh apply abyss`（重启生效），
另有 `status` / `verify` / `revert` / `preview`。配置在
`/data/adb/aurora_bootanim/bootanim.conf`，原动画备份在 `.../backup/`。

## 构建

```bash
python3 -m pip install pillow numpy
bash build.sh     # 需要 Android SDK build-tools 34 + platforms/android-34 + ffmpeg
```

## 边界与故障恢复

- **只替换第二屏开机动画**，第一屏 splash 不动；不刷 boot、不改系统分区。
- KSU 3.x 的 `system/` 挂载依赖 metamodule（社区推荐 Hybrid Mount）；
  `/system/media` 在部分机型是 `/product/media` 软链，覆盖不到就「没效果」——
  **这时临时 root 即时预览通道依然有效**，它不依赖挂载。
- vivo/OriginOS、新版 HyperOS/ColorOS 有系统校验，可能把替换还原或卡开机。
- **OTA 升级前先卸载本模块**；卡开机时进 KSU/Magisk 安全模式或
  `adb shell su -c 'touch /data/adb/modules/aurora_bootanim/disable'` 后重启卸载。
- 未在真机验证刷入、挂载、软重启与开机播放效果；SHA-256 只证明与本次 CI 构建一致。
