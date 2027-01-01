// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;

namespace StarSoftDesktop
{
    // One lightweight drawing visual, with no control or image plane per star.
    internal sealed class StarMarks : FrameworkElement
    {
        public float[] Values;
        public double Scale, PanX, PanY;
        public string Label;
        static readonly SolidColorBrush DimOverlay=MakeBrush(95,0,0,0);
        static SolidColorBrush MakeBrush(byte a,byte r,byte g,byte b){var br=new SolidColorBrush(Color.FromArgb(a,r,g,b));br.Freeze();return br;}
        static Pen MakePen(Brush br,double w){var p=new Pen(br,w);p.Freeze();return p;}
        readonly Pen[] pens=Enumerable.Range(0,17).Select(i=>MakePen(MakeBrush((byte)(60+i*12),249,249,246),1.25)).ToArray();
        readonly Pen outline=MakePen(Brushes.Black,3.25);

        public StarMarks(){IsHitTestVisible=false;Visibility=Visibility.Collapsed;ClipToBounds=true;}
        protected override void OnRender(DrawingContext dc)
        {
            if(Values==null)return;
            dc.DrawRectangle(DimOverlay,null,new Rect(RenderSize));
            int shown=0;
            for(int i=0;i+4<Values.Length&&shown<1200;i+=5){
                double x=(Values[i]+.5)*Scale+PanX,y=(Values[i+1]+.5)*Scale+PanY;
                double radius=Math.Max(3.5,Math.Min(42,Values[i+2]*Scale+3));
                if(x+radius<0||y+radius<0||x-radius>ActualWidth||y-radius>ActualHeight)continue;
                int level=Math.Max(0,Math.Min(16,(int)Math.Round(Values[i+3]*16)));
                var center=new Point(x,y);
                dc.DrawEllipse(null,outline,center,radius,radius);
                dc.DrawEllipse(null,pens[level],center,radius,radius);
                if(Values[i+4]>0)dc.DrawLine(pens[16],new Point(x-3,y),new Point(x+3,y));
                if(Values.Length<=75 || (Scale>=.75 && shown<48)){
                    string pct=(Values[i+3]*100).ToString("0.#",CultureInfo.InvariantCulture)+"%";
                    var text=Text(pct,11);
                    double left=x+radius+3;
                    dc.DrawRectangle(Brushes.Black,null,new Rect(left,y-8,text.Width+5,16));
                    dc.DrawText(text,new Point(left+2,y-7));
                }
                shown++;
            }
            var label=Text(Label+"    ·    "+Values.Length/5+" 颗    ·    越亮权重越高    M 松开恢复",12);
            var pos=new Point(Math.Max(8,(ActualWidth-label.Width)/2),18);
            dc.DrawRoundedRectangle(Brushes.Black,null,new Rect(pos.X-8,12,label.Width+16,29),8,8);
            dc.DrawText(label,pos);
        }
        FormattedText Text(string s,double size)
        {
            return new FormattedText(s,CultureInfo.CurrentCulture,FlowDirection.LeftToRight,
                new Typeface("Microsoft YaHei UI"),size,Brushes.White,VisualTreeHelper.GetDpi(this).PixelsPerDip);
        }
    }

    public partial class MainWindow
    {
        bool BoostPage { get { return _params.manual && _params.step==2; } }
        bool ZonePage { get { return _params.manual && _params.step==1; } }
        List<LocalMask> ActiveMasks {
            get { return ZonePage?_params.zoneMasks:BoostPage?_params.boostMasks:_params.localMasks; }
            set { if(ZonePage)_params.zoneMasks=value;else if(BoostPage)_params.boostMasks=value;else _params.localMasks=value; }
        }
        private StackPanel _softActions,_boostActions;
        private RubberSegmentControl _sourceChoice,_boostChoice;
        private TextBlock _selectionHint;
        private Button _pinSample,_linkPoint;
        private bool _showStarHits;
        private StarMarks _starMarks;
        private byte[] _picker,_smallPicker;
        private string _pickerJob;
        private readonly Dictionary<string,float[]> _marks=new Dictionary<string,float[]>();
        private readonly Dictionary<string,float[]> _prevMarks=new Dictionary<string,float[]>();
        private readonly byte[] _hitChunk=new byte[8192];
        private readonly HashSet<string> _unmatched=new HashSet<string>();
        static readonly string[] Sources={"inherit","follow","original","only"};

