// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shapes;

namespace StarSoftDesktop
{
    public class LocalMask
    {
        public string id;
        public string name;
        public string kind = "point";      // "point" | "line"
        public string polarity = "add";
        public string source, group, anchor;
        public double? sx, sy;
        public string[] include, exclude;
        static string[] CopyKeys(string[] a) { return a == null ? null : (string[])a.Clone(); }
        public void SyncRecipe(LocalMask other)
        {
            op=other.op; lm=other.lm; chr=other.chr; df=other.df;
            model=other.model; amount=other.amount; size=other.size; swell=other.swell;
            coreStrength=other.coreStrength; coreBlend=other.coreBlend; midResponse=other.midResponse; sat=other.sat; warmth=other.warmth; hue=other.hue;
            threshold=other.threshold; transition=other.transition; smode=other.smode;
            far=other.far; tint=other.tint; comp=other.comp; lockCore=other.lockCore;
            adaptive=other.adaptive;repair=other.repair;
        }
        public bool on = true;
        public double cx = 0.5;
        public double cy = 0.5;
        public double rx = 0.16;
        public double ry = 0.16;
        public double gap = 0.12;
        public double angle = 0.0;
        public int op = 100;
        public int lm = 50;
        public int chr = 50;
        public int df = 50;

        // Per-control recipes are retained for pre-v4 local adjustments.
        public int model = 2;              // 0=moffat, 1=psf, 2=filter
        public int amount = 240;
        public int size = 112;
        public int swell = 100;
        public int coreStrength = 100;
        public int coreBlend = 60;
        public int midResponse = 45;
        public int sat = 100;
        public int warmth, hue;
        public int threshold = 19;
        public int transition = 50;
        public int smode = 0;              // 0=screen, 1=linearDodge, 2=dodge, 3=lighten
        public int far = 28;
        public int tint = 85;
        public int comp = 100;
        public int lockCore = 1;
        public int @lock { get{return lockCore;} set{lockCore=value;} }
        public int adaptive = 1;
        public int repair = 1;

        public LocalMask Clone()
        {
            return new LocalMask
            {
                id = id, name = name, kind = kind, polarity = polarity, on = on,
                source=source, group=group, anchor=anchor, sx=sx, sy=sy, include=CopyKeys(include),exclude=CopyKeys(exclude),
                cx = cx, cy = cy, rx = rx, ry = ry, gap = gap, angle = angle,
                op = op, lm = lm, chr = chr, df = df,
                model = model, amount = amount, size = size, swell = swell,
                coreStrength = coreStrength, coreBlend = coreBlend, midResponse = midResponse, sat = sat, warmth = warmth, hue = hue,
                threshold = threshold, transition = transition, smode = smode,
                far = far, tint = tint, comp = comp, lockCore = lockCore,
                adaptive = adaptive, repair = repair
            };
        }

        public Dictionary<string, object> ToWorkerDict()
        {
            return new Dictionary<string, object>
            {
                { "id", id }, { "name", name }, { "kind", kind }, { "polarity", polarity }, { "on", on },
                { "source", source }, { "group", group }, { "anchor", anchor }, { "sx", sx }, { "sy", sy },
                { "include", include }, { "exclude", exclude },
                { "cx", cx }, { "cy", cy }, { "rx", rx }, { "ry", ry }, { "gap", gap }, { "angle", angle },
                { "op", op }, { "lm", lm }, { "chr", chr }, { "df", df },
                { "model", model }, { "amount", amount }, { "size", size }, { "swell", swell },
                { "coreStrength", coreStrength }, { "coreBlend", coreBlend }, { "midResponse", midResponse }, { "sat", sat }, { "warmth", warmth }, { "hue", hue },
                { "threshold", threshold }, { "transition", transition }, { "smode", smode },
                { "far", far }, { "tint", tint }, { "comp", comp }, { "lock", lockCore },
                { "adaptive", adaptive }, { "repair", repair }
            };
        }

        internal object ScopeData()
        {
            return new {id,name,kind,polarity,on,source,group,anchor,sx,sy,include,exclude,
                cx,cy,rx,ry,gap,angle,op,lm,chr,df};
        }

        public bool SameAs(LocalMask o)
        {
            if (o == null) return false;
            return source==o.source && group==o.group && anchor==o.anchor && sx==o.sx && sy==o.sy
                && (include??new string[0]).SequenceEqual(o.include??new string[0])
                && (exclude??new string[0]).SequenceEqual(o.exclude??new string[0])
                && id == o.id && name == o.name && kind == o.kind && polarity == o.polarity && on == o.on
                && Math.Abs(cx - o.cx) < 1e-9 && Math.Abs(cy - o.cy) < 1e-9
                && Math.Abs(rx - o.rx) < 1e-9 && Math.Abs(ry - o.ry) < 1e-9
                && Math.Abs(gap - o.gap) < 1e-9 && Math.Abs(angle - o.angle) < 1e-9
                && op == o.op && lm == o.lm && chr == o.chr && df == o.df
                && model == o.model && amount == o.amount && size == o.size && swell == o.swell
                && coreStrength == o.coreStrength && coreBlend == o.coreBlend && midResponse == o.midResponse && sat == o.sat && warmth==o.warmth && hue==o.hue
                && threshold == o.threshold && transition == o.transition && smode == o.smode
                && far == o.far && tint == o.tint && comp == o.comp && lockCore == o.lockCore
                && adaptive == o.adaptive && repair == o.repair;
        }
    }

    public partial class MainWindow
    {
        private Canvas _upointOverlay;
        private Border _upointReadoutBorder;
        private TextBlock _upointReadout;
        private SpringAccordionCard _upointCard;
        private Border _upointListTray, _upointEffectCard;
        private StackPanel _upointListPanel, _upointEditor, _upointEffectPanel;
        private ScrollViewer _upointScroll;
        private bool _resumeMaskRender;
        private Expander _starFine, _localMore;
        private string _lastScrolled;
        private sealed class MaskRow
        {
            public Border Row,Active;
            public TextBlock Name,Badge;
            public SquishSwitchControl Toggle;
        }
        private readonly Dictionary<string,MaskRow> _maskRows=new Dictionary<string,MaskRow>();
        private StackPanel _upointPointSizeWrap, _upointLineGapWrap, _upointDfWrap;
        private StackPanel _upointFilterGradesWrap, _upointFilterCoreWrap, _upointPsfWrap, _upointFarWrap;
        private TextBlock _upointEmptyHint;
        private Button _btnAddPoint, _btnAddLine, _btnDupMask, _btnToggleOverlay;
        private TextBlock _upointEffectTitle;
        private RubberSegmentControl _upointPolaritySeg, _upointGradeSeg, _upointSmodeSeg;
        private Slider _upSlSize, _upSlGap, _upSlOp, _upSlLm, _upSlChr, _upSlDf;
        private Slider _upSlAmt, _upSlRange, _upSlSwell, _upSlCoreStr, _upSlCoreBlend, _upSlMidResp, _upSlThr, _upSlSat, _upSlWarmth, _upSlHue, _upSlFar, _upSlTint, _upSlComp;
        private TextBlock _upValSize, _upValGap, _upValOp, _upValLm, _upValChr, _upValDf;
        private TextBlock _upValAmt, _upValRange, _upValSwell, _upValCoreStr, _upValCoreBlend, _upValMidResp, _upValThr, _upValSat, _upValWarmth, _upValHue, _upValFar, _upValTint, _upValComp;
        private SquishSwitchControl _upCbLock, _upCbAdaptive, _upCbRepair;

        private string _upointActiveId;
        private bool _subtractArmed;
        private string _upointAddKind; // null | "point" | "line"
        private bool _upointShowOverlay = true;
        private bool _draggingUPoint;
        private bool _upointDragMoved;
        private string _upointDragAction;
        private Point _upointDragStartSrc;
        private LocalMask _upointDragSnapshot;
        private int _upointSerial;
        private readonly Dictionary<string, int> _upointCounts = new Dictionary<string, int>();

        private static double UClamp(double v, double lo, double hi)
        {
            return v < lo ? lo : (v > hi ? hi : v);
        }

        private bool IsUPointModeActive()
        {
            return _params.manual && (_maskView == 0 || (ZonePage && _maskView==1)) && _source != null && _afterBmp != null;
        }

        private List<LocalMask> EnsureUPointList()
        {
            if (ActiveMasks == null) ActiveMasks = new List<LocalMask>();
            return ActiveMasks;
        }

        private LocalMask ActiveUPoint()
        {
            if (ActiveMasks == null || ActiveMasks.Count == 0) return null;
            if (!string.IsNullOrEmpty(_upointActiveId))
            {
                for (int i = 0; i < ActiveMasks.Count; i++)
                    if (ActiveMasks[i].id == _upointActiveId) return ActiveMasks[i];
            }
            _upointActiveId = ActiveMasks[0].id;
            return ActiveMasks[0];
        }

        private void CopyGlobalSoftToMask(LocalMask m)
        {
            if (m == null || _params.detail == null) return;
            var d = _params.detail;
            m.model = d["model"];
            m.amount = d["amount"] > 0 ? d["amount"] : _spec.grades[1][0];
            m.size = d["size"];
            m.swell = d["swell"];
            m.coreStrength = d["coreStrength"];
            m.coreBlend = d["coreBlend"];
            m.midResponse = d["midResponse"];
            m.sat = d["sat"];
            m.threshold = d["threshold"];
            m.transition = d["transition"];
            m.smode = d["smode"];
            m.far = d["far"];
            m.tint = d["tint"];
            m.comp = d["comp"];
            m.lockCore = d["lock"];
            m.adaptive = d["adaptive"];
            m.repair = d["repair"];
        }

