// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
using System;
using System.IO;
using System.Linq;
using System.Diagnostics;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Data;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Threading;

namespace StarSoftDesktop
{
    public partial class MainWindow
    {
        [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out int process);
        [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr window);
        private readonly DispatcherTimer _raiseTimer=new DispatcherTimer();
        private void RaiseClient()
        {
            if(!IsVisible || WindowState==WindowState.Minimized)return;
            _raiseTimer.Stop();
            Topmost=true;
            Activate();
            SetForegroundWindow(new System.Windows.Interop.WindowInteropHelper(this).Handle);
            _raiseTimer.Interval=TimeSpan.FromMilliseconds(700);
            _raiseTimer.Tick-=ReleaseTopmost;
            _raiseTimer.Tick+=ReleaseTopmost;
            _raiseTimer.Start();
        }
        private void ReleaseTopmost(object sender, EventArgs args)
        {
            _raiseTimer.Stop();
            Topmost=false;
        }
        // Opening a psjs can make Photoshop foreground again. Respect switches to other apps.
        private void ReturnFromPhotoshop()
        {
            if(!IsVisible || IsActive)return;
            try {
                int id;
                GetWindowThreadProcessId(GetForegroundWindow(),out id);
                using(var p=Process.GetProcessById(id)){
                    if(string.Equals(p.ProcessName,"Photoshop",StringComparison.OrdinalIgnoreCase))RaiseClient();
                }
            }catch(ArgumentException){}
            catch(InvalidOperationException){}
            catch(System.ComponentModel.Win32Exception){}
        }
        private void StartFromPhotoshop(object sender,EventArgs args)
        {
            ContentRendered-=StartFromPhotoshop;
            BeginReadFromPhotoshop();
        }

        private Border _loading,_renderChip,_dragHintBorder;
        private TextBlock _dragHint;
        private ProgressBar _largeProgress;
        private TextBlock _loadPercent;
        private Button _cancelLoad;
        private static StatusMarkControl BusyRing()
        {
            var ring = new StatusMarkControl(17) { Margin = new Thickness(0,0,9,0) };
            ring.SetState("running", -1);
            return ring;
        }

        private void BuildProgress(Grid grid)
        {
            var stage=new StackPanel();
            var header=new DockPanel();
            _loadPercent=new TextBlock{Foreground=BrPorcelain,FontSize=17,FontWeight=FontWeights.SemiBold,FontFamily=MonoFont};
            _loadPercent.SetBinding(TextBlock.TextProperty,new Binding("Value"){Source=_progressBar,StringFormat="{0:0}%"});
            DockPanel.SetDock(_loadPercent,Dock.Right);
            header.Children.Add(_loadPercent);
            var brand=new StackPanel{Orientation=Orientation.Horizontal,VerticalAlignment=VerticalAlignment.Center};
            var iconImg=MakeBrandIconImage(24);
            if(iconImg!=null){iconImg.Margin=new Thickness(0,0,9,0);brand.Children.Add(iconImg);}
            brand.Children.Add(new TextBlock{Text="MingStarSoft",FontSize=16,FontWeight=FontWeights.Bold,Foreground=BrPorcelain,VerticalAlignment=VerticalAlignment.Center});
            header.Children.Add(brand);
            stage.Children.Add(header);

            var message=new TextBlock{FontSize=13.5,Foreground=BrMuted,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,14,0,14)};
            message.SetBinding(TextBlock.TextProperty,new Binding("Text"){Source=_lblStatus});
            var activity=new DockPanel();
            activity.Children.Add(BusyRing());
            activity.Children.Add(message);
            stage.Children.Add(activity);

            _largeProgress=new ProgressBar{Height=6,Minimum=0,Maximum=100,Foreground=BrPorcelain,Background=BrMod2,BorderThickness=new Thickness(0)};
            _largeProgress.SetBinding(RangeBase.ValueProperty,new Binding("Value"){Mode=BindingMode.OneWay,Source=_progressBar});
            stage.Children.Add(_largeProgress);

            _cancelLoad=MakeSmallButton("取消读取",false);
            _cancelLoad.HorizontalAlignment=HorizontalAlignment.Right;
            _cancelLoad.Margin=new Thickness(0,16,0,0);
            _cancelLoad.Click+=(s,e)=>{
                if(_isBusyIo && _ioCts!=null)_ioCts.Cancel();
                else if(_initial){
                    ShutdownSession();_source=null;
                    _lblStatus.Text="已取消载入";UpdateSourceBadge();
                    _emptyHint.Visibility=Visibility.Visible;
                }
            };
            stage.Children.Add(_cancelLoad);

            _loading=new Border
            {
                Width=404,Padding=new Thickness(24,20,24,20),CornerRadius=new CornerRadius(16),
                VerticalAlignment=VerticalAlignment.Center,HorizontalAlignment=HorizontalAlignment.Center,
                Background=BrMod,BorderBrush=BrLineHi,BorderThickness=new Thickness(1),Child=stage,
                Effect=new DropShadowEffect{ShadowDepth=8,BlurRadius=32,Opacity=0.65,Color=System.Windows.Media.Colors.Black}
            };
            Grid.SetColumnSpan(_loading,3);Panel.SetZIndex(_loading,20);grid.Children.Add(_loading);

