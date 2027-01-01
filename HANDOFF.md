# MingStarSoft (MSF) Desktop 0.9.1 U4 Photo R1.1

[工程指南](docs/engineering/README.md) · [三张架构图与模块说明](docs/engineering/architecture.md) · [界面图册](docs/engineering/ui-guide.md) · [协议与工程格式](docs/engineering/contracts.md) · [开发流程](docs/engineering/development.md) · [测试与故障定位](docs/engineering/verification.md)

私库 `beta-private`（`X2Ming/StarSoft-Beta`）已以当前本地 `beta-photo-r1` 为准完成全线更名 **MingStarSoft（简称 MSF）** 并统一合并默认分支 `beta` 与 `beta-photo-r1`（原 `beta` 分支 HD+ 历史 `2c4a38f` 保留在合并记录中，树与代码以当前本地分支为唯一真源；公库 `origin/main` 保持不动）。工程默认保存为 `.msf`、Photoshop 新建结果组标记为 `[MSF:...]`，向下兼容读取旧版 `.starsoft` 与 `[SS:...]`；本机首次启动自动无损迁移旧 `StarSoftDesktop` 数据。

## 2026-12-31 交接：物理双段线性光柔拐点（`opticalKnee`）与 `中暗星响应`

### 1. 变更动机与物理模型（`plugin/engine.js`、`desktop/ranked-stars.cjs`、`desktop/range-draft.cjs`）
- **根因修复**：旧版 `ranked-stars.cjs` 在标定星等区间前硬筛 `power > 28`，导致超广角银拱（~97.9%）与 45MP 单张（~92–95%）的常规星点被压到 `uMag = 0` 下限；同时特大主星（`r > 8px`）星核偏肥、阶跃感偏重。
- **全星表连续标定 `filterScaleKnee(energies)`**：按 `[max(4.5, p05) .. max(pLo * 18, p99.8 * 2.2)]` 连续对数标定，不设 `power > 28` 截断，超广角银拱与单张 45MP 共享连续亮度刻度。
- **双段线性光软拐点传递函数（`paintFilter` 的 `useKnee` 分支）**：
  - Stage 1：`Super-Gaussian` 膨胀星核（`pCore = 2.60 - 0.85 * blend`），`rc` 引入 `giantTame = 1 - 0.16 * smooth(8, 22, s.r)` 收紧特大星白芯；
  - Stage 2：线性光 Moffat 远晕（`beta = 1.78`）；
  - 逐通道线性光叠加后经软拐点压缩 `dLc = dL / (1 + dL^k)^(1/k)`（`kneeExp = 2.45 - 0.65 * blend`），再转换为精确滤色（Screen）等效 sRGB LUT。`E.filterProfiles` 直接输出该 LUT，Windows OpenCL GPU（`desktop/gpu.cjs`）与 macOS 原生加速（`starsoft_accel.mm`）自动逐像素一致，无需维护第二套 GPU 公式。
  - **标量邻域保护**：`ranked-stars.cjs` 用确定性 128px 空间哈希预计算选星无关的 `s.closePair` / `s.crowd`，仅按标量柔化核/晕增益，不引入径向凹陷。
- **连续控制参数 `中暗星响应`（`midResponse`，`0–100%`，默认 `45%`）**：
  - 连续映射幂律指数 `gCore = 2.85 - 1.55 * midResp`、`gHalo = 2.95 - 1.60 * midResp` 与微弱平滑底托 `flC`/`flH`（彻底移除早期离线实验中的固定常量底 `Ec_bridge`，避免粉红星云/暗空密集小星爆亮）。
  - 建议手感：单张银河/深空 `20–35%`（暗空克制）、默认 `45%`、超广角银拱 `55–80%`（拉开中星层次）。

