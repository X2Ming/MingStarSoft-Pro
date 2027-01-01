// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
using System;
using System.IO;
using System.IO.Compression;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace StarSoftDesktop
{
    public sealed class HistoryEntry
    {
        public string at {get;set;}
        public int? parent {get;set;}
        public RenderParams settings {get;set;}
        [ScriptIgnore]
        public string TimeLabel {
            get {
                DateTime time;
                return DateTime.TryParse(at,out time) ? time.ToLocalTime().ToString("MM/dd  HH:mm:ss") : "—";
            }
        }
        private static int GetDetail(Dictionary<string,int> d, string k, int def)
        {
            int v;
            return (d!=null && d.TryGetValue(k,out v)) ? v : def;
        }
        [ScriptIgnore]
        public string StageLabel {
            get {
                var s=settings;
                if(!s.manual)return "快速  ·  "+(s.coreStyle==1?"饱满":"紧致")+(s.quickLimit==150?" · 150 颗":"");
                if(s.photo)return "通用柔焦  ·  "+RenderParams.Looks[GetDetail(s.detail,"pfStyle",0)];
                if(s.step==1)return "①  分区缩星";
                if(s.step==2)return "②  强化  ·  "+(GetDetail(s.detail,"coreStyle",0)==1?"饱满":"紧致");
                int model=GetDetail(s.detail,"model",2);
                string[] models=new[]{"经典柔焦","PSF 星晕","柔焦镜"};
                return "③  "+models[model>=0 && model<models.Length ? model : 2];
            }
        }
        private static string PhotoLabel(string k)
        {
            switch(k){
                case "pfAmount":return "强度";case "pfRadius":return "范围";case "pfGate":return "高光门槛";
                case "pfKnee":return "过渡";case "pfBlack":return "暗部保护";case "pfColor":return "饱和度";
                case "pfWarm":return "冷暖";case "pfAngle":return "角度";default:return "光芒轴数";
            }
        }
        private string _change;
        internal void DescribeChange(RenderParams old)
        {
            var s=settings;
            if(old==null || s.manual!=old.manual || (s.manual && s.step!=old.step))return;
            if(s.manual&&s.filters!=null){
                var now=s.filters.Where(f=>f.step==s.step).ToList();
                var prev=old.filters==null?new List<FilterLayer>():old.filters.Where(f=>f.step==s.step).ToList();
                var current=s.Current(s.step);
                if(current!=null&&now.Count!=prev.Count&&Math.Max(now.Count,prev.Count)>1){
                    _change=now.Count>prev.Count?"添加滤镜 · "+current.name:"删除滤镜";return;
                }
                if(now.Count==prev.Count&&!prev.Select(f=>f.id).SequenceEqual(now.Select(f=>f.id))){_change="调整滤镜顺序";return;}
                foreach(var f in now){
                    var before=prev.FirstOrDefault(p=>p.id==f.id);
                    if(before!=null&&before.name!=f.name){_change="重命名 · "+f.name;return;}
                    if((before==null||before.on)!=f.on){_change=(f.on?"启用 · ":"停用 · ")+f.name;return;}
                    if((before==null?100:before.opacity)!=f.opacity){_change=f.name+" · 不透明度 "+f.opacity+"%";return;}
                    if(!MasksEqual(before==null?null:before.masks,f.masks)){_change=f.name+" · 调整子蒙版";return;}
                }
            }
            if(s.photo){
                foreach(string key in new[]{"pfStyle","pfAmount","pfRadius","pfGate","pfKnee","pfBlack","pfColor","pfWarm","pfAngle","pfRays"}){
                    int a=GetDetail(old.detail,key,0),b=GetDetail(s.detail,key,0);
                    if(a==b)continue;
                    if(key=="pfStyle")_change="切换为 "+RenderParams.Looks[b];
                    else _change=PhotoLabel(key)+"  "+a+" → "+b;
                    return;
                }
                return;
            }
            var changes=new List<string>();
            Action<string,int,int,string> add=(name,a,b,unit)=>{
                if(a!=b)changes.Add(name+"  "+a+" → "+b+unit);
            };
            if(!s.manual){
                add("缩星",old.shrink,s.shrink,"%");
                add("强化",old.boost,s.boost,"%");
                add("柔焦",old.soft,s.soft,"%");
                add("范围",old.range,s.range,"%");
                add("饱和度",old.sat,s.sat,"%");
                add("星核强度",old.coreStrength,s.coreStrength,"%");
                add("核晕过渡",old.coreBlend,s.coreBlend,"%");
                add("中暗星响应",old.midResponse,s.midResponse,"%");
                if(old.graded!=s.graded)changes.Add(s.graded?"开启分档缩星":"关闭分档缩星");
                if(old.rescue!=s.rescue)changes.Add(s.rescue?"开启星核保色":"关闭星核保色");
                if(old.follow!=s.follow)changes.Add(s.follow?"跟随强化蒙版":"全图选星");
            }else if(old.detail!=null && s.detail!=null){
                foreach(var pair in Labels){
                    int a,b;
                    if(!old.detail.TryGetValue(pair.Key,out a)||!s.detail.TryGetValue(pair.Key,out b)||a==b)continue;
                    if(pair.Key=="boostRange"||pair.Key=="softRange")
                        changes.Add(pair.Value+"  "+(b<0?"旧门槛":(b/100.0).ToString("0.##")+"%"));
                    else if(pair.Key=="boostCount"||pair.Key=="softCount")
                        changes.Add(pair.Value+"  "+(b<0?"按比例":"前 "+b+" 颗"));
                    else if(pair.Key=="threshold"||pair.Key=="cut"||pair.Key=="radius")
                        changes.Add(string.Format("{0}  {1:0.0} → {2:0.0}{3}",pair.Value,a/10.0,b/10.0,pair.Key=="radius"?"×":""));
                    else if(pair.Key=="limit")
                        changes.Add(string.Format("{0}  {1} → {2}",pair.Value,a<=0?"自适应":a+" 颗",b<=0?"自适应":b+" 颗"));
                    else add(pair.Value,a,b,pair.Key=="layers"?" 层":pair.Key=="smooth"?"":"%");
                }
                foreach(var pair in Options){
                    int a,b;
                    if(old.detail.TryGetValue(pair.Key,out a)&&s.detail.TryGetValue(pair.Key,out b)&&a!=b&&b>=0&&b+1<pair.Value.Length)
                        changes.Add(pair.Value[0]+"  "+pair.Value[b+1]);
                }
                foreach(var prefix in new[]{"inY","outY"})
                    if(Enumerable.Range(1,4).Any(i=>GetDetail(old.detail,prefix+i,-1)!=GetDetail(s.detail,prefix+i,-1)))
                        changes.Add(prefix=="inY"?"银河内曲线":"银河外曲线");
                if(!CurveEqual(old.inCurve,s.inCurve))changes.Add("银河内曲线");
                if(!CurveEqual(old.outCurve,s.outCurve))changes.Add("银河外曲线");
                if(!MasksEqual(old.zoneMasks,s.zoneMasks))changes.Add("银河局部");
                if(!MasksEqual(old.boostMasks,s.boostMasks))changes.Add("局部强化");
                if(!MasksEqual(old.localMasks,s.localMasks)){
                    int aCnt=old.localMasks==null?0:old.localMasks.Count;
                    int bCnt=s.localMasks==null?0:s.localMasks.Count;
                    if(bCnt>aCnt)changes.Add("+ "+s.localMasks[bCnt-1].name);
                    else if(bCnt<aCnt)changes.Add("删除局部蒙版");
                    else changes.Add("局部柔焦  "+bCnt+" 个蒙版");
                }
            }
            if(changes.Count>0 && changes.Count<=2)_change=string.Join("     ",changes);
        }
        private static bool MasksEqual(List<LocalMask> a, List<LocalMask> b)
        {
            int ac=a==null?0:a.Count, bc=b==null?0:b.Count;
            if(ac!=bc)return false;
            for(int i=0;i<ac;i++)if(!a[i].SameAs(b[i]))return false;
            return true;
        }
        private static bool CurveEqual(int[][] a, int[][] b)
        {
            if(a==null && b==null)return true;
            if(a==null || b==null || a.Length!=b.Length)return false;
            for(int i=0;i<a.Length;i++)if(a[i][0]!=b[i][0]||a[i][1]!=b[i][1])return false;
            return true;
        }
        private static readonly Dictionary<string,string> Labels=new Dictionary<string,string>{
            {"curveMagMain","曲线主星"},{"curveMagBright","曲线次亮星"},{"curveMagMiddle","曲线中亮星"},{"curveMagFine","曲线普通细星"},{"curveMagDust","曲线极暗碎星"},
            {"magMain","主星"},{"magBright","次亮星"},{"magMiddle","中亮星"},{"magFine","普通细星"},{"magDust","极暗碎星"},
            {"rescue","星核保色"},{"colorBlend","核晕色彩过渡"},
            {"inner","银河内"},{"outer","银河外"},{"balance","疏密平衡"},{"opacity","强化"},
            {"layers","叠加"},{"core","星核强化"},{"keep","保色"},{"amount","柔焦"},{"swell","膨胀"},
            {"size","范围"},{"sat","饱和度"},{"coreStrength","星核强度"},{"coreBlend","核晕过渡"},{"midResponse","中暗星响应"},
            {"transition","过渡"},{"tint","光晕保色"},{"grade","星等分级"},{"comp","背景补偿"},{"far","远晕占比"},
            {"boostRange","强化选星范围"},{"boostCount","强化选星"},{"boostFade","强化选星过渡"},
            {"softRange","柔焦选星范围"},{"softCount","柔焦选星"},{"softFade","柔焦选星过渡"},
            {"threshold","亮星门槛"},{"radius","蒙版半径"},{"cut","强化门槛"},{"limit","选星上限"},{"strength","蒙版强度"},
            {"black","黑场"},{"white","白场"},{"gamma","中间调"},{"smooth","羽化平滑"},{"grad","去渐变"}
        };
        private static readonly Dictionary<string,string[]> Options=new Dictionary<string,string[]>{
            {"sblend",new[]{"星点混合","自动","线性减淡","滤色","变亮"}},
            {"sky",new[]{"银河蒙版","自动","夏银拱","冬银拱","手动"}},
            {"boostFine",new[]{"强化极细星","关","开"}},{"softFine",new[]{"柔焦极细星","关","开"}},
            {"graded",new[]{"滑块分档","关","开"}},{"curveGraded",new[]{"曲线分档","关","开"}},
            {"inCurveMode",new[]{"银河内","强度滑块","自定义曲线","旧叠加"}},
            {"outCurveMode",new[]{"银河外","强度滑块","自定义曲线","旧叠加"}},
            {"profile",new[]{"缩星保护","自动","C 主星","D 细星","关闭"}},
            {"follow",new[]{"跟随强化蒙版","关","开"}},{"blackMask",new[]{"蒙版","自动","手刷"}},
            {"lock",new[]{"护核","关","开"}},{"adaptive",new[]{"自适应","关","开"}},{"repair",new[]{"修复","关","开"}},
            {"bmode",new[]{"强化","滤色","线性减淡","颜色减淡","变亮"}},
            {"smode",new[]{"柔焦","滤色","线性减淡","颜色减淡","变亮"}}
        };
        [ScriptIgnore]
        public string ValuesLabel {
            get {
                if(_change!=null)return _change;
                var s=settings;
                var d=s.detail;
                if(s.photo)return string.Format("强度 {0}%    范围 {1}    门槛 {2}%",GetDetail(d,"pfAmount",62),GetDetail(d,"pfRadius",52),GetDetail(d,"pfGate",62));
                if(!s.manual)return string.Format("缩 {0}   强 {1}   柔 {2}   核 {3}   渡 {4}{5}",
                    s.shrink,s.boost,s.soft,s.coreStrength,s.coreBlend,s.follow?"   跟随":"");
                if(s.step==1){
                    int prof=GetDetail(d,"profile",0);
                    string[] profs=new[]{"自动","C 主星","D 细星","关闭保护"};
                    return string.Format("银河内 {0}%    银河外 {1}%    {2}",GetDetail(d,"inner",50),GetDetail(d,"outer",80),profs[prof>=0&&prof<profs.Length?prof:0]);
                }
                if(s.step==2)return string.Format("{0} 层    强化 {1}%    星核 {2}%    保色 {3}%",GetDetail(d,"layers",3),GetDetail(d,"opacity",50),GetDetail(d,"core",0),GetDetail(d,"keep",60));
                int model=GetDetail(d,"model",2);
                int mc=s.localMasks==null?0:s.localMasks.Count;
                return string.Format("柔 {0}   范围 {1}   饱和 {2}",GetDetail(d,"amount",240),GetDetail(d,"size",100),GetDetail(d,"sat",100))+
                    (model==2?string.Format("   核 {0}   渡 {1}",GetDetail(d,"coreStrength",100),GetDetail(d,"coreBlend",60)):"")+
                    (mc>0?string.Format("   局部 {0}",mc):"");
            }
        }
        public override string ToString()
        {
            DateTime t;
            var when = DateTime.TryParse(at, out t) ? t.ToLocalTime().ToString("MM/dd HH:mm:ss") : "";
            var s = settings;
            if(s.manual && s.detail!=null){
                var d=s.detail;
                string style=(d.ContainsKey("coreStyle")&&d["coreStyle"]==1)?"饱满":"紧致";
                return string.Format("{0}   步骤 {1}  {2}  内 {3}  外 {4}  强 {5}  柔 {6}",when,s.step,style,
                    d["inner"],d["outer"],s.step>=2?d["opacity"]:0,s.step>=3?d["amount"]:0);
            }
            string qStyle=s.coreStyle==1?"饱满":"紧致";
            return string.Format("{0}   {1}  缩 {2}  强 {3}  柔 {4}  核 {5}/{6}{7}",
                when, qStyle, s.shrink, s.boost, s.soft, s.coreStrength, s.coreBlend, s.follow ? "  跟随" : "");
        }
    }
    public sealed class HistoryList
    {
        public int version {get;set;}
        public List<HistoryEntry> entries {get;set;}
        public int active {get;set;}
        public static HistoryList Load(string dir)
        {
            return Parse(File.ReadAllText(Path.Combine(dir,"history.json"), Encoding.UTF8));
        }
        internal static HistoryList Parse(string raw)
        {
            var ser=new JavaScriptSerializer { MaxJsonLength = 16777216, RecursionLimit = 24 };
            var history=ser.Deserialize<HistoryList>(raw);
            if(history.version>5&&history.version!=7)throw new InvalidDataException("此工程需要更新版本的 MingStarSoft Desktop 打开。");
            // LocalMask.lock maps both legacy and nested rows in this single pass.
            foreach(var entry in history.entries)entry.settings.ProjectFilters();
            for(int i=1;i<history.entries.Count;i++){
                var entry=history.entries[i];
                int from=entry.parent??(i-1);
                if(from>=0 && from<i)entry.DescribeChange(history.entries[from].settings);
            }
            return history;
        }
    }

    public static class ProjectIO
    {
        public static void SaveAtomic(string path, Action<string> write, CancellationToken ct)
        {
            path = Path.GetFullPath(path);
            string temp = path + "." + Guid.NewGuid().ToString("N") + ".part";
            try
            {
                ct.ThrowIfCancellationRequested();
                write(temp);
                ct.ThrowIfCancellationRequested();
                if (File.Exists(path)) File.Replace(temp, path, null);
                else File.Move(temp, path);
            }
            finally { if (File.Exists(temp)) File.Delete(temp); }
        }
        public static void GuardOutput(string target, SourceInfo source)
        {
            foreach (var input in new[] {source.InputPath, source.BackgroundPath, source.ProjectPath})
                if (!string.IsNullOrEmpty(input) && string.Equals(Path.GetFullPath(target), Path.GetFullPath(input), StringComparison.OrdinalIgnoreCase))
                    throw new IOException("请另选输出文件名，保留原始输入和工程。");
        }
        public sealed class Metadata
        {
            public int w,h,depth;
            public double dpi;
            public bool screen;
            public string profile, mode, input, background;
        }
        static Metadata Read(string dir)
        {
            var meta = new JavaScriptSerializer { RecursionLimit=8 }.Deserialize<Metadata>(File.ReadAllText(Path.Combine(dir,"source.json")));
            if (meta.w<1 || meta.h<1 || meta.w>65535 || meta.h>65535 || (long)meta.w*meta.h>320000000 || (meta.depth!=8 && meta.depth!=16)
                || (meta.mode!="pair" && meta.mode!="stars" && meta.mode!="photo") || (meta.mode!="stars" && meta.screen) || string.IsNullOrWhiteSpace(meta.profile))
                throw new InvalidDataException("无效的工程尺寸、位深或图层模式。");
            return meta;
        }
        static IEnumerable<KeyValuePair<string,long>> Bands(Metadata m)
        {
            for(int y=0;y<m.h;y+=256)
                foreach(string prefix in m.mode=="photo"?new[]{"in-"}:new[]{"in-","bg-"})
                    yield return new KeyValuePair<string,long>(prefix+y+".bin",6L*m.w*Math.Min(256,m.h-y));
        }
        public static void Save(string dir, string destination, CancellationToken ct)
        {
            var m=Read(dir);
            SaveAtomic(destination, tmp=>{
                using(var zip=new ZipArchive(new FileStream(tmp,FileMode.CreateNew,FileAccess.Write),ZipArchiveMode.Create))
                {
                    Action<string,long> add=(name,length)=>{
                        ct.ThrowIfCancellationRequested();
                        using(var src=File.OpenRead(Path.Combine(dir,name)))
                        using(var dst=zip.CreateEntry(name,CompressionLevel.NoCompression).Open()){
                            if(length>0 && src.Length!=length) throw new InvalidDataException("工程源数据不完整。");
                            src.CopyTo(dst);
                        }
                    };
                    add("source.json",0);add("history.json",0);
                    if(File.Exists(Path.Combine(dir,"icc.bin")))add("icc.bin",0);
                    foreach(var part in Bands(m))add(part.Key,part.Value);
                }
            },ct);
        }
        static void Extract(ZipArchive z, string dir, string name, long limit, bool exact, CancellationToken ct)
        {
            ct.ThrowIfCancellationRequested();
            var e=z.GetEntry(name);
            if(e==null || e.Length<1 || e.Length>limit || (exact && e.Length!=limit)) throw new InvalidDataException("工程数据缺失或尺寸错误 " +name);
            using(var input=e.Open())
            using(var dst=new FileStream(Path.Combine(dir,name),FileMode.CreateNew,FileAccess.Write)){
                byte[] block=new byte[65536];
                for(int n;(n=input.Read(block,0,block.Length))!=0;){
                    if(dst.Position+n>e.Length)throw new InvalidDataException("工程数据长度超限。");
                    dst.Write(block,0,n);
                }
                if(dst.Length!=e.Length)throw new InvalidDataException("工程数据被截断。");
            }
        }
        public static SourceInfo Open(string dir,string path,CancellationToken ct)
        {
            // Only copy known image planes. Never unpack scripts, caches or arbitrary entry names.
            using(var z=new ZipArchive(File.OpenRead(path),ZipArchiveMode.Read)){
                Extract(z,dir,"source.json",65536,false,ct);
                var m=Read(dir);
                Extract(z,dir,"history.json",16777216,false,ct);
                var histHeader=new JavaScriptSerializer { MaxJsonLength = 16777216, RecursionLimit = 24 }
                    .Deserialize<HistoryList>(File.ReadAllText(Path.Combine(dir,"history.json"), Encoding.UTF8));
                if(histHeader!=null && histHeader.version>5&&histHeader.version!=7)
                    throw new InvalidDataException("此工程需要更新版本的 MingStarSoft Desktop 打开。");
                byte[] icc=null;
                if(z.GetEntry("icc.bin")!=null){
                    Extract(z,dir,"icc.bin",16777216,false,ct);
                    icc=File.ReadAllBytes(Path.Combine(dir,"icc.bin"));
                    Colors.Validate(icc);
                }else if(string.Equals(m.profile,"sRGB IEC61966-2.1",StringComparison.OrdinalIgnoreCase)){
                    // Older snapshots can declare standard sRGB without embedding its bytes.
                    icc=Colors.Find(m.profile);
                }
                foreach(var part in Bands(m)) Extract(z,dir,part.Key,part.Value,true,ct);
                return new SourceInfo{ProjectPath=path,DocName=Path.GetFileNameWithoutExtension(path),
                    Width=m.w,Height=m.h,Mode=m.mode,Depth=m.depth,Screen=m.screen,Profile=m.profile,
                    InputName=m.input,BackgroundName=m.background,Dpi=m.dpi>0?m.dpi:300,IccBytes=icc};
            }
        }
    }

    public static class Colors
    {
        public static void Validate(byte[] bytes)
        {
            if(bytes==null || bytes.Length<132 || Encoding.ASCII.GetString(bytes,16,4)!="RGB " ||
                Encoding.ASCII.GetString(bytes,36,4)!="acsp")throw new InvalidDataException("仅支持有效的 RGB ICC 配置。");
        }
        public static byte[] Find(string name)
        {
            foreach(var root in new[]{Path.Combine(Environment.SystemDirectory,@"spool\drivers\color"),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonProgramFilesX86),@"Adobe\Color\Profiles\Recommended"),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonProgramFilesX86),@"Adobe\Color\Profiles")})
            {
                if(!Directory.Exists(root)) continue;
                foreach(var path in Directory.GetFiles(root,"*.ic*")){
                    try{
                        if(!new[]{".icc",".icm"}.Contains(Path.GetExtension(path).ToLowerInvariant()))continue;
                        var data=File.ReadAllBytes(path);
                        Validate(data);
                        if(string.Equals(name,TiffIO.ParseIccDescription(data),StringComparison.OrdinalIgnoreCase))return data;
                    }catch(IOException){}catch(InvalidDataException){}catch(UnauthorizedAccessException){}
                }
            }
            return null;
        }
        public static byte[] Display(string dir,string filename,SourceInfo source)
        {
            return DisplaySize(dir,filename,source,source.Width,source.Height);
        }
        public static byte[] DisplaySize(string dir,string filename,SourceInfo source,int width,int height)
        {
            return ConvertPreview(dir, File.ReadAllBytes(Path.Combine(dir,filename)), source, width, height);
        }
        public static byte[] ConvertPreview(string dir,byte[] rgb,SourceInfo source,int width,int height)
        {
            int stride=width*3;
            if(rgb.Length!=stride*height)throw new InvalidDataException("预览像素长度不符。");
            if(source.IccBytes==null || source.Profile=="sRGB IEC61966-2.1")return rgb;
            // Preview only. Keep all editable planes in the original profile and precision.
            var ctx=new ColorContext(new Uri(Path.GetFullPath(Path.Combine(dir,"icc.bin"))));
            var dest=new ColorContext(PixelFormats.Rgb24);
            const int step=256;
            for(int y=0;y<height;y+=step){
                int h=Math.Min(step,height-y);
                var img=new WriteableBitmap(width,h,96,96,PixelFormats.Rgb24,null);
                img.WritePixels(new Int32Rect(0,0,width,h),rgb,stride,y*stride);
                var conv=new ColorConvertedBitmap(img,ctx,dest,PixelFormats.Rgb24);
                conv.CopyPixels(new Int32Rect(0,0,width,h),rgb,stride,y*stride);
            }
            return rgb;
        }
    }
}
