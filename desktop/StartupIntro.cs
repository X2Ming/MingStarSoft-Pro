// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
using System;
using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Media.Media3D;
using System.Windows.Shapes;

namespace StarSoftDesktop
{
    public partial class MainWindow
    {
        private Image _welcomeIcon;
        private StackPanel _welcomeCopy;
        private StartupIntro _intro;

        private static bool AllowIntro()
        {
            return SystemParameters.ClientAreaAnimation && !SystemParameters.HighContrast &&
                   !SystemParameters.IsRemoteSession && !AppPaths.PreferLowMemory &&
                   Environment.GetEnvironmentVariable("STARSOFT_LOW_MEMORY") != "1" &&
                   (RenderCapability.Tier >> 16) >= 2 && Environment.ProcessorCount >= 4;
        }

        // PS reads start on ContentRendered. The intro never owns or delays that request.
        private void StartIntro(bool fromPhotoshop=false)
        {
            if (_welcomeIcon == null || !AllowIntro() || _intro != null) return;
            _intro = new StartupIntro(MakeBrandIconImage(_welcomeIcon.Width), _welcomeIcon, _welcomeCopy, fromPhotoshop);
            if (fromPhotoshop) Panel.SetZIndex(_intro,30);
            _viewportHost.Children.Insert(_viewportHost.Children.IndexOf(_emptyHint), _intro);
            _loading.Opacity=0;
            _loading.IsHitTestVisible=false;
            PreviewKeyDown += IntroKey;
            PreviewMouseDown += IntroMouse;
            Closed += EndIntro;
            _intro.Unloaded += EndIntro;
            CompositionTarget.Rendering += IntroFrame;
        }

        private void IntroFrame(object sender, EventArgs e)
        {
            if (_intro == null || !_intro.IsLoaded) return;
            if (_sheet!=null) _intro.Skip();
            if (!_intro.IsVisible || WindowState == WindowState.Minimized || !_intro.Advance())
                StopIntro();
            else if (_loading.IsVisible) _loading.Opacity=1-_intro.Opacity;
        }

        private void IntroKey(object sender, KeyEventArgs e)
        {
            _intro.Skip();
            if (e.Key == Key.Escape) e.Handled = true;
        }

        private void IntroMouse(object sender, MouseButtonEventArgs e)
        {
            // A PS preview may already be ready underneath. Don't pan it on a skip.
            if (_intro.FromPhotoshop && _viewportHost.IsMouseOver) e.Handled=true;
            _intro.Skip();
        }
        private void EndIntro(object sender, EventArgs e) { StopIntro(); }
        private void StopIntro()
        {
            if (_intro == null) return;
            CompositionTarget.Rendering -= IntroFrame;
            PreviewKeyDown -= IntroKey;
            PreviewMouseDown -= IntroMouse;
            Closed -= EndIntro;
            _intro.Unloaded -= EndIntro;
            _welcomeIcon.ClearValue(OpacityProperty);
            _welcomeCopy.ClearValue(OpacityProperty);
            _loading.ClearValue(OpacityProperty);
            _loading.ClearValue(IsHitTestVisibleProperty);
            _viewportHost.Children.Remove(_intro);
            _intro = null;
        }
    }

