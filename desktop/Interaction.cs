// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;

namespace StarSoftDesktop
{
    public partial class MainWindow
    {
        private Button _undoButton, _redoButton;
        private Slider _fineDrag;
        private TextBox _numberInput;
        private Border _splitGrip, _leftLegend, _rightLegend;
        private readonly Dictionary<int,int> _redoBranch = new Dictionary<int,int>();

        private static double SnapNumber(Slider slider, double value)
        {
            var tick = slider.TickFrequency;
            return tick > 0 ? Math.Round(value / tick, MidpointRounding.AwayFromZero) * tick : value;
        }
        private bool SetTypedValue(Slider slider,string text,int multiplier)
        {
            if(!slider.IsEnabled || _isBusyIo)return false;
            double n;
            string value=text.Trim().TrimEnd('%','％','°','×').Replace('，','.').Replace(',','.');
            if(!double.TryParse(value,NumberStyles.Float,CultureInfo.InvariantCulture,out n) ||
                double.IsInfinity(n) || double.IsNaN(n))return false;
            n*=multiplier;
            if(n<slider.Minimum||n>slider.Maximum)return false;
            slider.Value=SnapNumber(slider,n);
            return true;
        }
        private void EditValue(Border pill,TextBlock label,Slider slider,int multiplier)
        {
            if(!slider.IsEnabled || _numberInput!=null)return;
            var box=new TextBox{
                Text=(slider.Value/multiplier).ToString("0.##",CultureInfo.InvariantCulture),
                Foreground=BrPorcelain,Background=BrMod2,CaretBrush=BrPorcelain,
                FontSize=12,FontFamily=MonoFont,Width=53,BorderThickness=new Thickness(0),
                Padding=new Thickness(0),TextAlignment=TextAlignment.Center
            };
            _numberInput=box;
            bool ended=false;
            Action<bool,bool> finish=(commit,blur)=>{
                if(ended)return;
                if(commit&&!SetTypedValue(slider,box.Text,multiplier)&&!blur){
                    box.SelectAll();pill.BorderBrush=Brushes.LightSalmon;
                    box.ToolTip=String.Format("请输入 {0} 至 {1} 的数值",slider.Minimum/multiplier,slider.Maximum/multiplier);
                    return;
                }
                ended=true;_numberInput=null;pill.BorderBrush=BrLine;pill.Child=label;
                if(!blur)Keyboard.ClearFocus();
            };
            box.PreviewKeyDown+=(s,e)=>{
                if(e.Key==Key.Enter||e.Key==Key.Escape){e.Handled=true;finish(e.Key==Key.Enter,false);}
            };
            box.LostKeyboardFocus+=(s,e)=>finish(true,true);
            pill.Child=box;
            box.Focus();Keyboard.Focus(box);box.SelectAll();
        }
        private void WireNumber(Border pill,TextBlock label,Slider slider,int multiplier)
        {
            pill.Cursor=Cursors.SizeWE;
            AttachTip(pill,"左右拖动调整，按 Shift 细调。双击输入数值，Enter 确认，Esc 取消。","left");
            double last=0,value=0;
            Action<FrameworkElement,MouseButtonEventArgs> begin=(owner,e)=>{
                if(!slider.IsEnabled||_isBusyIo||_numberInput!=null)return;
                e.Handled=true;
                if(owner==pill&&e.ClickCount>=2){EditValue(pill,label,slider,multiplier);return;}
                last=e.GetPosition(this).X;value=slider.Value;
                if(owner.CaptureMouse()){
                    _fineDrag=slider;BeginAdjustment(slider);
                }
            };
            Action<FrameworkElement,MouseEventArgs> move=(owner,e)=>{
                if(!owner.IsMouseCaptured||_fineDrag!=slider||e.LeftButton!=MouseButtonState.Pressed)return;
                double x=e.GetPosition(this).X;
                double baseGain=slider.TickFrequency<1?.10:Math.Max(1,(slider.Maximum-slider.Minimum)/200);
                value+=(x-last)*((Keyboard.Modifiers&ModifierKeys.Shift)!=0?(slider.TickFrequency<1?.01:.15):baseGain);
                value=Math.Max(slider.Minimum,Math.Min(slider.Maximum,value));
                last=x;slider.Value=SnapNumber(slider,value);e.Handled=true;
            };
            Action end=()=>{if(_fineDrag!=slider)return;_fineDrag=null;EndAdjustment(slider);};
            pill.MouseLeftButtonDown+=(s,e)=>begin(pill,e);
            pill.MouseMove+=(s,e)=>move(pill,e);
            pill.MouseLeftButtonUp+=(s,e)=>{if(pill.IsMouseCaptured){pill.ReleaseMouseCapture();e.Handled=true;}};
            pill.LostMouseCapture+=(s,e)=>end();
            slider.PreviewMouseLeftButtonDown+=(s,e)=>{
                if((Keyboard.Modifiers&ModifierKeys.Shift)!=0)begin(slider,e);
            };
            slider.PreviewMouseMove+=(s,e)=>move(slider,e);
            slider.LostMouseCapture+=(s,e)=>end();
            slider.IsEnabledChanged+=(s,e)=>{pill.Opacity=slider.IsEnabled?1:.42;};
        }
        private int HistoryTarget(bool redo)
        {
            if(_history==null||_history.SelectedIndex<0)return -1;
            int active=_history.SelectedIndex;
            var entries=_history.Items;
            var current=entries[active] as HistoryEntry;
            if(current==null)return -1;
            if(!redo){
                int index=current.parent??(active-1);
                return index>=0&&index<active?index:-1;
            }
            int next;
            if(_redoBranch.TryGetValue(active,out next)&&next>active&&next<entries.Count&&
               (((HistoryEntry)entries[next]).parent??(next-1))==active)return next;
            for(int i=entries.Count-1;i>active;i--)
                if((((HistoryEntry)entries[i]).parent??(i-1))==active)return i;
            return -1;
        }
        private void BrowseHistory(bool redo)
        {
            if(_isRendering||_liveInFlight||_dragOwner!=null||_draggingUPoint||_isBusyIo||_history==null||_history.SelectedIndex<0)return;
            int current=_history.SelectedIndex;
            int next=!redo&&_debounce.IsEnabled?current:HistoryTarget(redo);
            if(next<0)return;
            if(next<current)_redoBranch[next]=current;
            _debounce.Stop();
            RestoreAdjustment(((HistoryEntry)_history.Items[next]).settings,next,true);
        }
        private void AddHistoryButtons(StackPanel host)
        {
            _undoButton=MakeSmallButton("↶  撤销",false);
            _redoButton=MakeSmallButton("↷  重做",false);
            _undoButton.Click+=(s,e)=>BrowseHistory(false);
            _redoButton.Click+=(s,e)=>BrowseHistory(true);
            AttachTip(_undoButton,"撤销上一次参数或选区调整 · Ctrl+Z","bottom");
            AttachTip(_redoButton,"沿当前历史分支重做 · Ctrl+Y","bottom");
            foreach(var b in new[]{_undoButton,_redoButton}){
                b.Padding=new Thickness(9,5,9,5);b.Margin=new Thickness(0,0,6,0);
                b.IsEnabled=false;host.Children.Add(b);
            }
        }
        private void ResizeActiveMask(bool grow,bool fine)
        {
            if(!IsUPointModeActive()||_isBusyIo||_draggingUPoint||_dragOwner!=null)return;
            var m=ActiveUPoint();if(m==null)return;
            double k=fine?1.025:1.12;
            if(!grow)k=1.0/k;
            if(m.kind=="line")m.gap=UClamp(m.gap*k,.0005,3);
            else{
                k=UClamp(k,.0005/Math.Min(m.rx,m.ry),3/Math.Max(m.rx,m.ry));
                m.rx*=k;m.ry*=k;
            }
            ChangedSelection();
        }
        private Border Legend(string text,HorizontalAlignment align,VerticalAlignment v)
        {
            var host=new Border{Padding=new Thickness(10,5,10,5),CornerRadius=new CornerRadius(8),
                Background=BrushOfA(220,20,21,25),BorderBrush=BrMuted,BorderThickness=new Thickness(.5),
                IsHitTestVisible=false,HorizontalAlignment=align,VerticalAlignment=v,
                Child=new TextBlock{Text=text,Foreground=BrPorcelain,FontSize=12,FontWeight=FontWeights.SemiBold},
                Margin=new Thickness(15,0,15,17),Visibility=Visibility.Collapsed};
            _viewportHost.Children.Add(host);
            return host;
        }
        private void CreateComparison()
        {
            _splitGrip=Legend("‹  ›",HorizontalAlignment.Left,VerticalAlignment.Center);
            _splitGrip.CornerRadius=new CornerRadius(18);
            _splitGrip.Width=39;_splitGrip.Height=34;_splitGrip.Padding=new Thickness(0);
            ((TextBlock)_splitGrip.Child).HorizontalAlignment=HorizontalAlignment.Center;
            ((TextBlock)_splitGrip.Child).VerticalAlignment=VerticalAlignment.Center;
            ((TextBlock)_splitGrip.Child).FontSize=16;
            _leftLegend=Legend("原图",HorizontalAlignment.Left,VerticalAlignment.Bottom);
            _rightLegend=Legend("处理后",HorizontalAlignment.Right,VerticalAlignment.Bottom);
        }
        private void LayoutComparison()
        {
            if(_splitGrip==null)return;
            bool shown=_afterBmp!=null&&_viewMode==2&&!Comparing;
            _leftLegend.Visibility=_rightLegend.Visibility=_splitGrip.Visibility=ShowIf(shown);
            if(shown)_splitGrip.Margin=new Thickness(Math.Max(0,_viewportHost.ActualWidth*_splitRatio-19.5),0,0,0);
        }
        public sealed class WorkspaceState
        {
            public double x,y,w,h;
            public bool maximize,live;
            public double split;
            public Dictionary<string,bool> folds=new Dictionary<string,bool>();
        }
        private string WorkspacePath {get{return System.IO.Path.Combine(AppPaths.DataRoot,"workspace-v3.json");}}
        private Dictionary<string,SpringAccordionCard> Sections()
        {
            return new Dictionary<string,SpringAccordionCard>{
                {"quick",_quickKnobs},{"shrink",_step1Params},{"boost",_step2Params},{"soft",_step3Params},
                {"local",_upointCard},{"history",_historyCard}
            };
        }
        private void SaveWorkspace()
        {
            try{
                var b=RestoreBounds;
                if(b.IsEmpty||double.IsNaN(b.Width)||b.Width<1)b=new Rect(0,0,Width,Height);
                var o=new WorkspaceState{x=b.X,y=b.Y,w=b.Width,h=b.Height,
                    maximize=WindowState==WindowState.Maximized,live=_liveSoftEnabled,split=_splitRatio};
                foreach(var p in Sections())if(p.Value!=null)o.folds[p.Key]=p.Value.IsExpanded;
                o.folds["selectFine"]=_starFine.IsExpanded;
                o.folds["opticsMore"]=_localMore.IsExpanded;
                o.folds["levels"]=_levelsAdvExp.IsExpanded;
                Directory.CreateDirectory(AppPaths.DataRoot);
                ProjectIO.SaveAtomic(WorkspacePath,tmp=>File.WriteAllText(tmp,new JavaScriptSerializer().Serialize(o),new UTF8Encoding(false)),CancellationToken.None);
            }catch(IOException){}catch(UnauthorizedAccessException){}
        }
        private void LoadWorkspace()
        {
            if(!File.Exists(WorkspacePath))return;
            try{
                if(new FileInfo(WorkspacePath).Length>32768)return;
                var o=new JavaScriptSerializer().Deserialize<WorkspaceState>(File.ReadAllText(WorkspacePath));
                if(o==null)return;
                var desk=SystemParameters.WorkArea;
                if(o.w>=MinWidth&&o.h>=MinHeight&&o.w<=SystemParameters.VirtualScreenWidth&&o.h<=SystemParameters.VirtualScreenHeight){
                    Width=o.w;Height=o.h;
                    if(o.x+o.w>SystemParameters.VirtualScreenLeft+160&&o.x<SystemParameters.VirtualScreenLeft+SystemParameters.VirtualScreenWidth-160&&
                       o.y>=SystemParameters.VirtualScreenTop&&o.y<SystemParameters.VirtualScreenTop+SystemParameters.VirtualScreenHeight-100){
                        WindowStartupLocation=WindowStartupLocation.Manual;Left=o.x;Top=o.y;
                    }else{Width=Math.Min(o.w,desk.Width);Height=Math.Min(o.h,desk.Height);}
                }
                if(o.maximize)WindowState=WindowState.Maximized;
                if(o.split>=.05&&o.split<=.95)_splitRatio=o.split;
                if(o.folds!=null)foreach(var p in Sections())if(p.Value!=null&&o.folds.ContainsKey(p.Key))
                    p.Value.SetExpanded(o.folds[p.Key],false);
                if(o.folds!=null){
                    if(o.folds.ContainsKey("selectFine"))_starFine.IsExpanded=o.folds["selectFine"];
                    if(o.folds.ContainsKey("opticsMore"))_localMore.IsExpanded=o.folds["opticsMore"];
                    if(o.folds.ContainsKey("levels"))_levelsAdvExp.IsExpanded=o.folds["levels"];
                }
                _liveSoftEnabled=o.live;
                if(_liveSoftSwitch!=null)_liveSoftSwitch.SetChecked(o.live,false,false);
            }catch(Exception ex){System.Diagnostics.Trace.WriteLine("Workspace preferences skipped. "+ex.Message);}
        }
    }
}