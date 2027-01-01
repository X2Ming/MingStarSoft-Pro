// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace StarSoftDesktop
{
    public partial class MainWindow
    {
        private RubberSegmentControl _zoneScope,_zonePolarity,_bwScope,_scopePolarity;
        private StackPanel _zoneActions,_starActions,_softTools;
        private Button _zoneReset,_zoneLink,_soloBtn,_bwButton;
        private TextBlock _zoneHint;
        private bool _zoneSolo,_bwMask,_bwAll,_maskPending,_drawingQueued;
        private int _maskEpoch;
        private string _maskTarget;
        private readonly Image _maskImage=new Image { Stretch=Stretch.Fill,Visibility=Visibility.Collapsed,IsHitTestVisible=false };
        private WriteableBitmap _gray;
        private byte[] _grayBytes, _denyBytes;
        private bool ZoneView { get { return ZonePage&&_maskView==1&&_viewMode==0; } }
        private bool MaskIsVisible { get { return _bwMask||ZoneView; } }
        private static readonly string[] MaskLevels={"black","white","gamma","smooth","grad"};

        private static object ZoneSettings(RenderParams p)
        {
            return ZoneData(p.zoneMasks);
        }
        private static object ZoneData(IEnumerable<LocalMask> masks)
        {
            if(masks==null)return null;
            return masks.Select(m=>new {m.id,m.kind,m.name,m.on,m.polarity,m.op,m.lm,m.chr,m.df,
                m.cx,m.cy,m.rx,m.ry,m.gap,m.angle,m.sx,m.sy,m.group}).ToArray();
        }
        private void BuildZoneActions()
        {
            _scopePolarity=SegmentedRow(_upointEditor,new[]{"＋ 添加","− 减去"},i=>{
                var m=ActiveUPoint();if(m==null||_suppressSlider)return;
                m.polarity=i==1?"exclude":"add";ChangedSelection();
            });
            _zoneActions=new StackPanel();
            _upointEditor.Children.Add(_zoneActions);
            _zonePolarity=SegmentedRow(_zoneActions,new[]{"提白（银河内）","压黑（银河外）"},i=>{
                var m=ActiveUPoint();
                if(!ZonePage||m==null||_suppressSlider)return;
                m.polarity=i==1?"exclude":"add";ChangedSelection();
            });
            var bar=new UniformGrid{Rows=1,Margin=new Thickness(0,6,0,2)};
            _zoneReset=MakeSmallButton("重置取样",false);
            _zoneLink=MakeSmallButton("分组联动",false);
            _soloBtn=MakeSmallButton("仅看本点",false);
            foreach(var b in new[]{_zoneReset,_zoneLink,_soloBtn}){
                b.Margin=new Thickness(2,0,2,0);b.Padding=new Thickness(2,5,2,5);bar.Children.Add(b);
            }
            _zoneReset.Click+=(s,e)=>{var m=ActiveUPoint();if(m!=null){m.sx=m.sy=null;ChangedSelection();}};
            _zoneLink.Click+=(s,e)=>ChooseGroup();
            _soloBtn.Click+=(s,e)=>{
                if(_zoneSolo)CloseMaskPreview();
                else if(ZoneView){_zoneSolo=true;StyleChipBtn(_soloBtn,true);RequestLiveMask();}
            };
            _zoneActions.Children.Add(bar);
            _zoneHint=new TextBlock{Text="Ctrl 拖动取样点。按列表顺序应用，后面的区域可修正前面的结果。",
                Foreground=BrMuted,TextWrapping=TextWrapping.Wrap,FontSize=11,Margin=new Thickness(2,4,2,6)};
            _zoneActions.Children.Add(_zoneHint);
        }
        private void BuildMaskTools(StackPanel right)
        {
            _bwButton=MakeDockBtn("",false);
            var icon=new System.Windows.Shapes.Path{Data=Geometry.Parse("M7,1 A6,6 0 1 0 7,13 Z M7,1 A6,6 0 0 1 7,13 A6,6 0 0 0 7,1 Z"),
                Width=14,Height=14,StrokeThickness=1.2,Margin=new Thickness(0,0,5,0)};
            icon.SetBinding(System.Windows.Shapes.Shape.StrokeProperty,new System.Windows.Data.Binding("Foreground"){Source=_bwButton});
            icon.SetBinding(System.Windows.Shapes.Shape.FillProperty,new System.Windows.Data.Binding("Foreground"){Source=_bwButton});
            var label=new StackPanel{Orientation=Orientation.Horizontal};
            label.Children.Add(icon);label.Children.Add(new TextBlock{Text="黑白蒙版"});
            _bwButton.Content=label;
            AttachTip(_bwButton,"暗灰表示几何范围，白色表示实际命中强度。按住 M 查看精确百分比。","bottom");
            _bwButton.Click+=(s,e)=>{
                if(_bwMask)CloseMaskPreview();
                else{
                    EndNative(false);EndSoftPreview();SetViewMode(0);
                    _bwMask=true;_bwAll=false;HighlightSegment(_bwScope,_bwAll?1:0);
                    if(ZonePage)RequestLiveMask();else PaintStarMask();
                }
                UpdateImageVisibility();
            };
            right.Children.Add(_bwButton);
            _bwScope=SegmentedRow(right,new[]{"当前点","全部合成"},i=>{_bwAll=i==1;if(ZonePage)RequestLiveMask();else PaintStarMask();});
            _bwScope.Width=145;_bwScope.Margin=new Thickness(4,0,4,0);
        }
        private void RefreshMaskTools(bool show)
        {
            bool enabled=show&&(!ZonePage||!LegacyMasks)&&ActiveMasks!=null&&ActiveMasks.Count!=0;
            if((_bwMask&&!enabled)||(_zoneSolo&&(!ZoneView||ActiveUPoint()==null)))CloseMaskPreview();
            bool optics=show&&(_params.step==3||PhotoMode);
            _canvasTools.Visibility=ShowIf(enabled||optics);
            _softTools.Visibility=ShowIf(optics);
            _bwButton.Visibility=ShowIf(enabled);
            _bwScope.Visibility=ShowIf(_bwMask);
            _liveSoftSwitch.IsEnabled=!_bwMask;
            StyleSegmentBtn(_bwButton,_bwMask);
        }
        private bool IsMaskAdjustment(FrameworkElement owner)
        {
            if(!MaskIsVisible||owner==null)return false;
            if(_upointEditor!=null&&_upointEditor.IsAncestorOf(owner))return true;
            if(ZoneView)foreach(string k in MaskLevels)if(_knobs.ContainsKey(k)&&_knobs[k]==owner)return true;
            return false;
        }
        private void CloseMaskPreview()
        {
            _bwMask=_bwAll=_zoneSolo=false;
            _maskEpoch++;_maskPending=false;_maskTarget=null;
            _maskImage.Visibility=Visibility.Collapsed;_maskImage.Source=null;
            _gray=null;_grayBytes=_denyBytes=null;
            StyleChipBtn(_soloBtn,false);
        }
        private void EndMaskGesture(bool keepUntilFrame=false)
        {
            _maskEpoch++;_maskPending=false;
            if(!keepUntilFrame&&ZoneView&&!_zoneSolo)CloseMaskPreview();
        }
        private void MaskFrameAccepted()
        {
            if(_bwMask){if(ZonePage)_maskPending=true;else PaintStarMask();}
            else if(ZoneView&&!_zoneSolo)CloseMaskPreview();
            if(_zoneSolo)_maskPending=true;
        }
        private void SyncMaskVisibility()
        {
            if(_gray!=null)
                _maskImage.Visibility=ShowIf(MaskIsVisible&&!_showStarHits&&!_holdBefore&&_viewMode==0);
            if(!(_bwMask||_zoneSolo))return;
            var m=ActiveUPoint();
            if(m==null||_maskTarget==m.id)return;
            _maskTarget=m.id;
            if(_zoneSolo||ZonePage)RequestLiveMask();else QueueGeometry();
        }
        // Bound the image plane even for square panoramas. Same pixel dimensions
        // as the worker output, stretched by the existing image transform.
        private int PreviewEdge()
        {
            double big=Math.Max(_source.Width,_source.Height),small=Math.Min(_source.Width,_source.Height);
            return Math.Min(1280,(int)Math.Sqrt(500000*big/small));
        }
        private void EnsureGray(int w,int h)
        {
            if(w<=0||h<=0||w>1280||h>1280||w*h>502000)throw new InvalidDataException("预览蒙版尺寸无效。");
            if(_gray!=null&&_gray.PixelWidth==w&&_gray.PixelHeight==h)return;
            _grayBytes=new byte[w*h];
            _gray=new WriteableBitmap(w,h,96,96,PixelFormats.Gray8,null);
            _maskImage.Source=_gray;
            _maskImage.Width=_afterBmp.PixelWidth;_maskImage.Height=_afterBmp.PixelHeight;
            _maskImage.RenderTransform=_imgAfter.RenderTransform;
        }
        private void DisplayGray()
        {
            _gray.WritePixels(new Int32Rect(0,0,_gray.PixelWidth,_gray.PixelHeight),_grayBytes,_gray.PixelWidth,0);
            SyncMaskVisibility();
        }
        private void QueueGeometry()
        {
            if(_drawingQueued)return;
            _drawingQueued=true;
            Dispatcher.BeginInvoke(DispatcherPriority.Render,new Action(()=>{_drawingQueued=false;PaintStarMask();}));
        }
        private void RequestLiveMask()
        {
            if(!MaskIsVisible||_source==null||_afterBmp==null||_isBusyIo)return;
            if(_bwMask&&!ZonePage)QueueGeometry();
            _maskPending=true;
            ResumeMaskPreview();
        }
        private void ResumeMaskPreview()
        {
            if(_maskPending&&MaskIsVisible&&!_liveInFlight&&!_isRendering&&!_isBusyIo&&_source!=null)
                _liveTask=RunLiveMaskLoopAsync();
        }
        private Dictionary<string,object> MaskCommand()
        {
            if(_bwMask&&!ZonePage)return new Dictionary<string,object>{{"cmd","liveHits"},{"settings",WorkerSettings(_params)}};
            var d=_params.detail;
            var cmd=new Dictionary<string,object>{{"cmd","liveMask"},{"sky",d["sky"]},{"skyBase",d["skyBase"]},
                {"zoneMasks",LegacyMasks||_bwMask||_zoneSolo?ZoneSettings(_params):null},{"scope",_bwMask||(_zoneSolo&&!LegacyMasks)},{"solo",_zoneSolo||(_bwMask&&!_bwAll)},{"activeId",_upointActiveId},{"maxDim",PreviewEdge()}};
            foreach(string k in MaskLevels)cmd[k]=d[k];
            return cmd;
        }
        private async Task RunLiveMaskLoopAsync()
        {
            _liveInFlight=true;
            string dir=_jobDir;
            try{
                while(_maskPending&&MaskIsVisible&&!_isRendering){
                    _maskPending=false;
                    int epoch=_maskEpoch;
                    var reply=await _worker.SendAsync(MaskCommand());
                    if(dir!=_jobDir||epoch!=_maskEpoch||_isRendering||!MaskIsVisible)continue;
                    if(_bwMask&&!ZonePage){
                        ReadPicker(dir);
                        ReadRange(reply,dir,true);
                        if(_showStarHits)ShowStarMarks();
                        QueueGeometry();
                    }else{
                        EnsureGray(Convert.ToInt32(reply["outW"]),Convert.ToInt32(reply["outH"]));
                        using(var file=File.OpenRead(System.IO.Path.Combine(dir,"live-mask.gray"))){
                            int offset=0;
                            while(offset<_grayBytes.Length){
                                int n=file.Read(_grayBytes,offset,_grayBytes.Length-offset);
                                if(n==0)throw new EndOfStreamException();
                                offset+=n;
                            }
                        }
                        DisplayGray();
                    }
                }
            }catch(Exception ex){
                if(dir==_jobDir&&MaskIsVisible&&!_isRendering)_lblStatus.Text="实时蒙版暂不可用，松手后更新。"+ex.Message;
            }finally{
                if(dir==_jobDir){
                    _liveInFlight=false;
                    if(_dragOwner==null&&!_draggingUPoint)UpdateActionButtons();
                }
            }
        }

        private void PaintStarMask()
        {
            if(ZonePage||!_bwMask||_source==null||_afterBmp==null||ActiveMasks==null)return;
            var active=ActiveUPoint();
            if(active==null)return;
            double scale=Math.Min(1,PreviewEdge()/(double)Math.Max(_source.Width,_source.Height));
            int w=Math.Max(1,(int)Math.Round(_source.Width*scale)),h=Math.Max(1,(int)Math.Round(_source.Height*scale));
            EnsureGray(w,h);
            var controls=ActiveMasks;
            bool onlyNegative=_bwAll?!controls.Any(m=>m.on&&m.polarity!="exclude"):active.on&&active.polarity=="exclude";
            if(onlyNegative)for(int i=0;i<_grayBytes.Length;i++)_grayBytes[i]=35;
            else Array.Clear(_grayBytes,0,_grayBytes.Length);
            // Intersect once with the union of feathered exclusions.
            bool subtract=false;
            foreach(var m in controls){
                if(!m.on||m.op<=0||(!_bwAll&&m!=active))continue;
                if(m.polarity!="exclude"){PaintGeometry(m,w,h,_grayBytes,72);continue;}
                if(!subtract){
                    if(_denyBytes==null||_denyBytes.Length!=w*h)_denyBytes=new byte[w*h];
                    else Array.Clear(_denyBytes,0,_denyBytes.Length);
                    subtract=true;
                }
                PaintGeometry(m,w,h,_denyBytes,255);
            }
            if(subtract)for(int i=0;i<_grayBytes.Length;i++)_grayBytes[i]=(byte)((_grayBytes[i]*(255-_denyBytes[i])+127)/255);
            if(_bwAll&&onlyNegative&&!LegacyMasks)DrawHitRow("",w,h,scale,0);
            foreach(var m in controls){
                if(!m.on||(!_bwAll&&m!=active)||(_bwAll&&m.polarity=="exclude"))continue;
                DrawHitRow(m.id,w,h,scale,m.size);
            }
            DisplayGray();
        }
        private void DrawHitRow(string id,int w,int h,double scale,int size)
        {
            float[] stars;
            if(!_marks.TryGetValue(id,out stars))return;
            bool legacy=LegacyMasks;
            double support=BoostPage?_params.detail["radius"]*.155:Math.Max(1,(legacy?size:_params.detail["size"])*.021);
            for(int i=0;i<stars.Length;i+=5){
                double weight=stars[i+3];
                if(_bwAll&&!BoostPage&&legacy)weight*=ExclusionAt(stars[i],stars[i+1]);
                int x=(int)((stars[i]+.5)*w/_source.Width),y=(int)((stars[i+1]+.5)*h/_source.Height);
                StampHit(w,h,x,y,Math.Max(1.15,stars[i+2]*scale*support*.5),weight);
            }
        }
        private double ExclusionAt(double x,double y)
        {
            double deny=0;
            foreach(var m in ActiveMasks){
                float[] a;
                if(!m.on||m.polarity!="exclude"||!_marks.TryGetValue(m.id,out a))continue;
                int lo=0,hi=a.Length/5;
                while(lo<hi){
                    int mid=(lo+hi)/2,p=mid*5;
                    if(a[p]==x&&a[p+1]==y){deny=Math.Max(deny,a[p+3]);break;}
                    if(a[p]<x||(a[p]==x&&a[p+1]<y))lo=mid+1;else hi=mid;
                }
            }
            return 1-deny;
        }
        private void StampHit(int w,int h,int x,int y,double radius,double weight)
        {
            double peak=Math.Round(255*UClamp(weight,0,1));
            if(peak<=0)return;
            int pad=(int)Math.Ceiling(3*radius);
            double fall=-.5/(radius*radius);
            for(int j=Math.Max(0,y-pad);j<=Math.Min(h-1,y+pad);j++)
                for(int i=Math.Max(0,x-pad);i<=Math.Min(w-1,x+pad);i++){
                    int offset=j*w+i;
                    int v=(int)(peak*Math.Exp(fall*((i-x)*(i-x)+(j-y)*(j-y)))+.5);
                    if(v>_grayBytes[offset])_grayBytes[offset]=(byte)v;
                }
        }
        private void PaintGeometry(LocalMask m,int w,int h,byte[] target,int peak)
        {
            double dx=(double)_source.Width/w,dy=(double)_source.Height/h;
            double unit=Math.Min(_source.Width,_source.Height),cx=m.cx*_source.Width,cy=m.cy*_source.Height;
            double cos=Math.Cos(m.angle),sin=Math.Sin(m.angle),rx=Math.Max(1,unit*m.rx),ry=Math.Max(1,unit*m.ry);
            double gap=Math.Max(1,m.gap*unit),inner=1-m.df*.01,op=m.op*.01;
            bool line=m.kind=="line";
            double ex=Math.Abs(rx*cos)+Math.Abs(ry*sin),ey=Math.Abs(rx*sin)+Math.Abs(ry*cos);
            int x0=line?0:Math.Max(0,(int)((cx-ex)/dx)),x1=line?w:Math.Min(w,(int)Math.Ceiling((cx+ex)/dx));
            int y0=line?0:Math.Max(0,(int)((cy-ey)/dy)),y1=line?h:Math.Min(h,(int)Math.Ceiling((cy+ey)/dy));
            for(int j=y0;j<y1;j++){
                double y=(j+.5)*dy-cy;
                for(int i=x0;i<x1;i++){
                    double x=(i+.5)*dx-cx,v=-x*sin+y*cos,t;
                    if(line){t=1+v/gap;if(t<=0)continue;if(t>1)t=1;}
                    else{
                        double ax=(x*cos+y*sin)/rx,ay=v/ry,q=ax*ax+ay*ay;
                        if(q>=1)continue;
                        t=q<=inner*inner?1:(1-Math.Sqrt(q))/(1-inner);
                    }
                    double value=op*t*t*(3-2*t);
                    int p=j*w+i;
                    if(peak*value>target[p])target[p]=(byte)(peak*value+.5);
                }
            }
        }
    }
}
