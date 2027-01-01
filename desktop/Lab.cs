// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace StarSoftDesktop
{
    public static partial class TiffIO
    {
        public static SourceInfo ReadLab(string filename, string dir, CancellationToken ct, Action<int> progress)
        {
            int w,h,depth;
            double dpi;
            byte[] icc;
            string name;
            WriteBandsFromTiff(filename,dir,"lab-src",p => { ct.ThrowIfCancellationRequested(); progress(p); },
                out w,out h,out depth,out dpi,out icc,out name);
            if(w<8 || h<8) throw new InvalidDataException("Lab 处理的最小图像为 8 × 8 像素。");
            bool assumed=icc==null;
            if(assumed) { name="sRGB IEC61966-2.1"; icc=Colors.Find(name); }
            if(string.IsNullOrWhiteSpace(name)) throw new InvalidDataException("无法识别 TIFF 的色彩配置。");
            if(icc!=null) { Colors.Validate(icc); File.WriteAllBytes(Path.Combine(dir,"icc.bin"),icc); }
            var info=new SourceInfo { Width=w, Height=h, Depth=depth, Dpi=dpi, Profile=name, IccBytes=icc,
                InputName=Path.GetFileName(filename), DocName=Path.GetFileNameWithoutExtension(filename),
                InputPath=filename, AssumedSrgb=assumed };
            LabEngine.Save(dir,"lab-source.json",new {w,h,depth,dpi,profile=name,input=info.InputName});
            return info;
        }

        public static void ExportLab(string folder, string plane, SourceInfo source, string target, CancellationToken ct)
        {
            ProjectIO.GuardOutput(target,source);
            if(!LabEngine.Planes.Contains(plane)) throw new InvalidDataException("无效的 Lab 输出图层。");
            ProjectIO.SaveAtomic(target,tmp=>WriteStream(tmp,source.Width,source.Height,source.Dpi,source.IccBytes,writer=>{
                foreach(var part in LabEngine.Bands(folder,plane,source.Width,source.Height))
                    using(var input=File.OpenRead(part)) CopySamples(input,writer,ct);
            }),ct);
        }
    }

    public sealed class LabOptions
    {
        public string device="auto";
        public bool conv=true, separate=true, noise, unscreen, ansp=true, correctOnly;
        public double ss=.35, ash, sn=.25, nsd=3, dn=.50;
        public int iterations=1;
        public string[] Outputs()
        {
            var names=new List<string>();
            if(conv) names.Add("conv");
            if(noise) names.Add("noise");
            if(separate) { names.Add("bg"); names.Add("in"); }
            return names.ToArray();
        }
    }

    public sealed class LabProgress
    {
        public string stage {get;set;}
        public string message {get;set;}
        public string device {get;set;}
        public int tile {get;set;}
        public int count {get;set;}
        public double fraction {get;set;}
        public double seconds {get;set;}
    }

    public sealed class LabOutput
    {
        public string Folder;
        public Int32Rect Rect;
        public LabOptions Options;
        public bool Full,Exact;
        public string PlaneFolder(string key)
        {
            return Exact&&key=="bg"?Path.Combine(Folder,"matched"):Folder;
        }
        public string Device;
        public double Seconds;
    }

    // The job folder owns the RGB16 input. Results live in private subfolders until
    // the caller commits a complete pair to the ordinary Desktop v3 worker.
    public static class LabEngine
    {
        public const string BackendUrl = "https://github.com/Indigo2233/InDe-Suite/releases/download/v1.0.3-local/InDe-1.0.3-local-windows-x64.zip";
        public const string BackendReleasePage = "https://github.com/Indigo2233/InDe-Suite/releases/tag/v1.0.3-local";
        public const string BackendZipSha256 = "e5d591e37192e90907eb30ecd88e6445b1e85e51c859651eefaaf259ddd3edfb";
        public static readonly string[] Planes={"conv","noise","bg","in"};
        public static string ManagedBackendRoot
        {
            get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),@"MingStarSoftDesktop\Lab"); }
        }
        public static string ManagedBackendDir
        {
            get { return Path.Combine(ManagedBackendRoot,"InDeBackend"); }
        }
        public static string NewJob()
        {
            string id=DateTime.Now.ToString("yyyyMMdd-HHmmss-")+Guid.NewGuid().ToString("N").Substring(0,6);
            return Directory.CreateDirectory(Path.Combine(AppPaths.JobsRoot,id)).FullName;
        }
        public static void Save(string dir,string name,object obj)
        {
            File.WriteAllText(Path.Combine(dir,name),new JavaScriptSerializer().Serialize(obj),new UTF8Encoding(false));
        }
        public static bool ValidateBackendDir(string backend)
        {
            if(String.IsNullOrEmpty(backend)) return false;
            return File.Exists(Path.Combine(backend,"runtime","python.exe")) &&
                File.Exists(Path.Combine(backend,"engine","run_models.py")) &&
                File.Exists(Path.Combine(backend,"engine","models","InDeConv.onnx")) &&
                File.Exists(Path.Combine(backend,"engine","models","InDeNoise.onnx")) &&
                File.Exists(Path.Combine(backend,"engine","models","InDeStars.onnx"));
        }
        public static string TryBackend()
        {
            // Release and development layouts both share a single copy of the runtime.
            var candidates=new List<string> {
                Path.GetFullPath(Path.Combine(AppPaths.BaseDir,@"Lab","InDeBackend")),
                Path.GetFullPath(Path.Combine(AppPaths.BaseDir,@"..\Lab","InDeBackend"))
            };
            if(new DirectoryInfo(AppPaths.BaseDir).Name.Equals("dist",StringComparison.OrdinalIgnoreCase))
                candidates.Add(Path.GetFullPath(Path.Combine(AppPaths.BaseDir,@"..\..\..\Lab","InDeBackend")));
            // Auto-installed managed Lab backend (always writable without admin privileges).
            candidates.Add(ManagedBackendDir);
            candidates.Add(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),@"StarSoftDesktop\Lab\InDeBackend"));
            // Fallback to local installed InDe backend if portable Lab folder is not beside the EXE.
            candidates.Add(Path.GetFullPath(Path.Combine(AppPaths.BaseDir,@"..\InDe","InDeBackend")));
            candidates.Add(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),@"Programs\InDe\InDeBackend"));
            foreach(string backend in candidates) {
                if(ValidateBackendDir(backend)) return backend;
            }
            return null;
        }
        public static string Backend()
        {
            string found=TryBackend();
            if(found!=null) return found;
            throw new FileNotFoundException("缺少 Lab 离线组件。请在 Lab 窗口点击「自动下载并安装」或「导入本地 ZIP」。");
        }
        static string ComputeSha256(string filePath,double basePct,double spanPct,Action<double,string> progress,CancellationToken ct)
        {
            using(var sha=SHA256.Create())
            using(var fs=File.OpenRead(filePath)) {
                long total=Math.Max(1,fs.Length),done=0;
                byte[] buf=new byte[131072];
                int n;
                while((n=fs.Read(buf,0,buf.Length))>0) {
                    ct.ThrowIfCancellationRequested();
                    sha.TransformBlock(buf,0,n,null,0);
                    done+=n;
                    if(progress!=null) progress(basePct+spanPct*done/total,"校验安装包 SHA-256   "+(int)(100*done/total)+"%");
                }
                sha.TransformFinalBlock(new byte[0],0,0);
                return BitConverter.ToString(sha.Hash).Replace("-","").ToLowerInvariant();
            }
        }
        public static string InstallBackendFromZip(string zipPath,bool verifyOfficialSha256,Action<double,string> progress,CancellationToken ct,string targetRoot=null)
        {
            if(String.IsNullOrEmpty(zipPath)||!File.Exists(zipPath))
                throw new FileNotFoundException("未找到指定的 ZIP 安装包。");
            string root=String.IsNullOrEmpty(targetRoot)?ManagedBackendRoot:targetRoot;
            if(verifyOfficialSha256) {
                string actual=ComputeSha256(zipPath,0,18,progress,ct);
                if(!String.Equals(actual,BackendZipSha256,StringComparison.OrdinalIgnoreCase))
                    throw new InvalidDataException("安装包 SHA-256 校验失败，请重新下载官方 InDe 1.0.3 安装包。");
            }
            Directory.CreateDirectory(root);
            string staging=Path.Combine(root,"InDeBackend.staging-"+Guid.NewGuid().ToString("N").Substring(0,8));
            string dest=Path.Combine(root,"InDeBackend");
            string backup=Path.Combine(root,"InDeBackend.old-"+Guid.NewGuid().ToString("N").Substring(0,8));
            try {
                using(var fs=File.OpenRead(zipPath))
                using(var arc=new ZipArchive(fs,ZipArchiveMode.Read)) {
                    string marker="InDeBackend/runtime/python.exe";
                    string prefix=null;
                    foreach(var e in arc.Entries) {
                        string norm=e.FullName.Replace('\\','/');
                        if(norm.Equals(marker,StringComparison.OrdinalIgnoreCase)) { prefix="InDeBackend/"; break; }
                        if(norm.EndsWith("/"+marker,StringComparison.OrdinalIgnoreCase)) {
                            prefix=norm.Substring(0,norm.Length-marker.Length)+"InDeBackend/";
                            break;
                        }
                    }
                    if(prefix==null)
                        throw new InvalidDataException("压缩包内未找到 InDeBackend/runtime/python.exe，请选择官方 InDe-1.0.3-local-windows-x64.zip。");
                    string rootPrefix=prefix.Substring(0,prefix.Length-"InDeBackend/".Length);
                    var selected=new List<ZipArchiveEntry>();
                    long totalBytes=0;
                    foreach(var e in arc.Entries) {
                        string norm=e.FullName.Replace('\\','/');
                        if(norm.EndsWith("/")) continue;
                        if(norm.StartsWith(prefix,StringComparison.OrdinalIgnoreCase)) {
                            selected.Add(e);totalBytes+=Math.Max(1,e.Length);
                        }
                    }
                    if(selected.Count==0) throw new InvalidDataException("压缩包内缺少有效运行文件。");
                    Directory.CreateDirectory(staging);
                    string stagingFull=Path.GetFullPath(staging).TrimEnd('\\')+"\\";
                    long copied=0;
                    byte[] buf=new byte[131072];
                    double startPct=verifyOfficialSha256?18:2,spanPct=verifyOfficialSha256?79:95;
                    for(int i=0;i<selected.Count;i++) {
                        ct.ThrowIfCancellationRequested();
                        var e=selected[i];
                        string rel=e.FullName.Replace('\\','/').Substring(prefix.Length).Replace('/','\\');
                        string outPath=Path.GetFullPath(Path.Combine(staging,rel));
                        if(!outPath.StartsWith(stagingFull,StringComparison.OrdinalIgnoreCase))
                            throw new InvalidDataException("安装包包含非法路径："+e.FullName);
                        Directory.CreateDirectory(Path.GetDirectoryName(outPath));
                        using(var src=e.Open())
                        using(var dst=File.Create(outPath)) {
                            int n;
                            while((n=src.Read(buf,0,buf.Length))>0) {
                                ct.ThrowIfCancellationRequested();
                                dst.Write(buf,0,n);
                                copied+=n;
                            }
                        }
                        if(progress!=null && (i%25==0 || i==selected.Count-1))
                            progress(startPct+spanPct*copied/Math.Max(1,totalBytes),
                                "正在解压 Lab AI 组件   "+(i+1)+" / "+selected.Count);
                    }
                    // Preserve upstream NOTICE.md / docs beside InDeBackend when present.
                    foreach(var e in arc.Entries) {
                        string norm=e.FullName.Replace('\\','/');
                        if(norm.EndsWith("/")||!norm.StartsWith(rootPrefix,StringComparison.OrdinalIgnoreCase)) continue;
                        string tail=norm.Substring(rootPrefix.Length);
                        if(tail.Equals("NOTICE.md",StringComparison.OrdinalIgnoreCase)||tail.Equals("README.md",StringComparison.OrdinalIgnoreCase)) {
                            string outPath=Path.GetFullPath(Path.Combine(root,tail));
                            if(outPath.StartsWith(Path.GetFullPath(root).TrimEnd('\\')+"\\",StringComparison.OrdinalIgnoreCase))
                                using(var src=e.Open()) using(var dst=File.Create(outPath)) src.CopyTo(dst);
                        }
                    }
                }
                if(!ValidateBackendDir(staging))
                    throw new InvalidDataException("解压后的组件不完整（缺少核心模型或运行环境）。");
                if(progress!=null) progress(98,"正在完成安装…");
                if(Directory.Exists(dest)) Directory.Move(dest,backup);
                Directory.Move(staging,dest);staging=null;
                if(Directory.Exists(backup)) { try { Directory.Delete(backup,true); } catch(IOException) { } catch(UnauthorizedAccessException) { } }
                if(progress!=null) progress(100,"Lab AI 组件安装完成。");
                return dest;
            } catch {
                if(!Directory.Exists(dest)&&Directory.Exists(backup)) { try { Directory.Move(backup,dest); } catch { } }
                throw;
            } finally {
                if(!String.IsNullOrEmpty(staging)&&Directory.Exists(staging)) {
                    try { Directory.Delete(staging,true); } catch(IOException) { } catch(UnauthorizedAccessException) { }
                }
            }
        }
        public static string DownloadAndInstallBackend(Action<double,string> progress,CancellationToken ct,string targetRoot=null)
        {
            ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
            string root=String.IsNullOrEmpty(targetRoot)?ManagedBackendRoot:targetRoot;
            Directory.CreateDirectory(root);
            string tmpZip=Path.Combine(root,"InDe-download-"+Guid.NewGuid().ToString("N").Substring(0,8)+".zip.part");
            try {
                var req=(HttpWebRequest)WebRequest.Create(BackendUrl);
                req.UserAgent="MingStarSoftDesktop/0.9.1";
                req.AllowAutoRedirect=true;
                req.Timeout=30000;
                req.ReadWriteTimeout=60000;
                using(ct.Register(()=>{ try { req.Abort(); } catch { } }))
                using(var resp=(HttpWebResponse)req.GetResponse())
                using(var net=resp.GetResponseStream())
                using(var fs=File.Create(tmpZip)) {
                    long total=resp.ContentLength>0?resp.ContentLength:405288000L;
                    long got=0;
                    byte[] buf=new byte[65536];
                    var clock=Stopwatch.StartNew();
                    long lastTick=0;
                    int n;
                    while((n=net.Read(buf,0,buf.Length))>0) {
                        ct.ThrowIfCancellationRequested();
                        fs.Write(buf,0,n);
                        got+=n;
                        long ms=clock.ElapsedMilliseconds;
                        if(progress!=null && (ms-lastTick>=120 || got>=total)) {
                            lastTick=ms;
                            double frac=Math.Min(1.0,(double)got/total);
                            progress(frac*72.0,string.Format("正在下载 Lab AI 组件   {0:0.0} / {1:0.0} MB  ({2}%)",
                                got/1048576.0,total/1048576.0,(int)(frac*100)));
                        }
                    }
                }
                ct.ThrowIfCancellationRequested();
                return InstallBackendFromZip(tmpZip,true,(p,msg)=>{
                    if(progress!=null) progress(72.0+p*0.28,msg);
                },ct,root);
            } catch(WebException) {
                if(ct.IsCancellationRequested) throw new OperationCanceledException(ct);
                throw;
            } finally {
                if(File.Exists(tmpZip)) { try { File.Delete(tmpZip); } catch(IOException) { } catch(UnauthorizedAccessException) { } }
            }
        }

        public static void Discard(string folder)
        {
            if(String.IsNullOrEmpty(folder)) return;
            string path=Path.GetFullPath(folder);
            string root=Path.GetFullPath(AppPaths.JobsRoot).TrimEnd('\\')+"\\";
            if(!path.StartsWith(root,StringComparison.OrdinalIgnoreCase)) return;
            try { if(Directory.Exists(path)) Directory.Delete(path,true); }
            catch(IOException) { } // Old job cleanup retries after outstanding handles close.
            catch(UnauthorizedAccessException) { }
        }
        public static IEnumerable<string> Bands(string dir,string plane,int w,int h)
        {
            for(int y=0;y<h;y+=256) {
                string name=Path.Combine(dir,plane+"-"+y+".bin");
                if(new FileInfo(name).Length!=6L*w*Math.Min(256,h-y))
                    throw new InvalidDataException("图像分带长度错误，无法使用 "+Path.GetFileName(name));
                yield return name;
            }
        }

        public static SourceInfo CopyOriginal(string dir,string active,SourceInfo original,CancellationToken ct)
        {
            if(original.Mode!="pair")throw new InvalidOperationException("当前工程未保存独立的有星原图。");
            int y=0;
            foreach(string part in Bands(active,"in",original.Width,original.Height)) {
                ct.ThrowIfCancellationRequested();
                File.Copy(part,Path.Combine(dir,"lab-src-"+y+".bin"));
                y+=256;
            }
            var next=new SourceInfo {
                InputName=original.InputName,DocName=original.DocName,InputPath=original.InputPath,
                BackgroundPath=original.BackgroundPath,ProjectPath=original.ProjectPath,
                Width=original.Width,Height=original.Height,Dpi=original.Dpi,Depth=original.Depth,
                Profile=original.Profile,IccBytes=original.IccBytes,AssumedSrgb=original.AssumedSrgb
            };
            if(next.IccBytes!=null)File.WriteAllBytes(Path.Combine(dir,"icc.bin"),next.IccBytes);
            Save(dir,"lab-source.json",new {w=next.Width,h=next.Height,dpi=next.Dpi,depth=next.Depth,
                profile=next.Profile,input=next.InputName});
            return next;
        }

        public static SourceInfo ReadPs(string dir,Dictionary<string,object> meta)
        {
            var src=new SourceInfo {FromPhotoshop=true, DocId=Convert.ToInt32(meta["docId"]),
                DocName=Convert.ToString(meta["name"]),InputName=Convert.ToString(meta["input"]),
                Width=Convert.ToInt32(meta["w"]),Height=Convert.ToInt32(meta["h"]),
                Depth=Convert.ToInt32(meta["depth"]),Dpi=Convert.ToDouble(meta["dpi"]),
                Profile=Convert.ToString(meta["profile"])};
            src.IccBytes=Colors.Find(src.Profile);
            if(src.IccBytes!=null) File.WriteAllBytes(Path.Combine(dir,"icc.bin"),src.IccBytes);
            return src;
        }

        public static LabOutput Run(string job,SourceInfo source,LabOptions options,Int32Rect? region,
                                    IProgress<LabProgress> progress,CancellationToken ct)
        {
            ct.ThrowIfCancellationRequested();
            string backend=Backend();
            string script=AppPaths.ResolveAsset("lab_runner.py");
            if(!File.Exists(script)) throw new FileNotFoundException("缺少 lab_runner.py，请重新构建桌面端。");
            var rect=region ?? new Int32Rect(0,0,source.Width,source.Height);
            string dir=Directory.CreateDirectory(Path.Combine(job,"lab-result-"+Guid.NewGuid().ToString("N"))).FullName;
            try {
                Save(dir,"request.json",new { @params=options, region=new[]{rect.X,rect.Y,rect.Width,rect.Height} });
                var psi=new ProcessStartInfo {
                    FileName=Path.Combine(backend,"runtime","python.exe"),
                    Arguments="-I -B -u \""+script+"\" \""+backend+"\" \""+dir+"\"",
                    WorkingDirectory=dir, UseShellExecute=false,CreateNoWindow=true,
                    RedirectStandardOutput=true,RedirectStandardError=true
                };
                var result=new LabOutput{Folder=dir,Rect=rect,Options=options,Full=!region.HasValue};
                var serializer=new JavaScriptSerializer();
                var devices=new List<string>();
                using(var process=Process.Start(psi))
                using(ct.Register(()=>{
                    try { if(!process.HasExited) process.Kill(); }
                    catch(InvalidOperationException) { }
                    catch(System.ComponentModel.Win32Exception) { }
                })) {
                    if((long)rect.Width*rect.Height>16000000) {
                        try {process.PriorityClass=ProcessPriorityClass.BelowNormal;}
                        catch(InvalidOperationException) { }
                        catch(System.ComponentModel.Win32Exception) { }
                    }
                    Task<string> diagnostics=process.StandardError.ReadToEndAsync();
                    string line,error=null;
                    bool done=false;
                    while((line=process.StandardOutput.ReadLine())!=null) {
                        // ONNX Runtime may print provider diagnostics outside the JSON protocol.
                        if(!line.StartsWith("{",StringComparison.Ordinal)) continue;
                        var evt=serializer.Deserialize<LabProgress>(line);
                        if(evt.stage=="error"){ error=evt.message; continue; }
                        if(evt.stage=="done") { result.Seconds=evt.seconds; done=true; }
                        if(evt.tile==1 && !devices.Contains(evt.device)) devices.Add(evt.device);
                        if(progress!=null) progress.Report(evt);
                    }
                    process.WaitForExit();
                    ct.ThrowIfCancellationRequested();
                    if(process.ExitCode!=0 || !done || !File.Exists(Path.Combine(dir,"result.json"))) {
                        string reason=error ?? diagnostics.Result.Trim().Split('\n').Last();
                        if(String.IsNullOrEmpty(reason)) reason="进程退出码 "+process.ExitCode+"，可尝试切换 CPU。";
                        throw new InvalidOperationException("Lab 处理失败 · "+reason);
                    }
                }
                result.Device=String.Join(" + ",devices.Select(x=>x=="dml"?"DirectML":"CPU"));
                foreach(var plane in options.Outputs()) Bands(dir,plane,rect.Width,rect.Height).ToList();
                return result;
            } catch { Discard(dir); throw; }
        }

        public static BitmapSource Preview(string job,string dir,string plane,SourceInfo source,int width,int height,
                                           Int32Rect rect,int limit,CancellationToken ct)
        {
            // Never keep a full RGB48 bitmap in the window. Only fetch scanlines needed for display.
            double scale=Math.Min(1.0,(double)limit/Math.Max(rect.Width,rect.Height));
            int w=Math.Max(1,(int)Math.Round(rect.Width*scale)), h=Math.Max(1,(int)Math.Round(rect.Height*scale));
            byte[] row=new byte[rect.Width*6],rgb=new byte[w*h*3];
            int[] columns=Enumerable.Range(0,w).Select(i=>Math.Min(rect.Width-1,(int)((i+.5)*rect.Width/w))*6).ToArray();
            int line=0;
            for(int y=rect.Y/256*256;y<rect.Y+rect.Height;y+=256)
            using(var stream=File.OpenRead(Path.Combine(dir,plane+"-"+y+".bin"))) {
                ct.ThrowIfCancellationRequested();
                int rows=Math.Min(256,height-y);
                if(stream.Length!=6L*width*rows) throw new InvalidDataException("预览图像数据不完整。");
                for(;line<h;line++) {
                    int local=rect.Y+(int)((line+.5)*rect.Height/h)-y;
                    if(local>=rows) break;
                    stream.Position=6L*(local*width+rect.X);
                    int filled=0;
                    while(filled<row.Length) {
                        int n=stream.Read(row,filled,row.Length-filled);
                        if(n==0) throw new EndOfStreamException();
                        filled+=n;
                    }
                    for(int col=0,j=line*w*3;col<w;col++) {
                        int i=columns[col];
                        for(int c=0;c<3;c++,i+=2) rgb[j++]=(byte)(((row[i+1]<<8)+row[i]+128)/257);
                    }
                }
            }
            rgb=Colors.ConvertPreview(job,rgb,source,w,h);
            var preview=BitmapSource.Create(w,h,96,96,PixelFormats.Rgb24,null,rgb,w*3);
            preview.Freeze(); return preview;
        }


        static void ReadRow(Stream stream,byte[] row)
        {
            for(int pos=0;pos<row.Length;) {
                int n=stream.Read(row,pos,row.Length-pos);
                if(n==0)throw new EndOfStreamException("图像分带不完整。");
                pos+=n;
            }
        }

        // Keep the original AI background available. A second, reversible base
        // subtracts the nonnegative RGB16 stars from the last pre-separation image.
        public static void MatchBackground(string job,SourceInfo source,LabOutput result,CancellationToken ct)
        {
            if(!result.Options.separate || result.Options.unscreen)
                throw new InvalidOperationException("精确重组仅适用于线性减淡。");
            string dest=Path.Combine(result.Folder,"matched");
            if(Directory.Exists(dest))return;
            string pending=Directory.CreateDirectory(dest+"-tmp").FullName;
            int w=result.Rect.Width,h=result.Rect.Height;
            string prefix=result.Options.noise?"noise":result.Options.conv?"conv":"lab-src";
            bool raw=prefix=="lab-src";
            int stride=raw?source.Width:w;
            int left=raw?result.Rect.X:0,top=raw?result.Rect.Y:0;
            var baseRow=new byte[6*w];
            var stars=new byte[6*w];
            FileStream input=null;
            try {
                int offset=0;
                foreach(var file in Bands(result.Folder,"in",w,h)) {
                    using(var points=File.OpenRead(file))
                    using(var layer=File.Create(Path.Combine(pending,"bg-"+offset+".bin"))) {
                        for(int y=offset;y<Math.Min(offset+256,h);y++) {
                            ct.ThrowIfCancellationRequested();
                            int py=top+y;
                            if(input==null||py%256==0) {
                                if(input!=null)input.Dispose();
                                input=File.OpenRead(Path.Combine(raw?job:result.Folder,prefix+"-"+(py/256*256)+".bin"));
                            }
                            long pos=((long)(py%256)*stride+left)*6;
                            if(input.Position!=pos)input.Position=pos;
                            ReadRow(input,baseRow);ReadRow(points,stars);
                            for(int j=0;j<stars.Length;j+=2) {
                                int value=(baseRow[j]|(baseRow[j+1]<<8))-(stars[j]|(stars[j+1]<<8));
                                if(value<0)throw new InvalidDataException("星点层与分离前图像不匹配。");
                                baseRow[j]=(byte)value;baseRow[j+1]=(byte)(value>>8);
                            }
                            layer.Write(baseRow,0,baseRow.Length);
                        }
                    }
                    offset+=256;
                }
                ct.ThrowIfCancellationRequested();
                Directory.Move(pending,dest);
            } catch { Discard(pending); throw; }
            finally { if(input!=null)input.Dispose(); }
        }

        public static string Prepare(string job,SourceInfo source,LabOutput output,Dictionary<string,object> ps,
                                     CancellationToken ct,out SourceInfo info)
        {
            if(!output.Full || !output.Options.separate)
                throw new InvalidOperationException("进入精调需要全图星点和无星背景。");
            bool linked=ps!=null;
            string dir=linked?job:output.Folder;
            string ready=NewJob();
            try {
                foreach(string plane in new[]{"in","bg"})
                    foreach(string part in Bands(linked?dir:output.PlaneFolder(plane),plane,source.Width,source.Height)) {
                        ct.ThrowIfCancellationRequested();
                        File.Copy(part,Path.Combine(ready,Path.GetFileName(part)));
                    }
                string meta=Path.Combine(dir,"source.json");
                if(output.Exact&&!linked) {
                    var fields=new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(File.ReadAllText(meta));
                    ((Dictionary<string,object>)fields["lab"])["exact"]=true;
                    Save(ready,"source.json",fields);
                } else File.Copy(meta,Path.Combine(ready,"source.json"));
                if(source.IccBytes!=null) File.WriteAllBytes(Path.Combine(ready,"icc.bin"),source.IccBytes);
                info=new SourceInfo {
                    FromPhotoshop=linked, DocId=linked?source.DocId:0, DocName=source.DocName,
                    Width=source.Width,Height=source.Height, Depth=linked?source.Depth:16,
                    InputPath=source.InputPath, BackgroundPath=source.BackgroundPath,ProjectPath=source.ProjectPath,
                    Dpi=source.Dpi, Profile=source.Profile,
                    AssumedSrgb=source.AssumedSrgb, IccBytes=source.IccBytes, Mode="stars",Screen=output.Options.unscreen,
                    InputName=linked?Convert.ToString(ps["input"]):"InDeStars · 星点",
                    BackgroundName=linked?Convert.ToString(ps["background"]):"InDeStars · 无星背景"
                };
                ct.ThrowIfCancellationRequested();
                return ready;
            } catch { Discard(ready); throw; }
        }
    }
}
