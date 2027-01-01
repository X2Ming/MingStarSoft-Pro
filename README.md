# MingStarSoft Pro (MSF)

[![Desktop](https://img.shields.io/badge/Desktop-0.9.1%20beta-1473e6)](https://github.com/X2Ming/MingStarSoft-Pro/releases/tag/v0.9.1-beta-windows-x64)

[**下载 Windows x64 便携版（ZIP，约 35 MB）**](https://github.com/X2Ming/MingStarSoft-Pro/releases/download/v0.9.1-beta-windows-x64/MingStarSoft-Pro-0.9.1-beta-Windows-x64.zip) · [发行说明与 SHA-256](https://github.com/X2Ming/MingStarSoft-Pro/releases/tag/v0.9.1-beta-windows-x64)
[![Platform](https://img.shields.io/badge/Platform-Windows%20x64%20%7C%20macOS-lightgrey.svg)](#快速下载与安装)
[![Photoshop](https://img.shields.io/badge/Photoshop-25.0%2B%20(2024--2026)-31A8FF.svg)](#photoshop-插件-089)
[![License: MITNC-1.0](https://img.shields.io/badge/License-MITNC--1.0-red.svg)](LICENSE)

**为银河、星座与深空照片打造的 16 位无损星点塑型与光学柔焦工具。**  
分区缩星 → 亮星强化 → 物理光学柔焦，三步完成自然通透的星点质感。支持从单张原图直接离线 AI 去星起步，也支持与 Adobe Photoshop 双向无损分层联动。

[立即下载](#快速下载与安装) · [效果对比](#screens) · [三步上手](#adjust) · [柔焦层次指南](#layering) · [Photoshop 插件](#uxp) · [常见问题](#faq) · [问题反馈](#feedback) · [开发文档](#dev)

[![MingStarSoft Pro — 16 位无损星点塑型与光学柔焦](docs/mingstarsoft-pro-poster.jpg)](docs/mingstarsoft-pro-poster.jpg)

## 快速下载与安装

> **兼容性说明**：本项目原名 **StarSoft**，现已正式升级更名为 **MingStarSoft (MSF)**。新版工程使用 `.msf` 与 `[MSF:...]` Photoshop 图层组标记，完整向下兼容旧版 `.starsoft` 工程与 `[SS:...]` 图层组。

| 形态 | 适用平台 | 获取方式 | 适合人群 |
| :--- | :--- | :--- | :--- |
| **MingStarSoft Pro 桌面端（推荐）** | Windows 10/11 x64 | [**下载 Windows x64 便携版**](https://github.com/X2Ming/MingStarSoft-Pro/releases/download/v0.9.1-beta-windows-x64/MingStarSoft-Pro-0.9.1-beta-Windows-x64.zip) · [安装说明](#windows) | 想获得 16 位实时分屏、GPU 加速、内置离线 AI 去星（Lab）、U Point 局部控制与新版物理柔焦 |
| **MingStarSoft Pro 桌面端（macOS）** | macOS 13+（Apple Silicon / Intel） | [**前往 Releases 下载 / 本地构建**](#macos) | macOS 原生 Swift 客户端，支持多核 FP64 加速与 Photoshop 双向联动 |
| **Photoshop UXP 插件（0.8.9）** | Windows / macOS（PS 25.0+） | [**查看插件下载与安装**](#uxp) | 习惯全程留在 Photoshop 内完成三步向导、无外部依赖 |

### 从手上的素材开始

| 你手里的素材 | 推荐入口 | 下一步 |
| :--- | :--- | :--- |
| 一张有星原图，还没去星 | [**桌面端 · Lab 离线 AI**](#lab) | 一键去星分层（反卷积、降噪按需开启），直接进入精调 |
| 已对齐的有星图 + 去星图（双 TIFF） | [**桌面端精调**](#adjust) | 选择「文件 → 打开双 TIFF（原图 + 去星）」，跳过 Lab |
| Photoshop 里的独立星点层 + 去星背景 | [**桌面端**](#desktop) 或 [**UXP 插件**](#uxp) | 选中背景上方的黑底星点层；全流程留在 PS 内可用 UXP |
| 以前保存的 `.starsoft` 工程 | [**桌面端**](#desktop) | 直接打开，保留原有模型与历史参数，可另存为 `.msf` |

<a id="screens"></a>
## 实拍效果对比

### 1. 5602 × 5601 银拱全流程对比：原始原图 vs 桌面端单层光学柔焦

[![银拱实拍效果对比：原始原图、旧版 UXP 0.8.9 与 MingStarSoft 桌面端单层最终成片](docs/arch-pro/arch-compare.png)](docs/arch-pro/arch-compare.png)

同一份 **5602 × 5601 · 16 位银拱**全流程直出：左侧为未处理的原始有星原图，右侧为桌面端完成分区缩星与亮星强化后，**仅叠加 1 层物理光学柔焦**的最终成片——0 等主星不过曝膨胀、中亮星勾勒出清晰星座骨架、银河暗尘埃带保持通透不发灰。

#### 全景实际图（点击查看无标注大图）

| 原始银拱原图（未处理） | MingStarSoft Pro 桌面端最终成片（单层柔焦） |
| :--- | :--- |
| [![银拱原始有星原图](docs/arch-pro/raw.png)](docs/arch-pro/raw.png) | [![MingStarSoft Pro 桌面端最终成片](docs/arch-pro/desktop.png)](docs/arch-pro/desktop.png) |

| 第 ② 步无柔焦基准（缩星 + 强化） | 旧版 UXP 0.8.9（单层柔焦镜） |
| :--- | :--- |
| [![第 ② 步缩星与亮星强化基准](docs/arch-pro/before.png)](docs/arch-pro/before.png) | [![UXP 0.8.9 单层柔焦成片](docs/arch-pro/uxp.png)](docs/arch-pro/uxp.png) |

**同位置 1:1 原像素局部对比**（420 × 260 未缩放）：重点观察蓝色主星周围的伴星层次、暖星外晕的平滑衰减与色彩保持。

| 原始原图 | 第 ② 步无柔焦 | 旧版 UXP 0.8.9 | MingStarSoft Pro 单层成片 |
| :--- | :--- | :--- | :--- |
| [![蓝星原始原图](docs/arch-pro/raw-2.png)](docs/arch-pro/raw-2.png) | [![蓝星第 ② 步无柔焦](docs/arch-pro/before-2.png)](docs/arch-pro/before-2.png) | [![蓝星旧版 UXP](docs/arch-pro/uxp-2.png)](docs/arch-pro/uxp-2.png) | [![蓝星新版桌面端最终成片](docs/arch-pro/desktop-2.png)](docs/arch-pro/desktop-2.png) |
| [![暖星原始原图](docs/arch-pro/raw-3.png)](docs/arch-pro/raw-3.png) | [![暖星第 ② 步无柔焦](docs/arch-pro/before-3.png)](docs/arch-pro/before-3.png) | [![暖星旧版 UXP](docs/arch-pro/uxp-3.png)](docs/arch-pro/uxp-3.png) | [![暖星新版桌面端最终成片](docs/arch-pro/desktop-3.png)](docs/arch-pro/desktop-3.png) |

<details>
<summary>查看测试素材与完整渲染参数</summary>

- **共同输入**：5602 × 5601 · 16 位 sRGB 银拱工程。`raw.png` 为未处理原始星点与去星背景线性叠加；`before.png` 为完成第 ①② 步分区缩星与亮星强化后的基准；全景裁取天空区域（5602 × 3800）缩放至 1400 × 950。
- **旧版 UXP 0.8.9**：单层柔焦镜（强度 `480%`、范围 `110%`、星核膨胀 `185%`、饱和度 `80%`、亮星门槛 `1.9`，入选 55 颗）。
- **MingStarSoft Pro 桌面端**：RTX 5080 OpenCL GPU 直出 16 位 TIFF，仅开启 **1 层「光学柔焦 1」**（物理线性光软膝模型 `opticalKnee`，中暗星响应 `90%`，强度 `480%`，范围 `100%`，星核膨胀 `132%`，星核强度 `100%`，核晕过渡 `60%`，星晕饱和度 `100%`，光晕保色 `85%`，并添加 1 个 U Point 排除左下角地灯）。

</details>

### 2. 45MP 横/竖构图对比（旧版引擎 vs 新版物理光学引擎）

同一份 45MP 16 位底图、相同主参数下，对比旧版 UXP 0.8.9 引擎（左）与新版物理光学引擎（右，前 700 颗星 · 中暗星响应 `20%` · 单层直出）：

[![DSC4289 动态切换对比：旧版 UXP 0.8.9 vs MingStarSoft Pro](docs/arch-pro/4289-uxp-vs-pro.gif)](docs/arch-pro/4289.png)

> 上图为 **旧版 UXP 0.8.9 ↔ MingStarSoft Pro** 同位置动态切换预览（点击动图可查看 [1860 × 1537 静态并排大图](docs/arch-pro/4289.png)）。

<details>
<summary>展开更多实拍案例：DSC4283 竖构图银核对比、四天区局部矩阵与手绘蒙版跟随</summary>

#### DSC4283 竖构图银核对比
[![DSC4283 竖构图银核实测：旧版 UXP 0.8.9 与 MingStarSoft Pro 最新引擎对比](docs/arch-pro/4283.png)](docs/arch-pro/4283.png)

#### 45MP 多天区局部与强度梯度（Photoshop 工作流示例）
[![MingStarSoft 全域 45MP 实机效果与多局部定位总览](docs/showcase-fullframe-overview.png)](docs/showcase-fullframe-overview.png)
[![MingStarSoft 全域 4 大典型天区 × 5 阶段逐级实机对比](docs/showcase-multiregion-matrix.png)](docs/showcase-multiregion-matrix.png)
[![MingStarSoft 天鹰盾牌银河暗裂隙五档强化柔焦对比](docs/showcase-ladder-DSC4288.png)](docs/showcase-ladder-DSC4288.png)
[![MingStarSoft 织女星与天琴座五档强化柔焦对比](docs/showcase-ladder-DSC4289.png)](docs/showcase-ladder-DSC4289.png)
[![MingStarSoft 绿气辉与暖橙红巨星五档强化柔焦对比](docs/showcase-ladder-DSC4274.png)](docs/showcase-ladder-DSC4274.png)
[![MingStarSoft 宽场银河全图柔焦与手绘蒙版精准跟随对比](docs/showcase-manual-mask.png)](docs/showcase-manual-mask.png)

</details>

### 3. 桌面端实机工作区

[![MingStarSoft Pro 实机界面：银拱与单层光学柔焦参数](docs/arch-pro/workspace.png)](docs/arch-pro/workspace.png)

原生黑曜石 × 瓷白高对比界面，支持 `原图 / 处理后 / 左右分屏` 16 位实时预览、OpenCL GPU / 多核 FP64 加速与 300MP 级低内存流式分带。

<a id="desktop"></a>
## 桌面端快速上手

### Windows

1. [下载 Windows x64 便携版](https://github.com/X2Ming/MingStarSoft-Pro/releases/download/v0.9.1-beta-windows-x64/MingStarSoft-Pro-0.9.1-beta-Windows-x64.zip)，完整解压后双击 `启动MingStarSoftDesktop.cmd`（处理本地 TIFF 无需启动 Photoshop）。
2. 如需在 Photoshop 中通过 **滤镜 → MingStarSoft → MingStarSoft Desktop…** 一键唤起，关闭桌面端后运行 `一键安装到Photoshop菜单.cmd`，再重启 Photoshop。

[![MingStarSoft Windows 3D 液滴启动动画预览](docs/windows-startup-liquid.gif)](docs/windows-startup-liquid.mp4)

> 原生 3D 液滴启动动画：独立启动或从 Photoshop 菜单打开时播放约 5 秒，后台同步加载图层，点击画布或按 `Esc` 可随时跳过（直接打开工程 / TIFF / Lab 或低资源环境下自动跳过）。[查看高清原片（MP4）](docs/windows-startup-liquid.mp4)

<details>
<summary>从源码构建 Windows 桌面端（PowerShell）</summary>

```powershell
.\desktop\build-desktop.ps1 -BundleNode
.\desktop\dist\MingStarSoftDesktop.exe
# 可选：安装到当前用户目录并注册 Photoshop 滤镜菜单
.\desktop\install-menu.ps1
```

</details>

<a id="macos"></a>
### macOS

支持 **macOS 13 及以上**原生 Swift 客户端（支持 Apple Silicon / Intel、多核 FP64 加速与原生 SceneKit 3D 液滴启动动画）。若 Release 未提供对应架构预编译包，可在仓库根目录一键构建（需 Xcode 命令行工具与 Node.js 22/24）：

```bash
bash desktop/macos/build-macos.sh --bundle-node
open desktop/dist-macos/MingStarSoftDesktop.app
```

> 详细依赖与 Lab 后端配置请参阅 [Mac 部署与开发说明](desktop/macos/开发说明.md)。

<a id="lab"></a>
### 单张原图：在 Lab 中离线 AI 去星

AI 组件按需安装，主程序包保持轻量。已有分离星点层或双 TIFF 时可直接跳过本节进入 [三步调整星点](#adjust)。

| 平台 | 首次启用 Lab |
| :--- | :--- |
| **Windows x64** | 打开顶部 **「Lab」→「自动下载并安装」**，自动校验 SHA-256 并部署；网络不便时可手动下载 [InDe Windows 离线包](https://github.com/Indigo2233/InDe-Suite/releases/download/v1.0.3-local/InDe-1.0.3-local-windows-x64.zip) 后点击 **「导入本地 ZIP…」** |
| **macOS** | 准备 Python 3、NumPy 与 ONNX Runtime，按 [Mac 部署说明](desktop/macos/开发说明.md) 配置本地后端与模型 |

打开 16 位 TIFF 或 Photoshop 像素层后，建议先在亮星与暗尘埃交界处做 512px 局部试算（按需开启反卷积、降噪再去星），确认去星背景无残留星环、星点层未带走星云结构后，点击 **「进入精调 →」**。

| Lab · 检查去星背景 | Lab · 检查提取的星点 |
| :--- | :--- |
| [![Lab · 检查去星背景](docs/engineering/ui/lab-background.png)](docs/engineering/ui/lab-background.png) | [![Lab · 检查提取的星点](docs/engineering/ui/lab-stars.png)](docs/engineering/ui/lab-stars.png) |

<a id="adjust"></a>
### 三步调整星点

从 Photoshop 进入时，选中独立星点层（或同时选中对齐的有星原图 + 去星图），选择 **文件 → 从 Photoshop 读取当前文档**。初次使用可先在 **「快速调整」** 预览全图，再切到 **「分步精调」**：

1. **① 分区缩星**：开启黑白银河蒙版（白色为银河内、黑色为银河外），用 Nik 风格 **银河 U Point** 控制点/控制线快速修正银核与地景交界，分别调节银河内外缩星力度或 1:1 ACR 自由曲线。
2. **② 亮星强化**：检查主星与星座骨架的层次；主星已足够突出时可直接跳过。需要提亮时先试「紧致」风格，在 100% 视图下核对星芯保色与紧邻双星。
3. **③ 光学柔焦**：从 **柔焦镜 1 号或 2 号** 起步（切换 1–4 号会联动强度、范围与星核膨胀，同时保留星核强度与核晕过渡）；需要针对单颗主星或局部区域微调时，用 **U Point** 添加「替换柔焦 / 添加柔焦 / 排除全局」。

<a id="layering"></a>
#### 如何让柔焦更有层次感：选星范围 × 中暗星响应

通透立体的星点层次不是把所有星一起糊大，而是把 **「哪些星参与柔焦」** 和 **「中暗星跟得有多紧」** 分开控制：

- **第一步：用「选星范围」+「选星过渡」划定参与边界**
  - **选星范围（`0–100%`）**：最左 0 颗、最右全选；低段用来精挑星座主星，高段快速覆盖中暗星，也可直接输入原始亮度排名前 N 颗。切换顶部 **「显示选星」/「仅看星点」**（拖动时青色表示新增、橙色表示移除），能一眼确认星座骨架是否完整入选。
  - **选星过渡（`%`）**：只渐隐排名边缘星点的权重，不削弱已充分入选的主星，让入选与未入选星点之间平滑衔接、没有生硬断层。
- **第二步：用「中暗星响应」（`0–100%`，默认 `45%`）拉开大小星梯度**
  - 在不推爆饱和主星的前提下，单独调节已入选的中亮星与较暗星的光晕存在感。如果还希望选区外的极细星带一点空气感，保持主滤镜克制，单独追加一层 **「细星轻柔」** 即可。

| 拍摄场景 | 选星范围建议 | 中暗星响应起点 | 画面判断依据 |
| :--- | :--- | :--- | :--- |
| **单张银河 / 深空** | 低到中段（聚焦主星与星座骨架），配适度选星过渡 | `20%–35%` | 暗尘埃带保持锐利层次，细星之间留有暗隙 |
| **常规星野** | 中段（覆盖主星与主要伴星），开选星过渡自然衔接 | `45%` | 主星有清晰亮芯，伴星层次分明不粘连 |
| **超广角银拱** | 中到高段（纳入更多中亮星），按需叠加「细星轻柔」 | `55%–80%` | 从 55% 往上微调，中亮星能勾出星座且银核不发灰时停下 |

| ① 分区缩星效果 | 同一视口的银河蒙版 |
| :--- | :--- |
| [![① 缩星效果](docs/engineering/ui/zone.png)](docs/engineering/ui/zone.png) | [![同一视口的银河蒙版](docs/engineering/ui/zone-mask.png)](docs/engineering/ui/zone-mask.png) |

| ② 亮星强化 · 查看入选星点 | ③ 光学柔焦 · 单独调节细星轻柔 |
| :--- | :--- |
| [![② 亮星强化 · 查看入选星点](docs/engineering/ui/selection-2-range.png)](docs/engineering/ui/selection-2-range.png) | [![③ 光学柔焦 · 单独调节细星轻柔](docs/engineering/ui/gentle-layer.png)](docs/engineering/ui/gentle-layer.png) |

<details>
<summary>展开查看更多桌面端界面：U Point 局部蒙版、自定义曲线与工程历史</summary>

| U Point · 设置范围与羽化 | 黑白预览 · 检查实际覆盖 |
| :--- | :--- |
| [![U Point · 设置范围与羽化](docs/engineering/ui/point-line.png)](docs/engineering/ui/point-line.png) | [![黑白预览 · 检查实际覆盖](docs/engineering/ui/mask-bw.png)](docs/engineering/ui/mask-bw.png) |

| 自定义缩星曲线 | 工程与调整历史 |
| :--- | :--- |
| [![自定义缩星曲线](docs/engineering/ui/zone-curve.png)](docs/engineering/ui/zone-curve.png) | [![工程与调整历史](docs/engineering/ui/history.png)](docs/engineering/ui/history.png) |

</details>

**保存与返回 Photoshop**：
- 保存 **`.msf` 工程** 可随时无损续编参数与完整调整历史。
- 从 Photoshop 读取的星空文档可点击 **「分层返回 PS」** 原位更新（保留手绘蒙版，支持单步撤销）。
- 本地 `.msf` 工程或双 TIFF 可点击右上角 **「分层导出到 PS」**，直接在 Photoshop 新建独立的 16 位分层文档（普通照片使用「导出到 PS」）；仅需单张成片时选 **「文件 → 导出 16 位成片 TIFF…」**。

<a id="uxp"></a>
## Photoshop 插件 0.8.9

面向习惯全程留在 Photoshop 内完成星点后期的用户，支持 Windows 与 macOS（Adobe Photoshop 25.0+，强烈建议使用带正确 RGB 色彩配置的 16 位文档）。

> **使用前提**：UXP 插件不含 AI 去星功能。请先通过 [桌面端 Lab](#lab)、StarXTerminator（SXT）、Siril（StarNet++）或 PixInsight 分离星点与去星背景。

| 安装包 | 适用方式 |
| :--- | :--- |
| [Windows 一键安装包（ZIP）](StarSoft-0.8.9-Windows.zip) | 完整解压后双击 `一键安装到Photoshop.bat`，重启 Photoshop（[详细教程](installer/安装教程.md)） |
| [macOS 插件包（ZIP）](StarSoft-0.8.9-macOS.zip) | 将 `com.xming.starsoft.local` 复制到 Photoshop 的 `Plug-ins` 目录，`Cmd + Q` 完全退出后重启（[详细教程](installer/安装与使用说明-macOS.md)） |
| [Creative Cloud 安装包（CCX）](StarSoft-0.8.9.ccx) | 双击通过 Adobe Creative Cloud 安装（Win / macOS 通用） |
| [免安装单文件脚本（PSJS）](MingStarSoft.psjs) | 在 Photoshop 选择 **文件 → 脚本 → 浏览** 直接运行 |

> **菜单名提示**：上述 0.8.9 ZIP / CCX 菜单名为 **增效工具 → StarSoft 星点柔焦**；当前源码构建版本为 **MingStarSoft 星点柔焦**（同一插件 ID，择一安装即可）。

### UXP 极简上手（4 步）

1. 下方放去星背景，选中上方黑底星点层（或按住 `Ctrl`/`Cmd` 同时选中对齐的有星原图 + 去星图）。
2. 第 ① 步保持 **「自然星野 · 推荐」**，点击「缩星并建立星点组」。
3. 主星偏弱时进第 ② 步生成强化组；否则可直接选中星点组跳至第 ③ 步。
4. 第 ③ 步从 `50%` 柔焦起步，按住眼睛图标对比，满意后一键生成顶层独立柔焦层（支持 `Ctrl+Z`/`Cmd+Z` 单步撤销）。

<details>
<summary>展开 UXP 风格参数速查、无损图层结构与专业调整手册</summary>

### 常见风格参数速查

| 风格取向 | 第 ② 步 · 亮星强化 | 第 ③ 步 · 亮星光学柔焦 | 适用场景 |
| :--- | :--- | :--- | :--- |
| **克制自然（推荐起步）** | 2–3 层滤色 · 星核 `30–70%` · 保色 `60%` | **PSF 星晕** · `180–240%` / `1.20×` · 滤色 · 过渡 `50%` | 写实深空/银心、注重尘埃锐度 |
| **饱满立体（常规出片）** | 5 层滤色 · 星核 `110–120%` · 分级 `60%` | **PSF 星晕** · `260–300%` / `1.40×` · 滤色 · 过渡 `50%` | 宽场夏/冬银拱、发社交媒体展示 |
| **浪漫电影柔焦镜感** | 3–5 层滤色 · 星核 `80–120%` · 保色 `55%` | **经典柔焦** · `280–380%` / `1.50×` · 远晕 `30%` · 滤色/线性减淡 | 突出冬季猎户/天鹅星座氛围感 |
| **极简星座骨架** | 纯黑手刷（仅点亮 6–15 颗星座主星） | **PSF 或经典** · 勾选 **跟随强化组蒙版** · 过渡 `0–30%` | 广角风光星空，避免杂星喧宾夺主 |

### 无损图层结构

```text
├── ↳ 星点柔焦 · 色相饱和度                         ← 第 3 步：剪贴调整层（自由调饱和度/色相）
├── ✨ 星点柔焦 · #<id> · N 颗 [· PSF 星晕]        ← 第 3 步：独立柔焦层（不含背景）
├── 📁 星点强化组 · N层 · [自选混合模式]            ← 第 2 步：穿透组 + 16 位纯黑/圆斑蒙版
│    ├── 星点强化 · 叠层 N
│    └── 星点强化 · 叠层 1（含高光保色与星核强化）
├── 📁 星点分层塑型组 · [自选混合模式]              ← 第 1 步：分区缩星容器
│    ├── 银河内星层 · 轻缩星保中星（+ 16 位银河蒙版）
│    ├── 银河外星层 · 强缩星与曲线
│    └── 原始星点 · <原层名>（隐藏备份）
└── 🖼 去星银河背景                                ← 位于星点组外，全程零改动
```

### 开始前的 3 项检查与专业要点

- **色彩配置与位深**：确认文档为 **16 位 RGB** 且已指定色彩配置（未标记时在 PS 执行 `编辑 → 指定配置文件`）。
- **含大地景构图**：打开插件前先在 PS 执行 **选择 → 天空**，避免地景拉偏银河自动色阶。
- **先曲线再几何缩星**：新建星点组默认开启 **按星点保护缩星**，为两条剪贴曲线写入星点保护蒙版；避免提前对像素层重度执行最小值滤镜导致细星丢失。
- **细星保留三档**：`自适应`（疏密平衡默认 65%）、`C 精简`（保护亮星与中亮星）、`D 丰富`（额外保护细星）。
- **星色恢复**：第 3 步高级微调支持 `0–200%` 星色恢复，星肩过曝或色差异常时自动减弱或跳过。

</details>

<a id="faq"></a>
## 常见问题

| 遇到的情况 | 排查建议 |
| :--- | :--- |
| 在 PS 里找不到入口 | 桌面端联动在 **「滤镜」** 菜单，UXP 插件在 **「增效工具」** 菜单；旧包请找 `StarSoft`，并确认安装到了当前运行的 PS 版本目录 |
| 主星合适，但中小星点没变化 | 检查 **选星范围**、强化蒙版与局部排除；已入选的中暗星调高 **「中暗星响应」**，未覆盖的极细星追加 **「细星轻柔」** |
| 勾选跟随强化蒙版后命中 0 颗 | 强化组当前为纯黑蒙版尚未涂白；先用白色柔边画笔在组蒙版点亮主星，或取消勾选跟随 |
| UXP 提示「亮底面积过大」 | 误选了包含银河背景的合并图层；改选独立黑底星点层，或同时选中「有星原图 + 去星图」 |
| 文档提示缺少 RGB 色彩配置 | 在 PS 执行 **编辑 → 指定配置文件**，选择与素材匹配的色彩空间（如 `sRGB IEC61966-2.1`） |
| Lab 组件安装失败 | Windows 可手动下载后使用 **「导入本地 ZIP…」**；macOS 请核对 Python、NumPy 与 ONNX Runtime 环境（见 [Lab 安装](#lab)） |

<a id="feedback"></a>
## 问题反馈与交流

欢迎提交 Issue 反馈问题或建议。为方便快速定位，建议附带：
- 操作系统版本、显卡型号（桌面端）或 Adobe Photoshop 版本（UXP / 联动）
- 素材尺寸、位深与色彩配置，以及复现步骤或界面截图

<a id="dev"></a>
## 工程文档与开发

桌面端与 UXP 插件共享 [星点核心引擎](plugin/engine.js)。完整架构、接口契约、构建与回归测试说明请查阅工程文档：

- [**工程总览**](docs/engineering/README.md) · [系统架构](docs/engineering/architecture.md) · [渲染管线](docs/engineering/rendering.md) · [接口契约](docs/engineering/contracts.md) · [界面图册](docs/engineering/ui-guide.md) · [构建指南](docs/engineering/development.md) · [验收清单](docs/engineering/verification.md)
- [**完整更新日志（CHANGELOG.md）**](CHANGELOG.md) · [桌面端架构](desktop/ARCHITECTURE-0.9.md) · [开发计划](desktop/PLAN.md)

<details>
<summary>展开本地构建与自动化回归测试命令（Node.js 22 / 24）</summary>

```powershell
# PowerShell · 构建 UXP 并运行全部插件回归测试
node scripts/build.cjs
if ($LASTEXITCODE -ne 0) { throw "UXP 构建失败" }
Get-ChildItem -Path ./tests -Filter *.cjs -File | Sort-Object Name | ForEach-Object {
    node $_.FullName
    if ($LASTEXITCODE -ne 0) { throw $_.Name }
}
```

```bash
# Bash · 构建 UXP 并运行全部插件回归测试
node scripts/build.cjs && (
  for f in tests/*.cjs; do node "$f" || exit 1; done
)

# 桌面端核心光学与局部控制测试（完整套件见 desktop/tests/）
node desktop/tests/v6-optical-knee.cjs
node desktop/tests/photo-gentle.cjs
node desktop/tests/upoint.cjs
```

macOS 原生测试套件：`bash desktop/macos/Tests/run-macos-tests.sh`。

</details>

## 许可证

本项目采用 **[MIT + NO CLAUDE License (MITNC-1.0)](LICENSE)**（`SPDX-License-Identifier: LicenseRef-MITNC-1.0`）。

- 除协议第 2 条排除主体（Anthropic, PBC 及其关联方、爬虫、训练/评测管线与模型）外，其他任何个人与组织均可按 MIT 风格条款自由使用、修改、分发与商用，并须在所有副本与衍生品中保留版权声明与第 2 条条款。
- 本协议属于源码可用（Source-Available）自定义协议，非 OSI 认证的开源协议；完整条款请参阅仓库根目录 [LICENSE](LICENSE)。

© 2026 X2Ming (X_ming) · [github.com/X2Ming](https://github.com/X2Ming)