    // Native, silent adaptation of the four-turn studio shot. All coordinates are
    // device-independent. The final pose matches the 54 DIP welcome icon.
    internal sealed class StartupIntro : Grid
    {
        private const double DockStart = 3.04, DockEnd = 5.0;
        private const double InkStart = 2.0, InkEnd = 3.22;
        private const double SkipDuration = .30;
        internal readonly bool FromPhotoshop;
        private readonly Image icon, anchor;
        private readonly Grid stage = new Grid();
        private readonly StackPanel copy;
        private readonly Stopwatch clock = new Stopwatch();
        private readonly Stopwatch skipClock = new Stopwatch();
        private double poseTime, skipFrom, skipYaw;
        private GeometryModel3D body;
        private MeshGeometry3D starShape;
        private MeshGeometry3D liquidMesh;
        private Point3D[] droplet;
        private readonly ScaleTransform3D depth = new ScaleTransform3D();
        private readonly ScaleTransform iconScale = new ScaleTransform();
        private readonly ScaleTransform paperScale = new ScaleTransform();
        private readonly TranslateTransform paperPosition = new TranslateTransform();
        private double paperPhase=-1;
        private readonly Path paper = new Path {
            Stretch=Stretch.None,
            Fill=new RadialGradientBrush(Color.FromRgb(254,254,253),Color.FromRgb(243,242,240)),
            RenderTransformOrigin=new Point(.5,.5)
        };
        private readonly SolidColorBrush gleam = new SolidColorBrush(Color.FromRgb(74,74,72));
        private readonly SolidColorBrush eyeColor = new SolidColorBrush(Color.FromRgb(27,27,29));
        private readonly TranslateTransform3D face = new TranslateTransform3D();
        private readonly InkSurface inkSurface;
        private readonly ScaleTransform zoom = new ScaleTransform();
        private readonly TranslateTransform drift = new TranslateTransform();
        private readonly AxisAngleRotation3D yaw = new AxisAngleRotation3D(new Vector3D(0,1,0), 0);
        private readonly AxisAngleRotation3D roll = new AxisAngleRotation3D(new Vector3D(0,0,1), 0);
        private readonly RotateTransform orbit = new RotateTransform();
        private readonly Grid studio = new Grid { Width=1000, Height=820, IsHitTestVisible=false };
        private readonly Canvas sparks = new Canvas { Width=1000, Height=820 };
        private readonly Ellipse floorShadow = new Ellipse { Width=646, Height=73,
            RenderTransform=new TranslateTransform(-118,311) };
        private readonly StackPanel title=new StackPanel { Orientation=Orientation.Horizontal,
            HorizontalAlignment=HorizontalAlignment.Left, VerticalAlignment=VerticalAlignment.Top, Margin=new Thickness(32,26,0,0) };
        private double previous;
        private int slowFrames;

        internal StartupIntro(Image mark, Image target, StackPanel instructions, bool fromPhotoshop)
        {
            icon=mark; anchor=target; copy=instructions; FromPhotoshop=fromPhotoshop;
            inkSurface=new InkSurface((BitmapSource)mark.Source);
            IsHitTestVisible=false;
            Children.Add(stage);
            stage.Background=new RadialGradientBrush(Color.FromRgb(43,43,48),Color.FromRgb(9,9,11)) {
                Center=new Point(.50,.33), GradientOrigin=new Point(.55,.30), RadiusX=.56, RadiusY=.64 };
            var ink=new SolidColorBrush(Color.FromRgb(243,243,241));
            title.Children.Add(new TextBlock { Text="MingStarSoft", FontFamily=new FontFamily("Segoe UI"),
                FontSize=31, Foreground=ink, FontWeight=FontWeights.Medium });
            title.Children.Add(new Border { BorderBrush=ink, BorderThickness=new Thickness(1),
                CornerRadius=new CornerRadius(4), Margin=new Thickness(7,6,0,0), Padding=new Thickness(4,0,4,1),
                VerticalAlignment=VerticalAlignment.Top, Child=new TextBlock { Text="Pro", FontSize=11, Foreground=ink } });
            stage.Children.Add(title);
            stage.Children.Add(new TextBlock { Text="点击跳过   Esc", FontSize=12, Foreground=ink, Opacity=.72,
                HorizontalAlignment=HorizontalAlignment.Right,VerticalAlignment=VerticalAlignment.Top,Margin=new Thickness(0,36,32,0) });

            var mount=new Canvas();
            // The tile grows behind the solid model. Its pivot tracks the real icon.
            // Leave room for the leading wave before it settles to icon size.
            paper.Width=paper.Height=1.5*icon.Width;
            Canvas.SetLeft(paper,-.25*icon.Width);
            Canvas.SetTop(paper,-.25*icon.Width);
            var paperTransform=new TransformGroup();
            paperTransform.Children.Add(paperScale);
            paperTransform.Children.Add(paperPosition);
            paper.RenderTransform=paperTransform;
            paper.Opacity=0;
            mount.Children.Add(paper);
            var placement=new TransformGroup();
            placement.Children.Add(zoom); placement.Children.Add(drift);
            studio.RenderTransform=placement;
            mount.Children.Add(studio); stage.Children.Add(mount);
            floorShadow.Fill=new RadialGradientBrush(Color.FromArgb(190,0,0,0), Color.FromArgb(0,0,0,0));
            studio.Children.Add(floorShadow);
            sparks.RenderTransformOrigin=new Point(.5,.5);
            sparks.RenderTransform=orbit;
            AddSpark(-252,-156,18); AddSpark(207,-192,28); AddSpark(207,217,23); AddSpark(-250,223,12);
            AddSpark(-167,-224,8,true); AddSpark(310,-14,6,true); AddSpark(132,284,9,true);
            studio.Children.Add(sparks);
            studio.Children.Add(BuildStar());
            // Keep the moving mark independent of the empty-state layout. Photoshop
            // collapses that layout as soon as the first source starts loading.
            var markTransform=new TransformGroup();
            markTransform.Children.Add(iconScale);
            markTransform.Children.Add(paperPosition);
            icon.RenderTransformOrigin=new Point(.5,.5);
            icon.RenderTransform=markTransform;
            icon.Opacity=anchor.Opacity=copy.Opacity=0;
            var foreground=new Canvas();
            foreground.Children.Add(icon);
            Children.Add(foreground);
        }