            var row=new DockPanel();
            row.Children.Add(BusyRing());
            var progress=new TextBlock{FontSize=12,FontFamily=MonoFont,Foreground=BrPorcelain,
                VerticalAlignment=VerticalAlignment.Center,TextAlignment=TextAlignment.Right,MinWidth=34,Margin=new Thickness(9,0,0,0)};
            progress.SetBinding(TextBlock.TextProperty,new Binding("Value"){Source=_progressBar,StringFormat="{0:0}%"});
            DockPanel.SetDock(progress,Dock.Right);
            row.Children.Add(progress);
            var chip=new TextBlock{FontSize=12,Foreground=BrPorcelain,MaxWidth=260,
                TextTrimming=TextTrimming.CharacterEllipsis,VerticalAlignment=VerticalAlignment.Center};
            chip.SetBinding(TextBlock.TextProperty,new Binding("Text"){Source=_lblStatus});
            row.Children.Add(chip);
            _renderChip=new Border
            {
                Background=BrOverlay,BorderBrush=BrLineHi,BorderThickness=new Thickness(1),
                Padding=new Thickness(14,8,14,8),CornerRadius=new CornerRadius(18),Visibility=Visibility.Collapsed,
                VerticalAlignment=VerticalAlignment.Top,HorizontalAlignment=HorizontalAlignment.Center,
                Margin=new Thickness(0,14,0,0),IsHitTestVisible=false,Child=row
            };
            Panel.SetZIndex(_renderChip,10);
            _viewportHost.Children.Add(_renderChip);

            _dragHint=new TextBlock{Text="原图  ·  松开查看效果",Foreground=BrPorcelain,FontSize=12};
            _dragHintBorder=new Border
            {
                Background=BrOverlay,BorderBrush=BrLineHi,BorderThickness=new Thickness(1),
                Padding=new Thickness(14,7,14,7),CornerRadius=new CornerRadius(10),
                VerticalAlignment=VerticalAlignment.Top,HorizontalAlignment=HorizontalAlignment.Center,
                Margin=new Thickness(0,14,0,0),IsHitTestVisible=false,Child=_dragHint
            };
            _viewportHost.Children.Add(_dragHintBorder);
        }
        private void ShowInputProgress(int percent,string message)
        {
            if(!_isBusyIo || _source!=null)return;
            _progressBar.IsIndeterminate=_largeProgress.IsIndeterminate=false;
            _loadPercent.Visibility=Visibility.Visible;
            _lblStatus.Text=message;
            _progressBar.Value=Math.Max(0,Math.Min(20,percent*.2));
        }
        private bool _chipActive;
        private int _chipSeq;
        private void UpdateRenderChip(bool active, bool hideImmediately)
        {
            if (_renderChip == null) return;
            if (hideImmediately || !_renderChip.IsLoaded || !SystemParameters.ClientAreaAnimation)
            {
                _chipSeq++;
                _chipActive = active;
                _renderChip.BeginAnimation(OpacityProperty, null);
                _renderChip.Visibility = ShowIf(active);
                return;
            }
            if (_chipActive == active) return;
            int seq = ++_chipSeq;
            _chipActive = active;
            double from = _renderChip.Visibility == Visibility.Visible ? _renderChip.Opacity : 0;
            if (active) _renderChip.Visibility = Visibility.Visible;
            var fade = new DoubleAnimation(from, active ? 1 : 0, TimeSpan.FromMilliseconds(active ? 110 : 150));
            if (!active) fade.Completed += delegate {
                if (seq == _chipSeq && !_chipActive)
                {
                    _renderChip.Visibility = Visibility.Collapsed;
                    _renderChip.BeginAnimation(OpacityProperty, null);
                }
            };
            _renderChip.BeginAnimation(OpacityProperty, fade);
        }

        private void UpdateInspectorState()
        {
            bool waiting=_isBusyIo||_initial;
            if(waiting && _intro!=null && !_intro.FromPhotoshop)_intro.Skip();
            if(_switcher!=null)_switcher.IsEnabled=!waiting;
            if(_manualPane!=null)_manualPane.IsEnabled=!waiting;
            if(_loading!=null)_loading.Visibility=ShowIf(waiting);
            if(_emptyHint!=null)_emptyHint.Visibility=ShowIf(!waiting&&_afterBmp==null);
            if(_dragHintBorder!=null)_dragHintBorder.Visibility=ShowIf(!MaskIsVisible&&!waiting&&(_dragOwner!=null||_draggingPan||_draggingUPoint));
            bool suppressChip=waiting||_dragOwner!=null||_draggingUPoint||_draggingPan;
            UpdateRenderChip(!suppressChip&&_isRendering,suppressChip);
            if(_progressBar!=null && _largeProgress!=null)_progressBar.IsIndeterminate=_largeProgress.IsIndeterminate=_isBusyIo;
            if(_loadPercent!=null)_loadPercent.Visibility=ShowIf(!_isBusyIo);
            if(_cancelLoad!=null){
                _cancelLoad.Visibility=ShowIf(_initial||(_isBusyIo&&_source==null));
                _cancelLoad.Content=_initial?"取消载入":"取消读取";
            }
        }

        public class ControlData {
            public Dictionary<string,int[]> controls { get;set; }
            public int[][] grades { get;set; }
            public string[][] filterKeys { get;set; }
            public Dictionary<string,Dictionary<string,double>> coreStyles { get;set; }
        }
        private ControlData _spec;
        private readonly Dictionary<string,Slider> _knobs=new Dictionary<string,Slider>();
        private readonly Dictionary<string,RubberSegmentControl> _choices=new Dictionary<string,RubberSegmentControl>();
        private readonly Dictionary<string,SquishSwitchControl> _checks=new Dictionary<string,SquishSwitchControl>();
        private readonly Dictionary<string,UIElement> _sections=new Dictionary<string,UIElement>();
        private readonly Dictionary<string,int> _belongs=new Dictionary<string,int>();
        private Border _switcher;
        private StackPanel _manualPane,_quickPane;
        private ScrollViewer _inspector;
        private TextBlock _legacyOptics;
        private static string LegacyOpticsName(int model){return model==0?"旧版 · 经典柔焦":"旧版 · PSF 星晕";}
        private RubberSegmentControl _modeSeg,_stepSeg,_gradeSeg,_quickGradeSeg,_quickCoreSeg,_zoneViewSeg,_boostViewSeg;
        private StackPanel[] _pages;
        private Border _quickPresets,_quickFollowCard;
        private SpringAccordionCard _quickKnobs,_step1Params,_step2Params,_step3Params;
        private int _maskView,_buildingStep;
        private static Visibility ShowIf(bool yes){return yes?Visibility.Visible:Visibility.Collapsed;}