        private string NextUPointId()
        {
            _upointSerial++;
            var list = ActiveMasks;
            while (list != null && list.Any(x => x.id == "u" + _upointSerial)) _upointSerial++;
            return "u" + _upointSerial;
        }

        private string NextUPointName(string kind)
        {
            string prefix = kind == "line" ? "控制线 " : "控制点 ";
            int n = 1;
            var list = ActiveMasks;
            while (list != null && list.Any(x => x.name == prefix + n)) n++;
            return prefix + n;
        }

        private void BuildUPointOverlay()
        {
            _upointOverlay = new Canvas { IsHitTestVisible = false, Visibility = Visibility.Collapsed };
            _viewportHost.Children.Add(_upointOverlay);

            _upointReadout = new TextBlock
            {
                Foreground = BrPorcelain,
                FontSize = 11.5,
                FontFamily = MonoFont
            };
            _upointReadoutBorder = new Border
            {
                Background = BrOverlay,
                BorderBrush = BrLineHi,
                BorderThickness = new Thickness(1),
                Padding = new Thickness(12, 5, 12, 5),
                CornerRadius = new CornerRadius(9),
                VerticalAlignment = VerticalAlignment.Top,
                HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 52, 0, 0),
                IsHitTestVisible = false,
                Visibility = Visibility.Collapsed,
                Child = _upointReadout
            };
            _viewportHost.Children.Add(_upointReadoutBorder);
            BuildStarInspector();
        }

