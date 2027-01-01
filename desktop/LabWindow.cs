// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Microsoft.Win32;
using IOPath=System.IO.Path;

namespace StarSoftDesktop
{
    public partial class MainWindow
    {
        private Button _labLaunch,_labMenu,_labStart;

        private void ShowLab(string path,bool fromPs)
        {
            if(_isBusyIo||_isRendering||_dragOwner!=null||_liveInFlight||_draggingUPoint)return;
            HideFileMenu();
            var dialog=new LabWindow(this,path,fromPs);
            dialog.Owner=this;
            dialog.ShowDialog();
            if(dialog.PreparedJob!=null) OpenLabResult(dialog.PreparedJob,dialog.EditorSource);
        }

        private void OpenLabResult(string prepared,SourceInfo info)
        {
            StartJob(prepared);
            _source=info;
            _inspector.ScrollToTop();
            var initial=new RenderParams{manual=true,step=1,opticalKnee=true,detail=_spec.controls.ToDictionary(x=>x.Key,x=>x.Value[2])};
            RestoreAdjustment(initial,-1,false);
            SetViewMode(0);
            StartWorkerAndInitialRender();
        }

        // Native, on demand. The editor remains intact until a complete pair is ready.
        public sealed class LabWindow : Window
        {
            readonly MainWindow host;
            readonly JavaScriptSerializer json=new JavaScriptSerializer();
            readonly Dictionary<string,Button> tabs=new Dictionary<string,Button>();
            string job,plane;
            SourceInfo source;
            LabOutput output,lastFull;
            Dictionary<string,object> linked;
            bool transparent,busy,closing,overview,detail,dragging,written;
            double split=.46;
            CancellationTokenSource cancel;
            Int32Rect roi;
            BitmapSource map;
            readonly Grid surface=new Grid {Background=BrCanvasBg, ClipToBounds=true};
            readonly Canvas pictures=new Canvas {IsHitTestVisible=false};
            readonly Image before=new Image {Stretch=Stretch.Fill},after=new Image {Stretch=Stretch.Fill};
            readonly Border selection=new Border {BorderBrush=BrMint,BorderThickness=new Thickness(1.5),
                Background=BrushOfA(0x18,0x34,0xD3,0x99)};
            readonly Border divider=new Border {Background=BrPorcelain,Width=1.5};
            readonly Border handle=new Border {Width=32,Height=24,CornerRadius=new CornerRadius(12),Background=BrPorcelain};
            readonly DockPanel head=new DockPanel();
            readonly StackPanel tools=new StackPanel(),stages=new StackPanel(),splash=new StackPanel(),modes=new StackPanel();
            readonly StackPanel focusControls=new StackPanel(),noiseControls=new StackPanel();
            readonly TextBlock file=Label("选择有星原图",12,BrMuted),status=Label("",12,BrMuted),hint=Label("",11,BrMuted),
                legend=Label("",11,BrMuted),compute=Label("",11,BrMuted);
            readonly ProgressBar bar=new ProgressBar {Height=4,Minimum=0,Maximum=100,Margin=new Thickness(0,9,0,0)};
            Button recall,run,preview,write,export,edit,stop,locate,fit,actual,open,read;
            SquishSwitchControl conv,noise,separate,auto,correct,screen,exact,cpu;
            Slider ss,ash,sn,nsd,dn,iterations;
            FrameworkElement fixRow,psfRow,blendRow,exactRow;
            Border cardOne,cardTwo,cardThree,setupCard;
            public string PreparedJob {get;private set;}
            public SourceInfo EditorSource {get;private set;}