        private Button[] ButtonRow(Panel parent,string[] names,Action<int> action)
        {
            var row=new UniformGrid{Columns=names.Length,Margin=new Thickness(0,2,0,4)};
            var result=new Button[names.Length];
            for(int i=0;i<names.Length;i++){
                int item=i;
                var button=MakeSmallButton(names[i],false);
                button.Padding=new Thickness(4,6,4,6);
                button.Margin=new Thickness(i==0?0:3,0,i==names.Length-1?0:3,0);
                button.Click+=(s,e)=>action(item);
                result[i]=button;
                row.Children.Add(button);
            }
            parent.Children.Add(row);
            return result;
        }

        private RubberSegmentControl SegmentedRow(Panel parent,string[] names,Action<int> action)
        {
            var seg=new RubberSegmentControl(names,0,26,11.5,10,3);
            seg.SelectedIndexChanged+=action;
            parent.Children.Add(seg);
            return seg;
        }

        private void Highlight(Button[] buttons,int selected)
        {
            if(buttons==null)return;
            for(int i=0;i<buttons.Length;i++)StyleChipBtn(buttons[i],selected==i);
        }

        private void HighlightSegment(RubberSegmentControl seg,int selected)
        {
            if(seg==null)return;
            seg.SetSelectedIndex(selected,true);
        }

        private StackPanel Section(Panel parent,string key)
        {
            var body=new StackPanel();
            parent.Children.Add(body);_sections[key]=body;return body;
        }

        private TextBlock RowLabel(Panel parent,string title,string tip)
        {
            var lbl=new TextBlock
            {
                Text=title,Foreground=BrMuted,FontSize=11.5,FontWeight=FontWeights.Medium,
                Margin=new Thickness(1,6,0,5),HorizontalAlignment=HorizontalAlignment.Left
            };
            if(!string.IsNullOrEmpty(tip))AttachTip(lbl,tip,"left");
            parent.Children.Add(lbl);
            return lbl;
        }

        private void Pick(Panel panel,string key,params string[] names)
        {
            _belongs[key]=_buildingStep;
            _choices[key]=SegmentedRow(panel,names,i=>{
                if(key=="coreStyle") ApplyManualCoreStyle(i);
                else { _params.detail[key]=i; RefreshControls(); ParametersChanged(); }
            });
        }

        private SquishSwitchControl QuickSwitch(Panel host,string label,string tip,Action<bool> update)
        {
            var row=new DockPanel{Margin=new Thickness(0,4,0,4)};
            var toggle=MakeSquishToggle();
            DockPanel.SetDock(toggle,Dock.Right);
            toggle.Toggled+=v=>{if(_suppressSlider)return; update(v);ParametersChanged();};
            var title=new TextBlock{Text=label,VerticalAlignment=VerticalAlignment.Center,
                FontSize=12.5,Foreground=BrText,FontWeight=FontWeights.SemiBold};
            AttachTip(title,tip,"left");row.Children.Add(toggle);row.Children.Add(title);
            host.Children.Add(row);return toggle;
        }

        private SquishSwitchControl CheckOption(Panel parent,string key,string label,string tip)
        {
            _belongs[key]=_buildingStep;
            var row=new DockPanel{Margin=new Thickness(0,4,0,4)};
            var cb=MakeSquishToggle();
            DockPanel.SetDock(cb,Dock.Right);
            cb.Toggled+=on=>{if(_suppressSlider)return;_params.detail[key]=on?1:0;RefreshControls();ParametersChanged();};
            row.Children.Add(cb);
            var lbl=new TextBlock
            {
                Text=label,Foreground=BrText,FontSize=12,
                VerticalAlignment=VerticalAlignment.Center,HorizontalAlignment=HorizontalAlignment.Left
            };
            if(!string.IsNullOrEmpty(tip))AttachTip(lbl,tip,"left");
            row.Children.Add(lbl);
            parent.Children.Add(row);
            _checks[key]=cb;
            return cb;
        }

        private Expander _levelsAdvExp;
        private int[] _resolvedMaskOpt;
        private int[][] _maskPresets;
        private static readonly string[] LevelKeys = { "black", "white", "gamma", "smooth", "grad" };
        private void ReadMaskSettings(Dictionary<string,object> reply)
        {
            var ser = new JavaScriptSerializer();
            _resolvedMaskOpt = ser.ConvertToType<int[]>(reply["maskOpt"]);
            _maskPresets = ser.ConvertToType<int[][]>(reply["maskPresets"]);
            if (_resolvedMaskOpt.Length != LevelKeys.Length || _maskPresets.Length != 3 ||
                _maskPresets.Any(p=>p.Length != LevelKeys.Length))
                throw new InvalidOperationException("银河蒙版参数不完整。");
        }
        // Also handle switching presets and moving a slider within the debounce interval.
        private void SyncPresetLevels(Dictionary<string,int> d)
        {
            int sky=d["sky"];
            if(sky==3 || _maskPresets==null)return;
            for(int i=0;i<LevelKeys.Length;i++)d[LevelKeys[i]]=_maskPresets[sky][i];
            d["skyBase"]=sky;
        }
        private void Knob(Panel panel,string key,string label,string unit,string tip)
        {
            _belongs[key]=_buildingStep;
            var r=_spec.controls[key];
            Slider sl;TextBlock value;
            AddSliderRow(panel,label,r[0],r[1],r[2],unit,tip,out sl,out value,v=>{
                if(_suppressSlider)return;
                var d=_params.detail;d[key]=v;
                if(key=="black"||key=="white"||key=="gamma"||key=="smooth"||key=="grad"){
                    if(d["sky"]!=3){d["sky"]=3;HighlightSegment(_choices["sky"],3);}
                    if(key=="black" || key=="white"){
                        if(d["white"]<d["black"]+5)d["white"]=d["black"]+5;
                        RefreshControls();
                    }
                }
                if(key=="rescue")_knobs["colorBlend"].IsEnabled=v>0;
                if(key=="midResponse")_params.opticalKnee=true;
                if(key=="swell"||key=="coreStrength") UpdateManualFilterCoreLocks();
                if(key=="amount"||key=="size"||key=="swell")ShowGrade();
                UpdateCollapsibleSummaries();
            });
            if(unit=="×"||key=="cut"||key=="threshold"){
                Action update=()=>value.Text=(sl.Value/10).ToString("0.0")+unit;
                sl.ValueChanged+=(s,e)=>update();update();
            }else if(key=="limit"){
                Action update=()=>{int iv=(int)Math.Round(sl.Value);value.Text=iv<=0?"自适应":iv+" 颗";};
                sl.ValueChanged+=(s,e)=>update();update();
            }
            _knobs[key]=sl;
        }