        private void BuildUPointPanel(StackPanel s3)
        {
            _upointCard = new SpringAccordionCard("局部柔焦（U Point）", true, false);
            AttachTip(_upointCard.TitleBlock, "拖动手柄改变形状，Alt 拖动旋转，Ctrl 拖动单独取样。", "left");
            var body = _upointCard.Body;

            // Toolbar: + 控制点 | + 控制线 | 复制 | 显隐
            var bar = new System.Windows.Controls.Primitives.UniformGrid { Columns = 4, Margin = new Thickness(0, 0, 0, 8) };
            _btnAddPoint = MakeSmallButton("+ 控制点", false);
            _btnAddPoint.Padding = new Thickness(2, 5, 2, 5);
            _btnAddPoint.Margin = new Thickness(0, 0, 3, 0);
            _btnAddPoint.Click += (s, e) => ToggleUPointAddMode("point");
            AttachTip(_btnAddPoint, "点击画面添加控制点，按住 Alt 减去。拖动手柄缩放，Alt 拖动旋转。", "left");

            _btnAddLine = MakeSmallButton("+ 控制线", false);
            _btnAddLine.Padding = new Thickness(2, 5, 2, 5);
            _btnAddLine.Margin = new Thickness(2, 0, 2, 0);
            _btnAddLine.Click += (s, e) => ToggleUPointAddMode("line");
            AttachTip(_btnAddLine, "点击画面添加渐变控制线，按住 Alt 减去。按 Esc 取消。", "left");

            _btnDupMask = MakeSmallButton("复制", false);
            _btnDupMask.Padding = new Thickness(2, 5, 2, 5);
            _btnDupMask.Margin = new Thickness(2, 0, 2, 0);
            _btnDupMask.Click += (s, e) => DuplicateActiveUPoint();
            AttachTip(_btnDupMask, "复制当前选中的控制点或控制线及其独立柔焦配方。", "left");

            _btnToggleOverlay = MakeSmallButton("显示", true);
            _btnToggleOverlay.Padding = new Thickness(2, 5, 2, 5);
            _btnToggleOverlay.Margin = new Thickness(3, 0, 0, 0);
            _btnToggleOverlay.Click += (s, e) =>
            {
                _upointShowOverlay = !_upointShowOverlay;
                RefreshUPointPanel();
                DrawUPointOverlay();
            };
            AttachTip(_btnToggleOverlay, "切换画布上控制点轮廓的显隐（快捷键 H），不影响实际渲染。", "left");

            bar.Children.Add(_btnAddPoint);
            bar.Children.Add(_btnAddLine);
            bar.Children.Add(_btnDupMask);
            bar.Children.Add(_btnToggleOverlay);
            body.Children.Add(bar);

            _upointEmptyHint = new TextBlock
            {
                Text = "点上方「+ 控制点 / 控制线」在画面放置局部蒙版。\n每个控制点可设独立柔焦效果，拖手柄缩放、Alt+拖旋转。",
                Foreground = BrDim,
                FontSize = 11,
                TextWrapping = TextWrapping.Wrap,
                LineHeight = 18,
                Margin = new Thickness(2, 2, 2, 2)
            };
            body.Children.Add(_upointEmptyHint);

            // Recessed dark tray for mask rows (art-direction.md: surface step instead of boxed dividers!)
            _upointListPanel = new StackPanel();
            _upointScroll=new ScrollViewer{
                MaxHeight=146,Content=_upointListPanel,CanContentScroll=false,
                VerticalScrollBarVisibility=ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled
            };
            _upointScroll.PreviewMouseWheel+=(sender,e)=>{
                if(_upointScroll.ScrollableHeight<=0||
                   (e.Delta>0&&_upointScroll.VerticalOffset<=0)||
                   (e.Delta<0&&_upointScroll.VerticalOffset>=_upointScroll.ScrollableHeight)){
                    _inspector.ScrollToVerticalOffset(_inspector.VerticalOffset-e.Delta*.55);
                    e.Handled=true;
                }
            };
            _upointListTray = new Border
            {
                Background = BrTrack,
                BorderBrush = BrLine,
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(11),
                Padding = new Thickness(3),
                Margin = new Thickness(0, 0, 0, 10),
                Visibility = Visibility.Collapsed,
                Child = _upointScroll
            };
            body.Children.Add(_upointListTray);

            // Active mask editor (surface hierarchy, zero redundant horizontal dividers!)
            _upointEditor = new StackPanel { Visibility = Visibility.Collapsed };

            BuildZoneActions();
            var sourceControls=_starActions=new StackPanel();
            BuildStarControls(sourceControls);
            _softActions = new StackPanel();
            _upointEditor.Children.Add(_softActions);
            RowLabel(_softActions, "作用模式", "添加叠加独立效果。替换按权重从全局连续过渡。排除只减弱全局。");
            _upointPolaritySeg = SegmentedRow(_softActions, new[] { "添加柔焦", "替换柔焦", "排除全局" }, idx =>
            {
                var m = ActiveUPoint();
                if (m == null) return;
                string p = idx == 2 ? "exclude" : idx == 1 ? "replace" : "add";
                if (m.polarity == p) return;
                m.polarity = p;
                RefreshUPointPanel();
                if (p != "exclude") MotionReveal.PulseIn(_upointEffectCard, 6.0);
                DrawUPointOverlay();
                ParametersChanged();
            });

            _upointPointSizeWrap = new StackPanel();
            AddSliderRow(_upointPointSizeWrap, "整体大小", .05, 300, 16, "%", "按椭圆当前长宽比例等比缩放覆盖范围（占画幅短边百分比）。", out _upSlSize, out _upValSize, v =>
            {
                if (_suppressSlider) return;
                var m = ActiveUPoint();
                if (m == null || m.kind != "point") return;
                double cur = Math.Max(.0005, Math.Max(m.rx, m.ry));
                double k = (v / 10000.0) / cur;
                m.rx = UClamp(m.rx * k, .0005, 3);
                m.ry = UClamp(m.ry * k, .0005, 3);
                DrawUPointOverlay();
            }, 100);

            _upointLineGapWrap = new StackPanel { Visibility = Visibility.Collapsed };
            AddSliderRow(_upointLineGapWrap, "过渡宽度", .05, 300, 12, "%", "控制线从实线到虚线的渐变过渡宽度（占画幅短边百分比）。", out _upSlGap, out _upValGap, v =>
            {
                if (_suppressSlider) return;
                var m = ActiveUPoint();
                if (m == null || m.kind != "line") return;
                m.gap = UClamp(v / 10000.0, .0005, 3);
                DrawUPointOverlay();
            }, 100);

            AddSliderRow(_upointEditor, "不透明度 Op", 0, 100, 100, "%", "调节当前局部调整的作用权重。", out _upSlOp, out _upValOp, v =>
            {
                if (_suppressSlider) return;
                var m = ActiveUPoint();
                if (m != null) m.op = v;
            });
            var fine=new StackPanel{Margin=new Thickness(0,6,0,0)};
            _starFine=new Expander{Header="选星微调      Lm · Chr · Df",Foreground=BrMuted,FontSize=12,
                Margin=new Thickness(0,6,0,5),Content=fine,IsExpanded=false};
            AddSliderRow(fine, "亮度贴合 Lm", 0, 100, 50, "%", "与取样亮度越接近，权重越高。100% 为不限亮度。", out _upSlLm, out _upValLm, v =>
            {
                if (_suppressSlider) return;
                var m = ActiveUPoint();
                if (m != null) m.lm = v;
            });
            AddSliderRow(fine, "色度贴合 Chr", 0, 100, 50, "%", "与取样颜色越接近，权重越高。100% 为不限色度。", out _upSlChr, out _upValChr, v =>
            {
                if (_suppressSlider) return;
                var m = ActiveUPoint();
                if (m != null) m.chr = v;
            });

            _upointDfWrap = new StackPanel();
            AddSliderRow(_upointDfWrap, "边缘扩散 Df", 0, 100, 50, "%", "控制内虚线椭圆位置与边缘过渡宽度（Nik Diffusion）。", out _upSlDf, out _upValDf, v =>
            {
                if (_suppressSlider) return;
                var m = ActiveUPoint();
                if (m != null) { m.df = v; DrawUPointOverlay(); }
            });
            fine.Children.Add(_upointDfWrap);

            // Per-control-point independent softening controls in concentric recessed surface (zero divider lines!)
            _upointEffectPanel = new StackPanel();
            _upointEffectCard = new Border
            {
                Background = BrMod2,
                BorderBrush = BrLine,
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(11),
                Padding = new Thickness(10, 9, 10, 8),
                Margin = new Thickness(0, 8, 0, 0),
                Child = _upointEffectPanel
            };

            var effHdr = new DockPanel { Margin = new Thickness(0, 0, 0, 7) };
            var btnSyncGlobal = new Button
            {
                Content = "同步全局",
                Background = Brushes.Transparent,
                Foreground = BrMuted,
                BorderBrush = Brushes.Transparent,
                BorderThickness = new Thickness(0),
                Padding = new Thickness(6, 2, 6, 2),
                FontSize = 11,
                Cursor = Cursors.Hand
            };
            btnSyncGlobal.MouseEnter += (s, e) => btnSyncGlobal.Foreground = BrPorcelain;
            btnSyncGlobal.MouseLeave += (s, e) => btnSyncGlobal.Foreground = BrMuted;
            btnSyncGlobal.Click += (s, e) =>
            {
                var m = ActiveUPoint();
                if (m == null) return;
                CopyGlobalSoftToMask(m);
                RefreshUPointPanel();
                ParametersChanged();
            };
            AttachTip(btnSyncGlobal, "把当前全局第 ③ 步柔焦参数复制到此控制点。", "left");
            DockPanel.SetDock(btnSyncGlobal, Dock.Right);
            effHdr.Children.Add(btnSyncGlobal);
            _upointEffectTitle = new TextBlock
            {
                Text = "柔焦镜",
                Foreground = BrText,
                FontSize = 12,
                FontWeight = FontWeights.SemiBold,
                VerticalAlignment = VerticalAlignment.Center
            };
            effHdr.Children.Add(_upointEffectTitle);
            _upointEffectPanel.Children.Add(effHdr);

            _upointFilterGradesWrap = new StackPanel();
            _upointGradeSeg = SegmentedRow(_upointFilterGradesWrap, new[] { "1 号", "2 号", "3 号", "4 号" }, idx =>
            {
                var m = ActiveUPoint();
                if (m == null || _spec == null) return;
                var g = _spec.grades[idx];
                m.model = 2;
                m.amount = g[0];
                m.size = g[1];
                m.swell = g[2];
                RefreshUPointPanel();
                ParametersChanged();
            });
            _softActions.Children.Add(_upointFilterGradesWrap);

            _upointFilterCoreWrap = new StackPanel();
            AddSliderRow(_upointFilterCoreWrap, "星核膨胀", 0, 200, 100, "%", "本控制点柔焦镜叠加星核大小。", out _upSlSwell, out _upValSwell, v =>
            {
                if (_suppressSlider) return;
                var m = ActiveUPoint();
                if (m != null) { m.swell = v; UpdateUPointFilterLocks(m); ShowUPointGrade(m); }
            });
            AddSliderRow(_upointFilterCoreWrap, "星核强度", 0, 200, 100, "%", "本控制点柔焦镜星核亮度。", out _upSlCoreStr, out _upValCoreStr, v =>
            {
                if (_suppressSlider) return;
                var m = ActiveUPoint();
                if (m != null) { m.coreStrength = v; UpdateUPointFilterLocks(m); }
            });
            AddSliderRow(_upointFilterCoreWrap, "核晕过渡", 0, 100, 60, "%", "本控制点白芯到彩晕的渐变柔和度。", out _upSlCoreBlend, out _upValCoreBlend, v =>
            {
                if (_suppressSlider) return;
                var m = ActiveUPoint();
                if (m != null) m.coreBlend = v;
            });
            AddSliderRow(_upointFilterCoreWrap, "中暗星响应", 0, 100, 45, "%", "本控制点中等与较暗星点的柔焦响应。", out _upSlMidResp, out _upValMidResp, v =>
            {
                if (_suppressSlider) return;
                var m = ActiveUPoint();
                if (m != null) { m.midResponse = v; _params.opticalKnee = true; }
            });
            _upointEffectPanel.Children.Add(_upointFilterCoreWrap);

            AddSliderRow(_upointEffectPanel, "柔焦强度", 0, 1000, 240, "%", "本控制点独立的光学柔焦能量。", out _upSlAmt, out _upValAmt, v =>
            {
                if (_suppressSlider) return;
                var m = ActiveUPoint();
                if (m != null) { m.amount = v; ShowUPointGrade(m); RefreshUPointRowBadges(); }
            });
            AddSliderRow(_upointEffectPanel, "扩散范围", 55, 300, 112, "%", "本控制点光晕扩散半径倍率。", out _upSlRange, out _upValRange, v =>
            {
                if (_suppressSlider) return;
                var m = ActiveUPoint();
                if (m != null) { m.size = v; ShowUPointGrade(m); }
            });
            AddSliderRow(_upointEffectPanel, "亮星门槛", 15, 100, 19, "", "本控制点独立的选星亮度门槛（低于全局也可单独收录该区中亮星）。", out _upSlThr, out _upValThr, v =>
            {
                if (_suppressSlider) return;
                var m = ActiveUPoint();
                if (m != null) m.threshold = v;
            });
            Action updateUpThr = () => _upValThr.Text = (_upSlThr.Value / 10.0).ToString("0.0");
            _upSlThr.ValueChanged += (s, e) => updateUpThr();
            updateUpThr();

            AddSliderRow(_upointEffectPanel, "星色饱和度", 0, 200, 100, "%", "本控制点柔焦星色饱和度。", out _upSlSat, out _upValSat, v =>
            {
                if (_suppressSlider) return;
                var m = ActiveUPoint();
                if (m != null) m.sat = v;
            });

            AddSliderRow(_upointEffectPanel, "局部色温", -100, 100, 0, "", "仅调整本点或控制线内的星晕。负值偏冷，正值偏暖。", out _upSlWarmth, out _upValWarmth, v =>
            {
                if (_suppressSlider) return;
                var m=ActiveUPoint(); if (m!=null) m.warmth=v;
            });
            AddSliderRow(_upointEffectPanel, "局部色相", -45, 45, 0, "°", "沿中性轴旋转星晕色相，保留峰值。", out _upSlHue, out _upValHue, v =>
            {
                if (_suppressSlider) return;
                var m=ActiveUPoint(); if (m!=null) m.hue=v;
            });
            var advExp = new Expander
            {
                Header = "更多本点光学参数（混合模式 / 保色 / 护核）",
                Foreground = BrMuted,
                FontSize = 11,
                IsExpanded = false,
                Margin = new Thickness(0, 4, 0, 0)
            };
            var advBody = new StackPanel { Margin = new Thickness(0, 6, 0, 0) };

            _upointFarWrap = new StackPanel();
            AddSliderRow(_upointFarWrap, "远晕占比", 0, 100, 28, "%", "经典柔焦远晕弥散光占比。", out _upSlFar, out _upValFar, v =>
            {
                if (_suppressSlider) return;
                var m = ActiveUPoint();
                if (m != null) m.far = v;
            });
            advBody.Children.Add(_upointFarWrap);

            _upointPsfWrap = new StackPanel();
            _upCbLock = MakeUPointCheck(_upointPsfWrap, "锁定星核", v => { var m = ActiveUPoint(); if (m != null) m.lockCore = v ? 1 : 0; });
            _upCbAdaptive = MakeUPointCheck(_upointPsfWrap, "自适应星肩", v => { var m = ActiveUPoint(); if (m != null) m.adaptive = v ? 1 : 0; });
            advBody.Children.Add(_upointPsfWrap);

            AddSliderRow(advBody, "光晕保色", 0, 100, 85, "%", "保留星点固有色相。", out _upSlTint, out _upValTint, v =>
            {
                if (_suppressSlider) return;
                var m = ActiveUPoint();
                if (m != null) m.tint = v;
            });
            AddSliderRow(advBody, "背景补偿", 0, 200, 100, "%", "银心亮背景滤色补偿。", out _upSlComp, out _upValComp, v =>
            {
                if (_suppressSlider) return;
                var m = ActiveUPoint();
                if (m != null) m.comp = v;
            });
            _upCbRepair = MakeUPointCheck(advBody, "修复星晕断层", v => { var m = ActiveUPoint(); if (m != null) m.repair = v ? 1 : 0; });

            RowLabel(advBody, "本点混合模式", "本控制点输出到 Photoshop 时也会保留此混合模式。");
            _upointSmodeSeg = SegmentedRow(advBody, new[] { "滤色", "线性减淡", "颜色减淡", "变亮" }, idx =>
            {
                var m = ActiveUPoint();
                if (m == null || m.smode == idx) return;
                m.smode = idx;
                RefreshUPointPanel();
                ParametersChanged();
            });

            advExp.Content = advBody;_localMore=advExp;
            _upointEffectPanel.Children.Add(advExp);
            _upointEditor.Children.Add(sourceControls);
            _upointEditor.Children.Add(_upointPointSizeWrap);
            _upointEditor.Children.Add(_upointLineGapWrap);
            _upointEditor.Children.Add(_starFine);
            _upointEditor.Children.Add(_upointEffectCard);
            body.Children.Add(_upointEditor);

            s3.Children.Add(_upointCard);
        }

