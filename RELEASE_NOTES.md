# 极光开机动画 AuroraBootAnim v2.0.0

**「只在完整开机播一次」做成系统级保证；画面升级电影感，轻量护栏不退。**
同固定证书 `117a6c81…7d40`，预览 APK 可直接覆盖安装；模块 versionCode 190 → **200**。

## ① 为什么 v1.9 之后还会「莫名其妙显示动画」

上一版把跨框架收尾做对了，但还剩三个更底层的洞：

1. **默认配置下"持续看门"根本没跑**。`service.sh` 在 `SOFTBOOT_GUARD=0` 时直接 `exit 0`，v1.9 宣称的看门只在守护开启时生效。若 ROM 的 init 属性触发器把 `service.bootanim.exit` 改回 0，没人复位 → 下次亮屏拉起 bootanim 就播。
2. **metamodule / systemless overlay 没被处理**。安装期铺在 `$MOD/system/media/bootanimation.zip` 的文件会被 Hybrid Mount 之类挂到真实路径上，这层挂载**开机后一直存在、不在 `bind.state` 里**，`release.sh` 只拆 bind 拆不掉它 → 被拉起时读到的仍是自研包。
3. **厂商私有 bootanimation 实现未必读 `service.bootanim.exit`**，单靠复位标志不足以保证不播。

## ② 三层保证（全部幂等、可逆）

- **官方开关 `debug.sf.nobootanimation`**：AOSP `bootanimation_main.cpp` 读取它，置 1 后任何 `ctl.start bootanim` 直接退出。开机前 `post-fs-data.sh` 置 **0**（保证正常开机动画照常播），开机完成后 `release.sh` 置 **1**，之后亮屏/解锁一律不播。这是真正"只在开机播一次"的系统级开关，也覆盖不认 `exit` 标志的私有实现。
- **原厂回填**：拆完 bind 后，若真实路径内容仍等于自研包（残留 bind 或 metamodule overlay），用安装期备份的原厂 zip 再 bind 一层盖住，记 `restore.bound`；下次开机 `post-fs-data.sh` 先拆这一层再挂自研包。私有实现不认属性也会读到原厂。
- **常驻低频保险看门**：无论守护开关如何都运行，30s 一次只 `getprop`/`setprop`（不采样、不播动画、不写文件）。发现 `service.bootanim.exit=0` 或 `debug.sf.nobootanimation≠1` 且 bootanim 没在跑，立刻复位；**bootanim 正在运行时不动**，不会打断主动预览。

**连带逻辑都对齐了**：`preview.sh` / 独立临时-root 脚本播放前临时置 0、播完 `stop()` 置回 1；`softboot.sh` 走 preview 自动继承；`uninstall.sh` 拆回填层并复位开关为 0；`customize.sh` 覆盖安装时同样清理并复位。WebUI 与一键诊断新增 `nobootanimation`、`restore_layers`、看门状态与告警。

## ③ 更流畅好看炫酷精致（电影感，护栏不退）

保持 30fps / 96 帧 / ZIP_STORED / 循环逐帧无缝：

- **主题色扫光带**：一条大面积极缓正弦带，1 圈/循环上下巡游，像镜头扫过极光
- **上下边缘光晕**：压住纯黑边界，画面有"画框"感
- **双层机械环**：徽标外圈新增 12 刻度环 + 大光环缓慢呼吸，与内圈形成纵深
- **进度条端点光点**、**眉标题排版**（`AURORA BOOT SYSTEM`）、**进场光爆染主题色**（内层热白、外层主题色，不再是一团白）
- 全部低频大面积，仍是 2π 整数倍相位

量化：单帧 **63~75KB**（峰 70~80KB）、单套 **5.9~7.0MB**、平均帧间差 **1.56~2.50**、端点差 **0.012~0.018**、回环/相邻 **0.79~1.08**，亮度均值 **53~72**。门禁与 CI 的轻量/无缝护栏（均值 <90KB、峰 <105KB、包 <8MB、帧间差 <4.0）全部通过。

## ④ 保留能力

`post-fs-data.sh` 早期探测真实路径 + `mount -o bind`（不依赖 metamodule）、4 套 WebUI 切换、一键诊断与绑定通道卡、「立即收尾」、「▶执行」自定义动作、软重启播放（手动）、`updateJson` 更新检查、临时 root 即时预览、Magisk 兼容包独立发布与 raw 备用通道。

## 核验

`bash build.sh` 本地 BUILD SUCCESSFUL；门禁通过（新增 10 条 v2.0.0 断言）；CI 追加同批断言并本地完整复现 Verify；v3 签名有效；`SHA256SUMS.txt` 覆盖全部交付物。

边界：第一屏厂商 logo / splash 分区不在替换范围；bind 与回填只作用于真实存在的动画文件；安全模式 / late-load 下 `post-fs-data` 不执行；厂商 ROM 若有私有实现，`debug.sf.nobootanimation` 仍可能被忽略，此时由原厂回填兜底；OTA 前先卸载模块。**误触发修复仍未在真机锁屏/亮屏场景逐次验证**，装上后请用一键诊断确认 `nobootanimation=1`、`exit_flag=1`、`guard=0`、`release_state` 存在。