        private void InspectMask(int view)
        {
            CloseMaskPreview();
            _maskView=view;
            if(view!=0)SetViewMode(0);
            RefreshControls();ParametersChanged();
        }

        private void ApplyManualCoreStyle(int styleIndex)
        {
            var d=_params.detail;
            d["coreStyle"]=styleIndex;
            string styleName=styleIndex==1?"full":"tight";
            if(_spec.coreStyles!=null && _spec.coreStyles.ContainsKey(styleName)){
                var cs=_spec.coreStyles[styleName];
                d["layers"]=(int)Math.Round(cs["layers"]);
                d["core"]=(int)Math.Round(cs["core"]*100.0);
                d["keep"]=(int)Math.Round(cs["keep"]*100.0);
            }else{
                d["layers"]=styleIndex==1?5:3;
                d["core"]=styleIndex==1?115:0;
                d["keep"]=styleIndex==1?55:60;
            }
            RefreshControls();
            ParametersChanged();
        }

        private void UpdateManualFilterCoreLocks()
        {
            if(_params.detail==null)return;
            var d=_params.detail;
            bool filt=d["model"]==2;
            bool lockedCore=filt && d["swell"]==0;
            bool noCore=d["coreStrength"]==0;
            if(_knobs.ContainsKey("coreStrength"))_knobs["coreStrength"].IsEnabled=!lockedCore;
            if(_knobs.ContainsKey("coreBlend"))_knobs["coreBlend"].IsEnabled=!(lockedCore||noCore);
        }

        private void UpdateQuickFilterCoreLocks()
        {
            bool locked=_params.soft==0;
            bool noCore=_params.coreStrength==0;
            if(_slCoreStrength!=null)_slCoreStrength.IsEnabled=!locked;
            if(_slCoreBlend!=null)_slCoreBlend.IsEnabled=!(locked||noCore);
            if(_slMidResponse!=null)_slMidResponse.IsEnabled=!locked;
        }

