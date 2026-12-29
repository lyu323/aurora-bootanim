# 极光开机动画 AuroraBootAnim v1.4.1

**修了备用通道同步失败，补齐预览 APK 第四套，把一键诊断与执行动作做成可复用能力。**
同固定证书 `117a6c81…7d40`，预览 APK 可直接覆盖安装；模块 versionCode 140 → **141**，
管理器的「更新」按钮会自动出现。

## ① 备用通道同步失败（本轮重点修复）

上一版 Release 已发、构建 CI 全绿，但 `Sync release assets to apk-assets branch` 的
「Push to apk-assets」步骤失败：全集包 117,356,473 字节（约 112 MiB）含一份重复的
Magisk 兼容包（63MB），**超过 GitHub 仓库单文件 100MB 上限**，git push 被拒，raw 备用通道
没同步上。

- Magisk 兼容包独立成 `MAGISK-ONLY-AuroraBootAnim-v1.4.1.zip` 作为单独 Release 资产；
  全集包只保留 4 套动画包、脚本、视频、APK 与说明，降到 ~54MB，可正常进 raw 通道
- `sync-assets.yml` 加兜底：下载后先 `sha256sum -c`，再排除任何 >95MB 的资产并生成
  `RAW_CHANNEL.txt` / `RAW_SHA256SUMS.txt` 说明哪些只留在 Release
- `SHA256SUMS.txt` 把 Magisk 兼容包也列进校验清单

## ② 预览 APK 补齐第四套

v1.4.0 加了 `nebula` 星云涡旋，但预览 APK 还停在 3 套。现为 4 套：新增三条对数螺旋臂、
涡旋吸积环、46 星团闪烁的 Canvas 绘制；`hint()` 帧数文案从旧的「循环 24 帧」修正为
96 帧（进场 36 + 循环 60）；「查看状态」加守护心跳 `guard.state` 一行。

## ③ 诊断与自定义能力

- 新增 `bin/diag.sh`：把 WebUI 里那段长内联命令抽成模块脚本，WebUI「一键诊断」与终端共用；
  诊断项补 `boot.state`（开机完成钩子状态）、当前 `ACTION=`、两条通道判定
- WebUI 新增「▶执行按钮的动作」下拉（15 种）+「立即执行一次」，预览时长可选 3/5/8/12 秒；
  配置仍落在 `/data/adb/aurora_bootanim/action.conf`
- `action.sh` 新增 `diag` 动作，错误提示补上 nebula
- `verify_module.sh` 的 `$'\r'` bash 写法改为 POSIX `tr -cd`，Android sh 下更稳

## ④ 保留能力

4 套 360×800 / 30fps / 96 帧电影级动画（`aurora` 双螺旋晶核 / `abyss` 心跳血月 /
`minimal` 射线星爆 / `nebula` 星云涡旋）、预览视频、软重启守护双信号 + 25s 冷却、
`boot-completed.sh` 开机完成钩子、按钮图标、`updateJson` 更新检查、临时 root 即时预览、
systemless 覆盖 + 调试属性双通道、防呆命名与 `verify_module.sh`。

## 核验

`bash build.sh` 本地 BUILD SUCCESSFUL；门禁通过（新增 bin/diag.sh、WebUI 执行动作自定义、
诊断接入脚本断言）；CI 追加 dex 内含第四套、diag.sh、action-set、`sh -n` 全脚本等断言；
v3 签名有效；`SHA256SUMS.txt` 覆盖全部交付物；`apk-assets` 分支同步发布资产备用通道。

边界：第一屏厂商 logo / splash 分区不在替换范围；`ctl.restart zygote` 会重载正在使用的 App；
守护可用 `SOFTBOOT_GUARD=0` 关闭；厂商 ROM 有系统校验、OTA 前先卸载模块。
**未做真机刷入、挂载、软重启与开机播放验证**。