### 2. UI 入口、默认策略与兼容契约
- **新建工程默认开启**：Windows（`MingStarSoftDesktop.cs` 初始 `_params`、`StartJob`、`LabWindow.cs` `OpenLabResult`、`Controls.cs` `ResetManual(true)`）与 macOS（`MainWindowController.swift`）新开任务默认 `opticalKnee = true`。
- **双处 + U Point 同步**：`中暗星响应` 同时提供在 **快速调整**（`核心星点参数`，核晕过渡下方）、**分步精调 ③ 光学柔焦**（`filter` 分区）以及 **U Point 局部控制点**（每控制点独立 `midResponse`，已接入 `filters.cjs` / `worker.cjs` `localSoftKeys`、`UPoint.cs`、`MainWindow+UPointAndSheets.swift`、`Projects.cs`、`Models.swift`）。`coreStrength = 0` 时保持可用（因同时控制外晕响应）。
- **旧工程像素级无损兼容**：
  - `RenderParams.opticalKnee` 字段默认 `false`，反序列化不含 `opticalKnee` 的旧 `.msf`/`.starsoft`/历史/PS 回执时自动走旧公式（`RestoreAdjustment` 与快速模式 `_slMidResponse` 均受 `_suppressSlider` 保护，绝不误开启）；仅当用户手动拖动 `中暗星响应` 或点「从快速参数开始」时才启用 `opticalKnee = true`。
  - `worker.cjs`：`opticalKnee: true` 历史版本写 `v5`（含细星层写 `v7`，不写已被拒收的 `v6`）；无 `opticalKnee`/`midResponse` 的旧快速请求保持原对象键集合不变；`photoMode` 下不写入 `opticalKnee`/`midResponse`；`presets.cjs` 保存含 `opticalKnee` 的全局预设时写 `v3`（含细星写 `v5`）。
  - `ApplyPreset` 保持原有 8 参数签名不变（兼容 `manual-window.ps1` 反射调用）。

### 3. 已完成验证与当前状态
- **构建与本机安装**：已构建 `MingStarSoft.psjs` 与 `desktop/dist/MingStarSoftDesktop.exe`（`.NET Framework 4.x` C# 5.0 零警告），并已覆盖安装到 `%LOCALAPPDATA%\Programs\MingStarSoft-Desktop` 且核验全部运行时文件 SHA-256 一致。
- **回归测试（全绿）**：
  - 新增 [desktop/tests/v6-optical-knee.cjs](desktop/tests/v6-optical-knee.cjs)：连续标定、全参数径向单调无反转、`midResponse` 分离度、邻域保护、旧工程无损回读、个人预设读写、U Point 独立响应、**RTX 5080 OpenCL GPU 对比 `maxDiff = 0 / 65535`**。
  - Node 套件 **14/14 通过**：`tests/check-menu.cjs`、`v6-optical-knee.cjs`、`photo-gentle.cjs`、`upoint.cjs`、`v3-reedit.cjs`、`v5-ranges.cjs`、`v4-filters.cjs`、`v4-optics.cjs`、`v3-dirty.cjs`、`v3-presets.cjs`、`v3-accelerate.cjs`、`bridge.cjs`、`manual.cjs`、`bands.cjs`。
  - WPF 窗口与控件回归 **6/6 通过**：`regression.ps1`、`optics-window.ps1`、`v4-filters.ps1`、`v3-presets-ui.ps1`、`photo-window.ps1`，以及 `opticalKnee` 初始默认/旧 JSON 反序列化/`RestoreAdjustment` 防覆写/`CreateFreshJob` 复原检查。
  - 实图 45MP（8256×5504）目检：RTX 5080 全尺寸单次渲染 ~3.3s，`#1` 特亮核收紧、`#6` 暖星软拐点平滑、密集星云区在 `25%`/`45%` 无细星爆亮、`midResponse` 连续可调。
- **物理精度与银拱客户端复现修正（`plugin/engine.js`、`desktop/ranked-stars.cjs`、`desktop/gpu.cjs`、`MingStarSoft.psjs`）**：
  - 修复 `useKnee` 分支 `filterColor` 色彩转线性空间的重复伽马偏差，修正为先算 sRGB 色度再 `srgbToLin`。
  - 去掉 `useKnee` 下的 `screenGain` 双重增益，改用 `brightBgDamp` 并增加 `halo_headroom = eh / (1 + 0.40 * eh)` 保护，消除 `1.10×` `wScale` 膨胀，亮星绘制半径扩展至 `16×` 且 `giantTame` 移至 `r = 12..24`。
  - `desktop/ranked-stars.cjs` 为 `opticalKnee` 建立独立 `kneeProfiles` 缓存且令 `select = 1`，消除旧路径 `0.08 + 0.92 * smooth(s.level * 1.38)` 对中暗星的二次压制；同步更新 `desktop/gpu.cjs` 字节预估（`cut = 11.5`，`ranked ? 20 : 64`）。
  - 实测 5602×5601 银拱仅用客户端 **单层「光学柔焦 1」（中暗星响应 90%）** 直出 16 位成片，与 G 版离线参考全图 `MAE = 0.361 / 255`，45MP `_DSC4289` 干净无泛灰，OpenCL GPU 逐样本对齐（`maxDiff = 0 / 65535`）。README 已同步更新综合对比图与无标注实际图（`docs/arch-pro/`）。