        private void BuildInspector(ScrollViewer scroll,StackPanel body,Border modeSwitchHost)
        {
            using(var reader=new StreamReader(typeof(MainWindow).Assembly.GetManifestResourceStream("StarSoft.Controls")))
                _spec=new JavaScriptSerializer().Deserialize<ControlData>(reader.ReadToEnd());

            _inspector=scroll;
            _switcher=modeSwitchHost;

            // Mode switcher in Top Bar (RubberSegment concentric r=10 / inset=3 / thumb r=7)
            string[] modeNames=new[]{"快速调整","分步精调"};
            string[] modeTips=new[]{"快速通过预设与核心滑块完成分区缩星、亮星强化与光学柔焦。","分三步独立控制缩星曲线、亮星风格与柔焦模型，每步预览并输出截至当前步。"};
            _modeSeg=new RubberSegmentControl(modeNames,0,30,12.5,10,3){Width=172,Margin=new Thickness(0)};
            _modeSeg.SelectedIndexChanged+=idx=>SwitchMode(idx==1);
            for(int i=0;i<2;i++)AttachTip(_modeSeg.SlotElements[i],modeTips[i],"bottom");
            modeSwitchHost.Child=_modeSeg;

            // ---------------------------------------------------------
            // MANUAL PANE (分步精调) — Equal 10px Rounded Modular Stack
            // ---------------------------------------------------------
            _manualPane=new StackPanel{Visibility=Visibility.Collapsed};

            // Step Switcher Card (RubberSegment concentric r=14 / inset=4 -> thumb r=10 + WarmTooltip!)
            string[] stepNames=new[]{"① 分区缩星","② 亮星强化","③ 光学柔焦"};
            string[] stepTips=new[]{
                "按银河明暗自动分区压制碎星、收紧星肩。预览和导出仅截至缩星步。",
                "按星等分层提亮主星，支持「紧致 / 饱满」双风格与自动/手刷蒙版。",
                "用 1–4 号柔焦镜调节星核和星晕。可追加细星轻柔，单独处理未覆盖的星点。"
            };
            _stepSeg=new RubberSegmentControl(stepNames,0,32,11.5,14,4){Background=BrMod,Margin=new Thickness(0,0,0,10)};
            _stepSeg.SelectedIndexChanged+=idx=>GoToStep(idx+1);
            for(int i=0;i<3;i++)AttachTip(_stepSeg.SlotElements[i],stepTips[i],"bottom");
            _manualPane.Children.Add(_stepSeg);
            BuildFilterPanel();
            _zoneViewSeg=SegmentedRow(_manualPane,new[]{"缩星效果","银河蒙版","保护蒙版"},InspectMask);
            _zoneScope=SegmentedRow(_manualPane,new[]{"滤镜参数","子蒙版"},i=>ShowMaskInspector(i==1));
            _scopeSeg=new RubberSegmentControl(new[]{"滤镜参数","子蒙版"},0,29,11.5,12,4){
                Background=BrMod,Margin=new Thickness(0,0,0,10),Visibility=Visibility.Collapsed
            };
            _scopeSeg.SelectedIndexChanged+=index=>ShowMaskInspector(index==1);
            _manualPane.Children.Add(_scopeSeg);
            _rangeSummary=RowLabel(_manualPane,"","自动排名应用手动指定、跟随与子蒙版后的实际命中。");
            _rangeSummary.TextWrapping=TextWrapping.Wrap;
            _rangeSummary.Visibility=Visibility.Collapsed;

            _pages=new[]{new StackPanel(),new StackPanel(),new StackPanel()};
            foreach(var p in _pages)_manualPane.Children.Add(p);

            // ---- STEP 1: 分区缩星 ----
            _buildingStep=1;
            foreach(string prefix in new[]{"inY","outY"})for(int i=1;i<=4;i++)_belongs[prefix+i]=1;
            var s1=_pages[0];

            var s1MaskCard=MakeCard("银河范围与视图","白色为银河内（轻缩），黑色为银河外（强缩）。切换蒙版仅改变画面显示，导出仍为成片。");
            var s1m=(StackPanel)s1MaskCard.Child;
            RowLabel(s1m,"银河范围","自动识别银河分布，或切换夏/冬银拱预设；拖动任意蒙版滑块自动切入手动微调。");
            Pick(s1m,"sky","自动","夏银拱","冬银拱","手动");
            var levels=Section(s1m,"levels");
            Knob(levels,"black","银河范围（黑场）","%","提高黑场可收缩银河白区范围。");
            Knob(levels,"smooth","蒙版羽化平滑","","加大羽化使银河内外过渡更柔和。");
            _levelsAdvExp=new Expander{
                Header="高级色阶微调（白场 / 中间调 / 去渐变）",
                Foreground=BrMuted,FontSize=11.5,IsExpanded=false,
                Margin=new Thickness(0,4,0,0)
            };
            var advLevels=new StackPanel{Margin=new Thickness(0,6,0,0)};
            Knob(advLevels,"white","色阶白场","%","降低白场可扩大银河白区覆盖。");
            Knob(advLevels,"gamma","中间调","%","调整银河边界过渡斜率。");
            Knob(advLevels,"grad","去渐变","%","减弱低空光害与气辉对银河蒙版的干扰。");
            _levelsAdvExp.Content=advLevels;
            levels.Children.Add(_levelsAdvExp);
            s1.Children.Add(s1MaskCard);

            var s1ProtCard=MakeCard("星点保护","按局部星点疏密动态保护主星与细星，避免过度压暗。");
            var s1p=(StackPanel)s1ProtCard.Child;
            Pick(s1p,"profile","自动","C 主星","D 细星","关闭");
            Knob(Section(s1p,"balance"),"balance","疏密平衡","%","越高越偏重保留密集区域的细星。");
            s1.Children.Add(s1ProtCard);

            // Step 1 Shrink Strength — CardNav Spring Accordion (Default OPEN, 0..200%)
            _step1Params=new SpringAccordionCard("缩星强度",true,false);
            AttachTip(_step1Params.TitleBlock,"银河内外可分别选滑块或自定义曲线。两种方式各自保存亮度分档，同一方式用于内外时共享五档。","left");
            BuildCurveEditor(_step1Params.Body);
            var magnitude=Section(_step1Params.Body,"magnitude");
            BuildMagnitudeControls(magnitude,false);
            BuildMagnitudeControls(magnitude,true);
            RowLabel(_step1Params.Body,"星点混合模式","");
            Pick(_step1Params.Body,"sblend","自动","线性减淡","滤色","变亮");
            s1.Children.Add(_step1Params);

            // ---- STEP 2: 亮星强化 ----
            _buildingStep=2;
            var s2=_pages[1];

            var s2StyleCard=MakeCard("星核风格与选星","紧致保留星色轮廓，饱满增强白芯与内肩。");
            var s2s=(StackPanel)s2StyleCard.Child;
            _boostViewSeg=SegmentedRow(s2s,new[]{"强化效果","强化蒙版"},i=>InspectMask(i==1?3:0));
            RowLabel(s2s,"星核风格","紧致：克制保色不发胖（默认）；饱满：保留强白芯提升。");
            // Strictly name-only: 紧致 / 饱满 (zero parenthetical descriptors!)
            Pick(s2s,"coreStyle","紧致","饱满");
            AttachTip(_choices["coreStyle"].SlotElements[0],"紧致：默认 3 层 / 星核 0% / 保色 60%，保色提亮不发白发胖。","left");
            AttachTip(_choices["coreStyle"].SlotElements[1],"饱满：默认 5 层 / 星核 115% / 保色 55%，增强星核与内肩亮度。","left");
            RowLabel(s2s,"选星蒙版","自动圆斑按星等分级；纯黑蒙版供返回 PS 后用白笔手动点亮指定主星。");
            Pick(s2s,"blackMask","自动圆斑","纯黑手刷");
            s2.Children.Add(s2StyleCard);
            BuildRangePanel(s2,2);

            // Step 2 Core Params — CardNav Spring Accordion (Default OPEN)
            _step2Params=new SpringAccordionCard("核心星点参数",true,false);
            AttachTip(_step2Params.TitleBlock,"控制亮星强化强度、叠层数、保色与自动圆斑参数。点击可折叠。","left");
            Knob(_step2Params.Body,"opacity","强化组不透明度","%","控制整个星点强化组的最终混合强度。");
            Knob(_step2Params.Body,"layers","复制叠层"," 层","堆叠星点强化层数，越多主星越醒目。");
            RowLabel(_step2Params.Body,"混合模式","强化叠层混合模式，默认滤色最平滑。");
            Pick(_step2Params.Body,"bmode","滤色","线性减淡","颜色减淡","变亮");
            Knob(_step2Params.Body,"core","星核强化","%","紧致上限 100% 聚焦星芯；饱满上限 200% 可强化内肩。");
            Knob(_step2Params.Body,"keep","高光保色","%","压制高光溢出，防止彩星被强化成纯白。");
            var auto=Section(_step2Params.Body,"auto");
            var legacyBoost=Section(auto,"boostLegacy");
            Knob(legacyBoost,"cut","亮星门槛","","越低入选强化星点越多。");
            Knob(legacyBoost,"limit","最多点亮"," 颗","0 为自适应（按亮星门槛全天收录，最高兜底 20000 颗，适合全天接片）；向右拖动可手动锁定最多点亮颗数（1–3000 颗）。");
            Knob(auto,"grade","星等分级","%","拉开特亮主星与中亮星的蒙版灰度层次。");
            Knob(auto,"radius","圆斑半径","×","相对星体半径的蒙版羽化范围。");
            Knob(auto,"strength","蒙版强度","%","自动圆斑蒙版的整体不透明度上限。");
            s2.Children.Add(_step2Params);

            // ---- STEP 3: 光学柔焦 ----
            _buildingStep=3;
            var s3=_pages[2];

            // model is still part of saved filters. Only the lens has new presets.
            _belongs["model"]=_buildingStep;
            var s3ModelCard=MakeCompactCard();
            var s3m=new StackPanel();
            s3ModelCard.Child=s3m;
            _legacyOptics=RowLabel(s3m,"","保留已保存的光学模型和参数。添加新滤镜可使用柔焦镜。");

            var filterGrades=Section(s3m,"filterGrades");
            RowLabel(filterGrades,"柔焦镜档位","切换 1–4 号同步强度、范围与膨胀，同时保留你的星核强度和核晕过渡设置。");
            _gradeSeg=SegmentedRow(filterGrades,new[]{"1 号","2 号","3 号","4 号"},i=>SetGrade(i,false));
            for(int i=0;i<_gradeSeg.SlotElements.Length;i++){
                var g=_spec.grades[i];
                AttachTip(_gradeSeg.SlotElements[i],string.Format("{0} 号柔焦镜 · 强度 {1}% · 范围 {2}% · 膨胀 {3}%",i+1,g[0],g[1],g[2]),"left");
            }
            s3.Children.Add(s3ModelCard);

            // Step 3 Follow Mask Compact Card (Zero Subtitle!)
            var s3FollowCard=MakeCompactCard();
            var s3fRow=new StackPanel();
            CheckOption(s3fRow,"follow","柔焦跟随强化蒙版","仅对第 ② 步强化蒙版内的主星施加柔焦，强化为零或纯黑蒙版时不产生柔焦。");
            s3FollowCard.Child=s3fRow;
            s3.Children.Add(s3FollowCard);
            BuildRangePanel(s3,3);

            // Step 3 Core Params — CardNav Spring Accordion (Default OPEN)
            _step3Params=new SpringAccordionCard("核心星点参数",true,false);
            AttachTip(_step3Params.TitleBlock,"精细调节星核膨胀、星核强度、核晕过渡与光学散射参数。点击可折叠。","left");
            var filter=Section(_step3Params.Body,"filter");
            Knob(filter,"swell","星核膨胀","%","控制柔焦镜叠加星核的大小，0% 时保护原星芯。");
            Knob(filter,"coreStrength","星核强度","%","控制叠加白芯亮度：0% 只留彩晕，60% 自然保色，100% 档位标准，200% 强珠白。");
            Knob(filter,"coreBlend","核晕过渡","%","控制白芯到彩色光晕的渐变衔接柔和度，消除边缘硬圈。");
            Knob(filter,"midResponse","中暗星响应","%","控制中等与较暗星点的柔焦响应：单张银河调低（20–35%）保持暗空克制，超广角银拱调高（55–80%）拉开中等星层次。");
            Knob(_step3Params.Body,"amount","柔焦强度","%","整体光学柔焦能量强度。");
            Knob(_step3Params.Body,"size","扩散范围","%","外围彩色光晕的扩散半径倍率。");
            Knob(Section(_step3Params.Body,"softLegacy"),"threshold","亮星门槛","","越低入选柔焦的中亮星越多。");
            Knob(_step3Params.Body,"rescue","星核保色","%","依据未过曝星肩的估色校正白核。星肩信息不足时自动减弱，0% 关闭。");
            Knob(_step3Params.Body,"colorBlend","核晕色彩过渡","%","调节星核保色与周围星晕的衔接范围。");
            Knob(_step3Params.Body,"sat","星晕饱和度","%","补偿滤色叠加带来的色彩稀释，保留宝蓝与暖橙星色。");
            Knob(Section(_step3Params.Body,"transition"),"transition","中亮星过渡","%","跟随蒙版时，向中亮星延展柔和光晕的平滑度。");
            var psf=Section(_step3Params.Body,"psf");
            CheckOption(psf,"lock","锁定星核","PSF 模式下保护原星核不被光晕反冲发白。");
            CheckOption(psf,"adaptive","自适应星肩","已有自然星晕的亮星自动减量，避免过曝堆积。");
            Knob(Section(_step3Params.Body,"far"),"far","远晕占比","%","经典柔焦外围大半径弥散光的占比。");
            Knob(_step3Params.Body,"tint","光晕保色","%","提高保色保留星点固有色相，降低偏近中性珠白。");
            Knob(_step3Params.Body,"comp","背景补偿","%","根据银心高亮背景自动补偿滤色衰减。");
            CheckOption(_step3Params.Body,"repair","修复星晕断层","自动评估亮星边缘陡降并修补过渡与偏色。");
            RowLabel(_step3Params.Body,"柔焦混合模式","柔焦层与底图的混合方式，默认滤色。");
            Pick(_step3Params.Body,"smode","滤色","线性减淡","颜色减淡","变亮");
            s3.Children.Add(_step3Params);

            BuildPhotoPanel();
            BuildUPointPanel(_manualPane);

            var actionCard=MakeCompactCard();
            var actStack=new StackPanel();
            var actions=ButtonRow(actStack,new[]{"重置当前滤镜","从快速参数开始"},i=>ResetManual(i==1));
            _fromQuick=actions[1];
            AttachTip(actions[0],"恢复当前滤镜的默认参数，清除它的曲线和子蒙版。可用 Ctrl+Z 撤销。","left");
            AttachTip(actions[1],"按快速参数重新开始三步调整，清除滤镜、自定义曲线和子蒙版。保留原有历史。","left");
            actionCard.Child=actStack;
            _manualPane.Children.Add(actionCard);

            // Both modes share the pinned history drawer.
            body.Children.Insert(0,_manualPane);

            RefreshControls();
            UpdateQuickUiVisuals();
        }

