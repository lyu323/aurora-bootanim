# 极光开机动画 AuroraBootAnim v1.5.0

**修掉「刷了还是原来的开机动画」。这轮把之前建立在错误前提上的通道全部换掉，改成 AOSP/社区已验证的「早期探测真实路径 + systemless bind」。**
同固定证书 `117a6c81…7d40`，预览 APK 可直接覆盖安装；模块 versionCode 141 → **150**。

## ① 为什么之前没效果（三个真因，逐条查证）

1. **`debug.bootanimation.path` 在 AOSP 根本不存在**。BootAnimation.cpp 用的是编译进去的固定候选数组，bootanimation_main.cpp 只读 `debug.sf.nobootanimation`；AOSP FORMAT.md 的路径顺序是
   `/apex/com.android.bootanimation/etc/` → `/product/media/` → `/oem/media/` → `/system/media/`。
   之前 v1.3 起把「调试属性兜底」当主通道，等于什么都没改。
2. **时机不对**。bootanim 由 SurfaceFlinger 在 init 早期（`ctl.start=bootanim`）拉起，Zygote 之前；而 `service.sh` 是 late_start、与开机并行非阻塞，属性再怎么设也赶不上它打开 zip。KernelSU 官方「救砖」文档明确 `on_post_fs_data` 发生在**开机动画前**。
3. **路径优先级 + metamodule**。只往模块 `system/media/` 放一个文件，会被 `/product/media/bootanimation.zip` 抢先；且 KSU 3.x 的 `system/` 挂载依赖 metamodule，没装就完全不挂。KernelSU 模块库「原神开机动画」页还特别注明 `/system/media` 常是 `/product/media` 的软链，只有 Hybrid Mount 能跟随。

附带一个确凿 bug：手动 `ctl.start bootanim` 之前必须 `setprop service.bootanim.exit 0`（AOSP 调试顺序），旧 `preview.sh` 的 `stop()` 反而先置 1 → 动画起来立刻被 `checkExit()` 结束，所以即时预览/软重启播放也没效果。

## ② 这轮怎么修

- 新增 **`post-fs-data.sh`**：在开机动画前、阻塞但极轻量（不 sleep/不循环，KSU 该阶段 10s 超时）地执行「探测 → 备份原厂 → bind 覆盖」。
- 新增 **`bin/mount.sh`**：`strings /system/bin/bootanimation` 取出这台机器编译进去的候选路径，合并已知候选后用 `sort -u` 挑出真实存在且可读的文件，把模块内当前预设 zip 用 **`mount -o bind`** 叠到这些路径上。systemless、不 remount rw、不写分区、不改 SELinux；重启挂载自动消失，`uninstall.sh` / `revert` / WebUI 可 umount 回滚。
- 这条路线**不依赖 metamodule**（社区 Custom Bootanimation 模块同样用 post-fs-data + bind，宣称不需要 magic mount / meta-overlayfs）；装了 Hybrid Mount 时原有 `system/media` 覆盖照常叠加。
- `service.sh` 不再设不存在的属性，只负责安全模式/晚加载时的补挂与软重启守护；守护命中后走 `preview.sh` 已验证通道。
- `preview.sh` / `softboot.sh`：改为「bind 临时 zip 到真实路径 → `service.bootanim.exit 0` → `ctl.start bootanim` → 播完 umount 一层 + `exit 1`」。
- `boot-completed.sh` 只记录状态；`customize.sh` 安装期就探测并 `ui_print` 真实路径数。
- 一键诊断新增 `paths.state` / `bind.state` / `bind.count` / `early.state` / `bootanim_strings` 与明确判定；WebUI 新增「真实路径与绑定通道」卡，可重新探测、重新绑定、解除绑定。
- `action.sh` 加 `bind` / `unbind` / `probe` 动作；`bootanim.sh apply` 切换预设后自动 `remount`（cp 换 inode 后 bind 仍指旧文件）。

## ③ 保留能力

4 套 360×800 / 30fps / 96 帧电影级动画、预览视频、软重启守护双信号 + 25s 冷却、按钮图标、`updateJson` 更新检查、临时 root 即时预览、可回滚防呆命名、Magisk 兼容包独立发布与 raw 备用通道。

## 核验

`bash build.sh` 本地 BUILD SUCCESSFUL；门禁通过（新增 post-fs-data.sh / bin/mount.sh / `mount -o bind` / `strings` 探测 / `service.bootanim.exit 0` / 禁止 service.sh 再出现旧属性等断言）；CI 追加同批断言与全部 shell `sh -n`；v3 签名有效；`SHA256SUMS.txt` 覆盖全部交付物。

边界：第一屏厂商 logo / splash 分区不在替换范围；bind 只作用于真实存在的动画文件；安全模式 / late-load 下 post-fs-data 不执行，诊断会明确提示；`ctl.restart zygote` 会重载正在使用的 App；厂商 ROM 有系统校验、OTA 前先卸载模块。**未做真机刷入与开机播放验证**。