        private SquishSwitchControl MakeUPointCheck(Panel parent, string label, Action<bool> onChanged)
        {
            var row = new DockPanel { Margin = new Thickness(0, 4, 0, 4) };
            var cb = MakeSquishToggle();
            DockPanel.SetDock(cb, Dock.Right);
            cb.Toggled += on =>
            {
                if (_suppressSlider) return;
                onChanged(on);
                ParametersChanged();
            };
            row.Children.Add(cb);
            row.Children.Add(new TextBlock { Text = label, Foreground = BrText, FontSize = 11.5, VerticalAlignment = VerticalAlignment.Center });
            parent.Children.Add(row);
            return cb;
        }

        private bool CancelPlacement()
        {
            if(_upointAddKind==null)return false;
            _upointAddKind=null;_subtractArmed=false;
            RefreshUPointPanel();UpdatePlacementHint();UpdateUPointReadout();
            _viewportHost.Cursor=null;
            return true;
        }
        private void ToggleUPointAddMode(string kind)
        {
            if (!IsUPointModeActive()) return;
            if(_upointAddKind==kind){CancelPlacement();return;}
            _upointAddKind = kind;
            _subtractArmed=_upointAddKind!=null&&AltDown;
            if (_upointAddKind != null) { _upointShowOverlay = true;ShowMaskInspector(true); DrawUPointOverlay(); }
            RefreshUPointPanel();
            UpdateUPointReadout();
        }

        public LocalMask AddUPointAt(string kind, double cx, double cy)
        {
            if (_params.detail == null) _params.detail = FromQuick();
            EnsureFilter();
            var list = EnsureUPointList();
            if (list.Count >= 32) { ShowNotice("每个滤镜最多 32 个子蒙版。", "MingStarSoft"); return null; }
            var m = new LocalMask
            {
                id = NextUPointId(),
                name = NextUPointName(kind),
                kind = kind == "line" ? "line" : "point",
                polarity = SubtractPlacement?"exclude":"add", source = ZonePage?null:"inherit",
                on = true,
                cx = UClamp(cx, 0.0, 1.0),
                cy = UClamp(cy, 0.0, 1.0),
                rx = 0.16,
                ry = 0.16,
                gap = 0.12,
                angle = 0.0,
                op = 100,
                lm = 50,
                chr = 50,
                df = 50
            };
            if(!ZonePage){
                if(LegacyMasks){CopyGlobalSoftToMask(m);m.model=2;}
                SnapCenter(m);
            }
            list.Add(m);
            _upointActiveId = m.id;
            ShowMaskInspector(true);
            // Remain armed between clicks. Alt on the toolbar applies to the
            // next placement, while a held Alt keeps subtracting.
            _subtractArmed=false;
            if(list.Count>=32)_upointAddKind=null;
            _upointShowOverlay = true;
            RefreshUPointPanel();
            DrawUPointOverlay();
            PulseUPointOverlay();
            if(_upointAddKind==null)MotionReveal.PulseIn(_upointEditor, 5.0);
            UpdatePlacementHint();
            ParametersChanged();
            if(MaskIsVisible)RequestLiveMask();
            return m;
        }

        private void DuplicateActiveUPoint()
        {
            var cur = ActiveUPoint();
            if (cur == null) return;
            var list = EnsureUPointList();
            if (list.Count >= 32) { ShowNotice("每个滤镜最多 32 个子蒙版。", "MingStarSoft"); return; }
            var copy = cur.Clone();
            copy.id = NextUPointId();
            copy.include = copy.exclude = null; copy.anchor = null; copy.sx = copy.sy = null;
            copy.group = null; if(copy.source=="only")copy.source="inherit";
            copy.name = NextUPointName(copy.kind);
            copy.cx = UClamp(copy.cx + 0.04, 0.04, 0.96);
            copy.cy = UClamp(copy.cy + 0.04, 0.04, 0.96);
            list.Add(copy);
            _upointActiveId = copy.id;
            ShowMaskInspector(true);
            _upointShowOverlay = true;
            RefreshUPointPanel();
            DrawUPointOverlay();
            ParametersChanged();
        }

        private void RemoveUPointById(string id)
        {
            if (ActiveMasks == null) return;
            int idx = ActiveMasks.FindIndex(x => x.id == id);
            if (idx < 0) return;
            ActiveMasks.RemoveAt(idx);
            _upointCounts.Remove(id);
            if (ActiveMasks.Count == 0)
            {
                ActiveMasks = null;
                _upointActiveId = null;
            }
            else if (_upointActiveId == id)
            {
                _upointActiveId = ActiveMasks[Math.Min(idx, ActiveMasks.Count - 1)].id;
            }
            RefreshUPointPanel();
            DrawUPointOverlay();
            ParametersChanged();
        }

        private string FormatUPointBadge(LocalMask m)
        {
            if(!LegacyMasks){
                int hits;
                return (m.polarity=="exclude"?"− 减去 ":"＋ 添加 ")+m.op+"%"+(!ZonePage&&_upointCounts.TryGetValue(m.id,out hits)?" · "+hits+" 颗":"");
            }
            if(ZonePage)return (String.IsNullOrEmpty(m.group)?"":"联动 · ")+(m.polarity=="exclude"?"压黑 ":"提白 ")+m.op+"%";
            string tag;
            if (m.polarity == "exclude") tag = "排除全局";
            else if (m.model == 0) tag = string.Format("经典 {0}%", m.amount);
            else if (m.model == 1) tag = string.Format("PSF {0}%", m.amount);
            else
            {
                int gi = _spec == null ? -1 : Array.FindIndex(_spec.grades, g => m.amount == g[0] && m.size == g[1] && m.swell == g[2]);
                tag = gi >= 0 ? string.Format("{0}号镜", gi + 1) : string.Format("柔焦镜 {0}%", m.amount);
            }
            if(BoostPage)tag=m.polarity=="exclude"?"排除强化":"仅强化";
            else if(m.polarity=="replace")tag="替换 · "+tag;
            if(!String.IsNullOrEmpty(m.group))tag="联动 · "+tag;
            int cnt;
            if (_upointCounts.TryGetValue(m.id, out cnt))
                tag += " · " + cnt + "颗";
            return tag;
        }

        private void UpdateUPointFilterLocks(LocalMask m)
        {
            if (m == null) return;
            bool lockedCore = m.model == 2 && m.swell == 0;
            bool noCore = m.coreStrength == 0;
            if (_upSlCoreStr != null) _upSlCoreStr.IsEnabled = !lockedCore;
            if (_upSlCoreBlend != null) _upSlCoreBlend.IsEnabled = !(lockedCore || noCore);
        }

        private void ShowUPointGrade(LocalMask m)
        {
            if (m == null || _spec == null || _upointGradeSeg == null) return;
            int idx = m.model == 2 ? Array.FindIndex(_spec.grades, g => m.amount == g[0] && m.size == g[1] && m.swell == g[2]) : -1;
            HighlightSegment(_upointGradeSeg, idx);
        }

        private void RefreshUPointRowBadges()
        {
            RefreshUPointListOnly();
        }