            public LabWindow(MainWindow parent,string input,bool photoshop)
            {
                host=parent;
                Title="MingStarSoft Lab  ·  智能预处理";
                Background=BrShell;Foreground=BrText;FontFamily=parent.FontFamily;
                WindowStartupLocation=WindowStartupLocation.CenterOwner;
                Width=Math.Min(1220,SystemParameters.WorkArea.Width-30);
                Height=Math.Min(848,SystemParameters.WorkArea.Height-24);
                MinWidth=920;MinHeight=610;Icon=parent.Icon;
                UseLayoutRounding=true;
                DarkTitleBar.Apply(this);
                parent.PopulateStyles(Resources);
                Content=new Border{Background=BrShell,Child=Layout()};
                PreviewKeyDown+=(s,e)=>{
                    if(e.Key==Key.Escape) { if(busy)Cancel();else Close();e.Handled=true; }
                    if(e.Key==Key.Space && output!=null&&!overview&&!busy && !(e.OriginalSource is SquishSwitchControl)){ after.Opacity=0;e.Handled=true; }
                };
                PreviewKeyUp+=(s,e)=>{if(e.Key==Key.Space){after.Opacity=1;e.Handled=true;}};
                Deactivated+=(s,e)=>after.Opacity=1;
                Closing+=(s,e)=>{ if(busy){closing=true;Cancel();e.Cancel=true;} };
                Closed+=(s,e)=>LabEngine.Discard(job);
                ContentRendered+=async (s,e)=>{
                    if(input!=null||photoshop)await LoadInput(input,photoshop);
                };
                SetStatus("选择一张有星原图。可单独运行任一步骤，也可以按顺序串联。");
                Refresh();
            }
            static TextBlock Label(string value,double size,Brush color)
            {
                return new TextBlock{Text=value,Foreground=color,FontSize=size,VerticalAlignment=VerticalAlignment.Center};
            }
            static void Add(DockPanel parent,UIElement child,Dock direction)
            {
                DockPanel.SetDock(child,direction);parent.Children.Add(child);
            }
            Button Btn(string text,Action action,bool primary=false)
            {
                var b=host.MakeButton(text,primary?BrPorcelain:BrMod2,primary?BrObsidian:BrText,primary);
                b.Padding=new Thickness(11,6,11,6);
                b.HorizontalContentAlignment=HorizontalAlignment.Center;
                b.Click+=(s,e)=>action();
                return b;
            }
            static Border Frame(UIElement child,int padding)
            {
                return new Border{Background=BrMod,BorderBrush=BrLine,BorderThickness=new Thickness(1),
                    CornerRadius=new CornerRadius(12),Padding=new Thickness(padding),Child=child};
            }
            UIElement Layout()
            {
                var root=new DockPanel {Margin=new Thickness(12)};
                var logo=host.MakeBrandIconImage(26);
                if(logo!=null){logo.Margin=new Thickness(1,0,8,0);Add(head,logo,Dock.Left);}
                var brand=Label("MingStarSoft  /  Lab",15,BrPorcelain);brand.FontWeight=FontWeights.SemiBold;
                Add(head,brand,Dock.Left);
                read=Btn("从 Photoshop 读取",async()=>await LoadInput(null,true));
                open=Btn("打开单张 TIFF",PickFile);
                read.Margin=new Thickness(8,0,0,0);
                Add(head,read,Dock.Right);Add(head,open,Dock.Right);
                if(host._source!=null&&host._source.Mode=="pair") {
                    var use=Btn("取当前原图",async()=>await LoadInput(null,false));
                    use.ToolTip="使用当前双图工程里的原图副本，不重新解码或修改原工程。";
                    use.Margin=new Thickness(0,0,8,0);Add(head,use,Dock.Right);
                }
                file.TextTrimming=TextTrimming.CharacterEllipsis;file.Margin=new Thickness(20,0,12,0);
                head.Children.Add(file);
                var top=Frame(head,10);top.Margin=new Thickness(0,0,0,10);
                Add(root,top,Dock.Top);
                var foot=new DockPanel {Margin=new Thickness(6,10,2,0)};
                stop=Btn("取消处理",Cancel);stop.Background=BrDangerBg;stop.Foreground=BrDangerFg;
                Add(foot,stop,Dock.Right);
                var meter=new DockPanel {Margin=new Thickness(0,2,12,2)};
                Add(meter,bar,Dock.Bottom);
                status.TextWrapping=TextWrapping.Wrap;meter.Children.Add(status);
                foot.Children.Add(meter);Add(root,foot,Dock.Bottom);
                var side=new DockPanel {Width=306,Margin=new Thickness(10,0,0,0)};
                var actions=new StackPanel{Margin=new Thickness(0,10,0,0)};
                preview=Btn("预览局部",async()=>await RunLab(false));
                run=Btn("处理全图",async()=>await RunLab(true),true);
                export=Btn("导出 16 位 TIFF",PickExport);
                write=Btn("写回 Photoshop",async()=>await WriteToPs());
                edit=Btn("进入精调   →",async()=>await EnterEditor(),true);
                actions.Children.Add(Pair(preview,run));actions.Children.Add(Pair(export,write));
                edit.Height=35;actions.Children.Add(edit);
                hint.TextWrapping=TextWrapping.Wrap;hint.Margin=new Thickness(2,6,0,0);actions.Children.Add(hint);
                Add(side,actions,Dock.Bottom);
                BuildControls();
                side.Children.Add(new ScrollViewer{Content=tools,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled,
                    VerticalScrollBarVisibility=ScrollBarVisibility.Auto,CanContentScroll=false,PanningMode=PanningMode.VerticalOnly});
                Add(root,side,Dock.Right);
                var work=new DockPanel();
                var row=new DockPanel();
                modes.Orientation=stages.Orientation=Orientation.Horizontal;
                locate=Btn("定位",ShowMap);
                fit=Btn("适应",()=>ShowView(false));
                actual=Btn("原大",()=>ShowView(true));
                foreach(var item in new[]{locate,fit,actual}){
                    item.FontSize=11;item.Padding=new Thickness(9,4,9,4);item.Margin=new Thickness(4,0,0,0);modes.Children.Add(item);
                }
                Add(row,modes,Dock.Right);row.Children.Add(stages);
                var rowCard=Frame(row,7);rowCard.Margin=new Thickness(0,0,0,8);Add(work,rowCard,Dock.Top);
                foreach(string key in LabEngine.Planes){
                    var tab=Btn(PlaneName(key),()=>SwitchPlane(key));
                    tab.Padding=new Thickness(10,4,10,4);tab.FontSize=11.5;tab.Margin=new Thickness(0,0,4,0);
                    tabs.Add(key,tab);stages.Children.Add(tab);
                }
                legend.Margin=new Thickness(4,9,0,0);legend.TextTrimming=TextTrimming.CharacterEllipsis;
                Add(work,legend,Dock.Bottom);
                pictures.Children.Add(before);pictures.Children.Add(after);pictures.Children.Add(selection);
                pictures.Children.Add(divider);pictures.Children.Add(handle);
                var symbol=Label("‹   ›",13,BrObsidian);symbol.HorizontalAlignment=HorizontalAlignment.Center;
                symbol.FontWeight=FontWeights.Bold;handle.Child=symbol;
                surface.Children.Add(pictures);
                splash.HorizontalAlignment=HorizontalAlignment.Center;splash.VerticalAlignment=VerticalAlignment.Center;
                var icon=host.MakeBrandIconImage(50);if(icon!=null)splash.Children.Add(icon);
                var title=Label("从一张星空原图开始",19,BrPorcelain);
                title.HorizontalAlignment=HorizontalAlignment.Center;title.Margin=new Thickness(0,18,0,8);splash.Children.Add(title);
                var caption=Label("先选取一块星空，预览反卷积和去星效果",12,BrMuted);
                caption.HorizontalAlignment=HorizontalAlignment.Center;splash.Children.Add(caption);
                var choose=Btn("选择 TIFF 原图",PickFile,true);choose.Margin=new Thickness(0,22,0,0);
                choose.HorizontalAlignment=HorizontalAlignment.Center;splash.Children.Add(choose);surface.Children.Add(splash);
                surface.SizeChanged+=(s,e)=>ArrangeImage();
                surface.MouseLeftButtonDown+=PointerDown;
                surface.MouseMove+=(s,e)=>{if(dragging) MoveSplit(e.GetPosition(surface));};
                surface.MouseLeftButtonUp+=(s,e)=>{dragging=false;if(surface.IsMouseCaptured)surface.ReleaseMouseCapture();};
                surface.LostMouseCapture+=(s,e)=>dragging=false;
                surface.AllowDrop=true;
                surface.Drop+=async(s,e)=>{
                    if(busy||!e.Data.GetDataPresent(DataFormats.FileDrop))return;
                    string[] names=(string[])e.Data.GetData(DataFormats.FileDrop);
                    if(names.Length==1&&IsTiff(names[0]))await LoadInput(names[0],false);
                    else SetStatus("一次拖入一张 8 或 16 位 RGB TIFF。",true);
                };
                var imageFrame=Frame(surface,4);imageFrame.Background=BrCanvasBg;work.Children.Add(imageFrame);
                root.Children.Add(work);return root;
            }
            static UIElement Pair(Button a,Button b)
            {
                var row=new UniformGrid{Columns=2,Margin=new Thickness(0,0,0,7)};
                a.Height=b.Height=34;a.Margin=new Thickness(0,0,4,0);b.Margin=new Thickness(4,0,0,0);
                row.Children.Add(a);row.Children.Add(b);return row;
            }

