# 极光开机动画 AuroraBootAnim v1.9.0

**误触发这次挖到根了，不是调参数而是把收尾做成跨框架独立通道；同时把辉光精致化。**
同固定证书 `117a6c81…7d40`，预览 APK 可直接覆盖安装；模块 versionCode 180 → **190**。

## ① 为什么 v1.7/v1.8 修完还会「莫名其妙显示动画」

上一版把「释放 bind + 复位退出标志」只放在 `boot-completed.sh` 里，并默认关掉守护。这四处没兜住：

1. **`boot-completed.sh` 是 KernelSU 专有钩子**。Magisk / APatch 的模块规范只有 `post-fs-data.sh` / `service.sh`，交付里那个 `MAGISK-ONLY` 包刷入后该钩子**永远不执行** → 开机早期的 bind 一直挂着 → 亮屏、解锁、SurfaceFlinger 重启时系统再次 `ctl.start bootanim`，又播一遍自研动画。
2. **覆盖安装保留旧配置**。`customize.sh` 只在 conf 不存在时复制，从旧版升级上来的 `bootanim.conf` 里 `SOFTBOOT_GUARD=1` 原样保留，「默认关闭自动播放」形同虚设。
3. **守护仍有一条易误判分支**：「`init.svc.zygote` 恢复 running 且 pid 变化」。部分 ROM 在解锁 / 亮屏 / 退出省电时会重启 zygote 组件，pid 确实变 → 被当成软重启播一次。
4. **预览脚本异常残留**：`preview.sh` 若在被杀，`service.bootanim.exit=0` 和一层 bind 会留下；之后任何一次 bootanim 拉起都会 `checkExit` 不退出、循环播放。

**这轮的做法：把覆盖窗口压到最短，且不依赖任何单一钩子**

- 新增统一幂等收尾 **`bin/release.sh`**：拆预览层 `preview.bound`、拆开机层 `bind.state`、清 `preview.lock`、二次巡检未记入状态文件的叠加层（仅当本模块确实有层时才动）、把 `service.bootanim.exit` 复位 1、写 `release.state`（含 `bound_at`，可看覆盖暴露了多久）
- **`service.sh` 自己做收尾**：late_start service 里等 `sys.boot_completed=1`（最多 120s，超时也强制收尾）后直接调 `release.sh`。KSU 的 `boot-completed.sh` 只是更早触发的加速通道，两者调同一脚本、幂等；**Magisk/APatch 也完整覆盖**
- 删除守护里的 zygote 状态判定分支，**只认 `sys.boot_completed` 1→0→1 完整周期**；亮屏/解锁时该值恒为 1，绝不触发
- **持续看门**：守护期间发现 `service.bootanim.exit=0` 且 bootanim 没在运行，立刻复位 1
- **删掉「开机后兜底补挂 bind」**：开机完成后再挂覆盖本身就是误显示来源
- **`customize.sh` 强制迁移**：无论新旧安装都把 `SOFTBOOT_GUARD` 写成 0（保留用户选的 PRESET），清理旧状态文件并先跑一次 `release.sh`
- **`preview.sh` / 独立预览脚本加 `trap`**：EXIT / INT / TERM 一律走 `stop()`，`stop()` 再调 `release.sh`，被杀也不残留
- `uninstall.sh` 同样复用统一收尾
- WebUI 新增「立即收尾」按钮；一键诊断新增 `release_state`、`bind_at`、`bootanim_svc`，并在 `exit_flag=0` 时直接给出处理命令

## ② 更流畅好看炫酷精致（仍严守轻量护栏）

v1.8 的轻量化指标一个都没退：30fps / 96 帧 / ZIP_STORED / 循环逐帧无缝，单帧仍在 61~71KB、帧间差 1.39~2.34。在此基础上：

- **提亮与层次**：三层中心辉光 82/94/84、暗角 0.30→0.26、进场压暗 0.50→0.55，画面亮度均值从 ~41 提到 **50~68**，不再灰蒙蒙
- **主题色相缓慢呼吸**：三色柔光权重随相位低频交替（整数倍周期，首尾一致），像极光在换色
- **几何主体加厚**：六边晶核/破碎环/螺旋臂/同心环一律更粗描边 + 外层低频柔光（abyss、minimal 补上双层），中心加 12px 外圈
- **进场四角角标依次亮起**（左上→右上→左下→右下），标题下沿加一条极淡微光带
- 循环仍**逐像素无缝**：端点差 0.009~0.015，回环/相邻比 0.75~1.06

## ③ 保留能力

`post-fs-data.sh` 早期探测真实路径 + `mount -o bind`（不依赖 metamodule）、4 套 WebUI 切换、一键诊断与绑定通道卡、`▶执行` 自定义动作、软重启播放（手动）、`updateJson` 更新检查、临时 root 即时预览、Magisk 兼容包独立发布与 raw 备用通道。

## 核验

`bash build.sh` 本地 BUILD SUCCESSFUL；门禁通过（新增 12 条跨框架收尾断言 + 轻量/无缝量化护栏）；CI 追加同批断言并本地完整复现 Verify；v3 签名有效；`SHA256SUMS.txt` 覆盖全部交付物。

边界：第一屏厂商 logo / splash 分区不在替换范围；bind 只作用于真实存在的动画文件；安全模式 / late-load 下 `post-fs-data` 不执行；厂商 ROM 有系统校验、OTA 前先卸载模块。**误触发修复仍未在真机锁屏/亮屏场景逐次验证**，装上后请用 WebUI「一键诊断」确认 `release_state` 存在、`exit_flag=1`、守护 `guard=0`。