        private void RefreshUPointListOnly()
        {
            if (_upointListPanel == null) return;
            var list = ActiveMasks;
            bool has = list != null && list.Count > 0;
            if (_upointEmptyHint != null) _upointEmptyHint.Visibility = ShowIf(!has);
            if (_upointListTray != null) _upointListTray.Visibility = ShowIf(has);
            if (!has) {
                _upointListPanel.Children.Clear();_maskRows.Clear();_lastScrolled=null;
                return;
            }
            var ids=new HashSet<string>(list.Select(item=>item.id));
            foreach(string id in _maskRows.Keys.Where(k=>!ids.Contains(k)).ToArray()){
                _upointListPanel.Children.Remove(_maskRows[id].Row);
                _maskRows.Remove(id);
            }
            var active = ActiveUPoint();
            for (int i = 0; i < list.Count; i++)
            {
                var m = list[i];
                bool isSel = active != null && active.id == m.id;
                MaskRow saved;
                if(_maskRows.TryGetValue(m.id,out saved)){
                    if(_upointListPanel.Children.IndexOf(saved.Row)!=i){
                        _upointListPanel.Children.Remove(saved.Row);
                        _upointListPanel.Children.Insert(i,saved.Row);
                    }
                    saved.Active.Background=isSel?BrPorcelain:Brushes.Transparent;
                    saved.Row.Background=isSel?BrMod2:Brushes.Transparent;
                    saved.Name.Text=(m.kind=="line"?"╱ ":"◎ ")+m.name;
                    saved.Name.Foreground=m.on?(isSel?BrPorcelain:BrText):BrDim;
                    saved.Name.FontWeight=isSel?FontWeights.SemiBold:FontWeights.Normal;
                    saved.Badge.Text=FormatUPointBadge(m);
                    saved.Badge.Foreground=isSel?BrPorcelain:BrDim;
                    if(saved.Toggle.IsChecked!=m.on)saved.Toggle.SetChecked(m.on,false,false);
                    continue;
                }
                // Concentric inner row (tray r=11, pad=3 -> row r=8), zero heavy borders!
                var rowBd = new Border
                {
                    Background = isSel ? BrMod2 : Brushes.Transparent,
                    CornerRadius = new CornerRadius(8),
                    Padding = new Thickness(7, 6, 6, 6),
                    Margin = new Thickness(0, i == 0 ? 0 : 2, 0, 0),
                    Cursor = Cursors.Hand
                };
                string capId=m.id;
                rowBd.MouseEnter += (s,e)=>{if(_upointActiveId!=capId)rowBd.Background=BrModHi;};
                rowBd.MouseLeave += (s,e)=>rowBd.Background=_upointActiveId==capId?BrMod2:Brushes.Transparent;
                var dp = new DockPanel();

                // Left active indicator bar (2.5px Porcelain accent)
                var barInd = new Border
                {
                    Width = 2.5,
                    Height = 14,
                    CornerRadius = new CornerRadius(1.25),
                    Background = isSel ? BrPorcelain : Brushes.Transparent,
                    Margin = new Thickness(0, 0, 7, 0),
                    VerticalAlignment = VerticalAlignment.Center
                };
                DockPanel.SetDock(barInd, Dock.Left);
                dp.Children.Add(barInd);

                // Mini SquishSwitchControl (28x16) replaces raw Windows white CheckBox!
                var sw = new SquishSwitchControl(28, 16)
                {
                    Margin = new Thickness(0, 0, 8, 0)
                };
                sw.SetChecked(m.on, false, false);
                sw.Toggled += on =>
                {
                    var current=ActiveMasks==null?null:ActiveMasks.FirstOrDefault(item=>item.id==capId);
                    if(current==null)return;
                    current.on=on;
                    RefreshUPointPanel();
                    DrawUPointOverlay();
                    ParametersChanged();
                };
                DockPanel.SetDock(sw, Dock.Left);
                dp.Children.Add(sw);

                var delBtn = new Button
                {
                    Content = "×",
                    Width = 20,
                    Height = 20,
                    Padding = new Thickness(0),
                    Background = Brushes.Transparent,
                    Foreground = BrDim,
                    BorderBrush = Brushes.Transparent,
                    FontSize = 13,
                    Cursor = Cursors.Hand
                };
                delBtn.MouseEnter += (s, e) => delBtn.Foreground = BrPorcelain;
                delBtn.MouseLeave += (s, e) => delBtn.Foreground = BrDim;
                delBtn.Click += (s, e) => { e.Handled = true; RemoveUPointById(capId); };
                DockPanel.SetDock(delBtn, Dock.Right);
                dp.Children.Add(delBtn);

                var badgeTb = new TextBlock
                {
                    Text = FormatUPointBadge(m),MaxWidth=142,TextTrimming=TextTrimming.CharacterEllipsis,
                    Foreground = isSel ? BrPorcelain : BrDim,
                    FontSize = 10.5,
                    FontFamily = MonoFont,
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(6, 0, 4, 0)
                };
                DockPanel.SetDock(badgeTb, Dock.Right);
                dp.Children.Add(badgeTb);

                var nameTb = new TextBlock
                {
                    Text = (m.kind == "line" ? "╱ " : "◎ ") + m.name,
                    Foreground = m.on ? (isSel ? BrPorcelain : BrText) : BrDim,
                    FontSize = 11.5,
                    FontWeight = isSel ? FontWeights.SemiBold : FontWeights.Normal,
                    VerticalAlignment = VerticalAlignment.Center,
                    TextTrimming = TextTrimming.CharacterEllipsis
                };
                dp.Children.Add(nameTb);

                rowBd.Child = dp;
                rowBd.MouseLeftButtonDown += (s, e) =>
                {
                    if (_upointActiveId != capId)
                    {
                        _upointActiveId = capId;
                        RefreshUPointPanel();
                        MotionReveal.PulseIn(_upointEditor, 5.0);
                        DrawUPointOverlay();
                        PulseUPointOverlay();
                    }
                };
                _maskRows.Add(capId,new MaskRow{Row=rowBd,Name=nameTb,Active=barInd,Badge=badgeTb,Toggle=sw});
                _upointListPanel.Children.Insert(i,rowBd);
            }
            if(_lastScrolled!=_upointActiveId)ScrollToActive();
        }
        private void ScrollToActive()
        {
            if(_upointScroll==null||_upointActiveId==null)return;
            _lastScrolled=_upointActiveId;
            Dispatcher.BeginInvoke(new Action(()=>{
                MaskRow selected;
                if(_upointActiveId==null||!_maskRows.TryGetValue(_upointActiveId,out selected))return;
                _upointScroll.UpdateLayout();
                var pos=selected.Row.TranslatePoint(new Point(0,0),_upointListPanel).Y;
                if(pos<_upointScroll.VerticalOffset)_upointScroll.ScrollToVerticalOffset(pos);
                else if(pos+selected.Row.ActualHeight>_upointScroll.VerticalOffset+_upointScroll.ViewportHeight)
                    _upointScroll.ScrollToVerticalOffset(pos+selected.Row.ActualHeight-_upointScroll.ViewportHeight);
            }),System.Windows.Threading.DispatcherPriority.Loaded);
        }

        private void RefreshUPointPanel()
        {
            if (_upointCard == null) return;
            PlaceStarPanel();
            RefreshFilterRows();UpdatePlacementHint();
            var list = ActiveMasks;
            int total = list == null ? 0 : list.Count;
            int onCount = list == null ? 0 : list.Count(x => x.on);
            _upointCard.SetSummary(total == 0 ? "0 / 32" : string.Format("{0} / 32  ·  {1} 启用",total,onCount));

            StyleChipBtn(_btnAddPoint, _upointAddKind == "point");
            StyleChipBtn(_btnAddLine, _upointAddKind == "line");
            _btnDupMask.IsEnabled = total > 0 && total < 32;
            _btnAddLine.IsEnabled=_btnAddPoint.IsEnabled=total<32;
            if(_canvasPoint!=null){
                StyleSegmentBtn(_canvasPoint,_upointAddKind=="point");
                StyleSegmentBtn(_canvasLine,_upointAddKind=="line");
                RefreshViewportTools();
            }
            StyleChipBtn(_btnToggleOverlay, _upointShowOverlay);
            _btnToggleOverlay.Content = _upointShowOverlay ? "显示" : "隐藏";

            RefreshUPointListOnly();

            var m = ActiveUPoint();
            if (m == null)
            {
                _upointEditor.Visibility = Visibility.Collapsed;
                return;
            }
            _upointEditor.Visibility = Visibility.Visible;

            bool isPoint = m.kind == "point";
            RefreshStarControls(m);
            bool isAdd = LegacyMasks && m.polarity != "exclude" && !BoostPage && !ZonePage;
            _upointPointSizeWrap.Visibility = ShowIf(isPoint);
            _upointDfWrap.Visibility = ShowIf(isPoint);
            _upointLineGapWrap.Visibility = ShowIf(!isPoint);
            _upointEffectCard.Visibility = ShowIf(isAdd);
            _upointFilterGradesWrap.Visibility = ShowIf(isAdd && m.model == 2);
            _upointFilterCoreWrap.Visibility = ShowIf(isAdd && m.model == 2);
            _upointPsfWrap.Visibility = ShowIf(isAdd && m.model == 1);
            _upointFarWrap.Visibility = ShowIf(isAdd && m.model == 0);

            HighlightSegment(_upointPolaritySeg, m.polarity=="exclude" ? 2 : m.polarity=="replace" ? 1 : 0);
            _upointEffectTitle.Text = m.model == 2 ? "柔焦镜" : LegacyOpticsName(m.model);
            HighlightSegment(_upointSmodeSeg, m.smode);
            ShowUPointGrade(m);

            bool prevSup = _suppressSlider;
            _suppressSlider = true;
            try
            {
                double sizePct = SnapNumber(_upSlSize, UClamp(Math.Max(m.rx, m.ry) * 100.0, .05, 300));
                double gapPct = SnapNumber(_upSlGap, UClamp(m.gap * 100.0, .05, 300));
                _upSlSize.Value = sizePct;
                _upSlGap.Value = gapPct;
                _upSlOp.Value = m.op;
                _upSlLm.Value = m.lm;
                _upSlChr.Value = m.chr;
                _upSlDf.Value = m.df;
                _upSlAmt.Value = m.amount;
                _upSlRange.Value = m.size;
                _upSlSwell.Value = m.swell;
                _upSlCoreStr.Value = m.coreStrength;
                _upSlCoreBlend.Value = m.coreBlend;
                _upSlMidResp.Value = m.midResponse;
                _upSlThr.Value = m.threshold;
                _upSlSat.Value = m.sat;
                _upSlWarmth.Value=m.warmth; _upSlHue.Value=m.hue;
                _upSlFar.Value = m.far;
                _upSlTint.Value = m.tint;
                _upSlComp.Value = m.comp;
                _upCbLock.SetChecked(m.lockCore != 0, true, false);
                _upCbAdaptive.SetChecked(m.adaptive != 0, true, false);
                _upCbRepair.SetChecked(m.repair != 0, true, false);
                UpdateUPointFilterLocks(m);
            }
            finally { _suppressSlider = prevSup; }
        }

