# 极光开机动画 AuroraBootAnim v1.4.0

**继续优化与完善：新增第 4 套动画、WebUI 一键诊断、守护双信号/限时档、
开机完成钩子、按钮图标，并把整套交付链扩到四套。**
同固定证书 `117a6c81…7d40`，预览 APK 可直接覆盖安装；模块 versionCode 130 → **140**，管理器的「更新」按钮会自动出现。

## ① 第 4 套动画「星云涡旋 nebula」

三条对数螺旋星云臂、四层涡旋吸积环、46 星团闪烁、双极喷流，紫粉青配色；与原有极光晶核 / 深渊心跳 / 新星诞生共用电影级分层管线。四套全部 360×800 / 30fps / 96 帧、循环首尾严格无缝、RGB 24 位、ZIP_STORED。顺带整体提亮：底色抬升、暗角收浅、中心辉光加强、模糊半径 1.15 → 0.95（更锐利），预览视频改为四套连播 17.3s。

## ② WebUI 一键诊断（动画没生效时先看这里）

新增「一键诊断」按钮，一次列全：`systemless` 覆盖文件、`/system/media` 原文件、`debug.bootanimation.path`、bootanim/zygote 服务状态、zygote pid、`sys.boot_completed`、metamodule 是否安装、守护心跳 `guard.state`、当前预设与守护档位，并直接给判定结论。卡片改成数据驱动渲染（四套自动展开），并补齐 `ksu.exec` 多种回调签名兼容与状态解析修正。

## ③ 守护完善：双信号 + 三档 + 心跳

- 旧版只看 `init.svc.zygote` 从非 running 恢复，部分 ROM 软重启时该值可能不翻转 → 现在**双信号**：`zygote` pid 变化 **或** 服务状态恢复，命中才播；带 25s 冷却防重复播放
- `SOFTBOOT_GUARD=` 从 1/0 扩到三档：**1** 常驻（默认）、**2** 限时（开机后约 10 分钟，省电）、**0** 关闭。WebUI 三个按钮可直接切
- 每 30s 写一次 `guard.state` 心跳（含 `zygote_pid=`），诊断面板与「守护 开/限时/关」状态行都能读到；只写自身配置目录，30s 一次低频落盘
- 新增官方标准模块文件 **`boot-completed.sh`**：在 `sys.boot_completed=1` 后补一次调试属性对齐，并写 `boot.state`。与 `service.sh` 开机兜底互补，即使 service 没起来也会补
- 仍是每 3s 一次 `getprop` 的极轻循环，无联网、无二进制、不写系统分区

## ④ 按钮图标与原生能力

`module.prop` 新增官方可选的 `actionIcon` / `webuiIcon`，指向纯代码生成的 `icons/action.png`（循环箭头+播放三角）与 `icons/webui.png`（菱形晶核）；管理器「执行」「打开」按钮旁会显示。`action.sh` 的轮换链补上 nebula（aurora→abyss→minimal→nebula→aurora）；`updateJson` 仍指向 `update.json`，CI 校验版本码 140 与 `zipUrl` 必须指向唯一可刷包。

## ⑤ 保留能力

v1.3.0 的调试属性兜底、`bin/softboot.sh` 软重启播放、`▶执行` 自定义动作、三套→四套预设切换与可回滚、Magisk 兼容包、防呆命名与 `verify_module.sh`、raw 备用通道、临时 root 即时预览。

## 核验

`bash build.sh` 本地 BUILD SUCCESSFUL；门禁通过（四套动画格式、图标 PNG 头、actionIcon/webuiIcon、boot-completed、双信号/心跳、一键诊断、update.json 版本一致性）；CI 追加全部 shell 语法、四套预设存在性、图标 PNG 头、WebUI 能力断言；v3 签名有效；`SHA256SUMS.txt` 覆盖 7 个交付物。`apk-assets` 分支同步发布资产备用通道。

边界：第一屏 splash 不动；`ctl.restart zygote` 会重载正在使用的 App；厂商 ROM 有系统校验、OTA 前先卸载模块。**未做真机刷入、挂载、软重启与开机播放验证**。
