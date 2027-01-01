// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Imaging;

namespace StarSoftDesktop
{
    public sealed class RangeStats
    {
        public int step, position, total, automatic, actual, exact, manual, limited, extra, previous, partial, small;
        public bool following, muted;
        public int[] hist, lit;
    }
    // Only the current filter's rank table is resident. The worker has
    // resolved masks, pins, previous filters and "follow" in original order.
    // Dragging the endpoint never waits for an RGB frame or opens a file.
    internal sealed class RangeGuide
    {
        const int Header=10001;
        readonly float[] ranks;
        internal readonly int Stamp;
        internal RangeGuide(string path,int total,int stamp)
        {
            int count=checked(Header+total*5);
            using(var input=File.OpenRead(path)){
                if(input.Length!=4L*count)throw new InvalidDataException("选星索引长度错误。");
                ranks=new float[count];
                var block=new byte[Math.Min(65536,4*count)];
                for(int i=0;i<count*4;){
                    int n=input.Read(block,0,Math.Min(block.Length,count*4-i));
                    if(n==0)throw new EndOfStreamException();
                    Buffer.BlockCopy(block,0,ranks,i,n);i+=n;
                }
            }
            Stamp=stamp;
        }
        static int Span(int n,int total,int fade){
            if(fade==0||n==total||n<=1)return 0;
            return Math.Min(n-1,Math.Max(1,(Math.Min(n,total-n)*fade+50)/100));
        }
        static float Edge(int distance,int span){
            if(distance>=span)return 1;
            float t=(distance+.5f)/span;
            return Math.Max(1f/255,t*t*(3-2*t));
        }
        internal int Update(RangeStats s,Dictionary<string,int> d,string prefix,ref float[] output,out bool changed)
        {
            int wasEnd=s.automatic, exact=d[prefix+"Count"],position=d[prefix+"Range"];
            int end=exact<0?(int)ranks[position]:Math.Min(s.total,exact);
            int tail=Span(end,s.total,d[prefix+"Fade"]);
            s.exact=exact;s.automatic=end;
            s.actual=s.manual=s.previous=s.partial=s.limited=0;
            Array.Clear(s.lit,0,s.lit.Length);
            changed=false;
            int size=ranks.Length-Header,k=0;
            if(output==null||output.Length<size)output=new float[size];
            if(s.muted)return 0;
            for(int i=0,j=Header;i<s.total;i++,j+=5){
                int code=(int)ranks[j+3],flags=code>>6;
                bool inside=i<end;
                bool now=(flags&(inside?1:4))!=0;
                bool before=(flags&(i<wasEnd?1:4))!=0;
                if(inside){
                    if((flags&8)!=0)s.previous++;
                    if((flags&16)!=0)s.partial++;
                    if(!now)s.limited++;
                }
                if(!now&&!before)continue;
                float sign=0;
                if(now){
                    s.actual++;s.lit[code&63]++;
                    if(!inside||(flags&2)!=0)s.manual++;
                    else if(end-1-i<tail){
                        // Codes above one are persistent rings in the
                        // transition band. +/-1 remain addition/removal.
                        sign=2+Edge(end-1-i,tail);
                    }
                }
                if(now!=before){sign=now?1:-1;changed=true;}
                output[k++]=ranks[j];output[k++]=ranks[j+1];output[k++]=ranks[j+2];
                output[k++]=sign;output[k++]=ranks[j+4];
            }
            return k;
        }
    }
    internal sealed class RangeHistogram : FrameworkElement
    {
        internal RangeStats Stats;
        private readonly Brush idle=new SolidColorBrush(Color.FromRgb(62,63,73));
        private readonly Brush selected=new SolidColorBrush(Color.FromRgb(118,222,231));
        protected override void OnRender(DrawingContext dc)
        {
            if(Stats==null||Stats.hist.Length==0)return;
            double unit=ActualWidth/Stats.hist.Length,scale=ActualHeight/Math.Max(1,Math.Log(1+Stats.hist.Max()));
            for(int i=0;i<Stats.hist.Length;i++){
                int total=Stats.hist[i],lit=Stats.lit[i];
                double h=Math.Max(1,Math.Log(1+total)*scale),w=Math.Max(1,unit-2);
                dc.DrawRoundedRectangle(idle,null,new Rect(i*unit,ActualHeight-h,w,h),1.2,1.2);
                if(lit>0){
                    double v=Math.Max(1,h*lit/total);
                    dc.DrawRoundedRectangle(selected,null,new Rect(i*unit,ActualHeight-v,w,v),1.2,1.2);
                }
            }
        }
    }
    // Two visual layers, independent of the number of stars. Only the
    // transient difference layer fades. No per-star animation or control.
    internal sealed class RangeOverlay : FrameworkElement
    {
        internal int Mode, End;
        internal float[] Data;
        internal double Scale, PanX, PanY;
        private readonly Pen plus=MakePen(0x4b,0xe3,0xf1),minus=MakePen(0xff,0x9e,0x57),steady=MakePen(0xcb,0xe9,0xee);
        private static readonly Pen[] fades=Enumerable.Range(0,12).Select(i=>MakePen(0xcb,0xe9,0xee,(byte)(65+i*17))).ToArray();
        private WriteableBitmap bitmap;
        private int[] plane;
        private static Pen MakePen(byte r,byte g,byte b,byte a=255){
            var pen=new Pen(new SolidColorBrush(Color.FromArgb(a,r,g,b)),1.05);pen.Freeze();return pen;
        }
        internal RangeOverlay(){IsHitTestVisible=false;ClipToBounds=true;Visibility=Visibility.Collapsed;}
        internal void Release(){bitmap=null;plane=null;Data=null;End=0;Visibility=Visibility.Collapsed;}
        private void DrawMap(DrawingContext dc){
            double k=Math.Min(1,1440/Math.Max(ActualWidth,ActualHeight));
            int w=(int)Math.Ceiling(ActualWidth*k),h=(int)Math.Ceiling(ActualHeight*k);
            if(bitmap==null||bitmap.PixelWidth!=w||bitmap.PixelHeight!=h){
                bitmap=new WriteableBitmap(w,h,96,96,PixelFormats.Bgr32,null);plane=new int[w*h];
            }else Array.Clear(plane,0,plane.Length);
            for(int i=0;i<End;i+=5){
                if(Data[i+3]<0)continue;
                int x=(int)Math.Round(k*((Data[i]+.5)*Scale+PanX)),y=(int)Math.Round(k*((Data[i+1]+.5)*Scale+PanY));
                if(x<0||x>=w||y<0||y>=h)continue;
                int color=(int)Data[i+4],r=(int)Math.Min(7,Data[i+2]*Scale*k);
                if(r==0){plane[x+y*w]=Math.Max(plane[x+y*w],color);continue;}
                for(int j=Math.Max(0,y-r);j<=Math.Min(h-1,y+r);j++)
                    for(int l=Math.Max(0,x-r);l<=Math.Min(w-1,x+r);l++){
                        int d=(j-y)*(j-y)+(l-x)*(l-x);if(d>r*r)continue;
                        int val=d*3>r*r?(color&0xfefefe)>>1:color;
                        plane[l+j*w]=Math.Max(plane[l+j*w],val);
                    }
            }
            bitmap.WritePixels(new Int32Rect(0,0,w,h),plane,w*4,0);
            dc.DrawImage(bitmap,new Rect(RenderSize));
        }
        protected override void OnRender(DrawingContext dc)
        {
            if(Data==null||ActualWidth<1||ActualHeight<1)return;
            if(Mode==2){DrawMap(dc);return;}
            int shown=0;
            // Input is in descending original flux. Limit rings only, never
            // the candidate set or the all-star location view.
            for(int i=0;i<End&&shown<1200;i+=5){
                float sign=Data[i+3];
                if(Mode==1?sign<0:sign!=1&&sign!=-1)continue;
                double x=(Data[i]+.5)*Scale+PanX,y=(Data[i+1]+.5)*Scale+PanY;
                double r=Math.Max(3.2,Math.Min(44,Data[i+2]*Scale+2.5));
                if(x+r<0||y+r<0||x-r>ActualWidth||y-r>ActualHeight)continue;
                var pen=Mode==1?(sign>=2?fades[Math.Min(11,(int)((sign-2)*11))]:steady):sign>0?plus:minus;
                dc.DrawEllipse(null,pen,new Point(x,y),r,r);shown++;
            }
        }
    }
    public partial class MainWindow
    {
        private sealed class RangePanel
        {
            internal Border Card;
            internal Button Upgrade;
            internal StackPanel Body;
            internal TextBlock Total,Info,Fine;
            internal TextBox Count;
            internal Slider Position;
            internal RubberSegmentControl View;
            internal RangeHistogram Chart;
            internal RangeStats Last;
            internal bool Edited;
        }
        private readonly RangePanel[] _ranges=new RangePanel[4];
        private TextBlock _rangeSummary;
        private RangeOverlay _rangeMap,_rangeDelta;
        private byte[] _rangeBytes;
        private float[] _rangeDots;
        private int _rangeStep, _rangeEnd;
        private bool _rangeChanged;
        private RangeGuide _rangeGuide;
        private bool _localRange,_rangeSettling;
        private string _rangeOwner, _rangePreviousStatus;
        private string RangeDragHint
        {
            get {
                if (!RangeAdjusting) return null;
                if (_ranges[_params.step].View.SelectedIndex == 2) return "仅看星点  ·  松开精算";
                Slider fade;
                if (_knobs.TryGetValue(RangeName(_params.step)+"Fade", out fade) && fade == _dragOwner)
                    return "选星过渡  ·  圆环越淡，权重越低";
                return "选星  ·  青色新增，橙色移除";
            }
        }
        private static string RangeName(int step){return step==2?"boost":"soft";}
        private static bool HasRange(Dictionary<string,int> d,int step){
            int x;string p=RangeName(step);
            return d!=null&&((d.TryGetValue(p+"Range",out x)&&x>=0)||(d.TryGetValue(p+"Count",out x)&&x>=0));
        }
        private static void DefaultRange(Dictionary<string,int> d,int step){
            string p=RangeName(step);
            d[p+"Range"]=step==2?2500:4000;
            d[p+"Count"]=-1;d[p+"Fine"]=0;d[p+"Fade"]=15;
        }
        private void ActivateRange(int step){
            if(_params.step!=step||PhotoMode)return;
            if(LegacyMasks){AddFilter(false);return;}
            DefaultRange(_params.detail,step);
            if(CurrentFilter!=null)DefaultRange(CurrentFilter.detail,step);
            RefreshControls();ParametersChanged();
        }
        private void BuildRangePanel(Panel parent,int step)
        {
            string p=RangeName(step);
            var a=_ranges[step]=new RangePanel();
            a.Card=MakeCompactCard();
            var stack=new StackPanel();
            a.Card.Child=stack;parent.Children.Add(a.Card);
            a.Upgrade=MakeSmallButton("改用选星范围",false);
            a.Upgrade.Click+=(s,e)=>ActivateRange(step);
            stack.Children.Add(a.Upgrade);
            a.Body=new StackPanel();stack.Children.Add(a.Body);
            var line=new DockPanel{Margin=new Thickness(0,0,0,4)};
            var exact=new StackPanel{Orientation=Orientation.Horizontal};
            DockPanel.SetDock(exact,Dock.Right);line.Children.Add(exact);
            exact.Children.Add(new TextBlock{Text="前",VerticalAlignment=VerticalAlignment.Center,Foreground=BrMuted,FontSize=11});
            a.Count=new TextBox{Width=72,Height=23,MaxLength=10,Padding=new Thickness(4,2,4,2),Margin=new Thickness(5,0,5,0),
                Foreground=BrText,CaretBrush=BrText,Background=BrMod2,BorderBrush=BrLineHi,FontSize=12,FontFamily=MonoFont,
                TextAlignment=TextAlignment.Center,VerticalContentAlignment=VerticalAlignment.Center};
            exact.Children.Add(a.Count);
            exact.Children.Add(new TextBlock{Text="颗",VerticalAlignment=VerticalAlignment.Center,Foreground=BrMuted,FontSize=11});
            AttachTip(a.Count,"输入原始亮度排名前 N 颗。回车确认，Esc 取消。拖动范围滑块可恢复按比例选星。","left");
            a.Count.GotKeyboardFocus+=(s,e)=>{a.Count.SelectAll();a.Edited=false;};
            a.Count.TextChanged+=(s,e)=>{if(a.Count.IsKeyboardFocusWithin&&!_suppressSlider)a.Edited=true;};
            a.Count.PreviewKeyDown+=(s,e)=>{
                if(e.Key==Key.Enter||e.Key==Key.Escape){
                    e.Handled=true;
                    if(e.Key==Key.Escape){a.Edited=false;ShowCount(a);}
                    else CommitRangeCount(step);
                    Keyboard.ClearFocus();
                }
            };
            a.Count.LostKeyboardFocus+=(s,e)=>CommitRangeCount(step);
            a.Total=new TextBlock{Text="正在统计星点…",FontWeight=FontWeights.SemiBold,Foreground=BrText,FontSize=12,VerticalAlignment=VerticalAlignment.Center};
            line.Children.Add(a.Total);a.Body.Children.Add(line);
            a.Info=RowLabel(a.Body,"","自动范围按未强化的积分亮度从亮到暗排列。命中数已应用子蒙版、手动指定、排除和跟随。");
            a.Info.TextWrapping=TextWrapping.Wrap;a.Info.Margin=new Thickness(0,0,0,5);
            a.Chart=new RangeHistogram{Height=32,Margin=new Thickness(0,1,0,5)};
            AttachTip(a.Chart,"原始星等分布，左亮右暗。青色为命中部分。","left");
            a.Body.Children.Add(a.Chart);
            Slider sl;TextBlock value;
            AddSliderRow(a.Body,"选星范围",0,100,0,"%","最左 0 颗，最右全部。低段细调主星，高段快速覆盖暗星。",
                out sl,out value,v=>{
                    if(_suppressSlider)return;
                    _params.detail[p+"Count"]=-1;_params.detail[p+"Range"]=v;
                },100);
            a.Position=sl;
            Knob(a.Body,p+"Fade","选星过渡","%","只渐隐排名边缘，不改变已充分入选的主星。全选时所有候选完全入选。");
            CheckOption(a.Body,p+"Fine","包含极细星","扩展到通过形态与信噪比检查的细小星点。");
            var toggle=(DockPanel)a.Body.Children[a.Body.Children.Count-1];
            a.Fine=(TextBlock)toggle.Children[1];
            a.View=SegmentedRow(a.Body,new[]{"效果","显示选星","仅看星点"},i=>RefreshRangeOverlay());
            AttachTip(a.View,"显示选星优先标出视野内最亮的 1200 颗。仅看星点按原始星色和亮度显示全部命中的位置。","left");
        }
        private static void ShowCount(RangePanel a){
            a.Count.Text=a.Last==null?"":(a.Last.exact>=0?a.Last.exact:a.Last.automatic).ToString(CultureInfo.InvariantCulture);
            a.Edited=false;
        }
        private void CommitRangeCount(int step)
        {
            var a=_ranges[step];if(!a.Edited)return;
            a.Edited=false;
            int n;
            if(_params.step!=step||!int.TryParse(a.Count.Text.Trim(),NumberStyles.None,CultureInfo.InvariantCulture,out n)){
                ShowCount(a);return;
            }
            string p=RangeName(step);
            if(_params.detail[p+"Count"]==n)return;
            _params.detail[p+"Count"]=n;ParametersChanged();
        }
        private void SyncRanges(Dictionary<string,int> d){
            for(int j=2;j<=3;j++){
                var a=_ranges[j];if(a==null)continue;
                string p=RangeName(j);bool enabled=HasRange(d,j);
                a.Card.Visibility=ShowIf(j!=2||d["blackMask"]==0);
                a.Upgrade.Visibility=ShowIf(!enabled);
                a.Upgrade.Content=LegacyMasks?"新建选星范围滤镜":"改用选星范围";
                a.Body.Visibility=ShowIf(enabled);
                _sections[p+"Legacy"].Visibility=ShowIf(!enabled);
                if(enabled&&d[p+"Count"]<0)a.Position.Value=d[p+"Range"]/100.0;
            }
            _sections["transition"].Visibility=ShowIf(d["follow"]==1&&!HasRange(d,3));
        }
        private void ClearRange(){
            _rangeGuide=null;_localRange=_rangeSettling=false;_rangePreviousStatus=null;
            _rangeStep=_rangeEnd=0;_rangeOwner=null;_rangeDots=null;_rangeBytes=null;_rangeChanged=false;
            if(_rangeMap!=null){_rangeMap.Release();_rangeDelta.Release();}
            if(_rangeSummary!=null)_rangeSummary.Text="";
            foreach(var a in _ranges)if(a!=null){
                a.Last=null;a.Chart.Stats=null;a.Chart.InvalidateVisual();a.Edited=false;
                a.Total.Text="正在统计星点…";a.Info.Text="";ShowCount(a);
            }
        }
        private bool RangeAdjusting
        {
            get{
                if(_dragOwner==null||_params.step<2||_params.step>3||!_params.manual||PhotoMode)return false;
                var a=_ranges[_params.step];
                if(a==null)return false;
                Slider fade;
                return _dragOwner==a.Position||
                    (_knobs.TryGetValue(RangeName(_params.step)+"Fade",out fade)&&_dragOwner==fade);
            }
        }
        private void BeginRangeGesture(){
            _localRange=false;
            if(!RangeAdjusting)return;
            _rangePreviousStatus=_lblCacheInfo.Text;
            _rangeSettling=false;
            _localRange=_rangeGuide!=null&&_rangeStep==_params.step&&_ranges[_rangeStep].Last!=null&&
                (CurrentFilter==null?"":CurrentFilter.id)==_rangeOwner;
            _rangeChanged=false;
            RefreshRangeOverlay();
        }
        private void UpdateRangeGesture(){
            if(!_localRange||_rangeGuide==null||_rangeStep!=_params.step)return;
            var s=_ranges[_rangeStep].Last;
            _rangeEnd=_rangeGuide.Update(s,_params.detail,RangeName(s.step),ref _rangeDots,out _rangeChanged);
            DisplayRangeStats(s,true);
            DisplayRangeDots();
        }
        private void EndRangeGesture(bool changed){
            if(_rangePreviousStatus!=null){
                _lblCacheInfo.Text=changed?"正在更新星点…":_rangePreviousStatus;
                _rangePreviousStatus=null;
            }
            if(_localRange&&changed)_rangeSettling=true;
            _localRange=false;
            RefreshRangeOverlay();
        }
        private void DisplayRangeDots(){
            if(_rangeChanged){
                _rangeDelta.BeginAnimation(OpacityProperty,null);_rangeDelta.Opacity=1;
            }
            RefreshRangeOverlay();
        }
        private void ReadRange(Dictionary<string,object> reply,string dir,bool live)
        {
            // An older RGB draft must never roll the current endpoints back.
            if(live&&_localRange)return;
            object raw;
            if(!reply.TryGetValue("range",out raw)||raw==null){
                if(!live)ClearRange();
                return;
            }
            var s=new JavaScriptSerializer().ConvertToType<RangeStats>(raw);
            if(s.step!=_params.step||PhotoMode||!_params.manual)return;
            DisplayRangeStats(s,live);
            string owner=CurrentFilter==null?"":CurrentFilter.id;
            if(!live){
                int guide=reply.TryGetValue("rangeGuideStamp",out raw)?Convert.ToInt32(raw):0;
                if(guide<=0)_rangeGuide=null;
                else if(_rangeGuide==null||_rangeGuide.Stamp!=guide||_rangeOwner!=owner||_rangeStep!=s.step){
                    try{_rangeGuide=new RangeGuide(System.IO.Path.Combine(dir,"range-guide.bin"),s.total,guide);}
                    catch(IOException){_rangeGuide=null;}
                    catch(InvalidDataException){_rangeGuide=null;}
                }
            }else if(!RangeAdjusting)_rangeGuide=null;
            LoadRangeDots(dir,s,owner,live);
        }
        private void DisplayRangeStats(RangeStats s,bool live)
        {
            var a=_ranges[s.step];a.Last=s;
            a.Total.Text=string.Format("命中  {0:N0} / {1:N0}",s.actual,s.total);
            a.Info.Text="自动 "+s.automatic.ToString("N0")+
                (s.previous>0?"  ·  已避开 "+s.previous.ToString("N0"):"")+(s.partial>0?"  ·  补足 "+s.partial.ToString("N0"):"")+(s.manual>0?"  ·  手动 "+s.manual.ToString("N0"):"")+
                (s.limited>s.previous?"  ·  受限 "+(s.limited-s.previous).ToString("N0"):"")+(s.following?"  ·  跟随强化":"")+(s.muted?"  ·  未启用":"");
            _rangeSummary.Text=a.Total.Text+"    ·    "+a.Info.Text;
            if(RangeAdjusting)_lblCacheInfo.Text="当前滤镜  ·  "+a.Total.Text;
            a.Fine.Text="包含极细星   +"+s.extra.ToString("N0");
            if(s.small>0)a.Fine.Text="包含极细星和微小星   +"+(s.extra+s.small).ToString("N0");
            a.Chart.Stats=s;a.Chart.InvalidateVisual();
            bool prev=_suppressSlider;_suppressSlider=true;
            try{
                if(!a.Count.IsKeyboardFocusWithin||!a.Edited)ShowCount(a);
                if(!live&&_dragOwner!=a.Position)a.Position.Value=s.position/100.0;
            }finally{_suppressSlider=prev;}
        }
        private void LoadRangeDots(string dir,RangeStats s,string owner,bool live)
        {
            string filename=System.IO.Path.Combine(dir,"range.bin");
            using(var file=File.OpenRead(filename)){
                int bytes=checked((int)file.Length);
                if(bytes%20!=0)throw new InvalidDataException("选星位置数据不完整。");
                if(_rangeBytes==null||_rangeBytes.Length<bytes){
                    int capacity=Math.Max(4096,bytes+bytes/4);
                    _rangeBytes=new byte[capacity];_rangeDots=new float[capacity/4];
                }
                int offset=0;
                while(offset<bytes){
                    int n=file.Read(_rangeBytes,offset,bytes-offset);if(n==0)throw new EndOfStreamException();offset+=n;
                }
                Buffer.BlockCopy(_rangeBytes,0,_rangeDots,0,bytes);
                _rangeEnd=bytes/4;
            }
            _rangeStep=s.step;_rangeOwner=owner;
            _rangeChanged=false;
            for(int i=3;i<_rangeEnd;i+=5)if(_rangeDots[i]!=0){_rangeChanged=true;break;}
            if(!live&&_rangeSettling){_rangeChanged=false;_rangeSettling=false;}
            DisplayRangeDots();
            if(!live)FadeRangeChanges();
        }
        private void FadeRangeChanges()
        {
            if(!_rangeChanged||_rangeDelta==null)return;
            if(!SystemParameters.ClientAreaAnimation){_rangeDelta.Opacity=0;return;}
            _rangeDelta.BeginAnimation(OpacityProperty,new DoubleAnimation(1,0,TimeSpan.FromMilliseconds(260)));
        }
        private void RefreshRangeOverlay()
        {
            if(_rangeMap==null)return;
            bool show=_rangeStep>=2&&_params.manual&&_params.step==_rangeStep&&HasRange(_params.detail,_rangeStep)
                &&!_holdBefore&&_viewMode!=1&&!_showStarHits&&!PhotoMode&&!MaskIsVisible
                &&(CurrentFilter==null?"":CurrentFilter.id)==_rangeOwner;
            int mode=show?_ranges[_rangeStep].View.SelectedIndex:0;
            if(show&&mode==0&&RangeAdjusting)mode=1;
            foreach(var layer in new[]{_rangeMap,_rangeDelta}){
                bool on=show&&(layer==_rangeMap?mode!=0:_rangeChanged);
                layer.Visibility=ShowIf(on);
                if(!on)continue;
                layer.Mode=layer==_rangeMap?mode:0;layer.Data=_rangeDots;layer.End=_rangeEnd;
                layer.Scale=UPointScale();layer.PanX=_panX;layer.PanY=_panY;layer.InvalidateVisual();
            }
        }
    }
}