        private void PulseUPointOverlay()
        {
            if (_upointOverlay == null || !_upointOverlay.IsLoaded || _upointOverlay.Visibility != Visibility.Visible || _source == null) return;
            var active = ActiveUPoint();
            if (active == null) return;
            double s = UPointScale();
            double cx = active.cx * _source.Width * s + _panX;
            double cy = active.cy * _source.Height * s + _panY;
            var sc = new ScaleTransform(0.94, 0.94, cx, cy);
            _upointOverlay.RenderTransform = sc;
            _upointOverlay.Opacity = 0.45;
            long start = System.Diagnostics.Stopwatch.GetTimestamp();
            EventHandler handler = null;
            handler = delegate
            {
                if (!_upointOverlay.IsLoaded || _upointOverlay.Visibility != Visibility.Visible)
                {
                    CompositionTarget.Rendering -= handler;
                    _upointOverlay.RenderTransform = Transform.Identity;
                    _upointOverlay.Opacity = 1.0;
                    return;
                }
                double t = (System.Diagnostics.Stopwatch.GetTimestamp() - start) / (double)System.Diagnostics.Stopwatch.Frequency / 0.16;
                if (t >= 1.0)
                {
                    CompositionTarget.Rendering -= handler;
                    _upointOverlay.RenderTransform = Transform.Identity;
                    _upointOverlay.Opacity = 1.0;
                    return;
                }
                double ease = 1.0 - Math.Pow(1.0 - t, 3.0);
                double k = 0.94 + 0.06 * ease;
                sc.ScaleX = k;
                sc.ScaleY = k;
                _upointOverlay.Opacity = 0.45 + 0.55 * ease;
            };
            CompositionTarget.Rendering += handler;
        }

        private void ReadLocalMaskCounts(Dictionary<string, object> reply)
        {
            _upointCounts.Clear();
            if (reply == null || !reply.ContainsKey("localMaskCounts")) return;
            var arr = reply["localMaskCounts"] as System.Collections.IEnumerable;
            if (arr == null) return;
            foreach (var item in arr)
            {
                var d = item as IDictionary<string, object>;
                if (d == null || !d.ContainsKey("id") || !d.ContainsKey("count")) continue;
                _upointCounts[Convert.ToString(d["id"])] = Convert.ToInt32(d["count"]);
            }
        }

        // ---- Geometry & Coordinate Helpers (Exact ARCHITECTURE-0.9.md parity) ----

        private double UPointScale()
        {
            return _zoom / Math.Max(1, _divisor);
        }

        private Point ScreenToSourcePx(Point screen)
        {
            double s = UPointScale();
            return new Point((screen.X - _panX) / s, (screen.Y - _panY) / s);
        }

        private Point SourcePxToScreen(double sx, double sy)
        {
            double s = UPointScale();
            return new Point(sx * s + _panX, sy * s + _panY);
        }

        private static Point LocalInMask(Point pt, double cx, double cy, double angle)
        {
            double dx = pt.X - cx, dy = pt.Y - cy;
            double c = Math.Cos(angle), s = Math.Sin(angle);
            return new Point(dx * c + dy * s, dy * c - dx * s);
        }

        private static Point AlongMask(double cx, double cy, double theta, double dist)
        {
            return new Point(cx + Math.Cos(theta) * dist, cy + Math.Sin(theta) * dist);
        }

        private static double EllipsePerpDist(Point q, double a, double b)
        {
            if (a < 1e-3 || b < 1e-3) return 1e9;
            double nx = q.X / a, ny = q.Y / b;
            double r = Math.Sqrt(nx * nx + ny * ny);
            if (r < 1e-6) return Math.Min(a, b);
            double grad = Math.Sqrt((nx * nx) / (a * a) + (ny * ny) / (b * b));
            return grad > 1e-9 ? Math.Abs(r - 1.0) * r / grad : Math.Min(a, b);
        }

        private string HitTestMask(Point screenPos, LocalMask m, bool alt)
        {
            if (m == null || _source == null) return "";
            double s = UPointScale();
            double w = _source.Width, h = _source.Height, unit = Math.Min(w, h);
            double cxS = m.cx * w * s + _panX;
            double cyS = m.cy * h * s + _panY;
            double rxS = m.rx * unit * s;
            double ryS = m.ry * unit * s;
            double gapS = m.gap * unit * s;

            double dc = Math.Sqrt((screenPos.X - cxS) * (screenPos.X - cxS) + (screenPos.Y - cyS) * (screenPos.Y - cyS));
            // Leave handles reachable when a small mask is viewed at fit scale.
            double span = m.kind == "line" ? gapS : Math.Min(rxS, ryS);
            if (dc <= Math.Min(10.5, Math.Max(2.0, span * 0.5))) return "move";

            Point q = LocalInMask(screenPos, cxS, cyS, m.angle);
            if (m.kind == "line")
            {
                Point ah = AlongMask(cxS, cyS, m.angle - Math.PI * 0.5, gapS);
                double da = Math.Sqrt((screenPos.X - ah.X) * (screenPos.X - ah.X) + (screenPos.Y - ah.Y) * (screenPos.Y - ah.Y));
                if (da <= 11.5) return "angle";
                if (Math.Abs(q.Y + gapS) <= 7.0) return "gap";
                if (Math.Abs(q.Y) <= 7.0) return "move";
                return "";
            }

            Point[] hs = new[]
            {
                AlongMask(cxS, cyS, m.angle, rxS),
                AlongMask(cxS, cyS, m.angle + Math.PI * 0.5, ryS),
                AlongMask(cxS, cyS, m.angle + Math.PI, rxS),
                AlongMask(cxS, cyS, m.angle - Math.PI * 0.5, ryS)
            };
            string[] names = new[] { "east", "south", "west", "north" };
            double tol = Math.Min(10.5, Math.Max(6.0, 0.34 * Math.Min(rxS, ryS)));
            string nearest = "";
            for (int k = 0; k < 4; k++)
            {
                double dh = Math.Sqrt((screenPos.X - hs[k].X) * (screenPos.X - hs[k].X) + (screenPos.Y - hs[k].Y) * (screenPos.Y - hs[k].Y));
                if (dh <= tol) { nearest = names[k]; tol = dh; }
            }
            if (nearest != "") return nearest;
            if (EllipsePerpDist(q, rxS, ryS) <= 7.5) return alt ? "rotate" : "uniform";
            double inner = 1.0 - UClamp(m.df, 0, 100) / 100.0;
            if (m.df > 0 && inner > 0.03 && EllipsePerpDist(q, rxS * inner, ryS * inner) <= 6.5) return "diffusion";
            return "";
        }

        private bool UPointHandlesVisible
        {
            get { return !_showStarHits && IsUPointModeActive() && _upointShowOverlay
                    && ActiveMasks != null && ActiveMasks.Count > 0
                    && !_draggingPan && !_holdBefore && _viewMode != 1; }
        }

        // Hover and mouse-down must agree, including during continuous placement.
        // Only the selected mask draws handles. Other masks expose just their pins.
        private string UPointTargetAt(Point pos, bool alt, out LocalMask target)
        {
            target = null;
            if (!UPointHandlesVisible) return "";
            var active = ActiveUPoint();
            string hit = HitTestMask(pos, active, alt);
            target = active;
            double s = UPointScale(), w = _source.Width * s, h = _source.Height * s;
            double x = pos.X - _panX, y = pos.Y - _panY;
            // Prefer explicit handles over nearby pins, but allow switching to a
            // pin that sits on a broad ring or line.
            if (hit == "east" || hit == "west" || hit == "north" || hit == "south" || hit == "angle") return hit;
            double dx = x - active.cx * w, dy = y - active.cy * h;
            double best = hit == "move" ? Math.Min(144.0, dx * dx + dy * dy) : 144.0;
            var masks = ActiveMasks;
            for (int i = masks.Count - 1; i >= 0; --i)
            {
                LocalMask m = masks[i];
                if (m.id == active.id) continue;
                dx = x - m.cx * w; dy = y - m.cy * h;
                double d = dx * dx + dy * dy;
                if (d >= best) continue;
                best = d;
                target = m;
                hit = "move";
            }
            return hit;
        }

        private bool TryBeginUPointGesture(Point screenPos)
        {
            if (!IsUPointModeActive()) return false;
            LocalMask target;
            string hit = UPointTargetAt(screenPos, AltDown, out target);
            if (hit != "")
            {
                if (_upointActiveId != target.id)
                {
                    _upointActiveId = target.id;
                    RefreshUPointPanel();
                    DrawUPointOverlay();
                }
                if ((Keyboard.Modifiers & ModifierKeys.Control) != 0) hit = "sample";
                StartUPointDrag(target, hit, screenPos);
                return true;
            }
            if (string.IsNullOrEmpty(_upointAddKind)) return false;
            Point src = ScreenToSourcePx(screenPos);
            if (src.X >= 0 && src.Y >= 0 && src.X < _source.Width && src.Y < _source.Height)
                AddUPointAt(_upointAddKind, src.X / _source.Width, src.Y / _source.Height);
            return true;
        }