            static string PlaneName(string key)
            {
                switch(key) {
                    case "conv":return "反卷积"; case "noise":return "降噪";
                    case "bg":return "无星背景"; case "in":return "星点";
                    default:return "原图";
                }
            }
            SquishSwitchControl Toggle(StackPanel holder,string title,bool initial,string tag="")
            {
                var row=new DockPanel{Margin=new Thickness(0,tag==""?6:0,0,2)};
                var button=new SquishSwitchControl(tag==""?31:38,tag==""?18:21);
                button.SetChecked(initial,false,false);
                button.Toggled+=on=>Refresh();Add(row,button,Dock.Right);
                var label=Label(title,tag==""?11.5:13,tag==""?BrMuted:BrText);
                if(tag!="") {
                    label.FontWeight=FontWeights.SemiBold;
                    var id=Label(tag,10,BrMuted);id.FontFamily=MonoFont;id.Margin=new Thickness(0,0,7,0);
                    Add(row,id,Dock.Left);
                }
                label.Cursor=Cursors.Hand;label.MouseLeftButtonUp+=(s,e)=>button.SetChecked(!button.IsChecked,true,true);
                button.Focusable=true;
                button.KeyDown+=(s,e)=>{if(e.Key==Key.Enter||e.Key==Key.Space){button.SetChecked(!button.IsChecked,true,true);e.Handled=true;}};
                row.Children.Add(label);holder.Children.Add(row);
                return button;
            }
            Slider Knob(StackPanel holder,string name,int low,int high,int start,int scale)
            {
                var row=new DockPanel{Margin=new Thickness(0,7,0,0)};
                var label=Label(name,11.5,BrMuted);label.Width=74;Add(row,label,Dock.Left);
                var value=Label("",11,BrPorcelain);value.FontFamily=MonoFont;value.Width=44;value.TextAlignment=TextAlignment.Right;
                Add(row,value,Dock.Right);
                var slider=new Slider {Minimum=low,Maximum=high,Value=start,TickFrequency=1,SmallChange=1,
                    IsSnapToTickEnabled=true,IsMoveToPointEnabled=true,VerticalAlignment=VerticalAlignment.Center};
                SquishSliderBehavior.Attach(slider);
                Action display=()=>value.Text=(slider.Value/scale).ToString(scale==1?"0":scale==10?"0.0":"0.00");
                slider.ValueChanged+=(s,e)=>{display();Refresh();};
                slider.MouseDoubleClick+=(s,e)=>{slider.Value=start;e.Handled=true;};
                label.ToolTip="双击滑条恢复默认值";display();
                row.Children.Add(slider);holder.Children.Add(row);return slider;
            }
            void BuildControls()
            {
                var setup=new StackPanel();
                var setupTitle=Label("Lab 离线 AI 组件未安装",13,BrPorcelain);
                setupTitle.FontWeight=FontWeights.SemiBold;
                setup.Children.Add(setupTitle);
                var setupDesc=Label("单图反卷积、降噪与去星需下载约 387 MB 的官方 InDe 1.0.3 离线组件（仅下载一次，之后完全离线运行）。",11.5,BrMuted);
                setupDesc.TextWrapping=TextWrapping.Wrap;setupDesc.Margin=new Thickness(0,6,0,10);
                setup.Children.Add(setupDesc);
                var dlBtn=Btn("自动下载并安装（387 MB）",()=>InstallBackendOnline(),true);
                dlBtn.Height=33;dlBtn.Margin=new Thickness(0,0,0,7);
                setup.Children.Add(dlBtn);
                var importBtn=Btn("导入本地 ZIP…",PickBackendZip);
                var pageBtn=Btn("官方下载页",OpenBackendPage);
                setup.Children.Add(Pair(importBtn,pageBtn));
                setupCard=Frame(setup,14);setupCard.BorderBrush=BrMint;setupCard.Margin=new Thickness(0,0,0,10);
                tools.Children.Add(setupCard);

                var one=new StackPanel();
                conv=Toggle(one,"反卷积",true,"01");
                
                correct=Toggle(one,"仅校正星形",false);
                fixRow=(FrameworkElement)correct.Parent;one.Children.Add(focusControls);
                ss=Knob(focusControls,"星点锐化",0,70,35,100);
                ash=Knob(focusControls,"星晕调整",-50,50,0,100);
                sn=Knob(focusControls,"非星锐化",0,100,25,100);
                auto=Toggle(focusControls,"自动估算非星 PSF",true);
                nsd=Knob(focusControls,"PSF 直径",0,80,30,10);psfRow=(FrameworkElement)nsd.Parent;
                tools.Children.Add(cardOne=Frame(one,14));
                var two=new StackPanel();noise=Toggle(two,"降噪",false,"02");
                two.Children.Add(noiseControls);
                dn=Knob(noiseControls,"降噪强度",0,100,50,100);
                iterations=Knob(noiseControls,"迭代次数",1,5,1,1);
                tools.Children.Add(cardTwo=Frame(two,14));
                var three=new StackPanel();separate=Toggle(three,"去星与分层",true,"03");
                screen=Toggle(three,"用滤色合成星点",false);blendRow=(FrameworkElement)screen.Parent;
                screen.ToolTip="关闭时采用线性减淡（添加）。按滤色流程合成时开启。";
                exact=Toggle(three,"精确重组",false);
                exactRow=(FrameworkElement)exact.Parent;
                exactRow.ToolTip="用分离前的 16 位数据减去星点。线性减淡能精确还原，底图会保留更多暗部噪声。";
                exact.Toggled+=async on=>await ApplyExact();
                tools.Children.Add(cardThree=Frame(three,14));
                foreach(var card in new[]{cardOne,cardTwo,cardThree})card.Margin=new Thickness(0,0,0,8);
                var device=new StackPanel();
                cpu=Toggle(device,"仅使用 CPU",false);
                compute.Margin=new Thickness(0,5,0,0);compute.TextWrapping=TextWrapping.Wrap;
                device.Children.Add(compute);
                var deviceBox=Frame(device,12);deviceBox.Margin=new Thickness(0,0,0,8);
                tools.Children.Add(deviceBox);
                var defaults=Btn("恢复默认参数",ResetOptions);
                recall=Btn("返回上次全图",async()=>await RecallFull());
                tools.Children.Add(Pair(defaults,recall));
            }
            async void ResetOptions()
            {
                LoadSettings(new LabOptions(),false);
                if(output!=null&&CurrentOptions()&&output.Exact!=ExactWanted&&!written)await ApplyExact();
            }
            void LoadSettings(LabOptions o,bool match)
            {
                conv.IsChecked=o.conv;auto.IsChecked=o.ansp;separate.IsChecked=o.separate;
                noise.IsChecked=o.noise;screen.IsChecked=o.unscreen;cpu.IsChecked=o.device=="cpu";correct.IsChecked=o.correctOnly;
                exact.IsChecked=match;
                ss.Value=Math.Round(100*o.ss);sn.Value=Math.Round(100*o.sn);ash.Value=Math.Round(100*o.ash);
                dn.Value=Math.Round(100*o.dn);nsd.Value=Math.Round(10*o.nsd);iterations.Value=o.iterations;
                Refresh();
            }
            LabOptions CaptureSettings()
            {
                return new LabOptions {conv=conv.IsChecked,noise=noise.IsChecked,separate=separate.IsChecked,
                    correctOnly=correct.IsChecked,ansp=auto.IsChecked,unscreen=screen.IsChecked,
                    ss=ss.Value/100,ash=ash.Value/100,sn=sn.Value/100,nsd=nsd.Value/10,
                    device=cpu.IsChecked?"cpu":"auto",iterations=(int)iterations.Value,dn=dn.Value/100};
            }
            bool ExactWanted { get {return !transparent&&exact.IsChecked&&separate.IsChecked&&!screen.IsChecked;} }
            bool CurrentOptions()
            {
                return output!=null&&json.Serialize(output.Options)==json.Serialize(CaptureSettings());
            }
            bool Current() {return CurrentOptions()&&output.Exact==ExactWanted;}
            async Task Match(LabOutput target,CancellationToken ct)
            {
                if(ExactWanted)await Task.Run(()=>LabEngine.MatchBackground(job,source,target,ct),ct);
                target.Exact=ExactWanted;
            }
            public Task ApplyExact()
            {
                if(!CurrentOptions()||output.Exact==ExactWanted||busy)return Task.FromResult(0);
                if(output.Full&&written) { exact.IsChecked=output.Exact;Refresh();return Task.FromResult(0); }
                return Work("准备线性重组底图…",async ct=>{
                    bool prior=output.Exact;
                    try {
                        await Match(output,ct);
                        await Display("bg",detail,ct);
                    } catch { output.Exact=prior;exact.IsChecked=prior;throw; }
                });
            }
            public Task RecallFull()
            {
                if(lastFull==null)return Task.FromResult(0);
                return Work("读取已完成的全图…",async ct=>{
                    var previous=output;
                    LoadSettings(lastFull.Options,lastFull.Exact);
                    output=lastFull;
                    try {await Display(output.Options.separate?"bg":output.Options.noise?"noise":"conv",false,ct);}
                    catch {output=previous;throw;}
                    if(previous!=null&&previous!=lastFull)LabEngine.Discard(previous.Folder);
                });
            }
            static void Tint(Button b,bool on)
            {
                b.Background=on?BrModHi:Brushes.Transparent;b.Foreground=on?BrPorcelain:BrMuted;
                b.BorderBrush=on?BrLineHi:Brushes.Transparent;
            }
            void Refresh()
            {
                if(cpu==null)return;
                var o=CaptureSettings();
                bool hasBackend=LabEngine.TryBackend()!=null;
                bool have=source!=null,same=Current(),full=same&&output.Full;
                bool ready=hasBackend&&have&&!busy&&(o.conv||o.noise||o.separate);
                bool fromPs=have&&source.FromPhotoshop;
                if(setupCard!=null)setupCard.Visibility=ShowIf(!hasBackend);
                head.IsEnabled=tools.IsEnabled=!busy;
                splash.Visibility=ShowIf(!have);splash.IsEnabled=!busy;pictures.Visibility=ShowIf(have);
                stop.Visibility=ShowIf(busy);stop.IsEnabled=busy&&!cancel.IsCancellationRequested;
                bar.Visibility=ShowIf(busy);
                focusControls.Visibility=ShowIf(o.conv&&!o.correctOnly);fixRow.Visibility=ShowIf(o.conv);
                psfRow.Visibility=ShowIf(!o.ansp);
                noiseControls.Visibility=ShowIf(o.noise);blendRow.Visibility=ShowIf(o.separate);
                exactRow.Visibility=ShowIf(o.separate&&!o.unscreen&&!transparent);
                exactRow.IsEnabled=!(written&&output!=null&&output.Full);
                recall.IsEnabled=lastFull!=null&&(!full||output!=lastFull||overview);
                cardOne.BorderBrush=o.conv?BrLineHi:BrLine;
                cardTwo.BorderBrush=o.noise?BrLineHi:BrLine;
                cardThree.BorderBrush=o.separate?BrLineHi:BrLine;
                compute.Text=o.device=="cpu"?"使用 CPU 计算，可减少显存占用。":"自动选择 DirectML，设备不可用时回退至 CPU。";
                preview.IsEnabled=ready;preview.Content=full?"查看选区":"预览局部";
                run.IsEnabled=ready&&!full;
                run.Background=run.IsEnabled?BrPorcelain:BrMod2;
                run.Foreground=run.IsEnabled?BrObsidian:BrMuted;
                export.IsEnabled=full&&!busy&&!transparent&&source.IccBytes!=null;
                write.IsEnabled=full&&fromPs&&!busy&&!written;
                write.Content=written&&full?"已写回":"写回 Photoshop";
                edit.IsEnabled=full&&!busy&&o.separate&&!transparent;
                edit.Background=edit.IsEnabled?BrPorcelain:BrMod2;
                edit.Foreground=edit.IsEnabled?BrObsidian:BrMuted;
                edit.Content=fromPs&&linked==null?"独立精调   →":"进入精调   →";
                if(!hasBackend)hint.Text="请先在上方点击「自动下载并安装」或「导入本地 ZIP」安装 Lab AI 组件。";
                else if(!o.conv&&!o.noise&&!o.separate)hint.Text="至少开启一个处理步骤。";
                else if(transparent)hint.Text="透明图层请写回 Photoshop 以保留透明度。精调请先用不透明盖印。";
                else if(output!=null&&!same)hint.Text="参数已更改，画面保留上次结果。请重新处理。";
                else if(fromPs&&linked==null&&o.separate)hint.Text="先写回再进入精调，可与 PS 图层联动。";
                else if(have&&source.IccBytes==null)hint.Text="本机没有对应 ICC。预览仅供参考，建议写回原文档。";
                else if(!o.separate)hint.Text="可直接导出当前结果。开启去星后可进入精调。";
                else if(ExactWanted)hint.Text="线性重组可还原分离前像素，底图会保留部分暗部噪声。";
                else if(full)hint.Text="选中上方图层可单独导出，也可将双层结果送入精调。";
                else hint.Text="局部用于快速试参，最终效果以全图处理为准。";
                var planes=(output!=null?output.Options:o).Outputs();
                foreach(var kv in tabs){
                    kv.Value.Visibility=ShowIf(planes.Contains(kv.Key));kv.Value.IsEnabled=!busy&&output!=null;
                    Tint(kv.Value,plane==kv.Key&&!overview);
                }
                locate.IsEnabled=have&&!busy;fit.IsEnabled=output!=null&&!busy;
                actual.IsEnabled=output!=null&&!busy;
                Tint(locate,overview&&have);Tint(fit,!overview&&!detail&&have);Tint(actual,!overview&&detail&&have);
                surface.Cursor=!have||busy?Cursors.Arrow:overview?Cursors.Cross:Cursors.SizeWE;
                legend.Text=!have?"支持 8 / 16 位 RGB TIFF   ·   可拖入单张图像":
                    overview?"点击图像定位   ·   "+roi.Width+" × "+roi.Height+" px   ·   X "+roi.X+"   Y "+roi.Y:
                    "左侧原图   /   右侧"+PlaneName(plane)+"     ·     拖动分隔线对比   ·   按住空格看原图";
            }

