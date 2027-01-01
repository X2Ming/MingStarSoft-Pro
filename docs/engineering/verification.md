<!-- SPDX-License-Identifier: LicenseRef-MITNC-1.0 -->
<!-- Copyright (c) 2026 X_ming · github.com/X2Ming -->

# 需求追踪、测试与故障定位

[工程文档首页](README.md) · [界面图册](ui-guide.md) · [开发流程](development.md)

## 1　验收矩阵

编号只用于本手册。表中列出可验证条件和回归入口。实际执行范围见下节。

| 编号 | 操作与期望 | 关联实现 | 测试或观察点 |
|---|---|---|---|
| ST-01 | ① 在银河内外分别切换滑块和曲线，另一侧参数不被覆盖。恒等映射和旧叠加可回读 | [曲线](../../desktop/Curves.cs) | [v5-curves](../../desktop/tests/v5-curves.cjs) · [图 02](ui-guide.md#zone) |
| ST-02 | ②、③ 拖动范围，标记和实际命中同步，松开后以最新值为准 | [StarRange](../../desktop/StarRange.cs) | [v5-ranges](../../desktop/tests/v5-ranges.cjs) · [selection-window](../../desktop/tests/selection-window.ps1) |
| ST-03 | 普通 → 细星轻柔 → 新增普通。细星补足前层，第三层仍可独立选择 | [Filters](../../desktop/Filters.cs#L135) · [旧数据修复](../../desktop/filters.cjs#L38) | [photo-gentle](../../desktop/tests/photo-gentle.cjs) · [图 04](ui-guide.md#soft) |
| ST-04 | ③ 新建只显示柔焦镜。旧经典和 PSF 配方可打开、复制、保存、重开 | [Controls](../../desktop/Controls.cs#L504) | [optics-window](../../desktop/tests/optics-window.ps1) · [v4-optics](../../desktop/tests/v4-optics.cjs) |
| ST-05 | 新建工程默认启用 `opticalKnee` 物理软拐点；快速/分步/U Point 同步调节 `中暗星响应`；旧工程无损回读且 GPU 16 位逐像素一致 | [engine.js](../../plugin/engine.js) · [worker.cjs](../../desktop/worker.cjs) | [v6-optical-knee](../../desktop/tests/v6-optical-knee.cjs) |
| UI-01 | 连续添加时拖已有点、边缘和线，不误增。退出后恢复正常操作 | [命中优先级](../../desktop/UPoint.cs#L1163) | [placement-window](../../desktop/tests/placement-window.ps1) · [图 05](ui-guide.md#local) |
| UI-02 | 黑白蒙版、局部和全部合成切换不改变输出和历史。多层可单独显隐 | [MaskPreview](../../desktop/MaskPreview.cs) · [Filters](../../desktop/Filters.cs#L266) | [蒙版预览](../../desktop/tests/v3-mask-preview.ps1) · [滤镜窗口](../../desktop/tests/v4-filters.ps1) |
| UI-03 | 名称、菜单、开关互相独立，选中与启用可分别变化。长名称留出范围和开关空间 | [Windows](../../desktop/Filters.cs#L266) · [Mac](../../desktop/macos/Sources/FilterPanel.swift#L51) | [滤镜列表](ui-guide.md#filters) · [多层操作](../../desktop/tests/v4-filters.ps1) |
| IO-01 | 正确读取新旧工程、预设和自动历史，拒绝不兼容版本。保护原输入文件 | [ProjectIO](../../desktop/Projects.cs#L240) | [upoint](../../desktop/tests/upoint.cjs) · [预设](../../desktop/tests/v3-presets.cjs) · [文件回归](../../desktop/tests/regression.ps1) |
| IO-02 | 分层清单与图层对应。更新前检查已有回执、图层身份和手修状态 | [PS 计划](../../desktop/ps-plan.cjs) | [主机模拟](../../desktop/tests/v3-reedit.cjs) · [真实 PS 测试](../../desktop/tests/native-reedit.cjs)需另备临时文档 |
| IMG-01 | 同一可控输入的常驻和条带 16 位结果一致。补丁与完整重算一致 | [条带](../../desktop/bands.cjs) · [帧缓存](../../desktop/frame-cache.cjs) | [bands](../../desktop/tests/bands.cjs) · [v3-dirty](../../desktop/tests/v3-dirty.cjs) |
| IMG-02 | 单图通用柔焦独立运行。Lab 可看局部输出，需整图分层后才能进入精调 | [Photo](../../desktop/photo.cjs) · [Lab](../../desktop/Lab.cs#L517) | [photo](../../desktop/tests/photo.cjs) · [Lab 窗口](../../desktop/tests/lab-window.ps1) · [图 07](ui-guide.md#lab) |

## 2　已有证据与边界

**R1.1 交付版窗口。** Windows 银拱测试中，普通候选 473 个。范围 83.5% 对应 222 个。细星补扫后的示例为 312,403 / 312,545。再新增普通滤镜，范围 93.2% 时拖动与松开后的实际命中都是 353，前层避让数为 0。连续放点测试中，五次空白放置得到五个蒙版，期间移动、改大小、调羽化和控制线间距没有额外增加。截图见[图册](ui-guide.md)。

**R1.1 UI 排布。** 在 Windows 上用同一份 700 × 500 合成测试工程，对照 `dd2c102` 对应的程序。普通层与细星层同时开启时，两个程序的 `composite.u16` 摘要相同。单独关闭首层后，新旧程序的摘要仍一致。恢复首层、切换编辑行，结果回到初始值。另检查了六行列表的长名称、首末行滚动和开关区域，以及六个滤镜和九个子蒙版的撤销、重做与重开。窗口测试使用屏外布局和控件事件，动画观感需在显示器上复核。

**算法与工程。** R1.1 的 `photo-gentle`、`v5-ranges` 和 `v5-curves` 在合成样例上确认了常驻与条带的 16 位一致性。旧模型新建、复制、另存、重开经过 Windows 窗口回归。另有 [R1 历史验证](../../HANDOFF.md) 对比 U4 Photo 和 R1 的两组 8 位分层输入，未加细星层时合成数据逐样本相同。该结论只针对当时的输入和配方。

**文档取图。** 本次用实际 R1.1 窗口捕获了银拱三步、历史、单图柔焦和 Lab 的 512 × 512 局部结果，复用同版回归中的手势图。图中的设备与耗时属于取图环境。未据此评定整图 DirectML 速度、300 MP 完整流程、原始 16 位 PSB 往返或 macOS 原生运行。Mac 发布前仍须在目标机器上编译和验收。

## 3　复现顺序

先按[构建说明](development.md)准备程序。以下从仓库根目录运行，使用空临时目录。PowerShell 会话中的隔离设置只影响本次测试及其子进程。

```powershell
$qa = Join-Path $env:TEMP ("StarSoft-QA-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $qa | Out-Null
$env:STARSOFT_DATA_ROOT = Join-Path $qa "data"
$env:STARSOFT_SCRATCH = $qa

foreach ($suite in "v6-optical-knee","v5-curves","v5-ranges","photo-gentle","v4-filters","v4-optics","v3-dirty","photo") {
    node "desktop/tests/$suite.cjs" $qa
    if ($LASTEXITCODE -ne 0) { throw "Failed $suite" }
}
node desktop/tests/manual.cjs $qa
if ($LASTEXITCODE -ne 0) { throw "Fixture generation failed" }
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File desktop/tests/optics-window.ps1 -Scratch $qa -Screens
```

需要银拱一类的真实输入时，另备**可丢弃的双图工程副本**。② 和 ③ 各有一个已启用的普通排名滤镜，范围 100%，关闭跟随和局部限制。以下命令从环境变量取副本路径。它们调用应用内的事件处理方法，无需接管系统鼠标。

```powershell
$project = $env:STARSOFT_QA_PROJECT
if (-not $project -or -not (Test-Path -LiteralPath $project -PathType Leaf)) {
    throw "Set STARSOFT_QA_PROJECT to a disposable .starsoft fixture"
}
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File desktop/tests/selection-window.ps1 -Scratch $qa -Project $project -Dense -Screens
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File desktop/tests/placement-window.ps1 -Scratch $qa -Project $project -Screens
```

只改文档无需运行图像套件。算法变更先跑相关合成测试，再按受影响的界面或宿主执行。真实 Photoshop 测试与大图压力测试单独排期，先确认临时盘空间与可丢弃输入。仅模拟宿主成功不能证明 PS 写回成功。

<a id="diagnose"></a>
## 4　按症状排查

| 症状 | 首先核对 | 后续定位 |
|---|---|---|
| 拉满范围仍缺小星 | 读当前层分母，确认是否启用极细星或独立细星层 | 区分检测遗漏与显示降采样。原尺寸核查同一星区，检查来源、配准和噪声 |
| 自动命中很多，实际为零 | 检查层开关、强度、不透明度、跟随、局部限制与「已避开」 | 若自动 353、已避开 353，检查是否误继承补选字段。用「添加滤镜」和「复制」分别复现 |
| 计数变化但画面不变 | 看当前视图、过渡位置、是否还在草稿期、是否显示原图 | 对比 `rangeGuideStamp`、`ready.frame`、局部和正式帧。过渡可只调权重 |
| 放大出现方块 | 看状态栏的近似预览比例和当前步骤 | 比较原像素核查与 TIFF 同一小块，参见[各级分辨率](rendering.md#scale) |
| 继续拖动曲线需要等待 | 区分正式计算、手势与 I/O 状态 | 读 `CanExport`、`_isRendering`、`_liveInFlight` 和 `_revision`。记录实际等待区间 |
| PS 中找不到可编辑缩星曲线 | 先数第①步的计算通道，检查 `output.json` 中的 `shrinks` | 多通道走像素层与蒙版。单通道再检查剪贴曲线创建，见[写回边界](contracts.md) |
| 导出失败或进程异常退出 | 保留错误信息和环境，查看任务目录所在卷可用空间 | 对照条带长度、预览就绪、取消状态、GPU 回退、Lab 当前阶段和 PS 回执 |
| 重新打开工程出现意外状态 | 对照活动历史和自动历史来源 | 先备份工程与历史，使用隔离数据目录重新打开副本验证。不要先清空历史 |

性能记录至少带上程序提交、机器与设备、图像尺寸和位深、步骤和滤镜、冷启动或命中缓存、`divisor`、工作进程耗时和端到端耗时。区分「标记变化」「草稿显示」「正式结果」「文件落盘」。内存或加速结论应有相同输入、相同输出要求和对照组。

<a id="screens"></a>
## 5　更新界面证据

1. 固定版本、窗口尺寸和输入类型。Windows 图册使用 [v3-window.ps1](../../desktop/tests/v3-window.ps1) 的屏外取图方法，主窗口内容 1450 × 922，Lab 1440 × 920。滤镜近图取主窗口右栏 356 × 388 个逻辑单位，以 192 dpi 输出。拖动图保留手势状态，其余等画面和布局稳定。
2. 保留真实高亮、范围与禁用状态。比较图保持同一来源和视口。只提交截图，排除素材、工程、模型、工作目录、日志和用户路径。
3. 更新 [ui-guide.md](ui-guide.md) 的图注、相关测试和版本边界。检查所有相对链接、原尺寸 PNG 与 SVG，再查看暂存清单和 `git diff --cached --check`。

[返回工程文档首页](README.md)