- **交接待办与未来修改计划**：
  - **`.msf` 离线工程返回 Photoshop 工作流增强（方案 A，待实施）**：
    - 现状：`ProjectIO.Open` 为防误覆盖原文档将 `FromPhotoshop` 设为 `false` 且不保存 `ps-link.json`，导致打开 `.msf` / 本地双 TIFF 时右上角 `_btnWritePs` 按钮变灰，仅左上角「文件 ▾ → 新建独立 PS 分层文档」可用，且无法插回 PS 中已打开的原 PSD/PSB。
    - 规划：未绑定原 PS 的星空会话保持右上角主按钮可用（文案切换为 `发送到 PS  ↗`，绑定原 PS 时维持 `分层返回 PS  ↗`），点击弹出安全二选一确认框（严格禁止对未绑定会话执行覆盖原组的 `update`）：
      1. **写入当前 PS 文档（新增结果组）**（`desktop/photoshop.js` 新增 `action: "attach"`）：先强制核验当前 PS 激活文档与工程的 **像素尺寸、位深、RGB 色彩配置** 完全一致且无选区，通过后在顶层插入自包含的 `MingStarSoft Desktop · D [MSF:<token>]` 结果组（内含隐藏输入备份以支持后续重读），不改动已有图层，一步 `Ctrl+Z` 可撤销。
      2. **新建独立 PS 分层文档**（复用 `action: "new"`）：按工程原尺寸与 ICC 新建 16 位完整分层文档。
    - 涉及模块：Windows WPF（`MingStarSoftDesktop.cs`、`PhotoshopEdit.cs`、`Photo.cs`）、macOS Swift（`MainWindowController.swift`、`MainWindow+UPointAndSheets.swift`）、`desktop/photoshop.js`、测试（`desktop/tests/v3-reedit.cjs`、`desktop/tests/v3-ps-choices.ps1`）及契约文档（`docs/engineering/contracts.md`）。
  - macOS Swift 源码（`Models.swift`、`MainWindowController.swift`、`MainWindow+UPointAndSheets.swift`）已同步改动，需在 Mac 机器上执行 `bash desktop/macos/build-macos.sh` 编译并实机验收。
  - 协议合规：本仓库全部文件严格遵循 `MITNC-1.0`（`SPDX-License-Identifier: LicenseRef-MITNC-1.0`），桌面端/私库代码切勿推送到公库 `origin`。

## R1.1 UI 排布

