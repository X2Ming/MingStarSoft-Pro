# <img src="desktop/assets/MingStarSoft_Icon_128.png" width="54" align="absmiddle" alt=""> MingStarSoft Pro (MSF)

[![Desktop](https://img.shields.io/badge/Desktop-0.9.1%20Beta%202-1473e6)](https://github.com/X2Ming/MingStarSoft-Pro/releases)
[![Platform](https://img.shields.io/badge/Platform-Windows%20x64%20%7C%20macOS-lightgrey.svg)](#快速下载与安装)
[![Photoshop](https://img.shields.io/badge/Photoshop-25.0%2B%20(2024--2026)-31A8FF.svg)](#uxp)
[![License: MSF-NC-1.0](https://img.shields.io/badge/License-MSF--NC--1.0%20(Non--Commercial%20%2B%20NO%20CLAUDE)-red.svg)](LICENSE)
[![小红书](https://img.shields.io/badge/小红书-FF2442)](https://xhslink.com/o/77nmr7dIhcw)
[![抖音](https://img.shields.io/badge/抖音-161823)](https://v.douyin.com/9grIN93uoVk/)

**为银河、星座与深空照片打造的 16 位无损星点塑型与光学柔焦工具。**
分区缩星 → 亮星强化 → 物理光学柔焦，三步完成自然通透的星点质感。支持从单张原图直接离线 AI 去星起步，也支持与 Adobe Photoshop 双向无损分层联动。

[**下载 Windows x64 便携版**](https://github.com/X2Ming/MingStarSoft-Pro/releases/download/Pro-0.9.1-Windows-x64/MingStarSoft-Pro-0.9.1-Windows-x64.zip)　·　[**下载 macOS Apple 芯片版**](https://github.com/X2Ming/MingStarSoft-Pro/releases/download/Pro-0.9.1-macOS-arm64/MingStarSoft-Pro-0.9.1-macOS-arm64.zip)　·　[**下载 macOS Intel 版**](https://github.com/X2Ming/MingStarSoft-Pro/releases/download/Pro-0.9.1-beta.2-macOS-x64/MingStarSoft-Pro-0.9.1-beta.2-macOS-x64.zip)　·　[更新说明](https://github.com/X2Ming/MingStarSoft-Pro/releases)

[安装说明](#install) · [效果对比](#screens) · [三步上手](#adjust) · [柔焦层次指南](#layering) · [Photoshop 插件](#uxp) · [常见问题](#faq) · [问题反馈](#feedback) · [更多资料](#dev)

[![MingStarSoft Pro — 16 位无损星点塑型与光学柔焦](docs/mingstarsoft-pro-poster.jpg)](docs/mingstarsoft-pro-poster.jpg)

[![MingStarSoft Windows 3D 液滴启动动画预览](docs/windows-startup-liquid.gif)](docs/windows-startup-liquid.mp4)

[查看 Windows 版 3D 液滴启动动画（高清 MP4）](docs/windows-startup-liquid.mp4)

<a id="install"></a>

## 快速下载与安装

| 形态 | 适用平台 | 获取方式 | 适合人群 |
| :--- | :--- | :--- | :--- |
| **Windows 桌面版** | Windows 10 / 11 x64 | [**下载 ZIP**](https://github.com/X2Ming/MingStarSoft-Pro/releases/download/Pro-0.9.1-Windows-x64/MingStarSoft-Pro-0.9.1-Windows-x64.zip) · [安装说明](#windows) | 从单张原图开始去星、调整星点，或与 Photoshop 分层联动 |
| **Mac 桌面版** | macOS 13 及以上，Apple 芯片 | [**下载 ZIP**](https://github.com/X2Ming/MingStarSoft-Pro/releases/download/Pro-0.9.1-macOS-arm64/MingStarSoft-Pro-0.9.1-macOS-arm64.zip) · [安装说明](#macos) | 在 Mac 上独立处理 TIFF，或从 Photoshop 读取图层继续调整 |
| **Mac Intel 版** | macOS 13.5 及以上，Intel 芯片 | [**下载 Beta 2 ZIP**](https://github.com/X2Ming/MingStarSoft-Pro/releases/download/Pro-0.9.1-beta.2-macOS-x64/MingStarSoft-Pro-0.9.1-beta.2-macOS-x64.zip) · [安装说明](#macos) | 内置 x86_64 运行时，Lab 模型需另装 |
| **Photoshop 插件 0.8.9** | Windows / macOS，PS 25.0+ | [**下载与安装**](#uxp) | 已有星点层和去星背景，习惯在 Photoshop 中完成后期 |

### 从手上的素材开始

| 你手里的素材 | 推荐入口 | 下一步 |
| :--- | :--- | :--- |
| 一张有星原图，还没去星 | [**桌面端 · Lab 离线 AI**](#lab) | 一键去星分层（反卷积、降噪按需开启），直接进入精调 |
| 已对齐的有星图 + 去星图（双 TIFF） | [**桌面端精调**](#adjust) | 选择「文件 → 打开双 TIFF（原图 + 去星）」，跳过 Lab |
| Photoshop 里的独立星点层 + 去星背景 | [**桌面端**](#desktop) 或 [**UXP 插件**](#uxp) | 选中背景上方的黑底星点层；全流程留在 PS 内可用 UXP |
| 以前保存的 `.starsoft` 工程 | [**桌面端**](#desktop) | 直接打开，保留原有模型与历史参数，可另存为 `.msf` |

<a id="screens"></a>

## 实拍效果对比

[![银河星野处理前后对比，含蓝白主星、暖色亮星与蓝色伴星的同位置放大图](docs/arch-pro/milky-way-blink.png)](docs/arch-pro/milky-way-blink.png)

**本图使用最强档柔焦，方便看清处理前后的差异。** 亮星和中暗星的柔焦强度可以分级调节。实测中，用蒙版将两类星点分开处理，再略微降低中暗星的柔焦强度，能让主星更突出，细星之间的层次也更清楚。

每 2 秒切换一次，图下方为同位置局部放大。[查看 GIF 版](docs/arch-pro/4289-uxp-vs-pro.gif)

### 1. 银拱全景 · 从原图到成片

[![银拱实拍效果对比：原图、旧版 UXP 0.8.9 与 MingStarSoft 桌面端单层最终成片](docs/arch-pro/arch-compare.png)](docs/arch-pro/arch-compare.png)

同一张银拱，先做分区缩星和亮星强化，再叠加一层光学柔焦。点开下方大图，可以对照主星周围的光晕和银河暗尘埃带的细节。

#### 全景对照（点击查看无标注大图）

| 银拱原图 | MingStarSoft Pro 桌面端最终成片（单层柔焦） |
| :--- | :--- |
| [![银拱原始有星原图](docs/arch-pro/raw.png)](docs/arch-pro/raw.png) | [![MingStarSoft Pro 桌面端最终成片](docs/arch-pro/desktop.png)](docs/arch-pro/desktop.png) |

| 第 ② 步无柔焦基准（缩星 + 强化） | 旧版 UXP 0.8.9（单层柔焦镜） |
| :--- | :--- |
| [![第 ② 步缩星与亮星强化基准](docs/arch-pro/before.png)](docs/arch-pro/before.png) | [![UXP 0.8.9 单层柔焦成片](docs/arch-pro/uxp.png)](docs/arch-pro/uxp.png) |

**同位置局部对比**　点开原图，观察蓝色主星周围的小星，以及暖星光晕的颜色和过渡。

| 原图 | 第 ② 步无柔焦 | 旧版 UXP 0.8.9 | MingStarSoft Pro 单层成片 |
| :--- | :--- | :--- | :--- |
| [![蓝星原图](docs/arch-pro/raw-2.png)](docs/arch-pro/raw-2.png) | [![蓝星第 ② 步无柔焦](docs/arch-pro/before-2.png)](docs/arch-pro/before-2.png) | [![蓝星旧版 UXP](docs/arch-pro/uxp-2.png)](docs/arch-pro/uxp-2.png) | [![蓝星新版桌面端最终成片](docs/arch-pro/desktop-2.png)](docs/arch-pro/desktop-2.png) |
| [![暖星原图](docs/arch-pro/raw-3.png)](docs/arch-pro/raw-3.png) | [![暖星第 ② 步无柔焦](docs/arch-pro/before-3.png)](docs/arch-pro/before-3.png) | [![暖星旧版 UXP](docs/arch-pro/uxp-3.png)](docs/arch-pro/uxp-3.png) | [![暖星新版桌面端最终成片](docs/arch-pro/desktop-3.png)](docs/arch-pro/desktop-3.png) |

### 2. 银核与不同天区的局部对比

[![DSC4283 竖构图银核实测：旧版 UXP 0.8.9 与 MingStarSoft Pro 最新引擎对比](docs/arch-pro/4283.png)](docs/arch-pro/4283.png)

#### 不同天区的柔焦强度对比

[![MingStarSoft 全域 45MP 实机效果与多局部定位总览](docs/showcase-fullframe-overview.png)](docs/showcase-fullframe-overview.png)
[![MingStarSoft 全域 4 大典型天区 × 5 阶段逐级实机对比](docs/showcase-multiregion-matrix.png)](docs/showcase-multiregion-matrix.png)

#### 银河暗裂隙 · 从微弱到明显的光晕

[![MingStarSoft 天鹰盾牌银河暗裂隙五档强化柔焦对比](docs/showcase-ladder-DSC4288.png)](docs/showcase-ladder-DSC4288.png)

#### 织女星与天琴座 · 主星和伴星的层次

[![MingStarSoft 织女星与天琴座五档强化柔焦对比](docs/showcase-ladder-DSC4289.png)](docs/showcase-ladder-DSC4289.png)

#### 绿气辉与暖橙色亮星 · 星色变化

[![MingStarSoft 绿气辉与暖橙红巨星五档强化柔焦对比](docs/showcase-ladder-DSC4274.png)](docs/showcase-ladder-DSC4274.png)

#### 局部柔焦 · 用手绘蒙版控制范围

[![MingStarSoft 宽场银河全图柔焦与手绘蒙版精准跟随对比](docs/showcase-manual-mask.png)](docs/showcase-manual-mask.png)

### 3. 桌面端实机工作区

[![MingStarSoft Pro 实机界面：银拱与单层光学柔焦参数](docs/arch-pro/workspace.png)](docs/arch-pro/workspace.png)

切换「原图」「处理后」或「左右分屏」，放大检查星芯与光晕，再缩回全图判断星座轮廓。

<a id="desktop"></a>

## 桌面端快速上手

### Windows

1. [下载 Windows 版](https://github.com/X2Ming/MingStarSoft-Pro/releases/download/Pro-0.9.1-Windows-x64/MingStarSoft-Pro-0.9.1-Windows-x64.zip)，完整解压到新文件夹，双击 `启动MingStarSoftDesktop.cmd`。
2. 如需从 Photoshop 启动，先打开目标版本的 Photoshop，关闭桌面版，运行 `一键安装到Photoshop菜单.cmd`。重启 Photoshop 后选择「滤镜 → MingStarSoft」。

点击画布或按 `Esc` 可跳过启动动画。

<a id="macos"></a>

### macOS

1. [下载 Apple 芯片版](https://github.com/X2Ming/MingStarSoft-Pro/releases/download/Pro-0.9.1-macOS-arm64/MingStarSoft-Pro-0.9.1-macOS-arm64.zip) 或 [下载 Intel 版（macOS 13.5 起）](https://github.com/X2Ming/MingStarSoft-Pro/releases/download/Pro-0.9.1-beta.2-macOS-x64/MingStarSoft-Pro-0.9.1-beta.2-macOS-x64.zip)，解压后将 `MingStarSoftDesktop.app` 拖到「应用程序」。
2. 从「应用程序」打开。首次与 Photoshop 联动时，按系统提示允许自动化控制。

<a id="lab"></a>

### 单张原图：在 Lab 中离线 AI 去星

已有星点层或双 TIFF，可直接进入[三步调整星点](#adjust)。

| 平台 | 首次启用 Lab |
| :--- | :--- |
| **Windows x64** | 打开「Lab → 自动下载并安装」，也可以[下载官方组件包](https://github.com/Indigo2233/InDe-Suite/releases/download/v1.0.3-local/InDe-1.0.3-local-windows-x64.zip)后选择「导入本地 ZIP」 |
| **macOS** | 先安装 [Python 3](https://www.python.org/downloads/macos/)（建议 3.12），再打开「Lab → 自动下载并安装」。首次配置需要联网 |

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

想让亮星突出、细星保留层次，可以分别调整 **「哪些星参与柔焦」** 和 **「中暗星的光晕有多明显」**。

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

#### 局部蒙版、缩星曲线与工程历史

| U Point · 设置范围与羽化 | 黑白预览 · 检查实际覆盖 |
| :--- | :--- |
| [![U Point · 设置范围与羽化](docs/engineering/ui/point-line.png)](docs/engineering/ui/point-line.png) | [![黑白预览 · 检查实际覆盖](docs/engineering/ui/mask-bw.png)](docs/engineering/ui/mask-bw.png) |

| 自定义缩星曲线 | 工程与调整历史 |
| :--- | :--- |
| [![自定义缩星曲线](docs/engineering/ui/zone-curve.png)](docs/engineering/ui/zone-curve.png) | [![工程与调整历史](docs/engineering/ui/history.png)](docs/engineering/ui/history.png) |

**保存与返回 Photoshop**

- 保存 **`.msf` 工程** 可随时无损续编参数与完整调整历史。
- 从 Photoshop 读取的星空文档可点击 **「分层返回 PS」** 原位更新（保留手绘蒙版，支持单步撤销）。
- 本地 `.msf` 工程或双 TIFF 可点击右上角 **「分层导出到 PS」**，直接在 Photoshop 新建独立的 16 位分层文档（普通照片使用「导出到 PS」）；仅需单张成片时选 **「文件 → 导出 16 位成片 TIFF…」**。

<a id="uxp"></a>

## Photoshop 插件 0.8.9

Photoshop 25.0 及以上版本可用。先用[桌面端 Lab](#lab)、StarXTerminator、Siril 或 PixInsight 分离星点与背景，再在 Photoshop 中调整。

| 安装包 | 适用方式 |
| :--- | :--- |
| [Windows 一键安装包（ZIP）](https://raw.githubusercontent.com/X2Ming/MingStarSoft-Pro/main/StarSoft-0.8.9-Windows.zip) | 完整解压后双击 `一键安装到Photoshop.bat`，重启 Photoshop（[详细教程](installer/安装教程.md)） |
| [macOS 插件包（ZIP）](https://raw.githubusercontent.com/X2Ming/MingStarSoft-Pro/main/StarSoft-0.8.9-macOS.zip) | 将 `com.xming.starsoft.local` 复制到 Photoshop 的 `Plug-ins` 目录，`Cmd + Q` 完全退出后重启（[详细教程](installer/安装与使用说明-macOS.md)） |
| [Creative Cloud 安装包（CCX）](https://raw.githubusercontent.com/X2Ming/MingStarSoft-Pro/main/StarSoft-0.8.9.ccx) | 双击通过 Adobe Creative Cloud 安装（Win / macOS 通用） |
| [免安装单文件脚本（PSJS）](MingStarSoft.psjs) | 在 Photoshop 选择 **文件 → 脚本 → 浏览** 直接运行 |

安装 0.8.9 后，在「增效工具 → StarSoft 星点柔焦」中打开。

### UXP 极简上手（4 步）

1. 下方放去星背景，选中上方黑底星点层（或按住 `Ctrl`/`Cmd` 同时选中对齐的有星原图 + 去星图）。
2. 第 ① 步保持 **「自然星野 · 推荐」**，点击「缩星并建立星点组」。
3. 主星偏弱时进第 ② 步生成强化组；否则可直接选中星点组跳至第 ③ 步。
4. 第 ③ 步从 `50%` 柔焦起步，按住眼睛图标对比，满意后一键生成顶层独立柔焦层（支持 `Ctrl+Z`/`Cmd+Z` 单步撤销）。

### 常见风格参数速查

| 风格取向 | 第 ② 步 · 亮星强化 | 第 ③ 步 · 亮星光学柔焦 | 适用场景 |
| :--- | :--- | :--- | :--- |
| **克制自然（推荐起步）** | 2–3 层滤色 · 星核 `30–70%` · 保色 `60%` | **PSF 星晕** · `180–240%` / `1.20×` · 滤色 · 过渡 `50%` | 写实深空/银心、注重尘埃锐度 |
| **饱满立体（常规出片）** | 5 层滤色 · 星核 `110–120%` · 分级 `60%` | **PSF 星晕** · `260–300%` / `1.40×` · 滤色 · 过渡 `50%` | 宽场夏/冬银拱、发社交媒体展示 |
| **浪漫电影柔焦镜感** | 3–5 层滤色 · 星核 `80–120%` · 保色 `55%` | **经典柔焦** · `280–380%` / `1.50×` · 远晕 `30%` · 滤色/线性减淡 | 突出冬季猎户/天鹅星座氛围感 |
| **极简星座骨架** | 纯黑手刷（仅点亮 6–15 颗星座主星） | **PSF 或经典** · 勾选 **跟随强化组蒙版** · 过渡 `0–30%` | 广角风光星空，避免杂星喧宾夺主 |

<a id="faq"></a>

## 常见问题

| 遇到的情况 | 排查建议 |
| :--- | :--- |
| 在 PS 里找不到入口 | Windows 安装菜单后，在「滤镜 → MingStarSoft」打开。Mac 可从桌面版「文件 → 从 Photoshop 读取当前文档」进入。UXP 插件在「增效工具 → StarSoft 星点柔焦」 |
| Mac 首次打开提示无法验证开发者 | 在「系统设置 → 隐私与安全性」中查看打开选项。当前测试版尚未公证 |
| 主星合适，但中小星点没变化 | 检查 **选星范围**、强化蒙版与局部排除；已入选的中暗星调高 **「中暗星响应」**，未覆盖的极细星追加 **「细星轻柔」** |
| 勾选跟随强化蒙版后命中 0 颗 | 强化组当前为纯黑蒙版尚未涂白；先用白色柔边画笔在组蒙版点亮主星，或取消勾选跟随 |
| UXP 提示「亮底面积过大」 | 误选了包含银河背景的合并图层；改选独立黑底星点层，或同时选中「有星原图 + 去星图」 |
| 文档提示缺少 RGB 色彩配置 | 在 PS 执行 **编辑 → 指定配置文件**，选择与素材匹配的色彩空间（如 `sRGB IEC61966-2.1`） |
| Lab 组件安装失败 | [查看首次安装步骤](#lab)。Mac 用户安装 Python 后重新打开应用，再联网重试 |

<a id="feedback"></a>

## 问题反馈与交流

更多星空摄影作品，欢迎来我的[小红书](https://xhslink.com/o/77nmr7dIhcw)和[抖音](https://v.douyin.com/9grIN93uoVk/)看看。

请在 [GitHub Issues](https://github.com/X2Ming/MingStarSoft-Pro/issues) 留下系统版本、操作步骤和截图。涉及 Photoshop 联动时，请一并写上 Photoshop 版本。

<a id="dev"></a>

## 更多资料

[实拍与调整指南](docs/guide.md) · [界面图册](docs/engineering/ui-guide.md) · [更新日志](CHANGELOG.md) · [工程文档](docs/engineering/README.md) · [构建指南](docs/engineering/development.md)

## 许可证

[MingStarSoft Non-Commercial + NO CLAUDE License（MSF-NC-1.0）](LICENSE) · © 2026–2027 [X2Ming](https://github.com/X2Ming)