        private Dictionary<string,int> FromQuick()
        {
            var d=_spec.controls.ToDictionary(k=>k.Key,k=>k.Value[2]);
            d["inner"]=d["outer"]=_params.shrink;
            d["graded"]=_params.graded?1:0;
            d["rescue"]=_params.rescue?65:0;
            d["limit"]=_params.quickLimit;
            DefaultRange(d,2);DefaultRange(d,3);
            d["opacity"]=_params.boost;
            d["coreStyle"]=_params.coreStyle;
            string styleName=_params.coreStyle==1?"full":"tight";
            if(_spec.coreStyles!=null && _spec.coreStyles.ContainsKey(styleName)){
                var cs=_spec.coreStyles[styleName];
                d["layers"]=(int)Math.Round(cs["layers"]);
                d["core"]=(int)Math.Round(cs["core"]*100.0);
                d["keep"]=(int)Math.Round(cs["keep"]*100.0);
            }
            // Match plugin 0.8.9 guidedFilter(soft/100)
            int[] gf=ComputeGuidedFilter(_params.soft);
            d["model"]=2;
            d["amount"]=gf[0];
            d["size"]=Math.Max(55,_params.range);
            d["swell"]=gf[2];
            d["coreStrength"]=_params.coreStrength;
            d["coreBlend"]=_params.coreBlend;
            d["midResponse"]=_params.midResponse;
            d["sat"]=_params.sat;
            d["follow"]=_params.follow?1:0;
            d["threshold"]=d["follow"]==1?36:19;
            return d;
        }