        private void StartUPointDrag(LocalMask m, string action, Point screenPos)
        {
            if (!_viewportHost.CaptureMouse()) return;
            ShowMaskInspector(true);
            _resumeMaskRender=_debounce.IsEnabled||_isRendering||_renderQueued;
            if(_isRendering)_revision++;
            _draggingUPoint = true;
            _upointDragMoved = false;
            _upointDragAction = action;
            _upointDragStartSrc = ScreenToSourcePx(screenPos);
            _upointDragSnapshot = m.Clone();
            _debounce.Stop();
            _renderQueued = false;
            UpdateImageVisibility();
            UpdateActionButtons();
            DrawUPointOverlay();
            UpdateUPointReadout();
        }

        private void UpdateUPointDrag(Point screenPos)
        {
            if (!_draggingUPoint || _upointDragSnapshot == null || _source == null) return;
            var m = ActiveUPoint();
            if (m == null) return;

            Point cur = ScreenToSourcePx(screenPos);
            Point start = _upointDragStartSrc;
            if (Math.Abs(cur.X - start.X) > 0.1 || Math.Abs(cur.Y - start.Y) > 0.1) _upointDragMoved = true;

            double w = _source.Width, h = _source.Height, unit = Math.Min(w, h);
            double minPx = unit * .0005;
            double maxPx = unit * 3.0;
            var snap = _upointDragSnapshot;
            double sx = snap.cx * w, sy = snap.cy * h;
            double rxPx = snap.rx * unit, ryPx = snap.ry * unit, gapPx = snap.gap * unit;

            if (_upointDragAction == "sample")
            {
                m.sx=UClamp(cur.X/w,0,1); m.sy=UClamp(cur.Y/h,0,1); m.anchor=null;
                if(!ZonePage&&m.source==null)m.source="inherit";
            }
            else if (_upointDragAction == "move")
            {
                m.cx = UClamp((sx + cur.X - start.X) / w, 0.0, 1.0);
                m.cy = UClamp((sy + cur.Y - start.Y) / h, 0.0, 1.0);
            }
            else if (_upointDragAction == "rotate")
            {
                double a1 = Math.Atan2(cur.Y - sy, cur.X - sx);
                double a0 = Math.Atan2(start.Y - sy, start.X - sx);
                double a = snap.angle + (a1 - a0);
                while (a > Math.PI) a -= 2.0 * Math.PI;
                while (a < -Math.PI) a += 2.0 * Math.PI;
                m.angle = a;
            }
            else
            {
                Point q = LocalInMask(cur, sx, sy, snap.angle);
                Point z = LocalInMask(start, sx, sy, snap.angle);
                if (_upointDragAction == "diffusion")
                {
                    double rq = Math.Sqrt((q.X / rxPx) * (q.X / rxPx) + (q.Y / ryPx) * (q.Y / ryPx));
                    double rz = Math.Sqrt((z.X / rxPx) * (z.X / rxPx) + (z.Y / ryPx) * (z.Y / ryPx));
                    m.df = (int)Math.Round(UClamp(snap.df - 100.0 * (rq - rz), 0.0, 100.0));
                }
                else if (_upointDragAction == "angle")
                {
                    Point ep = AlongMask(sx, sy, snap.angle - Math.PI * 0.5, gapPx);
                    Point t = new Point(ep.X + cur.X - start.X, ep.Y + cur.Y - start.Y);
                    double dist = Math.Sqrt((t.X - sx) * (t.X - sx) + (t.Y - sy) * (t.Y - sy));
                    m.gap = UClamp(dist, minPx, maxPx) / unit;
                    double a = Math.Atan2(t.Y - sy, t.X - sx) + Math.PI * 0.5;
                    while (a > Math.PI) a -= 2.0 * Math.PI;
                    while (a < -Math.PI) a += 2.0 * Math.PI;
                    m.angle = a;
                }
                else if (_upointDragAction == "gap")
                {
                    m.gap = UClamp(gapPx - q.Y + z.Y, minPx, maxPx) / unit;
                }
                else if (_upointDragAction == "east" || _upointDragAction == "west")
                {
                    double dir = _upointDragAction == "east" ? 1.0 : -1.0;
                    m.rx = UClamp(rxPx + (q.X - z.X) * dir, minPx, maxPx) / unit;
                }
                else if (_upointDragAction == "north" || _upointDragAction == "south")
                {
                    double dir = _upointDragAction == "south" ? 1.0 : -1.0;
                    m.ry = UClamp(ryPx + (q.Y - z.Y) * dir, minPx, maxPx) / unit;
                }
                else if (_upointDragAction == "uniform")
                {
                    double rz = Math.Sqrt((z.X / rxPx) * (z.X / rxPx) + (z.Y / ryPx) * (z.Y / ryPx));
                    double rq = Math.Sqrt((q.X / rxPx) * (q.X / rxPx) + (q.Y / ryPx) * (q.Y / ryPx));
                    double factor = rq / Math.Max(1e-6, rz);
                    double minK = minPx / Math.Min(rxPx, ryPx);
                    double maxK = maxPx / Math.Max(rxPx, ryPx);
                    double k = UClamp(factor, minK, maxK);
                    m.rx = (rxPx * k) / unit;
                    m.ry = (ryPx * k) / unit;
                }
            }

            if(MaskIsVisible)RequestLiveMask();else RequestSoftPreview();
            DrawUPointOverlay();
            UpdateUPointReadout();
        }

        private void FinishUPointDrag(bool commit)
        {
            if (!_draggingUPoint) return;
            var snap = _upointDragSnapshot;
            string action = _upointDragAction;
            bool moved = _upointDragMoved;
            _draggingUPoint = false;
            EndMaskGesture();
            _upointDragMoved = false;
            _upointDragAction = null;
            _upointDragSnapshot = null;
            if (_viewportHost.IsMouseCaptured) _viewportHost.ReleaseMouseCapture();

            var m = ActiveUPoint();
            if (!commit && m != null && snap != null)
            {
                m.cx = snap.cx; m.cy = snap.cy; m.rx = snap.rx; m.ry = snap.ry;
                m.gap = snap.gap; m.angle = snap.angle; m.df = snap.df;
                m.anchor=snap.anchor; m.sx=snap.sx; m.sy=snap.sy; m.source=snap.source;
            }
            if (commit && moved && m!=null){
                if(!ZonePage&&action=="move")SnapCenter(m);
                if(!ZonePage&&action=="sample")SnapSample(m);
                PropagateGroup();
            }
            bool changed = commit && moved && m != null && (snap == null || !m.SameAs(snap));
            EndSoftPreview(changed);
            RefreshUPointPanel();
            UpdateUPointReadout();
            if(!changed&&moved&&(_bwMask||_zoneSolo))RequestLiveMask();
            if (changed||_resumeMaskRender)
            {
                _resumeMaskRender=false;
                if(changed)_historyIndex = -1;
                _ready = false;
                _revision++;
                _awaitDragResult = true;
                if (_viewMode == 1) SetViewMode(0);
                TriggerRender();
            }
            UpdateImageVisibility();
            UpdateActionButtons();
            DrawUPointOverlay();
        }

        private void UpdateUPointHoverCursor(Point screenPos)
        {
            if (_viewportHost == null || _draggingSplit || _draggingPan || _draggingUPoint) return;
            if (!IsUPointModeActive())
            {
                _viewportHost.Cursor = Cursors.Hand;
                return;
            }
            LocalMask active;
            string hit = UPointTargetAt(screenPos, AltDown, out active);
            if (hit == "move" || hit == "angle") _viewportHost.Cursor = Cursors.SizeAll;
            else if (hit == "rotate") _viewportHost.Cursor = Cursors.Cross;
            else if (hit == "east" || hit == "west") _viewportHost.Cursor = CursorForAngle(active.angle);
            else if (hit == "north" || hit == "south" || hit == "gap") _viewportHost.Cursor = CursorForAngle(active.angle + Math.PI * 0.5);
            else if (hit == "uniform" || hit == "diffusion")
            {
                double s = UPointScale();
                double cxS = active.cx * _source.Width * s + _panX;
                double cyS = active.cy * _source.Height * s + _panY;
                _viewportHost.Cursor = CursorForAngle(Math.Atan2(screenPos.Y - cyS, screenPos.X - cxS));
            }
            else _viewportHost.Cursor = string.IsNullOrEmpty(_upointAddKind) ? Cursors.Hand : Cursors.Cross;
        }

        private static Cursor CursorForAngle(double rad)
        {
            double deg = (rad * 180.0 / Math.PI) % 180.0;
            if (deg < 0) deg += 180.0;
            if (deg < 22.5 || deg >= 157.5) return Cursors.SizeWE;
            if (deg < 67.5) return Cursors.SizeNWSE;
            if (deg < 112.5) return Cursors.SizeNS;
            return Cursors.SizeNESW;
        }