            void SetStatus(string message,bool error=false)
            {
                status.Text=message;status.Foreground=error?BrDangerFg:BrMuted;
                status.ToolTip=message;
            }
            void Cancel()
            {
                if(!busy)return;
                cancel.Cancel();stop.IsEnabled=false;SetStatus("正在停止当前任务…");
            }
            async Task Work(string label,Func<CancellationToken,Task> action)
            {
                if(busy)return;
                busy=true;cancel=new CancellationTokenSource();
                bar.Value=0;SetStatus(label);Refresh();
                try { await action(cancel.Token); }
                catch(OperationCanceledException) { SetStatus("已取消，本次未完成的结果已丢弃。"); }
                catch(Exception e) { SetStatus(e.Message,true); }
                finally {
                    busy=false;cancel.Dispose();cancel=null;Refresh();
                    if(closing||PreparedJob!=null) Close();
                }
            }
            async void PickFile()
            {
                var picker=new OpenFileDialog{Title="选择有星原图",Filter="RGB TIFF|*.tif;*.tiff"};
                if(picker.ShowDialog(this)==true) await LoadInput(picker.FileName,false);
            }
            Task InstallBackendOnline()
            {
                return Work("正在连接官方下载源…",async ct=>{
                    var progress=new Progress<Tuple<double,string>>(e=>ShowProgress(e.Item1,e.Item2,ct));
                    await Task.Run(()=>LabEngine.DownloadAndInstallBackend((p,m)=>((IProgress<Tuple<double,string>>)progress).Report(Tuple.Create(p,m)),ct),ct);
                    SetStatus("Lab AI 组件已自动安装完成，可直接预览局部或处理全图。");
                });
            }
            async void PickBackendZip()
            {
                var picker=new OpenFileDialog{Title="选择官方 InDe-1.0.3-local-windows-x64.zip",Filter="ZIP 安装包|*.zip"};
                if(picker.ShowDialog(this)!=true) return;
                await Work("正在校验并安装本地 Lab 组件…",async ct=>{
                    var progress=new Progress<Tuple<double,string>>(e=>ShowProgress(e.Item1,e.Item2,ct));
                    await Task.Run(()=>LabEngine.InstallBackendFromZip(picker.FileName,false,(p,m)=>((IProgress<Tuple<double,string>>)progress).Report(Tuple.Create(p,m)),ct),ct);
                    SetStatus("本地 Lab AI 组件安装完成，可直接预览局部或处理全图。");
                });
            }
            void OpenBackendPage()
            {
                try { Process.Start(new ProcessStartInfo(LabEngine.BackendReleasePage){UseShellExecute=true}); }
                catch(Exception e) { SetStatus("无法打开浏览器："+e.Message,true); }
            }
            void ShowProgress(double percent,string message,CancellationToken ct)
            {
                if(!busy||ct.IsCancellationRequested||cancel.Token!=ct)return;
                bar.Value=percent;SetStatus(message);
            }
            public Task LoadInput(string filename,bool fromPs)
            {
                return Work("正在读取单张原图…",async ct=>{
                    string dir=LabEngine.NewJob();
                    try {
                        SourceInfo next;
                        bool alpha=false;
                        if(fromPs) {
                            var reply=await host._ps.RunActionAsync(dir,"lab-read",ct,s=>SetStatus(s),
                                p=>ShowProgress(p,"读取 Photoshop 图层   "+p+"%",ct));
                            Activate();
                            next=LabEngine.ReadPs(dir,reply);
                            alpha=Convert.ToBoolean(reply["transparent"]);
                        } else if(filename==null) {
                            next=await Task.Run(()=>LabEngine.CopyOriginal(dir,host._jobDir,host._source,ct),ct);
                        } else {
                            var report=new Progress<int>(v=>ShowProgress(v,"读取 TIFF   "+v+"%",ct));
                            next=await Task.Run(()=>TiffIO.ReadLab(filename,dir,ct,n=>((IProgress<int>)report).Report(n)),ct);
                        }
                        var thumb=await Task.Run(()=>LabEngine.Preview(dir,dir,"lab-src",next,next.Width,next.Height,
                            new Int32Rect(0,0,next.Width,next.Height),1280,ct),ct);
                        ct.ThrowIfCancellationRequested();
                        string previous=job;
                        job=dir;dir=null;source=next;map=thumb;transparent=alpha;
                        output=lastFull=null;plane=null;linked=null;written=false;
                        SetRoi(next.Width/2,next.Height/2);
                        file.Text=(filename==null&&!fromPs?"工程副本  ·  ":"")+next.InputName+"   ·   "+next.Width+" × "+next.Height+"   ·   "+next.Depth+" bit   ·   "+next.Profile;
                        file.ToolTip=file.Text;
                        ShowMap();
                        string desc=next.AssumedSrgb?"未嵌入 ICC，按 sRGB 处理。":"";
                        SetStatus(desc+"点击星区定位，然后预览局部或直接处理全图。");
                        LabEngine.Discard(previous);
                    } finally { LabEngine.Discard(dir); }
                });
            }
            public void SetRoi(int x,int y)
            {
                int w=Math.Min(512,source.Width),h=Math.Min(512,source.Height);
                roi=new Int32Rect(Math.Max(0,Math.Min(source.Width-w,x-w/2)),Math.Max(0,Math.Min(source.Height-h,y-h/2)),w,h);
                ArrangeImage();Refresh();
            }
            public void ShowMap()
            {
                overview=true;detail=false;before.Source=map;after.Source=null;
                ArrangeImage();Refresh();
            }
            async void PointerDown(object sender,MouseButtonEventArgs e)
            {
                if(busy||source==null)return;
                var p=e.GetPosition(surface);
                if(overview) {
                    double x=(p.X-Canvas.GetLeft(before))/before.Width,y=(p.Y-Canvas.GetTop(before))/before.Height;
                    if(x<0||x>1||y<0||y>1)return;
                    SetRoi((int)(x*source.Width),(int)(y*source.Height));
                    if(e.ClickCount==2&&preview.IsEnabled) await RunLab(false);
                } else {
                    dragging=surface.CaptureMouse();MoveSplit(p);
                }
                e.Handled=true;
            }
            void MoveSplit(Point p)
            {
                split=Math.Min(1,Math.Max(0,(p.X-Canvas.GetLeft(before))/before.Width));ArrangeImage();
            }
            static void Position(FrameworkElement el,double x,double y,double w,double h)
            {
                Canvas.SetLeft(el,x);Canvas.SetTop(el,y);el.Width=w;el.Height=h;
            }
            void ArrangeImage()
            {
                var img=before.Source as BitmapSource;
                if(img==null||surface.ActualWidth<=0||surface.ActualHeight<=0)return;
                double scale=Math.Min(surface.ActualWidth/img.PixelWidth,surface.ActualHeight/img.PixelHeight);
                if(detail) {
                    var screenSource=PresentationSource.FromVisual(this);
                    double dpi=screenSource==null?1:screenSource.CompositionTarget.TransformToDevice.M11;
                    scale=Math.Min(scale,1/dpi);
                }
                double w=img.PixelWidth*scale,h=img.PixelHeight*scale;
                double x=(surface.ActualWidth-w)/2,y=(surface.ActualHeight-h)/2;
                Position(before,x,y,w,h);Position(after,x,y,w,h);
                selection.Visibility=ShowIf(overview);divider.Visibility=handle.Visibility=ShowIf(!overview);
                if(overview) {
                    Position(selection,x+roi.X*w/source.Width,y+roi.Y*h/source.Height,roi.Width*w/source.Width,roi.Height*h/source.Height);
                } else {
                    after.Clip=new RectangleGeometry(new Rect(split*w,0,w*(1-split),h));
                    Position(divider,x+w*split,y,1.5,h);Position(handle,x+w*split-16,y+h*.83-12,32,24);
                }
            }
            public async Task Display(string name,bool zoom,CancellationToken ct)
            {
                var box=output.Rect;
                var region=zoom&&output.Full?roi:box;
                var where=output.Full?region:new Int32Rect(0,0,box.Width,box.Height);
                var images=await Task.Run(()=>{
                    var original=output.Full&&!zoom?map:LabEngine.Preview(job,job,"lab-src",source,source.Width,source.Height,region,1280,ct);
                    var processed=LabEngine.Preview(job,output.PlaneFolder(name),name,source,box.Width,box.Height,where,1280,ct);
                    return new[]{original,processed};
                },ct);
                ct.ThrowIfCancellationRequested();
                before.Source=images[0];after.Source=images[1];plane=name;overview=false;detail=zoom;
                ArrangeImage();Refresh();
                SetStatus((output.Full?"全图":"局部")+"   ·   "+output.Device+"   ·   "+output.Seconds.ToString("0.0")+" 秒   ·   "+
                    (zoom?"选区 "+region.Width+" × "+region.Height+" px":"适应窗口")+"   ·   "+PlaneName(plane)+(output.Exact&&plane=="bg"?"  /  精确重组":""));
            }
            public Task ChangeView(string name,bool zoom)
            {
                return Work("读取对比图…",ct=>Display(name,zoom,ct));
            }
            async void SwitchPlane(string name) { await ChangeView(name,detail); }
            async void ShowView(bool zoom) { await ChangeView(plane,zoom); }