        private int[] ComputeGuidedFilter(int softPct)
        {
            double s=Math.Max(0,Math.Min(100,softPct))/100.0;
            int maxAmt=_spec.grades[3][0];
            double amt=s*maxAmt;
            int i=0;
            while(i<3 && amt>_spec.grades[i][0])i++;
            int aAmt=i==0?0:_spec.grades[i-1][0];
            int aSize=i==0?80:_spec.grades[i-1][1];
            int aSwell=i==0?50:_spec.grades[i-1][2];
            int bAmt=_spec.grades[i][0],bSize=_spec.grades[i][1],bSwell=_spec.grades[i][2];
            double u=bAmt>aAmt?(amt-aAmt)/(bAmt-aAmt):0.0;
            return new[]{
                (int)Math.Round(amt),
                (int)Math.Round(aSize+u*(bSize-aSize)),
                (int)Math.Round(aSwell+u*(bSwell-aSwell))
            };
        }

        private void ResetManual(bool all)
        {
            CloseMaskPreview();
            if(all){_params.opticalKnee=true;_params.filters=null;_params.detail=FromQuick();_params.inCurve=null;_params.outCurve=null;_params.localMasks=null;_params.boostMasks=null;_params.zoneMasks=null;_upointActiveId=null;_upointAddKind=null;_upointCounts.Clear();}
            else{
                foreach(var key in FilterKeys(_params.step))_params.detail[key]=_spec.controls[key][2];
                if(_params.step>1)DefaultRange(_params.detail,_params.step);
                var f=CurrentFilter;
                if(f!=null){f.legacy=false;f.on=true;f.opacity=100;}
                if(_params.step==1){_params.inCurve=null;_params.outCurve=null;_params.zoneMasks=null;}
                if(_params.step==2)_params.boostMasks=null;
                if(_params.step==3){_params.localMasks=null;_upointActiveId=null;_upointAddKind=null;_upointCounts.Clear();}
            }
            _scopeChoice[_params.step]=false;_upointAddKind=null;_upointActiveId=null;
            _maskView=0;RefreshControls();ParametersChanged();_inspector.ScrollToTop();
        }
        private void SwitchMode(bool manual)
        {
            if(PhotoMode||_params.manual==manual)return;
            if(manual && _params.detail==null)_params.detail=FromQuick();
            CloseMaskPreview();
            _params.manual=manual;_maskView=0;
            if(_tooltip!=null)_tooltip.HideImmediate();
            RefreshControls();_inspector.ScrollToTop();
            MotionReveal.PulseIn(manual ? (FrameworkElement)_manualPane : (FrameworkElement)_quickPane, 7.0);
            ParametersChanged();
        }
        private void GoToStep(int step)
        {
            if(PhotoMode||(_params.step==step && _maskView==0))return;
            CloseMaskPreview();
            _params.step=step;_maskView=0;_upointAddKind=null;_showStarHits=false;_upointCounts.Clear();
            if(_tooltip!=null)_tooltip.HideImmediate();
            RefreshControls();_inspector.ScrollToTop();
            MotionReveal.PulseIn(_pages[step-1], 7.0);
            ParametersChanged();
        }
        private void SetGrade(int index,bool fromQuick)
        {
            if(fromQuick && _params.detail==null)_params.detail=FromQuick();
            var d=_params.detail;
            var grade=_spec.grades[index];
            // Preserve user's coreStrength & coreBlend across grade switches (exact plugin 0.8.9 behavior)
            d["model"]=2;d["amount"]=grade[0];d["size"]=grade[1];d["swell"]=grade[2];
            _params.manual=true;_params.step=3;_maskView=0;
            RefreshControls();_inspector.ScrollToTop();ParametersChanged();
        }
        private void ShowGrade()
        {
            if(_params.detail==null)return;
            var d=_params.detail;
            int idx=Array.FindIndex(_spec.grades,g=>d["amount"]==g[0] && d["size"]==g[1] && d["swell"]==g[2]);
            HighlightSegment(_gradeSeg,idx);
            if(_params.manual)HighlightSegment(_quickGradeSeg,idx);
        }
        private void UpdateCollapsibleSummaries()
        {
            if(_quickKnobs!=null)
                _quickKnobs.SetSummary(string.Format("{0}% · {1}% · {2}%",_params.shrink,_params.boost,_params.soft)
                    + (_params.quickLimit==150?" · 旧版 150 颗":""));
            if(_params.detail!=null){
                var d=_params.detail;
                if(_step1Params!=null)_step1Params.SetSummary("内 "+CurveSummary(0)+" · 外 "+CurveSummary(1));
                if(_step2Params!=null)_step2Params.SetSummary(string.Format("{0}层 · {1}%",d["layers"],d["opacity"]));
                if(_step3Params!=null)_step3Params.SetSummary(string.Format("{0}% · 核{1}%/{2}%",d["amount"],d["coreStrength"],d["coreBlend"]));
            }
        }
        private void RefreshControls()
        {
            bool manual=_params.manual;
            int step=_params.step;
            HighlightSegment(_modeSeg,manual?1:0);
            HighlightSegment(_stepSeg,step-1);
            if(_quickPane!=null)_quickPane.Visibility=ShowIf(!manual);
            if(_manualPane!=null)_manualPane.Visibility=ShowIf(manual);
            UpdateCollapsibleSummaries();
            if(!manual){UpdateQuickUiVisuals();_upointAddKind=null;UpdateUPointReadout();DrawUPointOverlay();return;}
            var d=_params.detail;
            SyncPresetLevels(d);
            for(int i=0;i<3;i++)_pages[i].Visibility=ShowIf(step==i+1);
            _zoneViewSeg.Visibility=ShowIf(step==1);
            ShowPhotoPanel();
            HighlightSegment(_zoneViewSeg,_maskView);
            HighlightSegment(_boostViewSeg,_maskView==3?1:0);
            _sections["levels"].Visibility=Visibility.Visible;
            if(_levelsAdvExp!=null && d["sky"]==3)_levelsAdvExp.IsExpanded=true;
            _sections["magnitude"].Visibility=ShowIf(d["profile"]!=3);
            _knobs["colorBlend"].IsEnabled=d["rescue"]>0;
            _sections["balance"].Visibility=ShowIf(d["profile"]==0);
            _sections["auto"].Visibility=ShowIf(d["blackMask"]==0);
            _legacyOptics.Visibility=ShowIf(d["model"]!=2);
            _legacyOptics.Text=d["model"]==2?"":LegacyOpticsName(d["model"]);
            _sections["filterGrades"].Visibility=ShowIf(d["model"]==2);
            _sections["filter"].Visibility=ShowIf(d["model"]==2);
            _sections["psf"].Visibility=ShowIf(d["model"]==1);
            _sections["far"].Visibility=ShowIf(d["model"]==0);
            // Dynamic core slider max (100% tight vs 200% full, exact plugin 0.8.9 rule)
            _suppressSlider=true;
            try{
                SyncRanges(d);
                if(_knobs.ContainsKey("core")){
                    int maxCore=d["coreStyle"]==1?200:100;
                    _knobs["core"].Maximum=maxCore;
                    if(d["core"]>maxCore)d["core"]=maxCore;
                }
                foreach(var kv in _knobs)kv.Value.Value=d[kv.Key];
                foreach(var kv in _choices)HighlightSegment(kv.Value,d[kv.Key]);
                foreach(var kv in _checks)kv.Value.SetChecked(d[kv.Key]!=0,true,false);
                UpdateManualFilterCoreLocks();
                ShowGrade();
                DrawCurve();
            }finally{_suppressSlider=false;}
            RefreshUPointPanel();
            UpdateUPointReadout();
            DrawUPointOverlay();
        }
        private bool _applyingSnapshot,_restoreFromEntry;
        private void RestoreAdjustment(RenderParams p,int index,bool render)
        {
            if(render){CloseMaskPreview();_maskView=0;}
            _params.photo=PhotoMode;_params.manual=p.manual;_params.step=p.step;
            _params.graded=p.graded;_params.rescue=p.rescue;
            _params.quickLimit=p.quickLimit;
            _params.coreStyle=p.coreStyle;
            _params.coreStrength=p.coreStrength;
            _params.coreBlend=p.coreBlend;
            _params.midResponse=p.midResponse;
            _params.opticalKnee=p.opticalKnee;
            _params.detail=p.detail==null?null:new Dictionary<string,int>(p.detail);
            if(_params.detail!=null)
                foreach(var kv in _spec.controls)if(!_params.detail.ContainsKey(kv.Key))_params.detail[kv.Key]=kv.Value[2];
            _params.inCurve=RenderParams.CloneCurve(p.inCurve);
            _params.outCurve=RenderParams.CloneCurve(p.outCurve);
            _params.localMasks=RenderParams.CloneLocalMasks(p.localMasks);
            _params.boostMasks=RenderParams.CloneLocalMasks(p.boostMasks);
            _params.zoneMasks=RenderParams.CloneLocalMasks(p.zoneMasks);
            _params.filters=RenderParams.CopyFilters(p.filters);
            if(_params.filters!=null&&!PhotoMode)foreach(var row in _params.filters)
                foreach(string k in FilterKeys(row.step))if(!row.detail.ContainsKey(k))row.detail[k]=_spec.controls[k][2];
            _params.ProjectFilters();_filterViewKey=null;
            if(render){_upointAddKind=null;_scopeChoice[_params.step]=null;}
            if(ActiveMasks==null || ActiveMasks.Count==0)_upointActiveId=null;
            else if(string.IsNullOrEmpty(_upointActiveId) || !ActiveMasks.Any(x=>x.id==_upointActiveId))
                _upointActiveId=ActiveMasks[0].id;
            RefreshControls();
            _applyingSnapshot=true;
            try{ApplyPreset(p.shrink,p.boost,p.soft,p.range,p.sat,p.follow,index,render);}
            finally{_applyingSnapshot=false;}
            if(render){_inspector.ScrollToTop();SetViewMode(0);}
        }
    }
}
