<!-- SPDX-License-Identifier: LicenseRef-MITNC-1.0 -->
<!-- Copyright (c) 2026 X2Ming -->

# MingStarSoft (MSF) Desktop · Lab 0.9.1 beta · U Point 4 + Photo 验证记录

## 2026-12-30 跨端合并版

- Windows x64，RTX 3050 Ti Laptop，节省内存模式，4283 实拍 5504 × 8256，RGB16。原始检测 64924 个，筛得常规 15789、额外极细 47040。强化 30 与柔焦 500 独立，显式跟随后 30。自动 500 的局部正选命中 5，减选命中 495。开启极细后两步分别全选 62829。
- 工作进程热态拖动中位数，常用范围强化 8.5 ms、柔焦 11.3 ms，接近全选时 41.9 ms、38.8 ms。全部入选的柔焦预览精算 5.54 s，16 位整图合成 14.34 s，进程峰值 718 MiB。原像素核查与导出相同位置 704 × 430 裁片逐字节一致。时间不含 Lab 推理、屏幕显示或 TIFF 文件编码。
- 4283 原尺寸裁片上，WPF 滑块、曲线、选星、蒙版连续拖动，单次历史与重开一致。旧工程、预设、图层回读、全内存和分带输出、OpenCL 与 CPU 对照通过。六种通用柔焦和单图 PS 脚本由模拟接口验证。
- 4270 只有屏幕截图。已用 4283 同类星点验证宽晕过渡，未验证 4270 原始工程。macOS 仅静态语法、构建脚本、模块和共享渲染器检查，未在原生设备编译运行。未将 3 亿像素或真实 Photoshop 单图往返记作通过。

## U Point 4 历史验证

2026-12-30，三步共六个滤镜、九个子蒙版的 WPF 界面通过保存、重开、撤销和重做。使用 4283 原尺寸裁片。减选测试通过注入工具栏记录的 Alt 状态和实际落点函数完成。未模拟物理键盘。

六滤镜 RGB16 的常规与分带结果逐像素一致。多强化层和自定义柔焦在本机 CPU、OpenCL 的测试中最大通道差为 0。PS 分层输出已做平面重组和脚本模拟，未在 Photoshop 宿主中重新写入。

4283 的 5504 × 8256 双层 16 位工程在本机首次读入及建表用时 10.78 秒。六滤镜渲染 14.18 秒，移动一处柔焦控制点重算 4016614 像素，用时 0.43 秒。工作进程峰值 3061 MiB。原像素检查的 224 × 224 区域与整图预览最大通道差为 0。数值不含 Lab 模型推理。

## 0.9.1 原版验证记录

本机为 Windows x64、Ryzen 7 5800H、16 GB 内存、RTX 3050 Ti Laptop 4 GB。性能数据只代表本机各轮的实际负载。完整实拍、测试工程与截图单独保存在开发机，不随源码包分发。