        private void AddSpark(double x,double y,double size,bool round=false)
        {
            Shape s=round ? (Shape)new Ellipse() : new Path {
                Data=Geometry.Parse("M 0,-1 C .22,-1 .13,-.44 .44,-.28 C .65,-.16 1,-.16 1,0 C 1,.22 .44,.13 .28,.44 C .16,.65 .16,1 0,1 C -.22,1 -.13,.44 -.44,.28 C -.65,.16 -1,.16 -1,0 C -1,-.22 -.44,-.13 -.28,-.44 C -.16,-.65 -.16,-1 0,-1 Z"),
                Stretch=Stretch.Fill };
            s.Width=s.Height=2*size;
            s.Fill=new RadialGradientBrush(Color.FromRgb(255,255,252),Color.FromRgb(136,136,142)){
                GradientOrigin=new Point(.72,.29) };
            Canvas.SetLeft(s,500+x-size);Canvas.SetTop(s,410+y-size);
            sparks.Children.Add(s);
        }

        private Viewport3D BuildStar()
        {
            var scene=new Model3DGroup();
            scene.Children.Add(new AmbientLight(Color.FromRgb(96,96,101)));
            scene.Children.Add(new DirectionalLight(Color.FromRgb(195,195,192),new Vector3D(-.9,-1,-.78)));
            scene.Children.Add(new DirectionalLight(Color.FromRgb(95,95,101),new Vector3D(1,.48,-.18)));
            var star=new Model3DGroup();
            var pearl=new MaterialGroup();
            pearl.Children.Add(new DiffuseMaterial(new ImageBrush(inkSurface.Map)));
            pearl.Children.Add(new SpecularMaterial(gleam,18));
            starShape=Surface(false);
            body=new GeometryModel3D(starShape,pearl);
            star.Children.Add(body);
            var ball=Surface(true);
            var graphite=new MaterialGroup();
            graphite.Children.Add(new DiffuseMaterial(eyeColor));
            graphite.Children.Add(new SpecularMaterial(new SolidColorBrush(Color.FromRgb(84,84,87)),30));
            foreach (int sign in new[]{-1,1}) {
                var tr=new Transform3DGroup();
                tr.Children.Add(new ScaleTransform3D(18,27,11));
                tr.Children.Add(new TranslateTransform3D(sign*39,25,111));
                tr.Children.Add(face);
                star.Children.Add(new GeometryModel3D(ball,graphite) { Transform=tr });
            }
            var spin=new Transform3DGroup();
            spin.Children.Add(depth);
            spin.Children.Add(new RotateTransform3D(yaw));
            spin.Children.Add(new RotateTransform3D(roll));
            star.Transform=spin;
            scene.Children.Add(star);
            var view=new Viewport3D { Camera=new OrthographicCamera(new Point3D(0,0,1000),
                new Vector3D(0,0,-1),new Vector3D(0,1,0),1000) };
            view.Children.Add(new ModelVisual3D { Content=scene });
            return view;
        }

