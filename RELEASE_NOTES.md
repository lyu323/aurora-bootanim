# 极光开机动画 AuroraBootAnim v1.7.0

**修掉「锁屏后解锁 / 亮屏时莫名其妙显示动画」，并把四套动画做得更流畅、精致、炫酷。**
同固定证书 `117a6c81…7d40`，预览 APK 可直接覆盖安装；模块 versionCode 160 → **170**。

## ① 为什么会「莫名其妙显示动画」

不是错觉，是两条遗留通道叠加出来的副作用：

1. **自动守护误判（主因）**：旧版 `service.sh` 默认常驻，只要 `zygote pid` 变化 **或** `init.svc.zygote` 从非 running 恢复 running，就调 `preview.sh` 播 6 秒自研动画。部分 ROM 在**解锁、亮屏、退出省电**时 zygote 服务状态会抖动甚至重启 zygote，于是被当成"软重启" → 屏幕突然冒出动画。
2. **开机后 bind 一直挂着**：`post-fs-data.sh` 的早期 bind 覆盖在开机完成后没有释放。某些 ROM 在亮屏/解锁/SurfaceFlinger 重启时会再次拉起 `bootanim`，读到的还是自研包；若 `service.bootanim.exit` 残留 0，甚至会一直循环不退出。

**四处一起修**：
- `SOFTBOOT_GUARD` 默认从 **1 → 0**，自动播放关闭；想软重启看动画请**主动**点 WebUI「软重启并播放」或 `bin/softboot.sh`
- 守护改为**严格状态机**：必须 `sys.boot_completed` 走完 **1→0→1** 完整软重启周期，或 `init.svc.zygote` 完整重启 **且** pid 确实变化；仅 pid 抖动/服务状态短暂变化不算，命中后再等 3 秒二次确认，冷却 30s
- **`boot-completed.sh` 开机完成后释放 bind + 复位 `service.bootanim.exit=1`**：后续任何误拉起的 bootanim 立刻退出、读原厂文件；下次完整开机 `post-fs-data.sh` 自动重挂，完全可逆
- `preview.sh` / 独立预览脚本加 **`preview.lock` 互斥**（防并发叠加 bind 后只 umount 一层导致动画残留），播完严格复位退出标志；`bootanim.sh apply` 不再 `remount`，避免切换预设又把覆盖挂回去

WebUI 新增防误触发说明与「开机后释放」状态；一键诊断新增 `exit_flag`、`preview_lock`、`boot_release`，并能区分"已按预期释放"与"真没生效"。

## ② 动画更流畅、好看、炫酷、精致

保持 360×800 / 30fps / 96 帧 / ZIP_STORED / 循环逐帧无缝（所有新增相位仍是 2π 整数倍，门禁数值断言守护）：

- **沿路径流光点**：aurora 双螺旋、nebula 三条螺旋臂上各加运行光点，带外圈描边；能量流有了明确方向感
- **64 颗低亮度星尘**：大面积细密质感，不引入高频噪点（保证 PNG 体积友好）
- **逐字符错峰亮度波**：标题不再整段同亮，字符依次微微起伏，呼吸感更精致
- **HUD 实时读数**：`LOAD 0xx%` / `SYS READY` 随进度弧变化，科技感落地
- **柔和心跳包络**：abyss 的 `max(0,sin)^8` 硬边改成高斯型包络，脉冲不再"咔"地跳
- **三段渐隐拖尾**：52 个能量粒子的单段硬尾改成方向一致、逐段变淡的拖尾，运动更顺滑
- 再弱化贯穿画面的镜头炫光并染上主题辅色，避免像屏幕坏线

四套的**回环帧差异与内部相邻帧差异比值仍为 0.81~1.01**，循环处和任意两帧一样平滑。

## ③ 保留能力

`post-fs-data.sh` 早期探测真实路径 + `mount -o bind`（不依赖 metamodule）、4 套动画 WebUI 切换、一键诊断与绑定通道卡、`▶执行` 自定义动作、软重启播放（手动）、`updateJson` 更新检查、临时 root 即时预览、Magisk 兼容包独立发布与 raw 备用通道。

## 核验

`bash build.sh` 本地 BUILD SUCCESSFUL；门禁通过（新增 8 条防误触发断言：默认守护关、开机后释放 bind、复位退出标志、严格状态机、预览互斥锁、apply 不重挂等）；CI 追加同批断言与循环无缝数值验证；v3 签名有效；`SHA256SUMS.txt` 覆盖全部交付物。

边界：第一屏厂商 logo / splash 分区不在替换范围；bind 只作用于真实存在的动画文件；安全模式 / late-load 下 `post-fs-data` 不执行；厂商 ROM 有系统校验、OTA 前先卸载模块。**动画效果尚未在真机开机流程中逐帧验证，误触发修复需真机锁屏/亮屏复测确认**。