|项目|已验证结果|
|---|---|
|05 模型与运行环境|从用户提供的 05 离线包读取 InDe 1.0.3。打包时对照其 manifest 逐文件检查 InDeBackend SHA-256，三个模型摘要另存于 Intermediate/05-lab/models.json。|
|计算与错误路径|7 项 Lab 测试通过，覆盖输入和透明边缘、取样、拼接、超宽分带、小图、参数与文件异常、自动回退。原有 37 项在前两轮均通过。并发大图压力下发现历史抽屉按时间轮询会漏掉已渲染帧，改为监听 SizeChanged，原高度变化阈值、虚拟化与解绑断言不变，独立复测连续三轮通过。|
|05 一致性|4283 的 768 × 640 区域在 CPU 和 DirectML 各自对照原 05，最大绝对误差不超过一个 RGB16 数值单位。480 × 384 的反射填充经修复后，反卷积、无星底图和星点与原版 CPU 结果逐通道完全相同。|
|4283 全图|5504 × 8256，RGB16，sRGB，300 dpi。默认自动 PSF、星 0.35、非星 0.25，反卷积和去星各 294 块。DirectML 分别耗时 804.16 秒与 482.29 秒。含启动共 1288.93 秒，推理进程峰值工作集 2065.6 MiB，不含显存或 Photoshop。此轮早于大图映射优化。|
|图层与工程|全图分带与导出 TIFF 像素相同，ICC 保留。原图、反卷积、无星、星点及精调五类对比已留档。普通工程三步结束后重开 RGB16 校验相同。另存的 v3 工程含 11 条记录、两处联动和一处局部强化，重开逐像素一致。|
|精确重组|05 默认的底图不保证加回星点后数值相等。选用配套底图后，4283 的 136323072 个通道值均与分离前一致。首次计算约 2.45 秒，复用约 0.29 秒。原大检查亮星周围仍可能有去星残余，建议按图选择底图。|
|WPF 与 Photoshop|480 × 384 实拍裁片完成当前原图快照、取消清理、全三模型、滤色、四层导出和工程重开。Photoshop 2027 新建的 16 位、8 位及透明 16 位文档全部通过，已校验三模型写回、精调返回、原图变化拒写与临时文档关闭。|
|3 亿像素|20000 × 15000，采用 4283 重复铺排作为压力输入。独立读写及取样探针峰值由 3599.8 MiB 降至 460.6 MiB，耗时从 16.30 增至 31.24 秒，回读 SHA-256 一致。此项未运行神经网络。出包时长测已完成 TIFF 导入，DirectML 运行中切到 CPU 重算，推理、导出与重开整体结论另行记录。|

## 复验入口

1. Build.cmd 生成 dist，Check.cmd 使用随包运行环境执行 Lab 数值检查和原有回归。有实拍原始缓存时可在 QA/raw 中提供 pair.bin 与 bg.bin。
2. 在 Source/desktop 内用 Windows PowerShell 的 -STA 模式运行 tests/lab-window.ps1，指定 -Tiff 和新建的 -Scratch 路径。-Cpu、-Three、-Screen、-CheckOriginal 和 -IncludeCancel 可组合验证。-SkipPreview 适合大图。输出保留在指定的测试目录。
3. tests/native-lab.cjs 是可选的本地真机验收脚本。它在独立目录生成 check.psjs，需在 Photoshop 确认执行，只用新建的临时文档。自动回归不调用它。
4. 数值与资源记录见 Intermediate/05-lab。300MP-io 两项只测缓冲区。对照数值请同时记录图幅、设备和版本，避免把缓存时间当作推理耗时。

---

# StarSoft Desktop 0.9.0 beta · Windows x64 历史验收报告

2026-12-30 本机复验。目录以工作区 StarSoft-4283 为起点，以下 QA、tools、Research 与 Delivery 均位于工作区根目录。旧版记录保留在 [01 的 VALIDATION](../../baseline/StarSoft/Source/desktop/VALIDATION.md)。

## 交付与结论

[免安装压缩包](../../Delivery/StarSoft-Desktop-0.9.0-beta-Windows-x64.zip) 共 36,445,375 字节。SHA-256 为 `6CF3F9D1474E344B00BE1EEE5D75AF0D7FC3134E9DF7B1B56A93796D9788D9FF`。包内为 StarSoftDesktop 目录下的 18 个运行及许可文件，以及项目说明.txt 和更改记录.txt。完整解压后从该目录启动 StarSoftDesktop.exe。保留 0.8 用户数据与原 Photoshop 菜单。未安装、覆盖、提交或推送。

- **通过**　全图 2 号，仅指定主星替换为 4 号，0%、50%、100% 的桌面 RGB16 均符合端点规则。4 个工程用解压版重新打开并导出，像素摘要全匹配。自动回归最后两轮各 37/37 项通过。真实 Photoshop 通过小图图层保留、PSD 重开、撤销、双层输入和 4283 连续更新。
- **性能目标部分达到**　45.44 MP 单星局部权重松手至 WPF 接收最新画面的中位耗时 80.42 ms，28/32 次不超过 100 ms。最慢 151.34 ms。初次打开、全局重画、完整输出与 PS 回写单独计时。该目标没有覆盖这些重操作。
- **仍有限制**　PS 与桌面合成存在最多 11/65535 的差异。小暖星在推荐设置下白核变宽。仅有 1 组实拍、1 台真机。300 MP 使用合成图，未对该大图做真实 PS 读写。各项细节见下文。
- [源码变更清单](../../源码变更清单.md) · [工程说明](PLAN.md) · [合成顺序](DESIGN-0.9.0.md) · [PS 回写设计](REEDIT-0.9.md) · [机器可读汇总](../../QA/acceptance-report.json) · [阶段记录](../../PROGRESS.md)