        private static bool AltDown {get{return (Keyboard.Modifiers&ModifierKeys.Alt)!=0;}}
        private static bool IsAltChange(KeyEventArgs e)
        {
            var key=e.Key==Key.System?e.SystemKey:e.Key;
            return key==Key.LeftAlt||key==Key.RightAlt;
        }
        private bool SubtractPlacement {get{return AltDown||(_upointAddKind!=null&&_subtractArmed);}}
        private void UpdatePlacementHint()
        {
            string sign=SubtractPlacement?"− ":"＋ ";
            if(_canvasPoint!=null){_canvasPoint.Content=sign+" 控制点";_canvasLine.Content=sign+" 控制线";}
            if(_btnAddPoint!=null){_btnAddPoint.Content=sign+"控制点";_btnAddLine.Content=sign+"控制线";}
            UpdateUPointReadout();
        }
        private void UpdateUPointReadout()
        {
            if (_upointReadoutBorder == null || _upointReadout == null) return;
            if (!_draggingUPoint && !string.IsNullOrEmpty(_upointAddKind) && IsUPointModeActive())
            {
                _upointReadout.Text = (SubtractPlacement?"− 减去":"＋ 添加")+(_upointAddKind=="line"?"控制线":"控制点")+
                    "  ·  空白处连续放置，拖动手柄调整"+(SubtractPlacement?"":"  ·  Alt 减去")+"  ·  Esc 或右键退出";
                _upointReadoutBorder.Visibility = Visibility.Visible;
                return;
            }
            if (_draggingUPoint && _source != null)
            {
                var m = ActiveUPoint();
                if (m != null)
                {
                    double unit = Math.Min(_source.Width, _source.Height);
                    int deg = (int)Math.Round(m.angle * 180.0 / Math.PI);
                    if (m.kind == "point")
                    {
                        int dw = (int)Math.Round(2.0 * m.rx * unit);
                        int dh = (int)Math.Round(2.0 * m.ry * unit);
                        _upointReadout.Text = string.Format("{0}  ·  {1} × {2} px  ·  扩散 {3}%{4}",
                            m.name, dw, dh, m.df, deg != 0 ? ("  ·  " + deg + "°") : "");
                    }
                    else
                    {
                        int gp = (int)Math.Round(m.gap * unit);
                        _upointReadout.Text = string.Format("{0}  ·  过渡 {1} px  ·  角度 {2}°", m.name, gp, deg);
                    }
                    _upointReadoutBorder.Visibility = Visibility.Visible;
                    return;
                }
            }
            _upointReadoutBorder.Visibility = Visibility.Collapsed;
        }

        private void DrawUPointOverlay()
        {
            if (_upointOverlay == null) return;
            SyncMaskVisibility();
            ShowStarMarks();
            if (!UPointHandlesVisible)
            {
                _upointOverlay.Children.Clear();
                _upointOverlay.Visibility = Visibility.Collapsed;
                return;
            }
            _upointOverlay.Visibility = Visibility.Visible;
            _upointOverlay.Children.Clear();

            double s = UPointScale();
            double w = _source.Width, h = _source.Height, unit = Math.Min(w, h);
            double span = Math.Max(400.0, Math.Max(_viewportHost.ActualWidth, _viewportHost.ActualHeight) * 1.6);
            var active = ActiveUPoint();

            var darkStroke = BrushOfA(0xE8, 0x10, 0x10, 0x10);
            var lightStroke = BrushOfA(0xF2, 0xF4, 0xF4, 0xF1);
            var exclStroke = BrushOfA(0xE0, 0xB8, 0xB8, 0xB2);
            var dimFill = BrushOfA(0xB8, 0x8A, 0x8A, 0x85);

            // 1. Draw inactive control points first as subtle pins
            for (int i = 0; i < ActiveMasks.Count; i++)
            {
                var m = ActiveMasks[i];
                if (active != null && m.id == active.id) continue;
                double cxS = m.cx * w * s + _panX;
                double cyS = m.cy * h * s + _panY;
                var pin = new Ellipse
                {
                    Width = 9, Height = 9,
                    Fill = m.on ? (m.polarity == "exclude" ? BrMod2 : lightStroke) : dimFill,
                    Stroke = darkStroke,
                    StrokeThickness = 1.5
                };
                Canvas.SetLeft(pin, cxS - 4.5);
                Canvas.SetTop(pin, cyS - 4.5);
                _upointOverlay.Children.Add(pin);
            }

            // 2. Draw active control point / control line
            if (active == null) return;
            double acx = active.cx * w * s + _panX;
            double acy = active.cy * h * s + _panY;
            double deg = active.angle * 180.0 / Math.PI;
            Brush topBr = active.polarity == "exclude" ? exclStroke : lightStroke;
            double opacity = active.on ? 1.0 : 0.45;

            if (active.kind == "point")
            {
                double rxS = Math.Max(3.0, active.rx * unit * s);
                double ryS = Math.Max(3.0, active.ry * unit * s);

                AddOverlayEllipse(acx, acy, rxS, ryS, deg, darkStroke, 2.6, null, opacity);
                AddOverlayEllipse(acx, acy, rxS, ryS, deg, topBr, 1.25,
                    active.polarity == "exclude" ? new DoubleCollection { 8, 4 } : null, opacity);

                double inner = 1.0 - UClamp(active.df, 0, 100) / 100.0;
                if (active.df > 0 && inner > 0.03)
                {
                    AddOverlayEllipse(acx, acy, rxS * inner, ryS * inner, deg, BrushOfA(0xB8, 0x10, 0x10, 0x10), 2.2, null, opacity);
                    AddOverlayEllipse(acx, acy, rxS * inner, ryS * inner, deg, BrushOfA(0xE8, 0xFF, 0xFF, 0xFF), 1.35, new DoubleCollection { 5, 5 }, opacity);
                }

                // 4 cardinal resize handles
                Point[] hs = new[]
                {
                    AlongMask(acx, acy, active.angle, rxS),
                    AlongMask(acx, acy, active.angle + Math.PI * 0.5, ryS),
                    AlongMask(acx, acy, active.angle + Math.PI, rxS),
                    AlongMask(acx, acy, active.angle - Math.PI * 0.5, ryS)
                };
                for (int k = 0; k < 4; k++)
                {
                    AddOverlayDot(hs[k].X, hs[k].Y, 4.2, topBr, darkStroke, 1.4, opacity);
                }
            }
            else
            {
                double gapS = Math.Max(4.0, active.gap * unit * s);
                double cos = Math.Cos(active.angle), sin = Math.Sin(active.angle);
                // Center dashed line
                AddOverlayLine(acx - cos * span, acy - sin * span, acx + cos * span, acy + sin * span, darkStroke, 2.5, null, opacity);
                AddOverlayLine(acx - cos * span, acy - sin * span, acx + cos * span, acy + sin * span, topBr, 1.4, new DoubleCollection { 6, 5 }, opacity);

                // Parallel solid fadeout line at local y = -gapS
                Point ah = AlongMask(acx, acy, active.angle - Math.PI * 0.5, gapS);
                AddOverlayLine(ah.X - cos * span, ah.Y - sin * span, ah.X + cos * span, ah.Y + sin * span, darkStroke, 2.5, null, opacity);
                AddOverlayLine(ah.X - cos * span, ah.Y - sin * span, ah.X + cos * span, ah.Y + sin * span, topBr, 1.25, null, opacity);

                // Subtle connector segment from center to handle
                AddOverlayLine(acx, acy, ah.X, ah.Y, BrushOfA(0x70, 0xF4, 0xF4, 0xF1), 1.0, new DoubleCollection { 3, 3 }, opacity);
                AddOverlayDot(ah.X, ah.Y, 4.6, topBr, darkStroke, 1.4, opacity);
            }

            // Center anchor bullseye
            if(active.sx.HasValue && active.sy.HasValue){
                Point sample=SourcePxToScreen(active.sx.Value*w,active.sy.Value*h);
                AddOverlayLine(acx,acy,sample.X,sample.Y,lightStroke,1,new DoubleCollection{3,4},.8);
                AddOverlayDot(sample.X,sample.Y,4.5,BrMod,lightStroke,1.5,1);
            }
            AddOverlayDot(acx, acy, 5.5, active.polarity == "exclude" ? BrMod : topBr, darkStroke, 1.6, opacity);
            if (active.polarity == "exclude")
                AddOverlayLine(acx - 2.6, acy, acx + 2.6, acy, topBr, 1.4, null, opacity);
        }

        private void AddOverlayEllipse(double cx, double cy, double rx, double ry, double deg, Brush stroke, double thickness, DoubleCollection dash, double opacity)
        {
            var el = new Ellipse
            {
                Width = 2.0 * rx,
                Height = 2.0 * ry,
                Stroke = stroke,
                StrokeThickness = thickness,
                Opacity = opacity,
                RenderTransformOrigin = new Point(0.5, 0.5),
                RenderTransform = new RotateTransform(deg)
            };
            if (dash != null) el.StrokeDashArray = dash;
            Canvas.SetLeft(el, cx - rx);
            Canvas.SetTop(el, cy - ry);
            _upointOverlay.Children.Add(el);
        }

        private void AddOverlayLine(double x1, double y1, double x2, double y2, Brush stroke, double thickness, DoubleCollection dash, double opacity)
        {
            var ln = new Line
            {
                X1 = x1, Y1 = y1, X2 = x2, Y2 = y2,
                Stroke = stroke,
                StrokeThickness = thickness,
                Opacity = opacity
            };
            if (dash != null) ln.StrokeDashArray = dash;
            _upointOverlay.Children.Add(ln);
        }

        private void AddOverlayDot(double cx, double cy, double r, Brush fill, Brush stroke, double strokeWidth, double opacity)
        {
            var el = new Ellipse
            {
                Width = 2.0 * r,
                Height = 2.0 * r,
                Fill = fill,
                Stroke = stroke,
                StrokeThickness = strokeWidth,
                Opacity = opacity
            };
            Canvas.SetLeft(el, cx - r);
            Canvas.SetTop(el, cy - r);
            _upointOverlay.Children.Add(el);
        }
    }
}