        // Revolve the rounded four-point outline into the domed front and back.
        private static MeshGeometry3D Surface(bool sphere)
        {
            int n=sphere?32:112, m=sphere?16:44;
            var mesh=new MeshGeometry3D();
            for(int i=0;i<n;i++) {
                int oct=i*8/n;
                double k=(double)i*8/n-oct;
                if(oct%2!=0) k=1-k;
                double j=1-k, x=162*j*j*k+135*j*k*k+99*k*k*k,
                    y=252*j*j*j+756*j*j*k+459*j*k*k+99*k*k*k;
                if(oct%4==1 || oct%4==2){double tmp=x;x=y;y=tmp;}
                if(oct>=4)x=-x;
                if(oct>=2 && oct<6)y=-y;
                double angle=2*Math.PI*i/n, r=sphere?1:133;
                for(int h=0;h<=m;h++) {
                    double phi=Math.PI*((double)h/m-.5),z=Math.Sin(phi),c=Math.Cos(phi);
                    double f=sphere?1:z*z*(1.65-.65*z*z);
                    var p=new Point3D(c*(x*(1-f)+r*Math.Sin(angle)*f),
                        c*(y*(1-f)+r*Math.Cos(angle)*f),z*(sphere?1:118));
                    mesh.Positions.Add(p);
                    if(!sphere)mesh.TextureCoordinates.Add(new Point(.5+p.X/504,.5-p.Y/504));
                    if(h==m)continue;
                    int a=i*(m+1)+h, b=((i+1)%n)*(m+1)+h;
                    mesh.TriangleIndices.Add(a); mesh.TriangleIndices.Add(a+1); mesh.TriangleIndices.Add(b);
                    mesh.TriangleIndices.Add(a+1); mesh.TriangleIndices.Add(b+1); mesh.TriangleIndices.Add(b);
                }
            }
            mesh.Freeze();
            return mesh;
        }

        private static double Ease(double t,double start,double end)
        {
            double u=Math.Min(1,Math.Max(0,(t-start)/(end-start)));
            return u*u*(3-2*u);
        }

        // Peak speed at one third, then reach the native icon with zero speed and acceleration.
        private static double DockRemaining(double t)
        {
            double u=Math.Min(1,Math.Max(0,(DockEnd-t)/(DockEnd-DockStart)));
            return u*u*u*(4-3*u);
        }

        // Integrate a raised-cosine velocity ramp. Speed and acceleration match
        // at both joins, so the last revolution can coast without a keyframe bump.
        private static double RampDistance(double elapsed,double duration)
        {
            return .5*(elapsed-duration/Math.PI*Math.Sin(Math.PI*elapsed/duration));
        }

        internal static double Turns(double t)
        {
            const double start=.07, cruise=.27, brake=.47, stop=InkStart;
            const double speed=4/((cruise-start)*.5+(brake-cruise)+(stop-brake)*.5);
            if(t<=start)return 0;
            if(t>=stop)return 4;
            if(t<cruise)return speed*RampDistance(t-start,cruise-start);
            if(t<brake)return speed*(t-(start+cruise)*.5);
            return 4-speed*RampDistance(stop-t,stop-brake);
        }

        // Keep the pose actually displayed, even if the UI missed a frame.
        internal void Skip()
        {
            if(skipClock.IsRunning)return;
            skipFrom=poseTime;
            skipYaw=Math.IEEERemainder(yaw.Angle,360);
            skipClock.Start();
        }

        // Pull the four tips into one rounded volume. The upper tip lags
        // behind the heavier base, then the lobes flow back into the glyph.
        private void LiquidShape(double amount)
        {
            if(amount<=0){
                if(body.Geometry!=starShape)body.Geometry=starShape;
                return;
            }
            var source=starShape.Positions;
            if(droplet==null){
                droplet=new Point3D[source.Count];
                for(int i=0;i<source.Count;i++){
                    Point3D p=source[i];
                    double r=Math.Sqrt(p.X*p.X+p.Y*p.Y+p.Z*p.Z);
                    double y=p.Y/r;
                    droplet[i]=new Point3D(149*p.X/r*(1-.14*y)+14*y*y*y,
                        156*y+37*Math.Pow(Math.Max(0,y),5),140*p.Z/r);
                }
                liquidMesh=new MeshGeometry3D { TriangleIndices=starShape.TriangleIndices,
                    TextureCoordinates=starShape.TextureCoordinates };
            }
            var points=new Point3DCollection(source.Count);
            for(int i=0;i<source.Count;i++){
                Point3D start=source[i];
                points.Add(start+amount*(droplet[i]-start));
            }
            points.Freeze();
            liquidMesh.Positions=points;
            if(body.Geometry!=liquidMesh)body.Geometry=liquidMesh;
        }