## 先看 4283

1. [离线画质对比](../../QA/Proofs/index.html) 中选择单星替换或分档与保色。拖动分界比较，选冷色主星、暖色亮星、中亮星、细星密集区、银河暗部或全图。局部为 320 × 320 原图取样，RGB16 直接量化到 8 位显示。全图预览长宽各 1/4。Chrome 离线检查 48 个图像、交换、放大、空格和窄屏显示，以及 [径向曲线](../../Research/Optics/4283-径向曲线.html) 的四组快捷对照与 RGB 通道。见 [检查结果](../../QA/Proofs/verified.json)。
2. 将 [4283-v3-Replace.starsoft](../../QA/4283/Projects/4283-v3-Replace.starsoft) 拖至 EXE。第③步使用全局 2 号、仅指定星点和局部 4 号。通过历史抽屉切换全局、旧添加、0%、50%、100%。按住 M 看权重，用原像素核查放大。另一份 [4283-v3-Colour.starsoft](../../QA/4283/Projects/4283-v3-Colour.starsoft) 保存五档和星肩保色对照。对比工程较大，均自带源像素。
3. [5 份全分辨率 TIFF](../../QA/4283/TIFF) 分别为全图 2 号、替换 0/50/100% 及分档保色后替换 100%。校验见 QA/fixtures.log，保留 sRGB ICC 和 300 dpi。[01 基准](../../baseline/StarSoft) 与 [同一批未改动输入](../../QA/jobs/4283) 单独留档。所有测试与研究文件都在交付 ZIP 以外。

## 环境与来源

Windows 11 中文版，AMD Ryzen 7 5800H 8 核 16 线程，16 GB 内存，NVIDIA GeForce RTX 3050 Ti Laptop 4 GB，驱动 610.88，Node v24.16.0，WPF 与 .NET Framework，Photoshop 2027。4283 为一组 5504 × 8256、RGB16、sRGB 的有星原图与去星背景，共 45,441,024 像素。05 Lab 独立保留。本轮未合并其代码或安装包。

基准使用 01 所含 beta@3752759 的完整工作区，含原 UPoint.cs 与 upoint.cjs 等未提交内容。[207 条 SHA-256](../../QA/baseline/verification-final.json) 逐一匹配。用原 Open-4283.cmd 启动，路径与进程见 QA/baseline。首个 after.rgb 在 34.133 s 时出现，预览 1/2，WPF 与 Node 的峰值分别为 531,673,088、817,614,848 字节。QA/original/run.json 原工作进程全尺寸首次打开 12.128 s，快速 7.846 s，热全图 2 号 2.079 s、原添加 2.672 s，峰值约 3255 MiB。各测试终点和倍率不同，不能直接按启动时间计算提速倍数。

## 分阶段结果与回归

|记录|通过 / 总计|覆盖与修复|
|---|---:|---|
|[接手](../../QA/base/tests.json)|19 / 21|桌面原有 10 项全通过。check-menu 仍断言旧饱满默认，field 混用了参考颜色与星晕固有饱和度。按 01 的紧致默认和固定固有饱和度修正两项测试，另做原版像素对照。|
|[① 局部](../../QA/s1/tests.json)|22 / 22|先保留 stage1-before.log。单星加入、排除与自动、跟随或原表、锁定与分离取样、重叠和联动。局部强化共用同一套选星。|
|[② 缩星和保色](../../QA/s2c/tests.json)|24 / 24|stage2-before.log 记录五档缺口。首轮 WPF 测试环境缺 Get-FileHash，改为 .NET 流式校验。s2b/ring-before.log 复现亮环，限制星肩扩展后重算。|
|[③ 性能和交互](../../QA/s3/tests.json)|29 / 29|局部前后范围及星晕外延、移动、删除、禁用与缓存失效。WPF 交互、分屏、原像素、并发和回退。|
|[④ 预设与 PS](../../QA/s4/tests.json)|35 / 35|带位置和不带位置的预设、跨图解除锚点、冲突、取消与其他图层保护。修正 0.35% 小半径往返精度。|
|[内存压力下的失败记录](../../QA/final/tests.json)|27 / 36|PS 测试后可用内存约 1.3 GiB，700 × 500 等小样本意外切到分带，9 项失败。修复小图预算与测试，增加 v3-memory，保留原失败日志。|
|[修复后](../../QA/acceptance/tests.json)与[发布构建](../../QA/shipped/tests.json)|37 / 37 和 37 / 37|原桌面 10 项、共享引擎 11 项、专项 16 项。发布构建的所有回归退出码为 0。另测解压包、真实 PS、实拍和合成大图。|

