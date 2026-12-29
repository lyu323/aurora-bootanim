# 极光开机动画 AuroraBootAnim

**3 套自制开机动画（bootanimation.zip）+ 可回滚模块 + 预览 APK + 预览视频 + 临时 root/软重启即时预览通道。**
全部帧由 `tools/gen_frames.py` 用 Python 确定性绘制（相位只依赖帧序号，无随机源），无外部素材、无联网、无恶意代码。PNG 编码字节会随 Pillow 版本略有差异，发布以 CI 的 `SHA256SUMS.txt` 为准。

> 新建独立仓库，与 `lyu323/ksulyu`、`lyu323/aurora-tune` 等既有项目无代码或构建链关联。

## 交付物

| 文件 | 说明 |
|---|---|
| `AuroraBootAnim-v1.1.1-preview.mp4` | **预览视频**：H.264 / 360×800 / 30fps / 13.3s，三套动画连播带转场，无声 |
| `AuroraBootAnim-v1.1.1-preview.apk` | 手机上实时预览三套动画 + 临时 root 即时预览控制，零权限零联网 |
| `AuroraBootAnim-v1.1.1-module.zip` | **KSU 标准包（推荐）**：刷入模块，含 3 套预设、切换/还原/即时预览脚本、WebUI |
| `AuroraBootAnim-v1.1.1-module-magisk.zip` | Magisk 系兼容包（同上 + 两个纯文本 META-INF 安装器条目） |
| `bootanimation-{aurora,abyss,minimal}.zip` | 三套独立动画包 |
| `aurora-preview.sh` | **独立临时 root 脚本**，不刷模块也能软重启后播放 |

## 刷写失败修复（v1.1.1）

上一版刷入报 `Error: specified file not found in archive`。ksud 用
`zip_extract_file_to_memory(zip, "module.prop")` 按精确名取根目录 `module.prop`，
而旧包带了自制 `META-INF/update-binary`、二次追加 zip + 符号链接导致条目权限异常。
现在按 KSU 官方规范重做：**根目录 module.prop、无 META-INF、无符号链接、一次性 zipfile 写入、
预置 system/media/bootanimation.zip**，并由 `check_safety.py` 模拟 ksud 预检逐项断言。

## 动画规格（v1.1.1 炫酷/流畅升级）

- `360 800 30`，`p 1 0 part0` 进场 36 帧 + `p 0 0 part1` **无缝循环 60 帧** = 96 帧 / 套
- 相位只用 2π 整数倍周期函数 ⇒ part1 首尾**严格连续**，不跳帧；进场用 easeOutCubic 缓动
- 多层高斯辉光、4 条多频极光丝带、粒子椭圆轨道、旋转晶核、脉动光环、
  透视网格地平线、逐字符字距淡入、扫描线 / 心跳波形
- PNG 为 **RGB 24 位**、尺寸与 desc.txt 一致、帧名 `00000.png` 连续编号；分辨率取 360×800（与 1080×2400 同为 9:20 等比），bootanimation 会居中显示不拉伸
- zip 全部 **ZIP_STORED（存储模式）**、desc.txt 为 LF、FPS 30（社区上限）
- 单套 10.3~15.0MB（等比 9:20，体积较上一版减半），低于社区建议的 60MB 上限

## 临时 root / 软重启也能用（重点）

软重启（`ctl.restart zygote`）**不会重走开机流程**，所以正常开机动画不会出现。
v1.1.1 改用 AOSP 标准调试通道手动拉起 `bootanim`：

```
setprop debug.bootanimation.path <zip>   # 指定动画包
setprop ctl.start bootanim               # 手动启动
setprop service.bootanim.exit 1          # 停止
```

只需**一次性临时 root**（KernelSU 临时授权 / 越狱模式 / `adb shell su` / Magisk 单次授权），
**不刷模块、不改系统分区、不硬重启、不需要 systemless 挂载**，随点随播。

```sh
# 已刷模块：直接用自带预设
sh /data/adb/modules/aurora_bootanim/bin/preview.sh aurora 5
sh /data/adb/modules/aurora_bootanim/bin/preview.sh --softreboot minimal 5
sh /data/adb/modules/aurora_bootanim/bin/preview.sh --stop
sh /data/adb/modules/aurora_bootanim/bin/preview.sh --status

# 没刷模块：把 zip 放 /sdcard/Download/ 后直接传路径
sh aurora-preview.sh /sdcard/Download/bootanimation-aurora.zip 5
```

预览 APK 里也有对应卡片：「播放当前预设 / 停止动画 / 软重启并播放 / 查看状态」，
点击后做一次 `su -c` 调用（命令由内部常量构成），并回显 root 身份与调试属性。

## 模块常规使用

管理器刷入 `AuroraBootAnim-v1.1.1-module.zip` → 重启，默认 `aurora`。

```sh
sh /data/adb/modules/aurora_bootanim/bin/bootanim.sh apply abyss   # 切换（重启生效）
sh /data/adb/modules/aurora_bootanim/bin/bootanim.sh status
sh /data/adb/modules/aurora_bootanim/bin/bootanim.sh verify
sh /data/adb/modules/aurora_bootanim/bin/bootanim.sh revert        # 还原安装前原动画
sh /data/adb/modules/aurora_bootanim/bin/bootanim.sh preview aurora 5
```

配置 `/data/adb/aurora_bootanim/bootanim.conf` 的 `PRESET=`；原动画备份在
`/data/adb/aurora_bootanim/backup/`。

## 构建

```bash
python3 -m pip install pillow numpy
bash build.sh     # 需要 Android SDK build-tools 34 + platforms/android-34 + ffmpeg
```

`check_safety.py` 是发布门禁：APK 零权限/零联网/零后台组件且含即时预览能力；
动画包校验 STORED、desc.txt、帧连续、PNG RGB 24 位与尺寸、体积上限；
模块仅纯文本脚本 + 预设资源，含 `ctl.start bootanim` / `debug.bootanimation.path` /
`ctl.restart zygote`，且剥离注释后无危险模式。

## 边界与故障恢复

- **只替换第二屏开机动画**，第一屏厂商 logo / splash 分区不动；不刷 boot、不改系统分区。
- KernelSU 3.x 的 `system/` 挂载依赖 metamodule（社区实测推荐 Hybrid Mount）；
  `/system/media` 在部分机型是 `/product/media` 软链，覆盖不到就「没效果」——
  **这时用上面的临时 root 即时预览通道依然有效**，因为它不依赖挂载。
- vivo/OriginOS、新版 HyperOS/ColorOS 有系统校验，可能把替换还原或卡开机。
- **OTA 升级前先卸载本模块**；卡开机时进 Magisk/KSU 安全模式或
  `adb shell su -c 'touch /data/adb/modules/aurora_bootanim/disable'` 后重启卸载。
- 未在真机验证刷入、挂载、软重启与开机播放效果；SHA-256 只证明与本次 CI 构建一致。
