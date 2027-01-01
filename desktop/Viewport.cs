// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
using System;
using System.Collections.Generic;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace StarSoftDesktop
{
    public partial class MainWindow
    {
        private SquishSwitchControl _liveSoftSwitch;
        private bool _liveSoftEnabled, _nativeShown, _nativePending, _softPreview;
        private Button _inspectButton, _canvasPoint, _canvasLine;
        private Border _canvasAdd, _canvasTools, _nativePair;
        private Image _referenceSample, _resultSample;
        private double _savedZoom, _savedX, _savedY;
        private int _softToken, _savedMode;

        private Border ViewportBar(StackPanel stack,HorizontalAlignment align)
        {
            var b=new Border{
                HorizontalAlignment=align,VerticalAlignment=VerticalAlignment.Top,
                CornerRadius=new CornerRadius(10), Background=BrOverlay, BorderBrush=BrLine,
                BorderThickness=new Thickness(1), Padding=new Thickness(4),
                Margin=new Thickness(14),Child=stack,Visibility=Visibility.Collapsed
            };
            _viewportHost.Children.Add(b);
            return b;
        }
        private void BuildViewportTools()
        {
            var left=new StackPanel{Orientation=Orientation.Horizontal};
            _canvasAdd=ViewportBar(left,HorizontalAlignment.Left);
            _canvasPoint=MakeDockBtn("＋  控制点",false);
            _canvasLine=MakeDockBtn("＋  控制线",false);
            _canvasPoint.Click+=(s,e)=>ToggleUPointAddMode("point");
            _canvasLine.Click+=(s,e)=>ToggleUPointAddMode("line");
            left.Children.Add(_canvasPoint);
            left.Children.Add(_canvasLine);
            AttachTip(_canvasAdd,"点击添加，Alt 点击减去。每个滤镜最多 32 个子蒙版。按 H 隐藏轮廓，步骤 2、3 可按住 M 查看命中星点。","bottom");
            var right=new StackPanel{Orientation=Orientation.Horizontal};
            _canvasTools=ViewportBar(right,HorizontalAlignment.Right);
            BuildMaskTools(right);
            var softTools=_softTools=new StackPanel{Orientation=Orientation.Horizontal};
            right.Children.Add(softTools);
            right=softTools;
            _inspectButton=MakeDockBtn("原像素核查",false);
            _inspectButton.Click+=(s,e)=>InspectNative();
            AttachTip(_inspectButton,"以当前控制点或视口中心为准，重算原像素并对比全局与局部。再次点击或按 Esc 返回。","bottom");
            right.Children.Add(_inspectButton);
            right.Children.Add(new TextBlock{Text="局部优先",VerticalAlignment=VerticalAlignment.Center,Foreground=BrMuted,
                FontSize=11.5,Margin=new Thickness(7,0,7,0)});
            _liveSoftSwitch=MakeSquishToggle();
            _liveSoftSwitch.Margin=new Thickness(0,0,7,0);
            _liveSoftSwitch.VerticalAlignment=VerticalAlignment.Center;
            _liveSoftSwitch.Toggled+=v=>{_liveSoftEnabled=v;if(!v)EndSoftPreview();};
            AttachTip(_liveSoftSwitch,"拖动时自动预览。开启后优先刷新控制点附近，关闭时覆盖整个可见画面。","bottom");
            right.Children.Add(_liveSoftSwitch);
            var samples=new StackPanel{Orientation=Orientation.Horizontal,IsHitTestVisible=false};
            _nativePair=ViewportBar(samples,HorizontalAlignment.Right);
            _nativePair.IsHitTestVisible=false;
            _nativePair.VerticalAlignment=VerticalAlignment.Bottom;
            _nativePair.Margin=new Thickness(14,0,14,65);
            _referenceSample=AddSample(samples,"全局");
            _resultSample=AddSample(samples,"当前结果");
            RefreshViewportTools();
        }
        private Image AddSample(StackPanel host,string text)
        {
            var card=new StackPanel{Margin=new Thickness(3)};
            var im=new Image{Width=132,Height=96,Stretch=Stretch.Uniform};
            card.Children.Add(im);
            card.Children.Add(new TextBlock{Text=text,FontSize=11.5,Margin=new Thickness(0,4,0,0),
                HorizontalAlignment=HorizontalAlignment.Center,Foreground=BrPorcelain});
            host.Children.Add(card);return im;
        }
        private void RefreshViewportTools()
        {
            if(_canvasTools==null)return;
            bool show=IsUPointModeActive();
            _canvasAdd.Visibility=ShowIf(show);
            RefreshMaskTools(show);
            _canvasAdd.IsEnabled=!_isBusyIo;
            _canvasPoint.IsEnabled=_btnAddPoint.IsEnabled;
            _canvasLine.IsEnabled=_btnAddLine.IsEnabled;
            _inspectButton.IsEnabled=CanExport||_nativeShown||_nativePending;
            _inspectButton.Content=_nativePending?"核查中…":_nativeShown?"返回全图":"原像素核查";
        }
        private int[] NativeRect(bool focus)
        {
            int[] v=GetVisibleNativeRect();
            var m=ActiveUPoint();
            double cx=v[0]+v[2]*.5,cy=v[1]+v[3]*.5;
            if(m!=null){
                double x=m.cx*_source.Width,y=m.cy*_source.Height;
                if(focus||(x>=v[0]&&x<v[0]+v[2]&&y>=v[1]&&y<v[1]+v[3])){cx=x;cy=y;}
            }
            if(focus){
                _zoom=_divisor;
                _panX=Math.Round(_viewportHost.ActualWidth*.5-cx);
                _panY=Math.Round((_viewportHost.ActualHeight-38)*.5-cy);
                ApplyTransform();
                v=GetVisibleNativeRect();
            }
            int w=Math.Min(v[2],focus?1280:768),h=Math.Min(v[3],focus?900:576);
            int x0=Math.Max(v[0],Math.Min(v[0]+v[2]-w,(int)Math.Round(cx-w*.5)));
            int y0=Math.Max(v[1],Math.Min(v[1]+v[3]-h,(int)Math.Round(cy-h*.5)));
            return new[]{x0,y0,w,h};
        }
        private void InspectNative()
        {
            if(_nativeShown||_nativePending){EndNative(true);return;}
            if(!CanExport||(!PhotoMode&&_params.step!=3)||!IsUPointModeActive())return;
            CloseMaskPreview();
            _savedZoom=_zoom;_savedX=_panX;_savedY=_panY;_savedMode=_viewMode;
            SetViewMode(0);
            _nativePending=true;
            _liveTask=RunSoftView(true);
        }
        private void EndNative(bool restore)
        {
            if(!_nativeShown&&!_nativePending)return;
            _nativeShown=_nativePending=false;
            _softToken++;
            HideLiveCurve();
            _nativePair.Visibility=Visibility.Collapsed;
            _resultSample.Source=_referenceSample.Source=null;
            if(restore&&_afterBmp!=null){
                _zoom=_savedZoom;_panX=_savedX;_panY=_savedY;
                SetViewMode(_savedMode);ApplyTransform();
            }
            RefreshViewportTools();
        }
        private bool SoftDrag
        {
            get{
                return !MaskIsVisible&&(_draggingUPoint||_dragOwner!=null)&&
                    _source!=null&&_afterBmp!=null&&!_isBusyIo&&!_isRendering&&!_holdBefore;
            }
        }
        private void RequestSoftPreview()
        {
            if(!SoftDrag)return;
            // Invalidate on gesture end only. Otherwise a continuous drag would discard every frame.
            if(_liveInFlight){_livePending=true;return;}
            _liveTask=RunSoftView(false);
        }
        private void EndSoftPreview(bool keepUntilFrame=false)
        {
            _softToken++;
            _livePending=false;
            if(_softPreview&&!keepUntilFrame){
                _softPreview=false;HideLiveCurve();
            }
        }
        private void SetLivePixels(int[] rect,byte[] buf,int width,int height)
        {
            _liveX=rect[0];_liveY=rect[1];_liveW=rect[2];_liveH=rect[3];
            if(_liveBmp==null||_liveBmp.PixelWidth!=width||_liveBmp.PixelHeight!=height){
                _liveBmp=MakeRgb24Bitmap(width,height,buf);
                _imgLive.Source=_liveBmp;
            }else _liveBmp.WritePixels(new Int32Rect(0,0,width,height),buf,width*3,0);
            _imgLive.Visibility=Visibility.Visible;
            ApplyLiveTransform();
        }
        private Int32Rect CenterSample(int[] rect)
        {
            var m=ActiveUPoint();
            double cx=m==null?rect[2]*.5:m.cx*_source.Width-rect[0];
            double cy=m==null?rect[3]*.5:m.cy*_source.Height-rect[1];
            int w=Math.Min(rect[2],264),h=Math.Min(rect[3],192);
            return new Int32Rect(Math.Max(0,Math.Min(rect[2]-w,(int)cx-w/2)),
                Math.Max(0,Math.Min(rect[3]-h,(int)cy-h/2)),w,h);
        }
        private async Task RunSoftView(bool inspect)
        {
            var source=_source;
            var dir=_jobDir;
            _liveInFlight=true;
            UpdateActionButtons();
            try{
                do{
                    _livePending=false;
                    int token=_softToken;
                    if(_isRendering||_source!=source||(inspect?!_nativePending:!SoftDrag))break;
                    bool local=_liveSoftEnabled&&_params.manual&&(_params.step==3||PhotoMode);
                    var rect=inspect||local?NativeRect(inspect):GetVisibleNativeRect();
                    var req=new Dictionary<string,object>{{"cmd",inspect?"inspect":"draft"},{"rect",rect},{"compare",inspect},{"raw",false}};
                    if(!inspect)req["settings"]=WorkerSettings(_params.Clone());
                    var reply=await _worker.SendAsync(req);
                    int width=Convert.ToInt32(reply["outW"]),height=Convert.ToInt32(reply["outH"]);
                    if(!inspect)rect=new[]{Convert.ToInt32(reply["x"]),Convert.ToInt32(reply["y"]),Convert.ToInt32(reply["w"]),Convert.ToInt32(reply["h"])};
                    if(token!=_softToken||_source!=source||_isRendering)continue;
                    byte[] before=null;
                    var after=await Task.Run(()=>{
                        if(inspect)before=Colors.DisplaySize(dir,"reference.rgb",source,rect[2],rect[3]);
                        return Colors.DisplaySize(dir,inspect?"inspect.rgb":"live.rgb",source,width,height);
                    });
                    if(token!=_softToken||_source!=source||_isRendering)continue;
                    if(!inspect){
                        if(!SoftDrag)break;
                        ReadRange(reply,dir,true);
                        _softPreview=true;
                        if(_viewMode!=2)_imgBefore.Visibility=Visibility.Collapsed;
                        _imgAfter.Visibility=Visibility.Visible;
                        _dragHint.Text=RangeAdjusting?RangeDragHint:local?"局部预览  ·  松开精算":"实时预览  ·  松开精算";
                    }
                    SetLivePixels(rect,after,width,height);
                    if(inspect){
                        _nativeShown=true;_nativePending=false;
                        var roi=CenterSample(rect);
                        _referenceSample.Source=new CroppedBitmap(MakeRgb24Bitmap(rect[2],rect[3],before),roi);
                        _resultSample.Source=new CroppedBitmap(_liveBmp,roi);
                        _nativePair.Visibility=Visibility.Visible;
                    }
                }while(_livePending&&!inspect);
            }catch(Exception ex){
                if(_source==source&&!_isRendering){
                    if(inspect)EndNative(true);
                    _lblStatus.Text="局部预览暂不可用 · "+ex.Message;
                    System.Diagnostics.Trace.WriteLine(ex);
                }
            }finally{
                if(_source==source){
                    _liveInFlight=false;
                    bool next=_livePending&&SoftDrag;
                    _livePending=false;
                    UpdateActionButtons();
                    if(MaskIsVisible)ResumeMaskPreview();else if(next)RequestSoftPreview();
                }
            }
        }
    }
}