完整命令、耗时和各项日志在对应目录的 tests.json 和同名 log。阶段快照另存 QA/milestones。QA/fullpath 补测 review、restore、large-render、manual-window 与 compare-perf，7 个快速调整输出与 01 摘要一致。共享引擎实拍另用 QA/release 与 QA/original 比较快速、2 号、旧添加三条路径。

- WPF 的 v3-geometry、v3-multi、v3-window、v3-interaction 实测点线混用、四向拉伸、等比缩放、旋转、虚线、独立取样、联动、删除、M、方括号、快捷键与编辑框、分屏、偏好和历史。第②、③步各可容纳 32 个对象。32 对象小图样例本轮内存增量约 25.18 MiB。独立 [UI 交互演示](../../UI-Preview/index.html) 按原版改成多点多线，checks 下另有 36 组检查。原生程序未加载浏览器或 React 运行时。
- v3-selection、v3-grades、v3-dirty、v3-accelerate 覆盖同配方或不同配方、非线性混合、排除和叠加、全局关闭、无命中、单星豁免、全量和增量、普通与分带、原像素和输出。小图 CPU 与 GPU 的 16 个适用组合最大差 0，gpu.log 的冷、热对照最大差 0。64 行边界对照最大差 0，无非零误差坐标。移动等序列分别用普通 CPU、分带 CPU、分带 GPU 与整帧重算核对。QA/real-ui 自动档重开时预览从 1/2 变 1/4，RGB16 一致。低内存档 1/4 重开后预览和成片均一致。
- v3-stability 在普通、分带分别注入写满、显卡缺失和失败、星表损坏、源图变化、迟到帧及 17 次连续局部操作。v3-memory 用 8、16、64 GB 预算模拟不同机器。可用内存低于保留量时，小图分配最多使用余量的 10%，仍尊重显式省内存。QA/tiny-compare.jsonl 小图 8 次渲染读写合计从约 120 降至 20 MiB，其中写入由 26.09 降至 10.07 MiB，两次采样的进程峰值均值增加约 24 MiB。磁盘写满与显卡故障为受控注入。

## 实拍画质

- 取左上角为原点，坐标从 0 开始。主星约 (3658.38, 1761.21)，区域半径 0.35%，按星表身份锁定。每张图比较 136,323,072 个 RGB16 通道。[端点比较](../../QA/release/compare.json) 中 0% 等于 01 全图 2 号，50% 等于两个完整端点逐通道相加除以二后四舍五入，两项全图与边界最大差均为 0。100% 相对 0% 仅变动 622,794 个通道，最远 262.2363 px，范围外差值为 0。最大效果量 27,361 出现在 (3685,1752,R)，属于主星的预期变化。
- 01 用先排除再添加模拟 4 号会同时截去部分弱权重。相对此旧办法有 18,852 个通道不同，最大 7，位于 (2434,529,R)。该结果只用于解释差异。以原版全局、真实替换端点和指定区域外保持原值为正式判据。
- [五档与星色研究](../../Research/Optics/缩星与柔焦优化研究.md) 含六张参考图的观察、固定星表、缩星亮度保留率、背景、核肩 RGB 及测量定义。试验 C 采用 D 细星保护，权重 5、30、72、100、135，星核保色和过渡各 65。蓝主星从分档 2 号改 4 号，半高直径 56.18 → 85.84 px，中心扣底 Y 为 0.59477 → 0.59478。4 号径向亮度最大回升由试验 B 的 0.04498 降到 0.00208。暖主星 2 号白核等效直径从 01 的 15.10 降至 4.65 px。较小暖星 (5214,732) 白核从 1.60 增至 3.39 px，单通道回升 0.01363。保色根据未饱和星肩估计，无法还原已完全剪切的真实颜色。旧工程保持原参数。
- QA/Proofs/Local 的首阶段端点与 QA/release 复验一致。QA/Proofs/FinalColour 对照实拍原图、原版 2 号、分档保色 2 号和局部 4 号。1:1 取样另外包含 (1763,2586)、(2080,1760)、(1120,7520)。原始数值取自 QA/colour3、Research/Optics 的 CSV 与 QA/4283/TIFF。