        void BuildStarInspector()
        {
            _rangeMap=new RangeOverlay();_rangeDelta=new RangeOverlay();
            _viewportHost.Children.Add(_rangeMap);_viewportHost.Children.Add(_rangeDelta);
            _starMarks=new StarMarks();
            _viewportHost.Children.Add(_starMarks);
            _viewportHost.MouseRightButtonDown+=StarContextMenu;
        }
        void ClearPicker()
        {
            ClearRange();
            Array.Clear(_scopeChoice,0,_scopeChoice.Length);
            _smallPicker=_picker=null;_pickerJob=null;_marks.Clear();_unmatched.Clear();_showStarHits=false;
            if(_starMarks!=null){_starMarks.Values=null;_starMarks.Visibility=Visibility.Collapsed;}
        }
        void ReadPicker(string dir)
        {
            if(_pickerJob!=dir){ClearPicker();_pickerJob=dir;}
            // Reuse each unchanged row on Op/geometry drags. A row that no
            // longer exists must not survive a step change or an empty result.
            _prevMarks.Clear();
            foreach(var kv in _marks)_prevMarks[kv.Key]=kv.Value;
            _marks.Clear();_unmatched.Clear();
            try{
                var idx=System.IO.Path.Combine(dir,"stars.idx");
                if(_picker==null&&File.Exists(idx))_picker=File.ReadAllBytes(idx);
                if(_smallPicker==null){
                    string small=System.IO.Path.Combine(dir,"small.idx");
                    if(File.Exists(small))_smallPicker=File.ReadAllBytes(small);
                }
                var hit=System.IO.Path.Combine(dir,"hits.bin");
                if(!File.Exists(hit))return;
                using(var stream=new BinaryReader(File.OpenRead(hit))){
                    int count=stream.ReadInt32();
                    if(count<0||count>33)return; // 32 controls plus the remaining stars for a subtract-only mask.
                    for(int i=0;i<count;i++){
                        int len=stream.ReadInt32();
                        if(len<0||len>256)return;
                        string key=Encoding.UTF8.GetString(stream.ReadBytes(len));
                        if(stream.ReadByte()!=0)_unmatched.Add(key);
                        int n=stream.ReadInt32();
                        if(n<0||n>2000000||20L*n>stream.BaseStream.Length-stream.BaseStream.Position)return;
                        float[] data;
                        if(!_prevMarks.TryGetValue(key,out data)||data.Length!=n*5)data=new float[n*5];
                        for(int pos=0;pos<n*20;){
                            int got=stream.Read(_hitChunk,0,Math.Min(_hitChunk.Length,n*20-pos));
                            if(got==0)throw new EndOfStreamException();
                            Buffer.BlockCopy(_hitChunk,0,data,pos,got);pos+=got;
                        }
                        _marks[key]=data;
                    }
                }
            }catch(IOException){_marks.Clear();_picker=null;}
            finally{_prevMarks.Clear();}
        }
        void ShowStarMarks()
        {
            RefreshRangeOverlay();
            if(_starMarks==null)return;
            var m=_showStarHits&&IsUPointModeActive()?ActiveUPoint():null;
            if(m==null){_starMarks.Visibility=Visibility.Collapsed;_starMarks.Values=null;return;}
            float[] values;
            _starMarks.Values=_marks.TryGetValue(m.id,out values)?values:new float[0];
            _starMarks.Scale=UPointScale();_starMarks.PanX=_panX;_starMarks.PanY=_panY;
            _starMarks.Label=m.name+(_unmatched.Contains(m.id)?" · 取样失配":"")+(_isRendering?" · 更新中":"");
            _starMarks.Visibility=Visibility.Visible;_starMarks.InvalidateVisual();
        }
        RubberSegmentControl _scopeSeg;
        readonly bool?[] _scopeChoice=new bool?[4];
        void ShowMaskInspector(bool local)
        {
            if(!_params.manual)return;
            if(!local&&_zoneSolo)CloseMaskPreview();
            _scopeChoice[_params.step]=local;
            if(local)_upointCard.SetExpanded(true,false);
            PlaceStarPanel();
            _inspector.ScrollToTop();
            if(local)ScrollToActive();
        }
        void PlaceStarPanel()
        {
            if(_pages==null||_upointCard==null)return;
            bool can=_params.manual&&(_maskView==0||(ZonePage&&_maskView==1));
            bool local=can&&(_scopeChoice[_params.step]??(ActiveMasks!=null&&ActiveMasks.Count>0));
            _scopeSeg.Visibility=ShowIf(can&&!ZonePage);
            _zoneScope.Visibility=ShowIf(can&&ZonePage);
            HighlightSegment(_zoneScope,local?1:0);
            HighlightSegment(_scopeSeg,local?1:0);
            _upointCard.Visibility=ShowIf(local);
            _rangeSummary.Visibility=ShowIf(local&&!ZonePage&&HasRange(_params.detail,_params.step));
            for(int i=0;i<3;i++)_pages[i].Visibility=ShowIf(!PhotoMode&&!local&&_params.step==i+1);
            _photoPane.Visibility=ShowIf(PhotoMode&&!local);
            if(!LegacyMasks){
                _upointCard.TitleBlock.Text="子蒙版";
                _upointEmptyHint.Text="当前滤镜作用于全图。点击画面添加控制点或控制线，只处理选中区域。按住 Alt 放置可排除区域。";
                return;
            }
            _upointCard.TitleBlock.Text=ZonePage?"银河局部":BoostPage?"局部强化选星":"局部柔焦";
            _upointEmptyHint.Text=ZonePage?"用控制点保留银核，或用控制线压黑地景。Ctrl 拖动可移动取样点。":BoostPage?"放置控制点或线，只强化所选星点。右键可单独选星，按住 M 核查权重。":
                "放置控制点或线，或右键单星直接替换。按住 M 查看权重，Ctrl 拖动可单独取样。";
        }
        void BuildStarControls(StackPanel panel)
        {
            _boostActions=new StackPanel();panel.Children.Add(_boostActions);
            RowLabel(_boostActions,"强化范围","存在启用的「仅强化」区域时，只对其命中的星进行强化。排除最后执行。");
            _boostChoice=SegmentedRow(_boostActions,new[]{"仅强化命中星","排除强化"},i=>{
                var m=ActiveUPoint();if(m==null||_suppressSlider)return;
                m.polarity=i==1?"exclude":"add";ChangedSelection();
            });
            RowLabel(panel,"选星来源","继承当前滤镜的选星设置，或改用强化星表、原始星表、仅右键指定的星点。");
            _sourceChoice=SegmentedRow(panel,new[]{"继承滤镜","跟随强化","原始星表","仅指定"},i=>{
                var m=ActiveUPoint();if(m==null||_suppressSlider||i<0)return;
                m.source=Sources[i];ChangedSelection();
            });
            var bar=new UniformGrid{Columns=3,Margin=new Thickness(0,6,0,4)};
            _pinSample=MakeSmallButton("锁定取样",false);
            _linkPoint=MakeSmallButton("联动…",false);
            var clear=MakeSmallButton("清空手选",false);
            foreach(var b in new[]{_pinSample,_linkPoint,clear}){
                b.Margin=new Thickness(2,0,2,0);b.Padding=new Thickness(3,5,3,5);bar.Children.Add(b);
            }
            _pinSample.Click+=(s,e)=>ToggleSample();
            _linkPoint.Click+=(s,e)=>ChooseGroup();
            clear.Click+=(s,e)=>{var m=ActiveUPoint();if(m!=null){m.include=m.exclude=null;ChangedSelection();}};
            AttachTip(_pinSample,"锁定后，移动作用区域不会改换参考星。Ctrl 拖动中心可独立改取样。","left");
            AttachTip(_linkPoint,"同组同步不透明度、Lm、Chr、Df 和光学配方。每个区域独立保持形状、位置和手选名单。","left");
            panel.Children.Add(bar);
            _selectionHint=new TextBlock{Foreground=BrMuted,FontSize=11,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(2,3,2,6)};
            panel.Children.Add(_selectionHint);
        }
        void RefreshStarControls(LocalMask m)
        {
            bool legacy=LegacyMasks;
            _softActions.Visibility=ShowIf(legacy&&!BoostPage&&!ZonePage);
            _boostActions.Visibility=ShowIf(legacy&&BoostPage);
            _scopePolarity.Visibility=ShowIf(!legacy);
            HighlightSegment(_scopePolarity,m.polarity=="exclude"?1:0);
            _zonePolarity.Visibility=ShowIf(legacy);
            _starActions.Visibility=ShowIf(!ZonePage);
            _zoneActions.Visibility=ShowIf(ZonePage);
            _starFine.Header=ZonePage?"亮度、色度与羽化":"选星微调      Lm · Chr · Df";
            if(ZonePage){
                _zoneHint.Text=legacy?"旧版银河蒙版 · 提白或压黑分区。":"Ctrl 拖动取样。多个添加区域取并集，减去区域最后扣除。";
                _starFine.IsExpanded=true;
                HighlightSegment(_zonePolarity,m.polarity=="exclude"?1:0);
                _zoneReset.IsEnabled=m.sx.HasValue;
                _zoneLink.Content=String.IsNullOrEmpty(m.group)?"分组联动":"取消联动";
                _soloBtn.Visibility=ShowIf(_maskView==1);
                StyleChipBtn(_soloBtn,_zoneSolo);
                return;
            }
            HighlightSegment(_boostChoice,m.polarity=="exclude"?1:0);
            HighlightSegment(_sourceChoice,Math.Max(0,Array.IndexOf(Sources,m.source)));
            StyleChipBtn(_pinSample,!String.IsNullOrEmpty(m.anchor));
            _pinSample.Content=String.IsNullOrEmpty(m.anchor)?"锁定取样":"解除锁定";
            _linkPoint.Content=String.IsNullOrEmpty(m.group)?"分组联动":"取消联动";
            int n=m.include==null?0:m.include.Length,k=m.exclude==null?0:m.exclude.Length;
            _selectionHint.Text=_unmatched.Contains(m.id)?"取样或指定星已失配，请重新选择。":
                String.Format("右键单星  ·  加入 {0}  /  排除 {1}    按住 M 看权重",n,k);
        }
        void ChangedSelection()
        {
            RefreshUPointPanel();DrawUPointOverlay();ParametersChanged();
        }
        void PropagateGroup()
        {
            if(!_params.manual)return;
            var m=ActiveUPoint();
            if(m==null||String.IsNullOrEmpty(m.group))return;
            foreach(var item in ActiveMasks)if(item!=m&&item.group==m.group)item.SyncRecipe(m);
        }
        void ChooseGroup()
        {
            var m=ActiveUPoint();if(m==null)return;
            if(!String.IsNullOrEmpty(m.group)){m.group=null;ChangedSelection();return;}
            if(ActiveMasks.Count<2){(ZonePage?_zoneHint:_selectionHint).Text="添加或复制第二个区域后再联动。";return;}
            var menu=new ContextMenu{PlacementTarget=ZonePage?_zoneLink:_linkPoint,Placement=PlacementMode.Bottom};
            foreach(var c in ActiveMasks.Where(x=>x!=m)){
                var target=c;
                var item=new MenuItem{Header="与 "+c.name+" 联动，采用其参数"};
                item.Click+=(o,e)=>{
                    m.group=target.group??("g"+Guid.NewGuid().ToString("N"));target.group=m.group;
                    m.SyncRecipe(target);ChangedSelection();
                };
                menu.Items.Add(item);
            }
            menu.IsOpen=true;
        }
        sealed class StarHit { public string Key;public double X,Y; }
        // A compact, immutable 20-byte record per reference star. Load on demand,
        // and score only when placing, releasing or opening the context menu.
        bool WantsSmallPicker {
            get {
                int flag;
                return _params.manual&&_params.step==3&&_params.detail!=null&&_params.detail["softFine"]!=0&&
                    _params.detail.TryGetValue("softSmall",out flag)&&flag!=0;
            }
        }
        StarHit PickStar(double x,double y,double limit)
        {
            bool includeSmall=WantsSmallPicker&&_smallPicker!=null;
            double best=Double.NegativeInfinity;byte[] winners=null;int chosen=-1;
            foreach(byte[] list in includeSmall?new[]{_picker,_smallPicker}:new[]{_picker}){
                if(list==null)continue;
                for(int p=20;p+19<list.Length;p+=20){
                    double dx=BitConverter.ToInt32(list,p)/1000.0+.5-x;
                    if(Math.Abs(dx)>limit)continue;
                    double dy=BitConverter.ToInt32(list,p+4)/1000.0+.5-y;
                    if(Math.Abs(dy)>limit)continue;
                    double r=BitConverter.ToInt32(list,p+8)/1000.0,power=BitConverter.ToInt32(list,p+12)/100.0;
                    double trust=BitConverter.ToSingle(list,p+16),dist=Math.Sqrt(dx*dx+dy*dy);
                    double bound=Math.Min(limit,Math.Max(5,2.2*r+4));
                    if(trust<.28||dist>bound||(list==_picker&&power<=1.25))continue;
                    double value=.58*(1-dist/bound)+.19*trust+.14*Math.Min(1,Math.Log(1+power)/6)+.09*Math.Min(1,r/9);
                    if(includeSmall)value=.25*value-.75*dist/Math.Min(10,limit);
                    if(value>best){best=value;chosen=p;winners=list;}
                }
            }
            if(chosen<0)return null;
            string key=Encoding.ASCII.GetString(winners,0,20);
            for(int i=0;i<4;i++)key+=":"+BitConverter.ToInt32(winners,chosen+4*i).ToString(CultureInfo.InvariantCulture);
            return new StarHit {Key=key,X=(BitConverter.ToInt32(winners,chosen)/1000.0+.5)/_source.Width,
                Y=(BitConverter.ToInt32(winners,chosen+4)/1000.0+.5)/_source.Height};
        }
        void SnapCenter(LocalMask m)
        {
            if(m.kind=="line"||m.anchor!=null||_source==null||m.sx.HasValue)return;
            var star=PickStar(m.cx*_source.Width,m.cy*_source.Height,Math.Min(28,12/UPointScale()));
            if(star!=null){m.cx=star.X;m.cy=star.Y;}
        }
        void SnapSample(LocalMask m)
        {
            var star=PickStar((m.sx??m.cx)*_source.Width,(m.sy??m.cy)*_source.Height,28);
            if(star!=null){m.anchor=star.Key;m.sx=star.X;m.sy=star.Y;}
        }
        void ToggleSample()
        {
            var m=ActiveUPoint();if(m==null||_source==null)return;
            if(m.anchor!=null||m.sx.HasValue){m.anchor=null;m.sx=m.sy=null;}
            else{
                SnapSample(m);
                if(m.anchor==null){_selectionHint.Text="附近没有可靠星点，已保留自由位置。";return;}
            }
            if(m.source==null)m.source="inherit";
            ChangedSelection();
        }
        void SetManualStar(StarHit star,int action)
        {
            var m=ActiveUPoint();
            if(m==null||action==3||action==4){
                if(action==3&&!BoostPage&&m==null)EnsureFilter().legacy=true;
                if(action==2)return;
                m=AddUPointAt("point",star.X,star.Y);
                if(m==null)return;
                m.polarity=action==1?"exclude":BoostPage||!LegacyMasks?"add":"replace";
                m.source="only";m.anchor=star.Key;m.sx=star.X;m.sy=star.Y;
                m.rx=m.ry=.035;action=0;
            }
            m.source=m.source??"inherit";
            var pos=new HashSet<string>(m.include??new string[0]);
            var neg=new HashSet<string>(m.exclude??new string[0]);
            pos.Remove(star.Key);neg.Remove(star.Key);
            if(action==0)pos.Add(star.Key);
            if(action==1)neg.Add(star.Key);
            m.include=pos.Count==0?null:pos.ToArray();m.exclude=neg.Count==0?null:neg.ToArray();
            ChangedSelection();
        }
        void StarContextMenu(object sender,MouseButtonEventArgs e)
        {
            if(!_draggingUPoint&&CancelPlacement()){e.Handled=true;return;}
            if(ZonePage||!IsUPointModeActive()||_draggingUPoint||_draggingPan||_isBusyIo)return;
            var p=ScreenToSourcePx(e.GetPosition(_viewportHost));
            var star=PickStar(p.X,p.Y,Math.Min(40,Math.Max(4,16/UPointScale())));
            e.Handled=true;
            if(star==null){_lblStatus.Text="附近没有可靠星点，请放大或自由放置控制点。";return;}
            var menu=new ContextMenu();
            var choices=new[]{"强制加入当前区域","从当前区域排除","恢复自动判断",BoostPage?"仅强化这一颗":"单星替换（兼容）","新建单星子蒙版"};
            for(int i=0;i<choices.Length;i++){
                int action=i;
                if(ActiveUPoint()==null&&i<3)continue;
                if(i==4&&(BoostPage||LegacyMasks))continue;
                if(i==3&&!BoostPage&&!LegacyMasks&&ActiveUPoint()!=null)continue;
                var cmd=new MenuItem{Header=choices[i]};
                cmd.Click+=(o,a)=>SetManualStar(star,action);menu.Items.Add(cmd);
            }
            menu.PlacementTarget=_viewportHost;menu.Placement=PlacementMode.MousePoint;menu.IsOpen=true;
        }
    }
}
