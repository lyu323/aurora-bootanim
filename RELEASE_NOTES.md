# 极光开机动画 AuroraBootAnim v1.3.0

**修复「软重启还是原来的动画」，并把管理器里的「执行 / 打开 / 更新」能力全部补齐，
WebUI 直接点选哪套动画。** 同固定证书 `117a6c81…7d40`，预览 APK 可直接覆盖安装。

## ① 软重启还是原来的动画（重点）

图一那个 iQOO 字样是**第一屏厂商 bootloader / splash 分区**，任何模块都改不了，本模块只换第二屏 `bootanimation.zip`。真正导致"还是原来的动画"的是两条：

- KSU 3.x 的 `system/` 挂载依赖 metamodule，没装或 `/system/media` 是软链时 systemless 覆盖不生效。官方明确**模块脚本无需 metamodule 即可工作**，所以新增 `service.sh`：开机阶段设置 AOSP 调试属性 `debug.bootanimation.path` 指向模块内预设，**不依赖挂载也能生效**。
- 软重启（`ctl.restart zygote`）不重走开机流程，`bootanim` 服务不会自动拉起。`service.sh` 的轻量守护（`SOFTBOOT_GUARD=1` 默认开，每 3 秒一次 `getprop init.svc.zygote`，可在 WebUI 关）检测 zygote 回来后手动 `ctl.start bootanim` 播一次；另有 `bin/softboot.sh` 一次性后台任务，点「软重启并播放」即触发，播完退出、非常驻。

## ② 图二/图三式管理器能力

| 入口 | 实现 |
|---|---|
| `<> 打开` WebUI | `webroot/index.html` 重做成交互界面：三套动画卡片（极光晶核 / 深渊心跳 / 新星诞生），各自「设为开机动画 / 立即预览 / 软重启并播放」；刷新状态、校验、停止预览、还原、守护开关、设置「▶执行」动作、输出控制台。用官方 `ksu.exec` 调本模块白名单脚本，纯本地无联网 |
| `▶ 执行` | `action.sh`：默认轮换到下一套并预览 5 秒；`action.conf` 的 `ACTION=` 支持 `cycle` / `apply:xxx` / `preview:xxx[:秒]` / `softboot:xxx` / `status` |
| `更新` | `module.prop` 加官方 `updateJson` 字段，指向 `update.json`；CI 生成并校验 versionCode 与 `zipUrl`（必须指向唯一可刷包），已装 v1.2.0 的设备会直接看到更新 |
| Web 界面自定义切换 | 点任意一套即写入 `PRESET=` 并更新 `system/media/bootanimation.zip`，重启生效；想立刻看就点「立即预览」 |

`customize.sh` 同步初始化 `action.conf`、新脚本权限与安装提示；所有脚本均通过 `sh -n` 与门禁。

## ③ 保留能力

v1.2.0 的电影级动画管线（360×800 / 30fps / 96 帧、双螺旋 / 心跳 / 星爆三套母题）、预览视频、零权限预览 APK、临时 root 即时预览、三套预设切换与可回滚、Magisk 兼容包、防呆命名与 `verify_module.sh`、raw 备用通道。

## 核验

`bash build.sh` 本地 BUILD SUCCESSFUL；门禁通过（新增 action.sh / service.sh / softboot.sh / updateJson / ksu.exec / update.json 版本一致性断言）；CI 追加全部 shell 语法、WebUI 能力、update.json 断言；v3 签名有效；`SHA256SUMS.txt` 覆盖 8 个交付物。`apk-assets` 分支同步发布资产备用通道。

边界：第一屏 splash 不动；`ctl.restart zygote` 会重载正在使用的 App；`service.sh` 守护可用 `SOFTBOOT_GUARD=0` 关闭；厂商 ROM 有系统校验、OTA 前先卸载模块。**未做真机刷入、挂载、软重启与开机播放验证**。