## 速度与内存

### 解压版 WPF 实测，4283 真实照片

测量程序从 QA/portable/中文 路径/StarSoftDesktop 加载发布版程序集与 node.exe。强制优先省内存，缩放 1/4，画面 1376 × 2064。给已经指定的单星调整局部 Op，变化区域为 164 × 164 预览像素。从结束调节到界面调度器接受最新像素计时，不含显示器扫描。进程工作集峰值各自采集，不能当作同时占用，也不含 PS 与显存。

|记录|工程首帧|次数|中位 ms|最慢 ms|≤100 ms|WPF 峰值 MiB|计算进程峰值 MiB|
|---|---:|---:|---:|---:|---:|---:|---:|
|[现场新建星表](../../QA/portable-real/latency.json)|41.577 s|16|78.71|151.34|14|300.85|578.77|
|[预放有效星表](../../QA/portable-warm/latency.json)|12.400 s|16|80.74|125.75|14|294.47|580.22|

第一轮与回归同时进行，原日志标为 warm project，复核实际读写路径后发现测试工具预放星表的位置有误。已改为 DataRoot/catalog-v1 并重新测第二轮。两次打开时间不能用于单独推算缓存增益。连续触发 47 次更新后，以最后一次结果核对原尺寸摘要。全量计算不会被每次拖动重复触发，旧帧不能覆盖最新画面。

[重开 4 个工程](../../QA/portable-projects/checks.json) 使用解压版和 1/4 预览，v1 全局、v2 添加、v3 替换、v3 分档保色分别恢复 2、3、6、5 个历史状态。打开耗时 13.58、14.14、14.77、21.45 s，导出并计算摘要耗时 5.23、7.56、6.10、7.01 s。分别匹配 original/global2、original/legacyAdd、release/replace100、colour3/hero。另测解压版 700 × 500 混合点线工程和 TIFF。

### 引擎分项，4283 真实照片

|操作|全尺寸|1/2 分带预览|
|---|---:|---:|
|优化前，同功能连续调权重中位，3 次|6242.6 ms|1802.9 ms|
|优化后，首次指定 4 号|192.58 ms|122.10 ms|
|变更权重，16 次中位 / 最慢|53.37 / 96.04 ms|33.56 / 71.38 ms|
|缓存命中且参数未变|18.26 ms|16.90 ms|
|原像素局部核查 384 × 384|89.63 ms|84.42 ms|
|全图改 3 号|1341.18 ms|418.70 ms|
|原尺寸导出像素缓冲|215.83 ms|5157.83 ms|
|工作进程峰值 / 暂存|3193.76 / 523.64 MiB|1002.86 / 392.84 MiB|

数据取自 QA/pre3-full、pre3-half、[cl-full](../../QA/cl-full/timings.json) 与 [cl-half](../../QA/cl-half/timings.json)。优化前为第二阶段已有替换功能的版本，01 无该操作。为覆盖不同分支，perf.cjs 在实际可用量满足条件时将 QA 进程看到的可用内存调整为至少 7.8 GiB 或 4.3 GiB，未写入产品。全尺寸打开命中星表 3.762 s，首张全局 4.740 s。半尺寸新建星表 11.809 s，首张全局 13.146 s。计数器包含嵌套函数，不能直接相加。全尺寸第一次全局的选星 46.56 ms、GPU 星晕 357.18 ms、合成 1080.87 ms、同步写入约 399 ms。局部只计算受影响星与前后外延，双端点缓存限制 12 MiB，星表磁盘预算 768 MiB。分带预览是缩小估算，原像素核查与输出仍按原尺寸重算。

