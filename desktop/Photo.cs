// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;

namespace StarSoftDesktop
{
    public static partial class TiffIO
    {
        public static SourceInfo LoadPhoto(string path,string dir,Action<int,string> progress)
        {
            int w,h,depth;double dpi;byte[] icc;string profile;
            WriteBandsFromTiff(path,dir,"in",n=>progress(n,"读取普通照片"),out w,out h,out depth,out dpi,out icc,out profile);
            bool assumed=icc==null;
            if(assumed){profile="sRGB IEC61966-2.1";icc=Colors.Find(profile);}
            if(string.IsNullOrWhiteSpace(profile))throw new InvalidDataException("无法识别照片的 RGB 配置。");
            if(icc!=null){Colors.Validate(icc);File.WriteAllBytes(Path.Combine(dir,"icc.bin"),icc);}
            var meta=new {w,h,depth,dpi=dpi>1?dpi:300,mode="photo",screen=false,profile,input=Path.GetFileName(path),background=""};
            File.WriteAllText(Path.Combine(dir,"source.json"),new JavaScriptSerializer().Serialize(meta),new UTF8Encoding(false));
            return new SourceInfo{Mode="photo",Screen=false,Width=w,Height=h,Depth=depth,Dpi=meta.dpi,InputPath=path,
                InputName=meta.input,DocName=Path.GetFileNameWithoutExtension(path),IccBytes=icc,Profile=profile,AssumedSrgb=assumed};
        }
    }

    public partial class RenderParams
    {
        public bool photo;
        internal static readonly string[] Looks={"HDF","辉光","黑柔","白柔","横纹","光华"};
    }

    public partial class MainWindow
    {
        private Button _photoOpen,_photoRead,_photoStart,_fromQuick;
        private Button[] _looks;
        private TextBlock _lookHelp,_photoTitle;
        private StackPanel _photoPane,_starNavigation;
        private bool PhotoMode {get{return _source!=null&&_source.Mode=="photo";}}
        private IEnumerable<string> FilterKeys(int step)
        {
            return PhotoMode?_spec.controls.Keys.Where(k=>k.StartsWith("pf",StringComparison.Ordinal)):_spec.filterKeys[step];
        }
        private void OpenPhoto()
        {
            HideFileMenu();
            var pick=new OpenFileDialog{Title="通用柔焦 · 打开单张照片",Filter="RGB 照片|*.tif;*.tiff;*.jpg;*.jpeg;*.png"};
            if(pick.ShowDialog(this)==true)BeginLoadTiffPair(pick.FileName,null,false,false);
        }
        private void SetSourceMode()
        {
            bool photo=PhotoMode;
            if(photo||_params.photo){
                _params.photo=photo;_params.manual=photo;_params.step=1;
                _params.detail=photo?_spec.controls.ToDictionary(k=>k.Key,k=>k.Value[2]):null;
                _params.filters=null;_params.zoneMasks=_params.boostMasks=_params.localMasks=null;
                _params.inCurve=_params.outCurve=null;
                _scopeChoice[1]=null;_filterViewKey=null;_upointActiveId=null;_showStarHits=false;
                if(photo)EnsureFilter();
            }
            _switcher.Child=photo?(UIElement)_photoTitle:_modeSeg;
            _starNavigation.Visibility=ShowIf(!photo);
            _useGpu.Visibility=ShowIf(!photo);
            _presetMenu.Visibility=ShowIf(!photo);
            _btnNewPsDoc.Visibility=ShowIf(!photo);
            RefreshControls();
        }
        private static readonly string[] PhotoTips={
            "高光向邻近区域柔和渗开，保留物体轮廓。",
            "拉宽光源周围的暖光或冷光，适合逆光与夜景。",
            "柔化亮部边缘，保留暗部密度和纹理。",
            "轻抬阴影，降低反差，适合明亮的人像与风景。",
            "让点光源沿一个方向延伸。用角度旋转光带。",
            "将高光沿多条轴线展开。每条轴线产生一对光芒。"
        };
        private void BuildPhotoPanel()
        {
            _photoTitle=new TextBlock{Text="通用柔焦",Foreground=BrPorcelain,FontWeight=FontWeights.SemiBold,
                FontSize=13,HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center,
                Padding=new Thickness(21,4,21,4)};
            _photoPane=new StackPanel{Visibility=Visibility.Collapsed};
            var styles=MakeCard("柔焦效果","可叠加多个不同效果，每个滤镜独立调节。");
            var body=(StackPanel)styles.Child;
            _looks=ButtonRow(body,RenderParams.Looks.Take(3).ToArray(),PickLook)
                .Concat(ButtonRow(body,RenderParams.Looks.Skip(3).ToArray(),i=>PickLook(i+3))).ToArray();
            _lookHelp=new TextBlock{Foreground=BrMuted,FontSize=11.5,LineHeight=17,Margin=new Thickness(1,5,1,0),
                TextWrapping=TextWrapping.Wrap};
            body.Children.Add(_lookHelp);_photoPane.Children.Add(styles);
            var light=new SpringAccordionCard("光线与扩散",true,false);
            Knob(light.Body,"pfAmount","效果强度","%","0% 完整保留输入像素。");
            Knob(light.Body,"pfRadius","扩散范围","","按画面长边缩放，横纹与光华会延伸得更远。");
            Knob(light.Body,"pfGate","高光门槛","%","向右只让更亮的光源产生扩散。");
            Knob(light.Body,"pfKnee","过渡柔和度","%","减弱亮度门槛附近的突变。");
            Knob(Section(light.Body,"photoDirection"),"pfAngle","光线角度","°","0° 为水平光带。");
            Knob(Section(light.Body,"photoAxes"),"pfRays","光芒轴数","","每轴产生一对光芒。");
            _photoPane.Children.Add(light);
            var color=new SpringAccordionCard("影调与颜色",true,false);
            Knob(color.Body,"pfBlack","暗部保护","%","避免暗部和黑位被过度提亮。");
            Knob(color.Body,"pfColor","光晕饱和度","%","只改变扩散光的色彩。");
            Knob(color.Body,"pfWarm","冷暖偏移","","向左偏冷，向右偏暖。");
            _photoPane.Children.Add(color);
            _manualPane.Children.Add(_photoPane);
        }
        private void PickLook(int style)
        {
            if(!PhotoMode||_params.detail["pfStyle"]==style)return;
            _params.detail["pfStyle"]=style;
            _params.CaptureFilters();_filterViewKey=null;
            RefreshControls();MotionReveal.PulseIn(_lookHelp,3.0);ParametersChanged();
        }
        private void ShowPhotoPanel()
        {
            _stepSeg.Visibility=_fromQuick.Visibility=ShowIf(!PhotoMode);
            _photoPane.Visibility=ShowIf(PhotoMode);
            if(!PhotoMode)return;
            _zoneViewSeg.Visibility=Visibility.Collapsed;
            int style=_params.detail["pfStyle"];
            Highlight(_looks,style);_lookHelp.Text=PhotoTips[style];
            _sections["photoDirection"].Visibility=ShowIf(style>=4);
            _sections["photoAxes"].Visibility=ShowIf(style==5);
        }

    }
}
