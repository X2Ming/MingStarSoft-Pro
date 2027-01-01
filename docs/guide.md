# MingStarSoft Pro 实拍与调整指南

[返回下载与安装](../README.md)

<a id="screens"></a>
## 实拍效果对比

### 1. 5602 × 5601 银拱全流程对比：原始原图 vs 桌面端单层光学柔焦

[![银拱实拍效果对比：原始原图、旧版 UXP 0.8.9 与 MingStarSoft 桌面端单层最终成片](arch-pro/arch-compare.png)](arch-pro/arch-compare.png)

同一份 **5602 × 5601 · 16 位银拱**全流程直出：左侧为未处理的原始有星原图，右侧为桌面端完成分区缩星与亮星强化后，**仅叠加 1 层物理光学柔焦**的最终成片——0 等主星不过曝膨胀、中亮星勾勒出清晰星座骨架、银河暗尘埃带保持通透不发灰。

#### 全景实际图（点击查看无标注大图）

| 原始银拱原图（未处理） | MingStarSoft Pro 桌面端最终成片（单层柔焦） |
| :--- | :--- |
| [![银拱原始有星原图](arch-pro/raw.png)](arch-pro/raw.png) | [![MingStarSoft Pro 桌面端最终成片](arch-pro/desktop.png)](arch-pro/desktop.png) |

| 第 ② 步无柔焦基准（缩星 + 强化） | 旧版 UXP 0.8.9（单层柔焦镜） |
| :--- | :--- |
| [![第 ② 步缩星与亮星强化基准](arch-pro/before.png)](arch-pro/before.png) | [![UXP 0.8.9 单层柔焦成片](arch-pro/uxp.png)](arch-pro/uxp.png) |

**同位置 1:1 原像素局部对比**（420 × 260 未缩放）：重点观察蓝色主星周围的伴星层次、暖星外晕的平滑衰减与色彩保持。

| 原始原图 | 第 ② 步无柔焦 | 旧版 UXP 0.8.9 | MingStarSoft Pro 单层成片 |
| :--- | :--- | :--- | :--- |
| [![蓝星原始原图](arch-pro/raw-2.png)](arch-pro/raw-2.png) | [![蓝星第 ② 步无柔焦](arch-pro/before-2.png)](arch-pro/before-2.png) | [![蓝星旧版 UXP](arch-pro/uxp-2.png)](arch-pro/uxp-2.png) | [![蓝星新版桌面端最终成片](arch-pro/desktop-2.png)](arch-pro/desktop-2.png) |
| [![暖星原始原图](arch-pro/raw-3.png)](arch-pro/raw-3.png) | [![暖星第 ② 步无柔焦](arch-pro/before-3.png)](arch-pro/before-3.png) | [![暖星旧版 UXP](arch-pro/uxp-3.png)](arch-pro/uxp-3.png) | [![暖星新版桌面端最终成片](arch-pro/desktop-3.png)](arch-pro/desktop-3.png) |

### 2. 45MP 横/竖构图对比（旧版引擎 vs 新版物理光学引擎）

同一份 45MP 16 位底图、相同主参数下，对比旧版 UXP 0.8.9 引擎（左）与新版物理光学引擎（右，前 700 颗星 · 中暗星响应 `20%` · 单层直出）：

[![DSC4289 动态切换对比：旧版 UXP 0.8.9 vs MingStarSoft Pro](arch-pro/4289-uxp-vs-pro.gif)](arch-pro/4289.png)

> 上图为 **旧版 UXP 0.8.9 ↔ MingStarSoft Pro** 同位置动态切换预览（点击动图可查看 [1860 × 1537 静态并排大图](arch-pro/4289.png)）。

<details>
<summary>展开更多实拍案例：DSC4283 竖构图银核对比、四天区局部矩阵与手绘蒙版跟随</summary>

#### DSC4283 竖构图银核对比
[![DSC4283 竖构图银核实测：旧版 UXP 0.8.9 与 MingStarSoft Pro 最新引擎对比](arch-pro/4283.png)](arch-pro/4283.png)

#### 45MP 多天区局部与强度梯度（Photoshop 工作流示例）
[![MingStarSoft 全域 45MP 实机效果与多局部定位总览](showcase-fullframe-overview.png)](showcase-fullframe-overview.png)
[![MingStarSoft 全域 4 大典型天区 × 5 阶段逐级实机对比](showcase-multiregion-matrix.png)](showcase-multiregion-matrix.png)
[![MingStarSoft 天鹰盾牌银河暗裂隙五档强化柔焦对比](showcase-ladder-DSC4288.png)](showcase-ladder-DSC4288.png)
[![MingStarSoft 织女星与天琴座五档强化柔焦对比](showcase-ladder-DSC4289.png)](showcase-ladder-DSC4289.png)
[![MingStarSoft 绿气辉与暖橙红巨星五档强化柔焦对比](showcase-ladder-DSC4274.png)](showcase-ladder-DSC4274.png)
[![MingStarSoft 宽场银河全图柔焦与手绘蒙版精准跟随对比](showcase-manual-mask.png)](showcase-manual-mask.png)

</details>

### 3. 桌面端实机工作区

[![MingStarSoft Pro 实机界面：银拱与单层光学柔焦参数](arch-pro/workspace.png)](arch-pro/workspace.png)


| Lab · 检查去星背景 | Lab · 检查提取的星点 |
| :--- | :--- |
| [![Lab · 检查去星背景](engineering/ui/lab-background.png)](engineering/ui/lab-background.png) | [![Lab · 检查提取的星点](engineering/ui/lab-stars.png)](engineering/ui/lab-stars.png) |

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
| [![① 缩星效果](engineering/ui/zone.png)](engineering/ui/zone.png) | [![同一视口的银河蒙版](engineering/ui/zone-mask.png)](engineering/ui/zone-mask.png) |

| ② 亮星强化 · 查看入选星点 | ③ 光学柔焦 · 单独调节细星轻柔 |
| :--- | :--- |
| [![② 亮星强化 · 查看入选星点](engineering/ui/selection-2-range.png)](engineering/ui/selection-2-range.png) | [![③ 光学柔焦 · 单独调节细星轻柔](engineering/ui/gentle-layer.png)](engineering/ui/gentle-layer.png) |

<details>
<summary>展开查看更多桌面端界面：U Point 局部蒙版、自定义曲线与工程历史</summary>

| U Point · 设置范围与羽化 | 黑白预览 · 检查实际覆盖 |
| :--- | :--- |
| [![U Point · 设置范围与羽化](engineering/ui/point-line.png)](engineering/ui/point-line.png) | [![黑白预览 · 检查实际覆盖](engineering/ui/mask-bw.png)](engineering/ui/mask-bw.png) |

| 自定义缩星曲线 | 工程与调整历史 |
| :--- | :--- |
| [![自定义缩星曲线](engineering/ui/zone-curve.png)](engineering/ui/zone-curve.png) | [![工程与调整历史](engineering/ui/history.png)](engineering/ui/history.png) |

</details>

**保存与返回 Photoshop**：
- 保存 **`.msf` 工程** 可随时无损续编参数与完整调整历史。
- 从 Photoshop 读取的星空文档可点击 **「分层返回 PS」** 原位更新（保留手绘蒙版，支持单步撤销）。
- 本地 `.msf` 工程或双 TIFF 可点击右上角 **「分层导出到 PS」**，直接在 Photoshop 新建独立的 16 位分层文档（普通照片使用「导出到 PS」）；仅需单张成片时选 **「文件 → 导出 16 位成片 TIFF…」**。

<a id="uxp"></a>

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