            public Task RunLab(bool full)
            {
                if(Current()&&output.Full) return ChangeView(plane,!full);
                if(CurrentOptions()&&(full==output.Full)&&(full||output.Rect.Equals(roi))&&output.Exact!=ExactWanted)
                    return ApplyExact();
                if(!full&&Current()&&output.Rect.Equals(roi)) return ChangeView(plane,true);
                var options=CaptureSettings();
                return Work("准备离线模型…",async ct=>{
                    var clock=Stopwatch.StartNew();
                    var stageClock=Stopwatch.StartNew();
                    var progress=new Progress<LabProgress>(e=>{
                        string stage=e.stage=="stars"?"去星":e.stage=="noise"?"降噪":e.stage=="conv"?"反卷积":"准备输入";
                        string device=e.device=="dml"?"DirectML":e.device=="cpu"?"CPU":e.device=="retry-cpu"?"回退到 CPU":"加载中";
                        string line=e.stage=="done"?"正在生成对比图…":stage+"   ·   "+device;
                        if(e.device=="retry-cpu")line+="   ·   "+e.message;
                        if(e.tile==1)stageClock.Restart();
                        if(e.count>0)line+="   ·   "+e.tile+" / "+e.count+" 块   ·   "+(100*e.fraction).ToString("0")+"%";
                        line+="   ·   "+clock.Elapsed.ToString(clock.Elapsed.TotalHours>=1?@"hh\:mm\:ss":@"mm\:ss");
                        if(e.tile>=4&&e.tile<e.count) {
                            double remaining=stageClock.Elapsed.TotalSeconds*(e.count-e.tile)/(e.tile-1);
                            if(remaining>60)line+="   ·   本步约剩 "+Math.Ceiling(remaining/60)+" 分钟";
                        }
                        ShowProgress(e.fraction*100,line,ct);
                    });
                    var next=await Task.Run(()=>LabEngine.Run(job,source,options,full?(Int32Rect?)null:roi,progress,ct),ct);
                    var previous=output;
                    output=next;
                    string selected=options.separate?"bg":options.noise?"noise":"conv";
                    try { await Match(next,ct);await Display(selected,!full,ct); }
                    catch { output=previous;LabEngine.Discard(next.Folder);throw; }
                    if(previous!=null&&previous!=lastFull)LabEngine.Discard(previous.Folder);
                    if(full) {
                        if(lastFull!=null)LabEngine.Discard(lastFull.Folder);
                        lastFull=next;linked=null;written=false;
                    }
                });
            }
            async void PickExport()
            {
                var sfd=new SaveFileDialog { FileName=IOPath.GetFileNameWithoutExtension(source.DocName)+"-"+PlaneName(plane)+".tif",
                    Filter="16 位 RGB TIFF|*.tif;*.tiff",DefaultExt=".tif",OverwritePrompt=true };
                if(sfd.ShowDialog(this)==true)await Export(sfd.FileName);
            }
            public Task Export(string target)
            {
                return Work("写入 16 位 TIFF…",async ct=>{
                    await Task.Run(()=>TiffIO.ExportLab(output.PlaneFolder(plane),plane,source,target,ct),ct);
                    SetStatus("已导出   "+target);
                });
            }
            public Task WriteToPs()
            {
                return Work("校验 Photoshop 原图…",async ct=>{
                    LabEngine.Save(job,"lab-apply.json",new {folder=IOPath.GetFileName(output.Folder),exact=output.Exact});
                    var reply=await host._ps.RunActionAsync(job,"lab-write",ct,s=>SetStatus(s),
                        p=>ShowProgress(p,p<20?"校验源图层…":"写入 Photoshop   "+p+"%",ct));
                    Activate();written=true;
                    if(Convert.ToBoolean(reply["linked"]))linked=reply;
                    SetStatus(linked!=null?"已写回独立图层。进入精调后仍可返回当前 Photoshop 文档。":"已写回 Photoshop，可在原文档中一步撤销。");
                });
            }
            public Task EnterEditor()
            {
                return Work("准备精调数据…",async ct=>{
                    SourceInfo next=null;
                    PreparedJob=await Task.Run(()=>LabEngine.Prepare(job,source,output,linked,ct,out next),ct);
                    EditorSource=next;
                });
            }
        }
        static bool IsTiff(string path)
        {
            return path.EndsWith(".tif",StringComparison.OrdinalIgnoreCase)||path.EndsWith(".tiff",StringComparison.OrdinalIgnoreCase);
        }
    }
}