        // One perimeter throughout. Spread from a liquid bead, then let each
        // corner arrive at the exact rounded square at a slightly different time.
        private void LiquidTile(double u)
        {
            if(u==paperPhase)return;
            paperPhase=u;
            double half=icon.Width*.5;
            double spread=Ease(u,0,.60), wave=4*u*(1-u);
            var path=new StreamGeometry();
            using(var ctx=path.Open()){
                for(int i=0;i<128;i++){
                    double a=i*Math.PI/64, x=Math.Cos(a), y=Math.Sin(a);
                    double hi=Math.Max(Math.Abs(x),Math.Abs(y)), sum=Math.Abs(x)+Math.Abs(y);
                    const double corner=.5;
                    double square=sum<=1.5*hi ? 1/hi :
                        corner*sum+Math.Sqrt(corner*corner*(sum*sum-2)+.25);
                    double flow=.14*y+.12*Math.Sin(3*a-4*u)+.05*Math.Sin(5*a+2*u);
                    double radius=(.14+.80*spread)*(1+wave*flow);
                    double settle=Ease(u+.07*wave*(x-y),.32,.95);
                    radius+=(square-radius)*settle+.034*Math.Sin(Math.PI*settle);
                    var point=new Point(half*(1.5+x*radius+.05*wave),half*(1.5+y*radius-.09*wave));
                    if(i==0)ctx.BeginFigure(point,true,true);
                    else ctx.LineTo(point,true,true);
                }
            }
            path.Freeze();
            paper.Data=path;
        }

        private bool LiquidSkip(double seconds)
        {
            double start=Math.Max(InkStart,skipFrom);
            double duration=Math.Min(SkipDuration,DockEnd-start);
            if(duration<=0)return false;
            double p=Math.Min(1,Math.Max(0,seconds/duration));
            // Speed through the existing paper, ink and docking sequence. An
            // already flat icon only finishes docking; never return to 3D.
            double t=start+(DockEnd-start)*p;
            double align=Ease(p,.04,.40);
            PoseAt(t,skipFrom+(InkStart-skipFrom)*align,skipYaw*(1-align));
            return seconds<duration;
        }

        internal bool Advance()
        {
            if(skipClock.IsRunning)return LiquidSkip(skipClock.Elapsed.TotalSeconds);
            if(!clock.IsRunning)clock.Start();
            double t=clock.Elapsed.TotalSeconds;
            slowFrames=t-previous>.065 ? slowFrames+1 : 0;
            previous=t;
            if(t>=DockEnd || slowFrames>=3 || ActualHeight<360 || ActualWidth<460)return false;
            Pose(t);
            return true;
        }

        private void Pose(double t)
        {
            poseTime=t;
            PoseAt(t,t,360*Turns(t));
        }

        private void PoseAt(double t,double spinTime,double angle)
        {
            double fluid=Ease(t,2.25,2.77)-Ease(t,2.77,3.42);
            LiquidShape(fluid);
            double lift=Ease(spinTime,.07,.70)-Ease(spinTime,.70,InkStart);
            double match=Ease(t,2.10,3.36);
            double fold=Ease(t,3.39,3.78);
            double scale=Math.Min(.54,Math.Min(ActualHeight/1450,ActualWidth/1360));
            double edge=icon.Width+(scale*550-icon.Width)*DockRemaining(t);
            yaw.Angle=angle;
            roll.Angle=-7+lift*13;
            orbit.Angle=lift*16*Math.Sin(spinTime*4.27);
            double decor=skipClock.IsRunning ? t+Math.Min(0,skipFrom-InkStart)*(1-Ease(t,InkStart,2.47)) : t;
            sparks.Opacity=1-Ease(decor,1.90,2.83);
            title.Opacity=1-Ease(decor,1.88,2.66);
            floorShadow.Opacity=1-Ease(t,2.06,2.94);
            inkSurface.Paint((t-InkStart)/(InkEnd-InkStart),Ease(t,2.94,3.51));
            gleam.Opacity=1-Ease(t,2.25,3.16);
            byte value=(byte)(27+228*Ease(t,2.41,2.65));
            eyeColor.Color=Color.FromRgb(value,value,(byte)Math.Min(255,value+2));
            face.OffsetX=30*match;
            face.OffsetY=-14*match;
            face.OffsetZ=20*fluid;
            depth.ScaleZ=1-.94*Ease(t,2.87,3.55);
            // Match the brand artwork: star centre (69,57.5), span 60 on its 128px tile.
            double size=scale*(1-match)+edge*(60.0/128/504)*match;
            var center=FromPhotoshop ? new Point(ActualWidth*.5,ActualHeight*.5-60)
                : anchor.TranslatePoint(new Point(icon.Width*.5,icon.Height*.5),this);
            double y=center.Y-.27*(edge-icon.Width);
            LiquidTile(Math.Max(0,Math.Min(1,(t-2.56)/1.04)));
            paper.Opacity=Ease(t,2.56,2.80);
            paperScale.ScaleX=paperScale.ScaleY=edge/icon.Width;
            paperPosition.X=center.X-icon.Width*.5;
            paperPosition.Y=y-icon.Height*.5;
            zoom.ScaleX=zoom.ScaleY=size;
            drift.X=center.X-500*size+edge*(5.0/128)*match;
            drift.Y=y-410*size-12*lift-edge*(6.5/128)*match-50*scale*(1-match);
            // On a PS launch the completed preview or live progress takes over.
            // Standalone launches settle directly onto the existing welcome screen.
            stage.Opacity=FromPhotoshop?1:1-Ease(t,3.78,4.40);
            Opacity=FromPhotoshop?1-Ease(t,4.55,DockEnd):1;
            iconScale.ScaleX=iconScale.ScaleY=edge/icon.Width;
            icon.Opacity=fold;
            if(!FromPhotoshop)copy.Opacity=Ease(t,4.31,DockEnd);
        }