[滤镜列表近图](docs/engineering/ui-guide.md#filters) · [完整的双层示例](docs/engineering/ui/gentle-layer.png) · [第三层独立选星](docs/engineering/ui/third-result.png)

交付目录后缀为 `R1.1-UI`，程序内版本、工程格式及历史目录沿用 R1.1。基线为 `dd2c102`。改动集中在 Windows 的 `Filters.cs` 和 macOS 的 `FilterPanel.swift`、`Theme.swift`，只涉及滤镜列表排布与绘制。选中行用蓝灰底和浅蓝图标，右侧开关只控制本层显隐。仍可通过「•••」管理滤镜。原有动画、排序事件、参数和算法保持不变。

## R1.1 界面与兼容

- Windows 和 macOS 的「③ 光学柔焦」直接显示「柔焦镜档位」1–4 号。新建普通滤镜和「细星轻柔」均使用 `model=2`。细星轻柔是可选预设，能单独调整或关闭。通用照片柔焦及独立 UXP 插件未改。
- 现有工程、预设、历史及独立局部配方保留 `model=0/1`。旧模型只读显示名称，原参数仍可编辑。复制旧层保留原效果，新增滤镜或控制点从柔焦镜开始。旧蒙版中明确点「同步全局」仍复制已有全局设置。
- 历史导入会跳过缺损、版本不兼容或与原图不符的旧版自动保存，不修改旧文件。当前自动历史与工程本身仍须通过校验。
- 「文件 → 性能与临时目录」左下角、系统程序属性及项目说明保留作者署名。主页链接仅在点击时打开。署名不会写入照片、工程图层或 Photoshop 输出。

## 行为

- 普通层保持「前 N 颗」「选星范围」「选星过渡」「包含极细星」。各层可以重叠。过渡仅作用于排名的暗端。没有新增跳过亮端或避让模式选择器。
- 细星层按原尺寸星点数据补选微小候选。它按顺序补足此前柔焦层未覆盖的部分，与普通层共用柔焦镜。手选、跟随强化和局部范围继续生效。拖动普通层选星时无需重新识别微小候选。
- 在细星层上点「＋ 添加滤镜」会回到独立的普通选星。明确复制整个滤镜时保留其类型、参数与子蒙版。导入旧 HD+ 记录时，自动命名的「光学柔焦 N」如果在细星层之后错误继承了补选字段，读取时还原独立选星。自定义名称和明确的副本保持原样。
- ②、③ 拖动选星范围或过渡时，客户端使用当前滤镜的临时星表同步更新计数、直方图和标记。拖动时「效果」临时显示标记，松开后恢复所选视图。「显示选星」最多圈出视野中 1200 个点。「仅看星点」显示全部命中位置。标记上限不影响计算，候选数量也不代表经天文校验的恒星数。
- 仍采用 Photo 的图像预览与原尺寸导出流程。首次识别微小候选和松开后的精算需要时间。选星标记更新与整幅 RGB 成像分别执行。
- 连续放置时命中已有中心或当前编辑柄，优先调整该对象。拖完仍可点空白处添加。Esc 或右键退出，保留 Alt 减去和独立取样。

## 工程与文件

U4 Photo 无细星层的原有工程继续使用 v1–v5。带有细星层历史的工程写入 v7，相应全局预设使用 v5。R1 只读导入兼容的旧自动历史，将后续记录写入同一数据根目录下的 `history-photo-r1`。需要 HD+ 专属参数或透明像素的工程应继续用 HD+ 打开。保留原工程，另存 R1 副本。私库仅保存代码、文档和测试，不包含用户样片、工程、绝对路径或离线模型。

## 构建

Windows x64 需要 Node.js 和 .NET Framework 4.8。仓库根目录运行

```powershell
node scripts/build.cjs --standalone-only
powershell.exe -NoProfile -ExecutionPolicy Bypass -File desktop/build-desktop.ps1 -BundleNode
```

运行 `desktop/dist/MingStarSoftDesktop.exe`。离线 Lab 按原版布局放在便携程序目录的同级。macOS 从仓库运行 `bash desktop/macos/build-macos.sh`，生成 `desktop/dist-macos/MingStarSoftDesktop.app`，依赖见 `desktop/macos/开发说明.md`。

## 验收

- `node desktop/tests/photo-gentle.cjs` 检查常驻与分块的 16 位输出一致、增加与关闭细星层、第三层独立选星、预设和旧 HD+ 自动历史恢复。另跑 `v5-ranges.cjs`、`v4-filters.cjs`、`v4-optics.cjs`、`v3-dirty.cjs`。
- `node desktop/tests/manual.cjs <临时目录>` 生成合成样例后，在 Windows PowerShell 的 STA 模式运行 `desktop/tests/optics-window.ps1 -Scratch <同一临时目录> -Screens`。检查署名、四档值、旧模型复制与另存、旧局部配方及新建滤镜。另跑 `desktop/tests/upoint.cjs` 验证 v2/v5 回读和未来版本保护。
- Windows 窗口回归使用 `desktop/tests/selection-window.ps1` 和 `placement-window.ps1`。需要指定 `-Scratch` 临时目录和 `-Project` 双图工程。选星用的 ②、③ 应各有一个开启的普通层，范围 100%，没有跟随或蒙版限制。加 `-Dense` 验证添加细星层后再加普通层。测试通过窗口事件处理函数驱动，无需移动系统鼠标。
- 以两组 8 位 PNG 分层输入和同一份 4289 手调参数比较 U4 Photo 与 R1，不加细星层时 8256×5504 与 5602×5601 的 16 位合成数据分别逐样本相同。银拱普通层 473 个候选，93.2% 对应 353 个。HD+ 异常复现为自动 353、避开 353、实际 0。R1 拖动及完成后均为 353。原始 16 位 PSB 不在此验证范围。
- Windows 已编译和验证。macOS 在 Windows 上只检查 Swift 语法、构建清单和运行模块，发布 Mac 二进制前需在 Mac 上编译并回归。