### 300 MP 合成，单独列示

QA/stress 由 4283 平铺成 20000 × 15000，455,355 颗参考星，1/8 预览。冷首帧 322.87 s，全尺寸输出结束累计 429.02 s，工作进程峰值 1570 MiB，该阶段磁盘增量约 3.67 GiB。分层准备独立运行 214.46 s，峰值 1428 MiB，该阶段空间增量约 8.38 GiB。WPF 命中缓存重开 86.63 s，一次滑杆 455.7 ms，WPF 峰值 284 MiB。保留 stress-300MP.starsoft、large-300MP.tif 和分带摘要。TIFF 两次读取一致。测试脚本初次定位夹具错误已修复。分层文件已在工作进程检查，未把合成大图送入 PS。各阶段磁盘增量未含所有原始工程、缓存及 PS 暂存，复跑应额外预留空间。

## Photoshop 实机与模拟分列

**真实宿主**　Photoshop 2027 通过本机 .psjs，仅使用本轮创建的临时文档和测试 PSD。未保存远程密码或更改安全选项。[发布包桥接](../../QA/portable/ps-bridge.json) 由解压版 PhotoshopBridge 调起，返回新文档的分层结果。以下分项通过工作区 UXP 测试脚本执行，计时排除人工确认。

- QA/PS/legacy 的单层星点与曲线路径完成。小样 1,050,000 通道，绝对差均值 0.582，最大 9，位置 (699,152,B)。[pair2](../../QA/PS/pair2/verify.log) 使用反向排布的 8 位与 16 位双层，校验差值分离、重命名、重复写回和单像素源变更拒绝。
- [host5](../../QA/PS/host5/native.json) 小图保存 PSD 并重开，文档 ID 已变化。手刷蒙版、隐藏、186/255 不透明度、重命名、剪贴曲线与层序均保留。验证取消回滚、无改动、三次更新和 PS 单步撤销。早期 host1 同时设置不透明度与其他属性未实际生效，拆开设置后读取真实值再测。
- [real3 RGB16](../../QA/PS/real3/RGB16.json) 用 4283 的 0、50、100% 合成结果逐通道核对。早期 real1 将滤色换成线性减淡，区域外有最多 18 码差异，改用反算滤色前景并保留混合方式。复验 0、50、100% 各自与桌面最大差均为 11/65535，峰位 (2499,887,R)，256 行边界最大差同为 11，转换到 8 位最多 1 码。PS 的 50% 与 PS 两端均值最大差 3，位置 (3734,1582,R)。两端效果量相对桌面最大差 7，位置 (3650,1779,R)，分带边界最大 5。半径 264 px 外对比 PS 自身 0 与 100% 差为 0。
- [连续回写](../../QA/PS/pipe2/native.json) 按 0 → 50 → 100 → 0 → 50%。每次更新 3/33 带，含计算、核验和宿主写入共 6.156、6.419、5.044、6.288 s。新建宿主文档 23.111 s，再读取 3.558 s，另计。全部分带摘要匹配完整参考层。[计算端](../../QA/PS/pipe2/worker.json) 单次准备 0.235–1.694 s，每次新增分带数据 32.25 MiB，原完整准备约 1300.08 MiB。工作进程峰值 561.86 MiB。该速度适用于核验成功且基础层不变的连续局部滤色更新，其他组合可能需要全量准备，早期重读路径首轮约 20.13 s。
- 工程按 v3 保存，读取 v1/v2 保留旧行为。PS 结果组以短标识关联本地 ps-links-v1 记录，单独从 TIFF 新建文档还需要本机量化补偿，本次共 34,080,768 字节。PSD 不内嵌星表和整图快照。清理本机记录、换电脑、改底层或改变受管结构后可能需要从原始输入或工程另建组。请保留独立工程。