        // A fixed-size texture follows the mesh, independent of window size or photo resolution.
        // Cache the arrival time of each soft ink front. Only its threshold changes per frame.
        private sealed class InkSurface
        {
            private const int N=192;
            private readonly float[] arrival=new float[N*N];
            private readonly byte[] contour=new byte[N*N];
            private readonly int[] pixels=new int[N*N];
            internal readonly WriteableBitmap Map=new WriteableBitmap(N,N,96,96,PixelFormats.Pbgra32,null);
            private double previous=-1,previousFlat=-1;

            internal InkSurface(BitmapSource artwork)
            {
                // Sample the actual mark in the model's final orientation. The eyes
                // remain separate geometry, so ignore the white holes in its centre.
                var gray=new FormatConvertedBitmap(artwork,PixelFormats.Gray8,null,0);
                int w=gray.PixelWidth,h=gray.PixelHeight;
                var tile=new byte[w*h];
                gray.CopyPixels(tile,w,0);
                double a=7*Math.PI/180,cos=Math.Cos(a),sin=Math.Sin(a);
                for(int i=0;i<arrival.Length;i++){
                    double x=(i%N+.5)*2/N-1,y=(i/N+.5)*2/N-1;
                    double u=x+.029*Math.Sin(8*y+2*x)+.012*Math.Sin(14*y-7*x);
                    double v=y+.023*Math.Sin(8*x-3*y)+.010*Math.Cos(18*x+7*y);
                    double d=Front(u+.24,v-.25,.03);
                    d=Merge(d,Front(u-.035,v+.58,.12));
                    d=Merge(d,Front(u-.52,v-.025,.18));
                    d=Merge(d,Front((u-.035)*.67,v+.105,.205));
                    d=Merge(d,Front(u+.015,v-.64,.32));
                    d=Merge(d,Front(u+.71,v+.01,.37));
                    arrival[i]=(float)Math.Min(.90,d);
                    if(x*x+y*y<.14)continue;
                    double px=(69+30*(cos*x-sin*y))*w/128-.5;
                    double py=(57.5+30*(sin*x+cos*y))*h/128-.5;
                    int j=(int)py*w+(int)px;
                    double fx=px-(int)px,fy=py-(int)py;
                    double light=(tile[j]*(1-fx)+tile[j+1]*fx)*(1-fy)
                                +(tile[j+w]*(1-fx)+tile[j+w+1]*fx)*fy;
                    contour[i]=(byte)(255*Ease(light,20,241));
                }
                Paint(0,0);
            }

            private static double Front(double dx,double dy,double delay)
            {
                return delay+1.32*Math.Sqrt(dx*dx+dy*dy);
            }

            private static double Merge(double a,double b)
            {
                double h=Math.Max(.12-Math.Abs(a-b),0);
                return Math.Min(a,b)-h*h/.48;
            }

            internal void Paint(double phase,double flat)
            {
                phase=Math.Max(0,Math.Min(1,phase));
                if(phase==previous && flat==previousFlat)return;
                previous=phase;
                previousFlat=flat;
                for(int i=0;i<pixels.Length;i++){
                    double k=Ease(phase,arrival[i],arrival[i]+.09);
                    int alpha=255-(int)(flat*contour[i]);
                    int gray=(int)(221-204*k)*alpha/255;
                    int blue=(int)(218-198*k)*alpha/255;
                    pixels[i]=(alpha<<24)|(gray<<16)|(gray<<8)|blue;
                }
                Map.WritePixels(new Int32Rect(0,0,N,N),pixels,4*N,0);
            }
        }
    }
}