**模拟与故障测试**　QA/shipped 里的 bridge、v3-ps-choices、v3-host-layers、v3-ps-prepare、v3-reedit 分别检查命令、身份、图层、分带摘要、旧回执、歧义、缺带、取消、来源变化与安全新建。QA/PS 各次宿主输出另存。部分早期测试的重复临时像素缓冲已释放，记录见 QA/scratch-retired.csv，保留原始输入、正式工程、对比图和关键结果。

## 复验命令

在 Windows PowerShell 中从工作区根目录执行，名称换成新的 QA 子目录名。每组按需独立运行。回归需要 Windows WPF 与已生成的 dist。数值分析需 Python 和 NumPy，离线页面自动检查需 Playwright 与本机 Chrome。重建步骤见 [PLAN](PLAN.md)。如需保留原发布包的哈希，请在独立副本中重建。

```powershell
Set-Location F:\ChatGPT\Codex\StarSoft-4283
$env:Path="$PWD\baseline\StarSoft\Source\desktop\dist;"+$env:Path
node .\tools\regress.cjs repeat-suite
node .\tools\real.cjs review-repeat
node .\tools\compare.cjs review-repeat
node .\tools\real.cjs colour-repeat
python .\tools\profiles.py colour-repeat
node .\tools\perf.cjs repeat-automatic auto --audit --long --cold
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\tools\check-full.ps1 -Name repeat-full
node .\tools\verify-proofs.cjs
python .\tools\evidence.py
```

验包和实际界面。check-package 在中文及空格路径解压并复制外部测试工具，包里没有这些脚本。已留档的 portable 可直接供后两项调用。为测冷启动，在 desktop-interaction 加 -Cold 并更换 -Name。

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\tools\check-package.ps1 -Archive .\Delivery\StarSoft-Desktop-0.9.0-beta-Windows-x64.zip -Case repeat-zip
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\tools\desktop-interaction.ps1 -Name repeat-ui -Low -Portable portable
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\tools\reopen-delivery.ps1 -Name repeat-projects -Portable portable
```

PS 复验需真实宿主，脚本仅操作此次测试创建的文件。把生成的 .psjs 在 Photoshop 中运行后再执行对应核验命令。native-reedit 的 make 去掉末尾 .\QA 可切换到含手改图层与 PSD 重开的合成小图。连续回写依赖已留存的参考回执及 real3 图层摘要。

```powershell
node .\Source\desktop\tests\native-pair.cjs source .\QA\PS\repeat-pair
# 在 PS 运行 QA\PS\repeat-pair\source.psjs
node .\Source\desktop\tests\native-pair.cjs write .\QA\PS\repeat-pair
# 在 PS 运行 QA\PS\repeat-pair\write.psjs
node .\Source\desktop\tests\native-pair.cjs verify .\QA\PS\repeat-pair
node .\Source\desktop\tests\native-reedit.cjs make .\QA\PS\repeat-real .\QA
# 在 PS 运行 QA\PS\repeat-real\QA.psjs
node .\Source\desktop\tests\native-reedit.cjs verify .\QA\PS\repeat-real
node .\tools\ps-diff.cjs repeat-real
node .\tools\ps-pipeline.cjs make repeat-pipe
# 启动下行后，在 PS 运行 QA\PS\repeat-pipe\run.psjs
node .\tools\ps-pipeline.cjs run repeat-pipe
```

另有 151 个完全重复的工作缓冲在核验 SHA-256 后释放，约 6.40 GiB。118 个合成样本分带完整保存在 stress-300MP.starsoft 内，33 个中间预览缓冲各有相同内容留存。详见 [逐项索引](../../QA/duplicate-scratch.csv)。用 powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\restore-scratch.ps1 可只读核验，需要在原测试目录恢复缓冲时追加 -Restore，仅恢复大图再加 -StressOnly。直接打开工程和按下列命令在新目录复跑均无需恢复。

合成超大图需在可用空间充足的盘上另跑，完整夹具、读回副本、图层及工程建议保留至少 30 GiB 余量。实测日志及成片已留档，无需为查看结果重新生成。

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\tools\stress.ps1 -Run repeat-stress -Tiff -Layers -Window
```
