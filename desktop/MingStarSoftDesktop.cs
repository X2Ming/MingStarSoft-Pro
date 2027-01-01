// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
// MingStarSoft Desktop · Lab 0.9.1 beta (Windows Native 64-bit WPF)
// Native desktop interface with the shared engine, optional OpenCL and Photoshop UXP bridge.

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using System.Windows.Threading;
using Microsoft.Win32;

[assembly: System.Reflection.AssemblyTitle("MingStarSoft Desktop")]
[assembly: System.Reflection.AssemblyProduct("MingStarSoft Desktop")]
[assembly: System.Reflection.AssemblyDescription("Star field editor for Windows x64")]
[assembly: System.Reflection.AssemblyCompany(StarSoftDesktop.ProductCredit.Author)]
[assembly: System.Reflection.AssemblyCopyright(StarSoftDesktop.ProductCredit.Copyright + " · " + StarSoftDesktop.ProductCredit.Profile)]
[assembly: System.Reflection.AssemblyVersion("0.9.1.0")]
[assembly: System.Reflection.AssemblyFileVersion("0.9.1.1")]
[assembly: System.Reflection.AssemblyInformationalVersion("0.9.1-beta+Lab.UPoint4.Photo.R1.1")]

namespace StarSoftDesktop
{
    internal static class ProductCredit
    {
        internal const string Author = "X_ming";
        internal const string Copyright = "© 2026 " + Author;
        internal const string Profile = "https://github.com/X2Ming";
    }

    public partial class RenderParams
    {
        public bool manual;
        public int step = 1;
        public Dictionary<string,int> detail;
        public int[][] inCurve;
        public int[][] outCurve;
        public List<LocalMask> localMasks, boostMasks, zoneMasks;
        public int quickLimit;
        public bool follow = false;
        public bool graded, rescue;
        public int coreStyle = 0;      // 0 = tight (紧致), 1 = full (饱满)
        public int shrink = 50;
        public int boost = 50;
        public int soft = 50;
        public int coreStrength = 100; // 0..200%
        public int coreBlend = 60;     // 0..100%
        public int midResponse = 45;   // 0..100%
        public bool opticalKnee;       // default false for legacy JSON; new sessions enable it
        public int range = 112;        // 50..200% (aligned with Grade 2 = 112%)
        public int sat = 100;

        public static int[][] CloneCurve(int[][] c)
        {
            if (c == null) return null;
            var copy = new int[c.Length][];
            for (int i = 0; i < c.Length; i++) copy[i] = new[] { c[i][0], c[i][1] };
            return copy;
        }

        public static List<LocalMask> CloneLocalMasks(List<LocalMask> list)
        {
            if (list == null || list.Count == 0) return null;
            var copy = new List<LocalMask>(list.Count);
            for (int i = 0; i < list.Count; i++) copy.Add(list[i].Clone());
            return copy;
        }

        public RenderParams Clone()
        {
            return new RenderParams
            {
                manual = manual, photo=photo, filters=CopyFilters(filters),
                step = step,
                detail = detail == null ? null : new Dictionary<string,int>(detail),
                inCurve = CloneCurve(inCurve),
                outCurve = CloneCurve(outCurve),
                localMasks = CloneLocalMasks(localMasks), boostMasks=CloneLocalMasks(boostMasks), zoneMasks=CloneLocalMasks(zoneMasks),
                quickLimit = quickLimit,
                follow = follow, graded=graded, rescue=rescue,
                coreStyle = coreStyle,
                shrink = shrink,
                boost = boost,
                soft = soft,
                coreStrength = coreStrength,
                coreBlend = coreBlend,
                midResponse = midResponse,
                opticalKnee = opticalKnee,
                range = range,
                sat = sat
            };
        }
    }

    public class SourceInfo
    {
        public bool FromPhotoshop;
        public int DocId;
        public string DocName;
        public int Width;
        public int Height;
        public int Depth = 16;
        public string Profile = "sRGB IEC61966-2.1";
        public string Mode = "pair"; // "pair" or "stars"
        public bool Screen;
        public string InputName;
        public string BackgroundName;
        public double Dpi = 300;
        public byte[] IccBytes;
        public string InputPath, BackgroundPath, ProjectPath;
        public bool AssumedSrgb;
    }

    public static class AppPaths
    {
        public static readonly string BaseDir = AppDomain.CurrentDomain.BaseDirectory;
        public static readonly string DataRoot = ResolveDataRoot();
        static string ResolveDataRoot()
        {
            var p=Environment.GetEnvironmentVariable("STARSOFT_DATA_ROOT");
            if(!String.IsNullOrWhiteSpace(p)&&System.IO.Path.IsPathRooted(p))
                return System.IO.Path.GetFullPath(p);
            string localApp=Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            string modern=System.IO.Path.Combine(localApp, "MingStarSoftDesktop", "0.9.1-Lab-U4");
            MigrateLegacyDataIfNeeded(localApp, modern);
            return modern;
        }
        static void MigrateLegacyDataIfNeeded(string localApp, string modern)
        {
            try
            {
                string marker=System.IO.Path.Combine(modern, ".migrated-from-starsoft");
                if(File.Exists(marker)) return;
                string legacy=System.IO.Path.Combine(localApp, "StarSoftDesktop", "0.9.1-Lab-U4");
                if(!Directory.Exists(legacy)) return;
                Directory.CreateDirectory(modern);
                foreach(string name in new[]{"workspace-v3.json","photoshop.txt","scratch.txt","low-memory.flag"})
                {
                    CopyIfMissing(System.IO.Path.Combine(legacy, name), System.IO.Path.Combine(modern, name));
                }
                foreach(string sub in new[]{"history-photo-r1","history-v1","presets-v1","ps-links-v1","catalog-v1"})
                {
                    CopyDirMissing(System.IO.Path.Combine(legacy, sub), System.IO.Path.Combine(modern, sub));
                }
                string legacyTopPs=System.IO.Path.Combine(localApp, "StarSoftDesktop", "photoshop.txt");
                string modernTopPs=System.IO.Path.Combine(localApp, "MingStarSoftDesktop", "photoshop.txt");
                CopyIfMissing(legacyTopPs, modernTopPs);
                File.WriteAllText(marker, "migrated", Encoding.UTF8);
            }
            catch(IOException) { }
            catch(UnauthorizedAccessException) { }
        }
        static void CopyIfMissing(string src, string dst)
        {
            try
            {
                if(!File.Exists(src) || File.Exists(dst)) return;
                Directory.CreateDirectory(System.IO.Path.GetDirectoryName(dst));
                File.Copy(src, dst, false);
            }
            catch(IOException) { }
            catch(UnauthorizedAccessException) { }
        }
        static void CopyDirMissing(string srcDir, string dstDir)
        {
            if(!Directory.Exists(srcDir)) return;
            try
            {
                Directory.CreateDirectory(dstDir);
                foreach(string f in Directory.GetFiles(srcDir))
                    CopyIfMissing(f, System.IO.Path.Combine(dstDir, System.IO.Path.GetFileName(f)));
                foreach(string d in Directory.GetDirectories(srcDir))
                    CopyDirMissing(d, System.IO.Path.Combine(dstDir, System.IO.Path.GetFileName(d)));
            }
            catch(IOException) { }
            catch(UnauthorizedAccessException) { }
        }
        public static string JobsRoot = ResolveJobsRoot();
        public static bool PreferLowMemory = File.Exists(System.IO.Path.Combine(DataRoot,"low-memory.flag"));
        public static string ResolveJobsRoot()
        {
            string local=System.IO.Path.Combine(DataRoot,"jobs");
            string root=Environment.GetEnvironmentVariable("STARSOFT_SCRATCH");
            var config=System.IO.Path.Combine(DataRoot,"scratch.txt");
            try {
                if(String.IsNullOrWhiteSpace(root) && File.Exists(config))root=File.ReadAllText(config).Trim();
                if(!String.IsNullOrWhiteSpace(root) && System.IO.Path.IsPathRooted(root))
                    return System.IO.Path.Combine(System.IO.Path.GetFullPath(root),"MingStarSoftDesktop","jobs");
            } catch(IOException) {}
            catch(ArgumentException) {}
            return local;
        }
        public static readonly string CatalogRoot = System.IO.Path.Combine(DataRoot, "catalog-v1");
        public static readonly string PsPathFile = System.IO.Path.Combine(DataRoot, "photoshop.txt");

        public static string ResolveAsset(string name)
        {
            string p1 = System.IO.Path.Combine(BaseDir, name);
            if (File.Exists(p1)) return p1;
            string p2 = System.IO.Path.Combine(BaseDir, "..", name);
            if (File.Exists(p2)) return System.IO.Path.GetFullPath(p2);
            return p1;
        }

        public static string FindNodeExe()
        {
            string bundled = System.IO.Path.Combine(BaseDir, "node.exe");
            if (File.Exists(bundled)) return bundled;
            string[] candidates = {
                @"C:\Program Files\nodejs\node.exe",
                @"C:\Program Files (x86)\nodejs\node.exe"
            };
            foreach (var c in candidates) if (File.Exists(c)) return c;
            var envPath = Environment.GetEnvironmentVariable("PATH") ?? "";
            foreach (var dir in envPath.Split(';'))
            {
                if (string.IsNullOrWhiteSpace(dir)) continue;
                try
                {
                    string f = System.IO.Path.Combine(dir.Trim(), "node.exe");
                    if (File.Exists(f)) return f;
                }
                catch { }
            }
            return "node.exe";
        }

        public static string FindPhotoshopExe()
        {
            try
            {
                foreach (var proc in Process.GetProcessesByName("Photoshop"))
                {
                    try
                    {
                        string path = proc.MainModule.FileName;
                        if (!string.IsNullOrEmpty(path) && File.Exists(path)) return path;
                    }
                    catch { }
                }
            }
            catch { }

            string localAppRoot = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            foreach (string savedFile in new[] {
                PsPathFile,
                System.IO.Path.Combine(localAppRoot, @"MingStarSoftDesktop\photoshop.txt"),
                System.IO.Path.Combine(localAppRoot, @"StarSoftDesktop\0.9.1-Lab-U4\photoshop.txt"),
                System.IO.Path.Combine(localAppRoot, @"StarSoftDesktop\photoshop.txt"),
                System.IO.Path.Combine(localAppRoot, @"Programs\StarSoft-Lab-093\photoshop.txt")
            })
            {
                if (File.Exists(savedFile))
                {
                    string saved = File.ReadAllText(savedFile, Encoding.UTF8).Trim().Trim('"');
                    if (File.Exists(saved)) return saved;
                }
            }

            var roots = new List<string>();
            roots.Add(System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "Adobe"));
            foreach (var drive in DriveInfo.GetDrives())
            {
                if (drive.DriveType != DriveType.Fixed) continue;
                roots.Add(System.IO.Path.Combine(drive.Name, "Adobe"));
                roots.Add(System.IO.Path.Combine(drive.Name, "Program Files", "Adobe"));
            }
            var found = new List<string>();
            foreach (var r in roots)
            {
                if (!Directory.Exists(r)) continue;
                try
                {
                    foreach (var d in Directory.GetDirectories(r, "Adobe Photoshop*"))
                    {
                        string exe = System.IO.Path.Combine(d, "Photoshop.exe");
                        if (File.Exists(exe)) found.Add(exe);
                    }
                }
                catch { }
            }
            if (found.Count > 0)
            {
                found.Sort((a, b) =>
                {
                    bool ba = a.IndexOf("Beta", StringComparison.OrdinalIgnoreCase) >= 0;
                    bool bb = b.IndexOf("Beta", StringComparison.OrdinalIgnoreCase) >= 0;
                    if (ba != bb) return ba ? 1 : -1;
                    return string.Compare(b, a, StringComparison.OrdinalIgnoreCase);
                });
                return found[0];
            }

            try
            {
                using (var clsidKey = Registry.ClassesRoot.OpenSubKey(@"Photoshop.Application\CLSID"))
                {
                    string clsid = clsidKey != null ? clsidKey.GetValue("") as string : null;
                    if (!string.IsNullOrEmpty(clsid))
                    {
                        using (var srvKey = Registry.ClassesRoot.OpenSubKey(@"CLSID\" + clsid + @"\LocalServer32"))
                        {
                            string cmd = srvKey != null ? srvKey.GetValue("") as string : null;
                            if (!string.IsNullOrEmpty(cmd))
                            {
                                int idx = cmd.IndexOf(".exe", StringComparison.OrdinalIgnoreCase);
                                if (idx > 0)
                                {
                                    string exe = cmd.Substring(0, idx + 4).Trim().Trim('"');
                                    if (File.Exists(exe)) return exe;
                                }
                            }
                        }
                    }
                }
            }
            catch { }

            return null;
        }
    }

    public static partial class TiffIO
    {
        public const int BandSize = 256;

        public static string ParseIccDescription(byte[] icc)
        {
            if (icc == null || icc.Length < 132) return null;
            try
            {
                int tagCount = ReadBE32(icc, 128);
                if (tagCount <= 0 || tagCount > 200) return null;
                for (int i = 0; i < tagCount; i++)
                {
                    int off = 132 + i * 12;
                    if (off + 12 > icc.Length) break;
                    string sig = Encoding.ASCII.GetString(icc, off, 4);
                    if (sig != "desc") continue;
                    int dOff = ReadBE32(icc, off + 4);
                    int dLen = ReadBE32(icc, off + 8);
                    if (dOff < 0 || dOff + 12 > icc.Length || dLen < 12) continue;
                    string dtype = Encoding.ASCII.GetString(icc, dOff, 4);
                    if (dtype == "desc")
                    {
                        int slen = ReadBE32(icc, dOff + 8);
                        if (slen > 1 && dOff + 12 + slen <= icc.Length)
                            return Encoding.ASCII.GetString(icc, dOff + 12, slen - 1).Trim('\0', ' ');
                    }
                    else if (dtype == "mluc" && dOff + 28 <= icc.Length)
                    {
                        int recCount = ReadBE32(icc, dOff + 8);
                        if (recCount >= 1)
                        {
                            int sLen = ReadBE32(icc, dOff + 20);
                            int sOff = ReadBE32(icc, dOff + 24);
                            if (sLen > 0 && dOff + sOff + sLen <= icc.Length)
                                return Encoding.BigEndianUnicode.GetString(icc, dOff + sOff, sLen).Trim('\0', ' ');
                        }
                    }
                }
            }
            catch { }
            return null;
        }

        private static int ReadBE32(byte[] b, int o)
        {
            return (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
        }

        public static void LoadTiffPairToJob(
            string firstPath, string bgPath, bool firstIsStars, bool screenMode,
            string jobDir, Action<int, string> progress, out SourceInfo info)
        {
            progress(2, "读取输入 TIFF 文件");
            int w1, h1, depth1; double dpi1; byte[] icc1; string prof1;
            int w2, h2, depth2; double dpi2; byte[] icc2; string prof2;

            WriteBandsFromTiff(firstPath, jobDir, "in", p => progress(2 + p * 35 / 100, "读取第一张 TIFF"),
                out w1, out h1, out depth1, out dpi1, out icc1, out prof1);
            WriteBandsFromTiff(bgPath, jobDir, "bg", p => progress(38 + p * 35 / 100, "读取去星背景 TIFF"),
                out w2, out h2, out depth2, out dpi2, out icc2, out prof2);

            if (w1 != w2 || h1 != h2)
                throw new InvalidOperationException(string.Format("两张 TIFF 尺寸不一致：{0}×{1} vs {2}×{3}。", w1, h1, w2, h2));
            if (w1>65535 || h1>65535 || (long)w1 * h1 > 320000000L)
                throw new InvalidOperationException("支持最多 3.2 亿像素，单边上限 65535 像素。");

            if ((icc1 == null) != (icc2 == null) || (icc1 != null && !icc1.SequenceEqual(icc2)))
                throw new InvalidDataException("两张 TIFF 的 ICC 配置不同，请先在 PS 中将两张都转换为同一 RGB 配置并嵌入配置文件。");
            string profile = icc1 == null ? "sRGB IEC61966-2.1" : (prof1 ?? prof2);
            if (string.IsNullOrWhiteSpace(profile)) throw new InvalidDataException("无法识别 TIFF 的 ICC 配置名称。");
            byte[] icc = icc1 ?? Colors.Find(profile);
            if (icc != null) Colors.Validate(icc);
            if (icc != null && icc.Length > 0)
                File.WriteAllBytes(System.IO.Path.Combine(jobDir, "icc.bin"), icc);

            info = new SourceInfo
            {
                FromPhotoshop = false, InputPath = firstPath, BackgroundPath = bgPath, AssumedSrgb = icc1 == null,
                DocName = System.IO.Path.GetFileNameWithoutExtension(firstPath),
                Width = w1,
                Height = h1,
                Depth = Math.Max(depth1, depth2),
                Profile = profile,
                Mode = firstIsStars ? "stars" : "pair",
                Screen = firstIsStars && screenMode,
                InputName = System.IO.Path.GetFileName(firstPath),
                BackgroundName = System.IO.Path.GetFileName(bgPath),
                Dpi = dpi1 > 1 ? dpi1 : 300,
                IccBytes = icc
            };

            var ser = new JavaScriptSerializer();
            var meta = new Dictionary<string, object>
            {
                { "w", info.Width },
                { "h", info.Height },
                { "mode", info.Mode },
                { "screen", info.Screen },
                { "profile", info.Profile },
                { "depth", info.Depth },
                { "dpi", Math.Round(info.Dpi) },
                { "input", info.InputName },
                { "background", info.BackgroundName }
            };
            File.WriteAllText(System.IO.Path.Combine(jobDir, "source.json"), ser.Serialize(meta), new UTF8Encoding(false));
            progress(75, "TIFF 数据已就绪");
        }

        private static void WriteBandsFromTiff(
            string path, string jobDir, string prefix, Action<int> pct,
            out int width, out int height, out int depth, out double dpi, out byte[] iccBytes, out string profileName)
        {
            iccBytes = null;
            profileName = null;
            using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read))
            {
                var dec = BitmapDecoder.Create(fs, BitmapCreateOptions.PreservePixelFormat | BitmapCreateOptions.IgnoreColorProfile, BitmapCacheOption.None);
                var frame = dec.Frames[0];
                width = frame.PixelWidth;
                height = frame.PixelHeight;
                dpi = frame.DpiX > 1 ? frame.DpiX : 300;
                if (width>65535 || height>65535 || (long)width * height > 320000000L) throw new InvalidDataException("支持最多 3.2 亿像素，单边上限 65535 像素。");
                if(prefix=="in" || prefix=="lab-src"){
                    var volume=new DriveInfo(System.IO.Path.GetPathRoot(jobDir));
                    long needed=(long)width*height*18+1073741824L;
                    if(volume.IsReady && volume.AvailableFreeSpace<needed)
                        throw new IOException("临时盘空间不足，请预留 " + Math.Ceiling(needed/1073741824.0) + " GB，或用 STARSOFT_SCRATCH 指定临时目录后重启。");
                }
                if (frame.Format != PixelFormats.Rgb48 && frame.Format != PixelFormats.Rgb24 &&
                    frame.Format != PixelFormats.Bgr24 && frame.Format != PixelFormats.Bgr32)
                    throw new InvalidDataException("请提供不含透明通道的 8 或 16 位 RGB 照片。");
                depth = frame.Format == PixelFormats.Rgb48 ? 16 : 8;

                if (frame.ColorContexts != null && frame.ColorContexts.Count > 0)
                {
                    try
                    {
                        using (var cs = frame.ColorContexts[0].OpenProfileStream())
                        using (var ms = new MemoryStream())
                        {
                            cs.CopyTo(ms);
                            iccBytes = ms.ToArray();
                            profileName = ParseIccDescription(iccBytes);
                        }
                    }
                    catch (Exception ex) { throw new InvalidDataException("读取嵌入 ICC 失败。", ex); }
                }

                BitmapSource src = frame;
                if (src.Format != PixelFormats.Rgb48)
                {
                    var conv = new FormatConvertedBitmap();
                    conv.BeginInit();
                    conv.Source = src;
                    conv.DestinationFormat = PixelFormats.Rgb48;
                    conv.EndInit();
                    src = conv;
                }

                int stride = width * 6;
                byte[] bandBuf = new byte[stride * BandSize];
                for (int y = 0; y < height; y += BandSize)
                {
                    int bh = Math.Min(BandSize, height - y);
                    int byteLen = stride * bh;
                    src.CopyPixels(new Int32Rect(0, y, width, bh), bandBuf, stride, 0);
                    string outFile = System.IO.Path.Combine(jobDir, prefix + "-" + y + ".bin");
                    using (var ofs = new FileStream(outFile, FileMode.Create, FileAccess.Write, FileShare.None))
                    {
                        ofs.Write(bandBuf, 0, byteLen);
                    }
                    pct((y + bh) * 100 / height);
                }
            }
        }

        public static void WriteRgb16Tiff(string u16Path, string outTiffPath, int width, int height, double dpi, byte[] iccBytes)
        {
            WriteChecked(u16Path, outTiffPath, width, height, dpi, iccBytes, CancellationToken.None);
        }

        public static void WriteChecked(string u16Path, string outTiffPath, int width, int height, double dpi, byte[] iccBytes, CancellationToken ct)
        {
            if (width < 1 || height < 1 || width>65535 || height>65535 || (long)width * height > 320000000L) throw new InvalidDataException("导出尺寸无效。");
            long expected = 6L * width * height;
            using (var src = File.OpenRead(u16Path))
            {
                if (src.Length != expected) throw new InvalidDataException("16 位像素数据长度不正确，原文件未改动。");
                ProjectIO.SaveAtomic(outTiffPath, tmp => WriteStream(tmp, width, height, dpi, iccBytes, writer => CopySamples(src, writer, ct)), ct);
            }
        }

        private static void CopySamples(Stream src, BinaryWriter writer, CancellationToken ct)
        {
            var buffer = new byte[256 * 1024];
            int read;
            while ((read = src.Read(buffer, 0, buffer.Length)) > 0)
            {
                ct.ThrowIfCancellationRequested();
                writer.Write(buffer, 0, read);
            }
        }

        private static void WriteStream(string outTiffPath, int width, int height, double dpi, byte[] iccBytes, Action<BinaryWriter> writePixels)
        {
            long pixelBytes = (long)width * height * 6L;
            if (pixelBytes > 3900000000L)
                throw new InvalidOperationException("图像超过标准 32 位 TIFF 文件上限（4 GB）。");

            bool hasIcc = iccBytes != null && iccBytes.Length > 0;
            int numEntries = hasIcc ? 12 : 11;
            int ifdSize = 2 + numEntries * 12 + 4;
            int extraOffset = 8 + ifdSize;
            int bpsOffset = extraOffset;
            int xresOffset = bpsOffset + 6;
            int yresOffset = xresOffset + 8;
            int iccOffset = yresOffset + 8;
            int dataOffset = iccOffset + (hasIcc ? iccBytes.Length : 0);
            if ((dataOffset & 1) != 0) dataOffset++;

            uint dpiNum = (uint)Math.Max(72, Math.Round((dpi > 1 ? dpi : 300) * 100));
            uint dpiDen = 100;

            using (var bw = new BinaryWriter(new FileStream(outTiffPath, FileMode.CreateNew, FileAccess.Write, FileShare.None)))
            {
                bw.Write((byte)'I'); bw.Write((byte)'I');
                bw.Write((ushort)42);
                bw.Write((uint)8);

                bw.Write((ushort)numEntries);
                Action<ushort, ushort, uint, uint> tag = (id, type, count, val) =>
                {
                    bw.Write(id); bw.Write(type); bw.Write(count); bw.Write(val);
                };

                tag(256, 4, 1, (uint)width);
                tag(257, 4, 1, (uint)height);
                tag(258, 3, 3, (uint)bpsOffset);
                tag(259, 3, 1, 1);
                tag(262, 3, 1, 2);
                tag(273, 4, 1, (uint)dataOffset);
                tag(277, 3, 1, 3);
                tag(278, 4, 1, (uint)height);
                tag(279, 4, 1, (uint)pixelBytes);
                tag(282, 5, 1, (uint)xresOffset);
                tag(283, 5, 1, (uint)yresOffset);
                if (hasIcc)
                    tag(34675, 7, (uint)iccBytes.Length, (uint)iccOffset);
                bw.Write((uint)0);

                bw.Write((ushort)16); bw.Write((ushort)16); bw.Write((ushort)16);
                bw.Write(dpiNum); bw.Write(dpiDen);
                bw.Write(dpiNum); bw.Write(dpiDen);
                if (hasIcc) bw.Write(iccBytes);
                while (bw.BaseStream.Position < dataOffset) bw.Write((byte)0);

                writePixels(bw);
                if (bw.BaseStream.Position != dataOffset + pixelBytes) throw new InvalidDataException("写入数据长度不符。");
                bw.Flush();
                ((FileStream)bw.BaseStream).Flush(true);
            }
        }
    }

    public class PhotoshopBridge
    {
        public string PhotoshopExe { get; set; }

        public PhotoshopBridge()
        {
            PhotoshopExe = AppPaths.FindPhotoshopExe();
        }

        public async Task<Dictionary<string, object>> RunActionAsync(
            string jobDir, string action, CancellationToken ct, Action<string> onStatus, Action<int> onRead = null)
        {
            if (string.IsNullOrEmpty(PhotoshopExe) || !File.Exists(PhotoshopExe))
                throw new InvalidOperationException("未找到 Photoshop.exe，请先点击左上「文件 ▾ → 指定 Photoshop 路径」选择安装目录。");

            string preamblePath = AppPaths.ResolveAsset("ps-preamble.js");
            string scriptPath = AppPaths.ResolveAsset("photoshop.js");
            if (!File.Exists(preamblePath))
                throw new FileNotFoundException("缺少运行时组件 ps-preamble.js，请重新运行桌面版构建脚本。", preamblePath);
            if (!File.Exists(scriptPath))
                throw new FileNotFoundException("缺少组件 photoshop.js。", scriptPath);

            Directory.CreateDirectory(jobDir);
            string links = System.IO.Path.Combine(AppPaths.DataRoot, "ps-links-v1");
            Directory.CreateDirectory(links);
            string opId = Guid.NewGuid().ToString("N");
            string activeFile = System.IO.Path.Combine(jobDir, "active.txt");
            string replyFile = System.IO.Path.Combine(jobDir, "reply-" + opId + ".json");
            string progressFile = System.IO.Path.Combine(jobDir, "progress-" + opId + ".txt");
            int lastPercent = 0;
            string psjsFile = System.IO.Path.Combine(jobDir, "run-" + opId + ".psjs");

            var utf8 = new UTF8Encoding(false);
            File.WriteAllText(activeFile, opId, utf8);

            var ser = new JavaScriptSerializer();
            var reqObj = new Dictionary<string, object>
            {
                { "dir", jobDir.Replace('\\', '/') },
                { "links", links.Replace('\\', '/') },
                { "id", opId },
                { "action", action }
            };
            string preamble = File.ReadAllText(preamblePath, Encoding.UTF8);
            string body = File.ReadAllText(scriptPath, Encoding.UTF8);
            string fullScript = preamble + "\nconst DESKTOP_REQUEST=" + ser.Serialize(reqObj) + ";\n" + body + "\n";
            File.WriteAllText(psjsFile, fullScript, utf8);

            onStatus(action == "new" ? "正在 Photoshop 中新建文档…" :
                action == "read" || action == "lab-read" || action == "photo-read" ? "正在向 Photoshop 请求读取当前文档图层…" : "正在向 Photoshop 写回分层结果…");

            var psi = new ProcessStartInfo
            {
                FileName = PhotoshopExe,
                Arguments = "\"" + psjsFile + "\"",
                WorkingDirectory = AppPaths.DataRoot,
                UseShellExecute = false
            };
            var sw = Stopwatch.StartNew();
            var idleSw = Stopwatch.StartNew();
            string lastProgressText = null;
            DateTime lastProgressWriteUtc = DateTime.MinValue;
            try
            {
                ct.ThrowIfCancellationRequested();
                using (Process.Start(psi)) { }
                while (true)
                {
                    if (ct.IsCancellationRequested)
                    {
                        try { File.WriteAllText(activeFile, "cancelled", utf8); } catch { }
                        throw new OperationCanceledException("已取消 Photoshop 通信。");
                    }
                    if (File.Exists(progressFile))
                    {
                        try
                        {
                            DateTime wt = File.GetLastWriteTimeUtc(progressFile);
                            string txt = File.ReadAllText(progressFile).Trim();
                            if (wt != lastProgressWriteUtc || txt != lastProgressText)
                            {
                                lastProgressWriteUtc = wt;
                                lastProgressText = txt;
                                idleSw.Restart();
                            }
                            int pct;
                            if (onRead != null && int.TryParse(txt, out pct) && pct > lastPercent && pct <= 100)
                            {
                                onRead(pct); lastPercent = pct;
                            }
                        }
                        catch (IOException) { }
                    }
                    if (File.Exists(replyFile))
                    {
                        await Task.Delay(60, ct);
                        string raw = File.ReadAllText(replyFile, Encoding.UTF8);
                        if (!string.IsNullOrWhiteSpace(raw))
                        {
                            var reply = ser.Deserialize<Dictionary<string, object>>(raw);
                            bool ok = reply != null && reply.ContainsKey("ok") && Convert.ToBoolean(reply["ok"]);
                            if (!ok)
                            {
                                string msg = (reply != null && reply.ContainsKey("message") && reply["message"] != null)
                                    ? Convert.ToString(reply["message"])
                                    : "Photoshop 返回未知错误。";
                                if (action=="update" && reply!=null && reply.ContainsKey("safeGroup") && Convert.ToBoolean(reply["safeGroup"]))
                                    throw new ReeditException(msg);
                                throw new InvalidOperationException(msg);
                            }
                            return reply.ContainsKey("result") ? reply["result"] as Dictionary<string, object> : new Dictionary<string, object>();
                        }
                    }
                    if (idleSw.Elapsed.TotalSeconds > 300)
                        throw new TimeoutException("等待 Photoshop 响应超时（超过 5 分钟无进展）。请确认 Photoshop 未弹出阻塞对话框。");
                    if (sw.Elapsed.TotalSeconds > 1800)
                        throw new TimeoutException("Photoshop 传输总耗时超过 30 分钟上限，已停止等待。");
                    await Task.Delay(120, ct);
                }
            }
            finally
            {
                try
                {
                    if (File.Exists(activeFile) && File.ReadAllText(activeFile).Trim() == opId)
                        File.WriteAllText(activeFile, "closed", utf8);
                }
                catch (IOException) { }
                try { if (File.Exists(psjsFile)) File.Delete(psjsFile); } catch { }
                try { if (File.Exists(replyFile)) File.Delete(replyFile); } catch { }
                try { if (File.Exists(progressFile)) File.Delete(progressFile); } catch { }
            }
        }
    }

    public class WorkerHost : IDisposable
    {
        private Process _proc;
        private readonly object _lock = new object();
        private TaskCompletionSource<Dictionary<string, object>> _pending;
        private readonly JavaScriptSerializer _ser = new JavaScriptSerializer { MaxJsonLength = 64 * 1024 * 1024 };
        public event Action<int, string> Progress;

        public void Start(string jobDir)
        {
            Stop();
            string nodeExe = AppPaths.FindNodeExe();
            string workerJs = AppPaths.ResolveAsset("worker.cjs");
            if (!File.Exists(workerJs))
                throw new FileNotFoundException("缺少计算进程 worker.cjs。", workerJs);

            var psi = new ProcessStartInfo
            {
                FileName = nodeExe,
                Arguments = "\"" + workerJs + "\" \"" + jobDir + "\"",
                WorkingDirectory = System.IO.Path.GetDirectoryName(workerJs),
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardInput = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                StandardOutputEncoding = Encoding.UTF8,
                StandardErrorEncoding = Encoding.UTF8
            };
            psi.EnvironmentVariables["STARSOFT_DATA_ROOT"]=AppPaths.DataRoot;
            if(AppPaths.PreferLowMemory)psi.EnvironmentVariables["STARSOFT_LOW_MEMORY"]="1";
            _proc = new Process { StartInfo = psi, EnableRaisingEvents = true };
            var stderrBuf = new StringBuilder();
            _proc.OutputDataReceived += (s, e) =>
            {
                if (string.IsNullOrEmpty(e.Data)) return;
                try
                {
                    var obj = _ser.Deserialize<Dictionary<string, object>>(e.Data);
                    if (obj == null || !obj.ContainsKey("kind")) return;
                    string kind = Convert.ToString(obj["kind"]);
                    if (kind == "progress")
                    {
                        int pct = obj.ContainsKey("percent") ? Convert.ToInt32(obj["percent"]) : 0;
                        string msg = obj.ContainsKey("message") ? Convert.ToString(obj["message"]) : "";
                        var ev = Progress;
                        if (ev != null) ev(pct, msg);
                        return;
                    }
                    TaskCompletionSource<Dictionary<string, object>> tcs;
                    lock (_lock) { if (!ReferenceEquals(s, _proc)) return; tcs = _pending; _pending = null; }
                    if (tcs != null)
                    {
                        if (kind == "error")
                            tcs.TrySetException(new InvalidOperationException(obj.ContainsKey("message") ? Convert.ToString(obj["message"]) : "计算失败"));
                        else
                            tcs.TrySetResult(obj);
                    }
                }
                catch { }
            };
            _proc.ErrorDataReceived += (s, e) =>
            {
                if (!string.IsNullOrEmpty(e.Data)) lock (stderrBuf) stderrBuf.AppendLine(e.Data);
            };
            _proc.Exited += (s, e) =>
            {
                TaskCompletionSource<Dictionary<string, object>> tcs;
                lock (_lock) { if (!ReferenceEquals(s, _proc)) return; tcs = _pending; _pending = null; }
                if (tcs != null)
                {
                    string err;
                    lock (stderrBuf) err = stderrBuf.ToString().Trim();
                    tcs.TrySetException(new InvalidOperationException(string.IsNullOrEmpty(err) ? "计算进程意外退出。" : err));
                }
            };
            _proc.Start();
            _proc.BeginOutputReadLine();
            _proc.BeginErrorReadLine();
        }

        public Task<Dictionary<string, object>> SendAsync(Dictionary<string, object> cmd)
        {
            if (_proc == null || _proc.HasExited)
                throw new InvalidOperationException("计算进程未启动。");
            var tcs = new TaskCompletionSource<Dictionary<string, object>>(TaskCreationOptions.RunContinuationsAsynchronously);
            lock (_lock)
            {
                if (_pending != null) throw new InvalidOperationException("上一轮计算尚未结束。");
                _pending = tcs;
            }
            string json = _ser.Serialize(cmd);
            byte[] data = Encoding.UTF8.GetBytes(json + "\n");
            try
            {
                _proc.StandardInput.BaseStream.Write(data, 0, data.Length);
                _proc.StandardInput.BaseStream.Flush();
            }
            catch { lock (_lock) { if (_pending == tcs) _pending = null; } throw; }
            return tcs.Task;
        }

        public void Stop()
        {
            lock (_lock)
            {
                if (_pending != null) { _pending.TrySetCanceled(); _pending = null; }
            }
            if (_proc != null)
            {
                try
                {
                    if (!_proc.HasExited)
                    {
                        try { _proc.StandardInput.Close(); } catch { }
                        if (!_proc.WaitForExit(800)) _proc.Kill();
                    }
                }
                catch { }
                try { _proc.Dispose(); } catch { }
                _proc = null;
            }
        }

        public void Dispose() { Stop(); }
    }

    public partial class MainWindow : Window
    {
        // ui_v3 Monochrome Obsidian x Porcelain Palette (100% frozen static brushes -> zero memory overhead)
        private static readonly SolidColorBrush BrShell     = BrushOf(0x0A, 0x0A, 0x0D);
        private static readonly SolidColorBrush BrCanvasBg  = BrushOf(0x09, 0x09, 0x0B);
        private static readonly SolidColorBrush BrTrack     = BrushOf(0x0D, 0x0D, 0x10);
        private static readonly SolidColorBrush BrMod       = BrushOf(0x13, 0x13, 0x17);
        private static readonly SolidColorBrush BrMod2      = BrushOf(0x1A, 0x1A, 0x20);
        private static readonly SolidColorBrush BrModHi     = BrushOf(0x25, 0x25, 0x2E);
        private static readonly SolidColorBrush BrOverlay   = BrushOfA(0xE8, 0x13, 0x13, 0x18);
        private static readonly SolidColorBrush BrLine      = BrushOfA(0x15, 0xFF, 0xFF, 0xFF);
        private static readonly SolidColorBrush BrLineHi    = BrushOfA(0x28, 0xFF, 0xFF, 0xFF);
        private static readonly SolidColorBrush BrPorcelain = BrushOf(0xF4, 0xF4, 0xF1);
        private static readonly SolidColorBrush BrObsidian  = BrushOf(0x0E, 0x0E, 0x11);
        private static readonly SolidColorBrush BrText      = BrushOf(0xF4, 0xF4, 0xF1);
        private static readonly SolidColorBrush BrMuted     = BrushOf(0x9A, 0x9A, 0xA4);
        private static readonly SolidColorBrush BrDim       = BrushOf(0x63, 0x63, 0x6D);
        private static readonly SolidColorBrush BrMint      = BrushOf(0x34, 0xD3, 0x99);
        private static readonly SolidColorBrush BrDangerBg  = BrushOf(0x3E, 0x19, 0x1E);
        private static readonly SolidColorBrush BrDangerFg  = BrushOf(0xFF, 0xA4, 0xAA);
        private static readonly FontFamily MonoFont = new FontFamily("Cascadia Mono, Consolas, Microsoft YaHei UI");

        private static SolidColorBrush BrushOf(byte r, byte g, byte b)
        {
            var br = new SolidColorBrush(Color.FromRgb(r, g, b));
            br.Freeze();
            return br;
        }
        private static SolidColorBrush BrushOfA(byte a, byte r, byte g, byte b)
        {
            var br = new SolidColorBrush(Color.FromArgb(a, r, g, b));
            br.Freeze();
            return br;
        }

        private readonly PhotoshopBridge _ps = new PhotoshopBridge();
        private readonly WorkerHost _worker = new WorkerHost();
        private readonly RenderParams _params = new RenderParams { opticalKnee = true };
        private readonly DispatcherTimer _debounce;
        private WarmTooltipHost _tooltip;

        private string _jobDir;
        private SourceInfo _source;
        private WriteableBitmap _beforeBmp, _preBoostBmp, _preSoftBmp;
        private int _preBoostVersion, _preSoftVersion, _displayFrame;
        private string _lastPreviewTiming;
        private int _renderStep = 3, _dragStage = 0, _divisor = 1;
        private bool _softStage;
        private int ActiveCompareStage {
            get {
                if (_holdBefore) return 0;
                if (_draggingUPoint) return ZonePage ? 0 : BoostPage ? 1 : 2;
                if (_draggingPan) return _softStage ? 2 : (_renderStep == 2 && _preBoostBmp != null ? 1 : 0);
                if (_dragOwner != null || _awaitDragResult) return _dragStage;
                return 0;
            }
        }
        private bool ShowPreSoft { get { return ActiveCompareStage == 2; } }
        private bool ShowPreBoost { get { return ActiveCompareStage == 1; } }
        private WriteableBitmap _afterBmp, _liveBmp;
        private Image _imgLive;
        private double _liveX, _liveY, _liveW, _liveH;
        private bool _liveInFlight, _livePending;
        private Task _liveTask;
        private BitmapImage _appIconBmp;
        private List<Point> _brightStars = new List<Point>();
        private int _starIdx = -1;

        private bool _isRendering;
        private bool _renderQueued;
        private bool _isBusyIo;
        private CancellationTokenSource _ioCts;

        // Viewport state
        private double _zoom = 1.0;
        private double _panX = 0;
        private double _panY = 0;
        private int _viewMode = 0; // 0 = After, 1 = Before, 2 = Split
        private bool _holdBefore = false;
        private FrameworkElement _dragOwner;
        private bool _dragNeedsRender, _awaitDragResult;
        private bool Comparing { get { return _holdBefore || (!MaskIsVisible && _draggingPan); } }
        private double _splitRatio = 0.5;
        private bool _draggingPan = false;
        private bool _draggingSplit = false;
        private Point _dragStart;
        private double _panStartX, _panStartY;

        // UI controls
        private Grid _rootGrid;
        private Grid _viewportHost;
        private Border _canvasBorder;
        private Canvas _imgCanvas;
        private Image _imgAfter;
        private Image _imgBefore;
        private RectangleGeometry _beforeClip;
        private Border _splitLine;
        private StackPanel _emptyHint;
        private TextBlock _lblZoom;
        private TextBlock _lblStarNav;
        private TextBlock _lblDocBadge;
        private TextBlock _lblCacheInfo;
        private TextBlock _lblStatus;
        private ProgressBar _progressBar;
        private CheckBox _useGpu;
        private Button _btnFileMenu, _btnReadPs, _btnOpenTiff, _btnWritePs, _btnNewPsDoc, _btnExportTiff, _btnCancelIo;
        private Button _btnMenuOpenProj, _btnMenuSaveProj;
        private RubberSegmentControl _viewModeSeg;
        private StatusMarkControl _statusMark;
        private GlideMenuController _fileMenuGlide;
        private Button _btnPrevStar, _btnNextStar;
        private Button[] _presetButtons;
        private Slider _slShrink, _slBoost, _slSoft, _slCoreStrength, _slCoreBlend, _slMidResponse, _slRange, _slSat;
        private TextBlock _vShrink, _vBoost, _vSoft, _vCoreStrength, _vCoreBlend, _vMidResponse, _vRange, _vSat;
        private bool _suppressSlider;
        private bool _ready, _initial, _closeAfterIo;
        private int _revision, _historyIndex = -1;
        private SpringAccordionCard _historyCard;
        private Button _openProject, _saveProject;
        private SquishSwitchControl _follow,_quickGraded,_quickRescue;
        private Panel _presetPanel, _parameterPanel;
        private bool LocalOutput { get { return _source != null && !_source.FromPhotoshop; } }
        private bool CanExport { get { return _ready && !_liveInFlight && _dragOwner == null && !_draggingUPoint && !_isBusyIo && !_isRendering && _source != null && _afterBmp != null; } }

        public MainWindow()
        {
            Title = "MingStarSoft Pro · 0.9.1 Beta 2";
            Width = 1400;
            Height = 870;
            MinWidth = 1080;
            MinHeight = 680;
            Background = BrShell;
            Foreground = BrText;
            FontFamily = new FontFamily("Microsoft YaHei UI");
            WindowStartupLocation = WindowStartupLocation.CenterScreen;

            LoadAppIcon();
            DarkTitleBar.Apply(this);

            _debounce = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(220) };
            _debounce.Tick += (s, e) => { _debounce.Stop(); TriggerRender(); };

            _worker.Progress += (pct, msg) => Dispatcher.BeginInvoke(new Action(() =>
            {
                _progressBar.Value = Math.Max(0, Math.Min(100, _initial ? 20 + .8 * pct : pct));
                _lblStatus.Text = msg;
                SyncStatusMark();
            }));

            ShowActivated = true;
            Loaded += (s, e) => RaiseClient();
            Deactivated += (s, e) => {
                if (_tooltip != null) _tooltip.HideImmediate();
                HideFileMenu();
                _holdBefore=false; _showStarHits=false;
                if(_dragOwner!=null){
                    var owner=_dragOwner;
                    if(owner.IsMouseCaptureWithin)Mouse.Capture(null);
                    EndAdjustment(owner);
                }
                if(_draggingUPoint)FinishUPointDrag(false);
                FinishPan();
                UpdateImageVisibility();
            };
            BuildStyles();
            BuildUi();
            BuildViewportTools();
            LoadWorkspace();

            KeyDown += OnWindowKeyDown;
            KeyUp += OnWindowKeyUp;
            Closing += (s, e) =>
            {
                if (_isBusyIo)
                {
                    _closeAfterIo = true; e.Cancel = true;
                    if (_ioCts != null) _ioCts.Cancel();
                    return;
                }
                SaveWorkspace();
                ShutdownSession();
            };
        }

        private void LoadAppIcon()
        {
            try
            {
                using (var st = typeof(MainWindow).Assembly.GetManifestResourceStream("StarSoft.AppIcon"))
                {
                    if (st == null) return;
                    var bmp = new BitmapImage();
                    bmp.BeginInit();
                    bmp.CacheOption = BitmapCacheOption.OnLoad;
                    bmp.StreamSource = st;
                    bmp.EndInit();
                    bmp.Freeze();
                    _appIconBmp = bmp;
                    Icon = bmp;
                }
            }
            catch { }
        }

        private Image MakeBrandIconImage(double size)
        {
            if (_appIconBmp == null) return null;
            var img = new Image
            {
                Source = _appIconBmp,
                Width = size,
                Height = size,
                Stretch = Stretch.UniformToFill,
                Clip = new RectangleGeometry(new Rect(0, 0, size, size), size * 0.28, size * 0.28)
            };
            RenderOptions.SetBitmapScalingMode(img, BitmapScalingMode.HighQuality);
            return img;
        }

        private void AttachTip(FrameworkElement target, string text, string side)
        {
            if (_tooltip != null && target != null && !string.IsNullOrEmpty(text))
                _tooltip.Attach(target, text, side);
        }

        public void HandleStartupArgs(string[] args)
        {
            if (args == null || args.Length == 0)
            {
                StartIntro();
                return;
            }
            if ((args.Length == 1 && IsTiff(args[0])) || args[0].Equals("--lab", StringComparison.OrdinalIgnoreCase) ||
                args[0].Equals("--lab-ps", StringComparison.OrdinalIgnoreCase))
            {
                string image=IsTiff(args[0])?args[0]:args.Length>1?args[1]:null;
                bool ps=args[0].Equals("--lab-ps",StringComparison.OrdinalIgnoreCase);
                ContentRendered += (s,e)=>ShowLab(image,ps);
                return;
            }
            if (args.Length == 1 && (args[0].EndsWith(".msf", StringComparison.OrdinalIgnoreCase) || args[0].EndsWith(".starsoft", StringComparison.OrdinalIgnoreCase)) && File.Exists(args[0]))
            {
                Loaded += (s, e) => BeginOpenProject(args[0]);
                return;
            }
            if (args.Any(a => string.Equals(a, "--from-ps", StringComparison.OrdinalIgnoreCase)))
            {
                StartIntro(true);
                ContentRendered += StartFromPhotoshop;
                return;
            }
            for (int i = 0; i < args.Length - 2; i++)
            {
                bool isPair = string.Equals(args[i], "--pair", StringComparison.OrdinalIgnoreCase);
                bool isStars = string.Equals(args[i], "--stars", StringComparison.OrdinalIgnoreCase);
                if (isPair || isStars)
                {
                    string f1 = args[i + 1], f2 = args[i + 2];
                    if (File.Exists(f1) && File.Exists(f2))
                    {
                        Loaded += (s, e) => BeginLoadTiffPair(f1, f2, isStars, false);
                    }
                    return;
                }
            }
        }

        private void BuildStyles()
        {
            PopulateStyles(Resources);
        }

        private void PopulateStyles(ResourceDictionary dict)
        {
            // 1. Concentric dark button template (zero Aero white flash!)
            var btnStyle = new Style(typeof(Button));
            var tpl = new ControlTemplate(typeof(Button));
            var bd = new FrameworkElementFactory(typeof(Border), "bd");
            bd.SetValue(Border.BackgroundProperty, new TemplateBindingExtension(Button.BackgroundProperty));
            bd.SetValue(Border.BorderBrushProperty, new TemplateBindingExtension(Button.BorderBrushProperty));
            bd.SetValue(Border.BorderThicknessProperty, new TemplateBindingExtension(Button.BorderThicknessProperty));
            bd.SetValue(Border.CornerRadiusProperty, new CornerRadius(8));
            bd.SetValue(Border.PaddingProperty, new TemplateBindingExtension(Button.PaddingProperty));
            var cp = new FrameworkElementFactory(typeof(ContentPresenter));
            cp.SetValue(ContentPresenter.HorizontalAlignmentProperty, new TemplateBindingExtension(Control.HorizontalContentAlignmentProperty));
            cp.SetValue(ContentPresenter.VerticalAlignmentProperty, VerticalAlignment.Center);
            bd.AppendChild(cp);
            tpl.VisualTree = bd;

            var trigHover = new Trigger { Property = UIElement.IsMouseOverProperty, Value = true };
            trigHover.Setters.Add(new Setter(Border.BorderBrushProperty, BrLineHi, "bd"));
            tpl.Triggers.Add(trigHover);

            var trigPress = new Trigger { Property = ButtonBase.IsPressedProperty, Value = true };
            trigPress.Setters.Add(new Setter(UIElement.OpacityProperty, 0.80, "bd"));
            tpl.Triggers.Add(trigPress);

            var trigDis = new Trigger { Property = UIElement.IsEnabledProperty, Value = false };
            trigDis.Setters.Add(new Setter(UIElement.OpacityProperty, 0.34, "bd"));
            tpl.Triggers.Add(trigDis);

            btnStyle.Setters.Add(new Setter(Control.TemplateProperty, tpl));
            btnStyle.Setters.Add(new Setter(Control.HorizontalContentAlignmentProperty, HorizontalAlignment.Center));
            dict[typeof(Button)] = btnStyle;

            // 2. Monochrome darkroom CheckBox (replaces bright Windows Aero CheckBox on _useGpu & dialogs)
            const string cbXaml =
                "<Style xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'" +
                "       xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'" +
                "       TargetType='{x:Type CheckBox}'>" +
                "  <Setter Property='Foreground' Value='#F4F4F1'/>" +
                "  <Setter Property='Cursor' Value='Hand'/>" +
                "  <Setter Property='Template'>" +
                "    <Setter.Value>" +
                "      <ControlTemplate TargetType='{x:Type CheckBox}'>" +
                "        <StackPanel Orientation='Horizontal' Background='Transparent' VerticalAlignment='Center'>" +
                "          <Border x:Name='Box' Width='15' Height='15' CornerRadius='4.5' Margin='0,0,7,0'" +
                "                  Background='#1A1A20' BorderBrush='#38FFFFFF' BorderThickness='1' VerticalAlignment='Center'>" +
                "            <Path x:Name='Tick' Data='M 3.2,7.4 L 6.0,10.2 L 11.4,4.4' Stroke='#0A0A0D' StrokeThickness='2'" +
                "                  StrokeStartLineCap='Round' StrokeEndLineCap='Round' StrokeLineJoin='Round' Visibility='Collapsed'/>" +
                "          </Border>" +
                "          <ContentPresenter VerticalAlignment='Center'/>" +
                "        </StackPanel>" +
                "        <ControlTemplate.Triggers>" +
                "          <Trigger Property='IsChecked' Value='True'>" +
                "            <Setter TargetName='Box' Property='Background' Value='#F4F4F1'/>" +
                "            <Setter TargetName='Box' Property='BorderBrush' Value='#F4F4F1'/>" +
                "            <Setter TargetName='Tick' Property='Visibility' Value='Visible'/>" +
                "          </Trigger>" +
                "          <Trigger Property='IsMouseOver' Value='True'>" +
                "            <Setter TargetName='Box' Property='BorderBrush' Value='#88F4F4F1'/>" +
                "          </Trigger>" +
                "          <Trigger Property='IsEnabled' Value='False'>" +
                "            <Setter Property='Opacity' Value='0.38'/>" +
                "          </Trigger>" +
                "        </ControlTemplate.Triggers>" +
                "      </ControlTemplate>" +
                "    </Setter.Value>" +
                "  </Setter>" +
                "</Style>";
            dict[typeof(CheckBox)] = (Style)System.Windows.Markup.XamlReader.Parse(cbXaml);

            // 3. Squish Capsule Slider, Rounded ProgressBar, Dark Expander & Slim Dark ScrollBar styles
            dict[typeof(Slider)] = SquishSliderBehavior.CreateSliderStyle();
            dict[typeof(ProgressBar)] = SquishSliderBehavior.CreateProgressBarStyle();
            dict[typeof(Expander)] = SquishSliderBehavior.CreateDarkExpanderStyle();
            dict[typeof(ScrollBar)] = SquishSliderBehavior.CreateDarkScrollBarStyle();
        }

        private void SyncStatusMark()
        {
            if (_statusMark == null) return;
            string msg = _lblStatus != null ? (_lblStatus.Text ?? "") : "";
            if (msg.Contains("失败") || msg.Contains("错误"))
                _statusMark.SetState("failed", 1.0);
            else if (_isBusyIo)
                _statusMark.SetState("running", -1.0);
            else if (_isRendering)
                _statusMark.SetState("running", _progressBar != null ? Math.Max(0.06, _progressBar.Value / 100.0) : -1.0);
            else
                _statusMark.SetState("done", 1.0);
        }

        private void BuildUi()
        {
            // Outer shell wrapper with BrShell (#0A0A0D) background & STRICT 10px equal outer padding!
            var shellHost = new Border { Background = BrShell, Padding = new Thickness(10) };
            _rootGrid = new Grid { Background = BrShell };
            PopulateStyles(shellHost.Resources);
            PopulateStyles(_rootGrid.Resources);
            _rootGrid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto }); // Row 0: Independent Top Bar
            _rootGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(10) }); // Strict 10px gutter
            _rootGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) }); // Row 2: Canvas + Right Stack
            _rootGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(10) }); // Strict 10px gutter
            _rootGrid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto }); // Row 4: Independent Bottom Bar

            // Shared WarmTooltip overlay across entire window
            _tooltip = new WarmTooltipHost(_rootGrid, _rootGrid);

            // =========================================================================
            // MODULE A: Top Independent Rounded Bar (r=14, h=52, inset=5 -> pills r=9)
            // =========================================================================
            var topBar = new Border
            {
                Height = 52,
                Background = BrMod,
                BorderBrush = BrLine,
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(14),
                Padding = new Thickness(8, 5, 6, 5)
            };
            var topGrid = new Grid();
            topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            // Left: Locked V7-02 Icon + MingStarSoft + File Dropdown + Doc Badge
            var topLeft = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            var brand = new StackPanel { Orientation = Orientation.Horizontal };
            var iconImg = MakeBrandIconImage(28);
            if (iconImg != null) { iconImg.Margin = new Thickness(2, 0, 8, 0); brand.Children.Add(iconImg); }
            brand.Children.Add(new TextBlock { Text = "MingStarSoft", FontSize = 14, FontWeight = FontWeights.Bold, Foreground = BrPorcelain, VerticalAlignment = VerticalAlignment.Center });
            var about = new Button { Content = brand, Background = Brushes.Transparent, BorderThickness = new Thickness(0),
                Padding = new Thickness(0), Cursor = Cursors.Hand, VerticalAlignment = VerticalAlignment.Center };
            System.Windows.Automation.AutomationProperties.SetName(about, "关于 MingStarSoft");
            about.Click += (s, e) => ShowAbout();
            AttachTip(about, "关于 MingStarSoft", "bottom");
            topLeft.Children.Add(about);
            topLeft.Children.Add(new TextBlock { Text = "0.9.1 Beta 2", FontSize = 10, FontFamily = MonoFont, Foreground = BrDim, Margin = new Thickness(5, 2, 10, 0), VerticalAlignment = VerticalAlignment.Center });
            topLeft.Children.Add(new Border { Width = 1, Height = 18, Background = BrLine, Margin = new Thickness(0, 0, 8, 0) });

            _btnFileMenu = MakeMenuTriggerButton("文件  ▾");
            _btnFileMenu.Click += (s, e) => { ToggleFileMenu(); };
            AttachTip(_btnFileMenu, "读取 Photoshop 文档、打开双 TIFF、管理 .msf 工程或导出 16 位成片。", "bottom");
            topLeft.Children.Add(_btnFileMenu);
            _labLaunch=MakeButton("Lab",BrMod2,BrPorcelain,true);
            _labLaunch.FontSize=12;
            _labLaunch.Padding=new Thickness(10,5,10,5);
            _labLaunch.Margin=new Thickness(5,0,0,0);
            _labLaunch.Click+=(s,e)=>ShowLab(null,false);
            AttachTip(_labLaunch,"单张 TIFF 或 Photoshop 图层，反卷积、降噪与去星。","bottom");
            topLeft.Children.Add(_labLaunch);

            _lblDocBadge = new TextBlock
            {
                Text = "未载入图像",
                Foreground = BrDim,
                FontSize = 11,
                FontFamily = MonoFont,
                Margin = new Thickness(10, 0, 0, 0),
                MaxWidth = 310,
                TextTrimming = TextTrimming.CharacterEllipsis,
                VerticalAlignment = VerticalAlignment.Center
            };
            topLeft.Children.Add(_lblDocBadge);

            _btnCancelIo = MakeButton("取消", BrDangerBg, BrDangerFg, true);
            _btnCancelIo.Padding = new Thickness(10, 5, 10, 5);
            _btnCancelIo.Margin = new Thickness(8, 0, 0, 0);
            _btnCancelIo.Visibility = Visibility.Collapsed;
            _btnCancelIo.Click += (s, e) => { if (_ioCts != null) _ioCts.Cancel(); };
            topLeft.Children.Add(_btnCancelIo);
            topGrid.Children.Add(topLeft);

            // Lightweight concentric File Popup (GlideSelect style: r=14, padding=5 -> item r=9)
            BuildFilePopup();

            // Center: Concentric RubberSegment Mode Switcher Host (快速调整 / 分步精调)
            var modeHost = new Border
            {
                Background = Brushes.Transparent,
                VerticalAlignment = VerticalAlignment.Center,
                HorizontalAlignment = HorizontalAlignment.Center
            };
            Grid.SetColumn(modeHost, 1);
            topGrid.Children.Add(modeHost);

            // Primary output follows the live document binding, not the editing mode.
            var topRight = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            AddHistoryButtons(topRight);
            _btnWritePs = MakePrimaryCta("分层返回 PS  ↗");
            _btnWritePs.Click += (s, e) => BeginWriteToPhotoshop(LocalOutput);
            AttachTip(_btnWritePs, "本地工程会在 Photoshop 中新建独立的 16 位文档。从 Photoshop 读取时返回原文档。", "bottom");
            topRight.Children.Add(_btnWritePs);
            Grid.SetColumn(topRight, 2);
            topGrid.Children.Add(topRight);

            topBar.Child = topGrid;
            Grid.SetRow(topBar, 0);
            _rootGrid.Children.Add(topBar);

            // =========================================================================
            // MAIN WORKSPACE ROW: Canvas Module + 10px Equal Gutter + Right Card Stack
            // =========================================================================
            var mainGrid = new Grid();
            mainGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            mainGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(10) }); // Strict 10px gutter
            mainGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(344) });

            // MODULE B: Left Independent Rounded Canvas (r=16)
            _canvasBorder = new Border
            {
                Background = BrCanvasBg,
                BorderBrush = BrLine,
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(16),
                ClipToBounds = true
            };
            _viewportHost = new Grid
            {
                Background = BrCanvasBg,
                ClipToBounds = true,
                Cursor = Cursors.Hand
            };
            _viewportHost.SizeChanged += (s, e) =>
            {
                _viewportHost.Clip = new RectangleGeometry(new Rect(0, 0, _viewportHost.ActualWidth, _viewportHost.ActualHeight), 15, 15);
                ApplyTransform();
            };

            _imgCanvas = new Canvas { IsHitTestVisible = false };
            _imgAfter = new Image { Stretch = Stretch.None };
            _imgLive = new Image { Stretch = Stretch.None, Visibility = Visibility.Collapsed };
            _imgBefore = new Image { Stretch = Stretch.None, Visibility = Visibility.Collapsed };
            _beforeClip = new RectangleGeometry(new Rect(0, 0, 0, 0));
            RenderOptions.SetBitmapScalingMode(_imgAfter, BitmapScalingMode.HighQuality);
            RenderOptions.SetBitmapScalingMode(_imgLive, BitmapScalingMode.HighQuality);
            RenderOptions.SetBitmapScalingMode(_imgBefore, BitmapScalingMode.HighQuality);
            _imgCanvas.Children.Add(_imgAfter);
            _imgCanvas.Children.Add(_maskImage);
            _imgCanvas.Children.Add(_imgLive);
            _imgCanvas.Children.Add(_imgBefore);

            _splitLine = new Border
            {
                Width = 1.5,
                Background = BrushOfA(0x90, 0xF4, 0xF4, 0xF1),
                HorizontalAlignment = HorizontalAlignment.Left,
                VerticalAlignment = VerticalAlignment.Stretch,
                Visibility = Visibility.Collapsed,
                Cursor = Cursors.SizeWE
            };

            // Minimal Monochrome Empty State with Locked V7-02 Icon
            _emptyHint = new StackPanel
            {
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            };
            var bigIcon = _welcomeIcon = MakeBrandIconImage(54);
            if (bigIcon != null)
            {
                bigIcon.HorizontalAlignment = HorizontalAlignment.Center;
                bigIcon.Margin = new Thickness(0, 0, 0, 14);
                _emptyHint.Children.Add(bigIcon);
            }
            _welcomeCopy = new StackPanel();
            _emptyHint.Children.Add(_welcomeCopy);
            _welcomeCopy.Children.Add(new TextBlock
            {
                Text = "MingStarSoft Desktop · Lab 0.9.1",
                Foreground = BrPorcelain,
                FontSize = 15,
                FontWeight = FontWeights.SemiBold,
                HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 0, 0, 8)
            });
            _welcomeCopy.Children.Add(new TextBlock
            {
                Text = "打开单张照片，或在「文件」中读取 Photoshop、双 TIFF 和 .msf / .starsoft 工程\n滚轮缩放 · 按住画布查看柔焦前并拖动平移 · 松开查看效果",
                Foreground = BrDim,
                FontSize = 12,
                TextAlignment = TextAlignment.Center,
                HorizontalAlignment = HorizontalAlignment.Center,
                LineHeight = 22
            });

            _viewportHost.Children.Add(_imgCanvas);
            _viewportHost.Children.Add(_splitLine);
            BuildUPointOverlay();
            _labStart=MakeButton("单张原图   ·   打开 Lab",BrMod2,BrPorcelain,true);
            _labStart.HorizontalAlignment=HorizontalAlignment.Center;
            _labStart.Margin=new Thickness(0,17,0,0);
            _labStart.Click+=(s,e)=>ShowLab(null,false);
            _photoStart=MakeButton("单张照片   ·   通用柔焦",BrPorcelain,BrMod,true);
            _photoStart.HorizontalAlignment=HorizontalAlignment.Center;
            _photoStart.Margin=new Thickness(10,17,0,0);
            _photoStart.Click+=(s,e)=>OpenPhoto();
            var startRow=new StackPanel{Orientation=Orientation.Horizontal,HorizontalAlignment=HorizontalAlignment.Center};
            startRow.Children.Add(_labStart);startRow.Children.Add(_photoStart);
            _emptyHint.Children.Add(startRow);
            _viewportHost.Children.Add(_emptyHint);

            // Floating Bottom Concentric View Dock inside Canvas (r=12, padding=4 -> pills r=8)
            var viewDock = BuildFloatingViewDock();
            _viewportHost.Children.Add(viewDock);
            CreateComparison();

            _viewportHost.MouseWheel += OnViewportWheel;
            _viewportHost.MouseLeftButtonDown += OnViewportDown;
            _viewportHost.MouseMove += OnViewportMove;
            _viewportHost.MouseLeftButtonUp += OnViewportUp;
            _viewportHost.LostMouseCapture += (s,e)=>{
                if(e.OriginalSource==_viewportHost){
                    if(_draggingUPoint)FinishUPointDrag(false);
                    FinishPan();
                }
            };

            _canvasBorder.Child = _viewportHost;
            Grid.SetColumn(_canvasBorder, 0);
            mainGrid.Children.Add(_canvasBorder);

            // =========================================================================
            // MODULE C: Right Independent Equal-Gutter (10px) Rounded Module Stack
            // =========================================================================
            var rightScroll = new ScrollViewer
            {
                VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled
            };
            var rightStack = new StackPanel();

            // ---- QUICK MODE PANE ----
            _quickPane = new StackPanel();

            // Card 1: Presets + Soft Filter 1-4 + Core Style (Compact, Always Open, ZERO Subtitle)
            _quickPresets = MakeCard("快速档位预设", "一键切换星点处理预设、柔焦镜 1–4 号直达或紧致/饱满星核风格。");
            var preBody = (StackPanel)_quickPresets.Child;
            _presetPanel = preBody;

            var preGrid = new UniformGrid { Columns = 4, Margin = new Thickness(0, 0, 0, 6) };
            _presetButtons = new Button[5];
            string[] pLabels = new[] { "归零", "自然克制", "常规推荐", "浓郁星晕" };
            int[][] pVals = new[] {
                new[] { 0, 0, 0, 100, 100 },
                new[] { 35, 35, 35, 105, 100 },
                new[] { 50, 50, 50, 112, 100 },
                new[] { 65, 75, 80, 145, 125 }
            };
            for (int i = 0; i < 4; i++)
            {
                int idx = i;
                var b = MakeSmallButton(pLabels[i], i == 2);
                b.Padding = new Thickness(2, 6, 2, 6);
                b.Margin = new Thickness(i == 0 ? 0 : 3, 0, i == 3 ? 0 : 3, 0);
                b.Click += (s, e) => ApplyPreset(pVals[idx][0], pVals[idx][1], pVals[idx][2], pVals[idx][3], pVals[idx][4], false);
                _presetButtons[i] = b;
                preGrid.Children.Add(b);
            }
            preBody.Children.Add(preGrid);

            var dPresetBtn = MakeSmallButton("默认参数", false);
            dPresetBtn.Padding = new Thickness(8, 5, 8, 5);
            dPresetBtn.Margin = new Thickness(0, 0, 0, 6);
            dPresetBtn.Click += (s, e) => ApplyPreset(75, 65, 50, 112, 150, false);
            AttachTip(dPresetBtn, "缩星 75%、强化 65%、柔焦 50%（2 号镜）。柔焦独立选星。", "left");
            _presetButtons[4] = dPresetBtn;
            preBody.Children.Add(dPresetBtn);

            // Soft Filter 1-4 row inside Presets (RubberSegment sliding pill!)
            var softRow = new DockPanel { Margin = new Thickness(0, 6, 0, 6) };
            var softLbl = new TextBlock { Text = "柔焦镜", Foreground = BrMuted, FontSize = 12, VerticalAlignment = VerticalAlignment.Center };
            AttachTip(softLbl, "沿用当前参数直接进入第 ③ 步柔焦镜对应档位（1–4 号）。", "left");
            softRow.Children.Add(softLbl);
            _quickGradeSeg = new RubberSegmentControl(new[] { "1号", "2号", "3号", "4号" }, 1, 24, 11, 9, 2)
            {
                Width = 176,
                Margin = new Thickness(0),
                HorizontalAlignment = HorizontalAlignment.Right
            };
            _quickGradeSeg.SelectedIndexChanged += idx => SetGrade(idx, true);
            DockPanel.SetDock(_quickGradeSeg, Dock.Right);
            softRow.Children.Add(_quickGradeSeg);
            preBody.Children.Add(softRow);

            // Core Style row inside Presets (紧致 / 饱满 — RubberSegment!)
            var styleRow = new DockPanel();
            var styleLbl = new TextBlock { Text = "星核风格", Foreground = BrMuted, FontSize = 12, VerticalAlignment = VerticalAlignment.Center };
            AttachTip(styleLbl, "紧致：默认保色提亮不发胖；饱满：增强星核与内肩亮度。", "left");
            styleRow.Children.Add(styleLbl);
            _quickCoreSeg = new RubberSegmentControl(new[] { "紧致", "饱满" }, 0, 24, 11, 9, 2)
            {
                Width = 112,
                Margin = new Thickness(0),
                HorizontalAlignment = HorizontalAlignment.Right
            };
            _quickCoreSeg.SelectedIndexChanged += idx =>
            {
                if (_params.coreStyle == idx) return;
                _params.coreStyle = idx;
                UpdateQuickUiVisuals();
                ParametersChanged();
            };
            AttachTip(_quickCoreSeg.SlotElements[0], "紧致：克制保色、轮廓紧致不发白（推荐起点）。", "left");
            AttachTip(_quickCoreSeg.SlotElements[1], "饱满：5 层强星核提升，适合需要饱满珠白星芯的场景。", "left");
            DockPanel.SetDock(_quickCoreSeg, Dock.Right);
            styleRow.Children.Add(_quickCoreSeg);
            preBody.Children.Add(styleRow);

            _quickPane.Children.Add(_quickPresets);

            // Card 2: Core Star Parameters — CardNav Spring Accordion (Default OPEN!)
            _quickKnobs = new SpringAccordionCard("核心星点参数", true, false);
            AttachTip(_quickKnobs.TitleBlock, "快速调整缩星、强化、星核和柔焦。拖动柔焦滑块时保留缩星和强化，松开更新效果。点击可折叠。", "left");
            var pBody = _quickKnobs.Body;
            _parameterPanel = pBody;
            AddSliderRow(pBody, "银河分区缩星", 0, 200, _params.shrink, "%", "银河外强缩压碎星，银河内轻缩保中亮星（上限 200%）。", out _slShrink, out _vShrink, v => { _params.shrink = v; UpdateCollapsibleSummaries(); });
            AddSliderRow(pBody, "亮星分级强化", 0, 100, _params.boost, "%", "按星等自动分级强化主星，突出星座骨架。", out _slBoost, out _vBoost, v => { _params.boost = v; UpdateCollapsibleSummaries(); });
            AddSliderRow(pBody, "光学柔焦强度", 0, 100, _params.soft, "%", "50% 对应 2 号柔焦镜，随力度联动星核膨胀与光晕。", out _slSoft, out _vSoft, v => { _params.soft = v; UpdateQuickFilterCoreLocks(); UpdateCollapsibleSummaries(); });
            AddSliderRow(pBody, "星核强度", 0, 200, _params.coreStrength, "%", "独立控制叠加星核的亮度：0% 仅留彩晕，60% 自然保色，100% 档位标准。", out _slCoreStrength, out _vCoreStrength, v => { _params.coreStrength = v; UpdateQuickFilterCoreLocks(); });
            AddSliderRow(pBody, "核晕过渡", 0, 100, _params.coreBlend, "%", "独立控制白芯向彩色光晕渐变的柔和度，消除星核边缘硬圈。", out _slCoreBlend, out _vCoreBlend, v => { _params.coreBlend = v; });
            AddSliderRow(pBody, "中暗星响应", 0, 100, _params.midResponse, "%", "控制中等与较暗星点的柔焦响应：单张银河调低（20–35%）保持暗空克制，超广角银拱调高（55–80%）拉开中等星层次。", out _slMidResponse, out _vMidResponse, v => { _params.midResponse = v; if (!_suppressSlider) _params.opticalKnee = true; });
            AddSliderRow(pBody, "星晕扩散范围", 50, 200, _params.range, "%", "控制外围彩色柔焦光晕的覆盖半径。", out _slRange, out _vRange, v => { _params.range = v; });
            AddSliderRow(pBody, "柔焦星色饱和度", 0, 200, _params.sat, "%", "补偿滤色叠加带来的星色变淡，保持宝蓝与暖橙饱和度。", out _slSat, out _vSat, v => { _params.sat = v; });
            _quickPane.Children.Add(_quickKnobs);

            // Card 3: Follow Mask Toggle (Compact Single-Row Rounded Card, NO Collapse, ZERO Subtitle!)
            _quickFollowCard = MakeCompactCard();
            var followRow = new DockPanel();
            _follow = MakeSquishToggle();
            DockPanel.SetDock(_follow, Dock.Right);
            _follow.Toggled += on => { if (_suppressSlider) return; _params.follow = on; ParametersChanged(); };
            followRow.Children.Add(_follow);
            var followTitle = new TextBlock
            {
                Text = "柔焦跟随强化蒙版",
                Foreground = BrText,
                FontSize = 12.5,
                FontWeight = FontWeights.SemiBold,
                VerticalAlignment = VerticalAlignment.Center,
                HorizontalAlignment = HorizontalAlignment.Left
            };
            AttachTip(followTitle, "仅对强化后的主星施加柔焦，保护银河暗尘埃带通透。强化为零时自动作用于全图。", "left");
            followRow.Children.Add(followTitle);
            var options=new StackPanel();
            _quickGraded=QuickSwitch(options,"按亮度分档缩星","优先保护主星和次亮星，逐步压低细碎星点。分步模式可逐档调整。",v=>_params.graded=v);
            _quickRescue=QuickSwitch(options,"恢复星核颜色","从未过曝的星肩推断颜色。强度 65%，低可信度的星点会减弱或跳过。",v=>_params.rescue=v);
            followRow.Margin=new Thickness(0,4,0,4);
            options.Children.Add(followRow);
            _quickFollowCard.Child = options;
            _quickPane.Children.Add(_quickFollowCard);

            rightStack.Children.Add(_quickPane);

            // Card 4: Project & History — CardNav Spring Accordion (Default CLOSED!)
            _historyCard = new SpringAccordionCard("工程与调整历史", false, true);
            AttachTip(_historyCard.TitleBlock, "保存/打开含 16 位原图快照的 .msf / .starsoft 工程，或一键回溯任意历史参数。点击展开。", "left");
            var projBody = _historyCard.Body;
            var projBtns = new UniformGrid { Columns = 2, Margin = new Thickness(0, 0, 0, 8) };
            _openProject = MakeSmallButton("打开 .msf", false);
            _saveProject = MakeSmallButton("保存工程", false);
            _openProject.Margin = new Thickness(0, 0, 3, 0);
            _saveProject.Margin = new Thickness(3, 0, 0, 0);
            _openProject.Padding = _saveProject.Padding = new Thickness(6, 6, 6, 6);
            _openProject.Click += (s, e) => OpenProjectDialog();
            _saveProject.Click += (s, e) => BeginSaveProject();
            projBtns.Children.Add(_openProject);
            projBtns.Children.Add(_saveProject);
            projBody.Children.Add(projBtns);

            MountDrawer(mainGrid,rightScroll,projBody);

            rightScroll.Content = rightStack;
            BuildInspector(rightScroll, rightStack, modeHost);


            Grid.SetRow(mainGrid, 2);
            _rootGrid.Children.Add(mainGrid);

            // =========================================================================
            // MODULE D: Bottom Independent Rounded Status Bar (r=11, strict 10px gap!)
            // =========================================================================
            var statusBar = new Border
            {
                Background = BrMod,
                BorderBrush = BrLine,
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(11),
                Padding = new Thickness(14, 7, 14, 8)
            };
            var footer = new StackPanel();
            var stGrid = new DockPanel { Margin = new Thickness(0, 0, 0, 6) };
            var signature = new TextBlock { Text = ProductCredit.Copyright, Foreground = BrMuted,
                FontSize = 11, Margin = new Thickness(14, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center };
            DockPanel.SetDock(signature, Dock.Right);
            stGrid.Children.Add(signature);

            _useGpu = new CheckBox
            {
                Content = "使用 GPU 加速",
                FontSize = 11.5,
                FontWeight = FontWeights.Medium,
                Foreground = BrText,
                IsChecked = true,
                VerticalAlignment = VerticalAlignment.Center,
                Cursor = Cursors.Hand,
                ToolTip = "使用 OpenCL FP64 加速缩星、星核强化、适用的柔焦镜绘制与分层合成。显卡不可用时自动切换为 CPU。"
            };
            var gpuText = new FrameworkElementFactory(typeof(TextBlock));
            gpuText.SetBinding(TextBlock.TextProperty, new System.Windows.Data.Binding());
            gpuText.SetValue(TextBlock.TextTrimmingProperty, TextTrimming.CharacterEllipsis);
            gpuText.SetValue(FrameworkElement.MaxWidthProperty, 224.0);
            _useGpu.ContentTemplate = new DataTemplate { VisualTree = gpuText };
            _useGpu.Click += (s, e) =>
            {
                SetDeviceStatus("", "");
                ParametersChanged();
            };
            DockPanel.SetDock(_useGpu, Dock.Right);
            stGrid.Children.Add(_useGpu);

            _lblCacheInfo = new TextBlock
            {
                Text = "",
                Foreground = BrDim,
                FontSize = 11,
                FontFamily = MonoFont,
                Margin = new Thickness(14, 0, 16, 0),
                VerticalAlignment = VerticalAlignment.Center
            };
            DockPanel.SetDock(_lblCacheInfo, Dock.Right);
            stGrid.Children.Add(_lblCacheInfo);

            var statusLeft = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            _statusMark = new StatusMarkControl(18) { Margin = new Thickness(0, 0, 8, 0) };
            statusLeft.Children.Add(_statusMark);
            _lblStatus = new TextBlock
            {
                Text = "就绪 · 点击左上「文件 ▾」读取 Photoshop 或双 TIFF",
                Foreground = BrText,
                FontWeight = FontWeights.Medium,
                FontSize = 12,
                TextTrimming = TextTrimming.CharacterEllipsis,
                VerticalAlignment = VerticalAlignment.Center
            };
            statusLeft.Children.Add(_lblStatus);
            stGrid.Children.Add(statusLeft);
            footer.Children.Add(stGrid);

            var progLine = new DockPanel();
            _progressBar = new ProgressBar
            {
                Height = 6,
                Minimum = 0,
                Maximum = 100,
                Value = 0,
                Background = BrMod2,
                Foreground = BrPorcelain,
                BorderThickness = new Thickness(0),
                VerticalAlignment = VerticalAlignment.Center
            };
            var percent = new TextBlock
            {
                FontSize = 11,
                FontFamily = MonoFont,
                FontWeight = FontWeights.SemiBold,
                Foreground = BrMuted,
                TextAlignment = TextAlignment.Right,
                Width = 42,
                VerticalAlignment = VerticalAlignment.Center
            };
            percent.SetBinding(TextBlock.TextProperty, new System.Windows.Data.Binding("Value") { Source = _progressBar, StringFormat = "{0:0}%" });
            DockPanel.SetDock(percent, Dock.Right);
            progLine.Children.Add(percent);
            progLine.Children.Add(_progressBar);
            footer.Children.Add(progLine);

            statusBar.Child = footer;
            Grid.SetRow(statusBar, 4);
            _rootGrid.Children.Add(statusBar);

            // Both overlays bind directly to the footer controls at construction time.
            BuildProgress(mainGrid);

            shellHost.Child = _rootGrid;
            Content = shellHost;
            UpdateQuickFilterCoreLocks();
            UpdateCollapsibleSummaries();
            UpdateActionButtons();
        }

        private void BuildFilePopup()
        {
            var menuCard = new Border
            {
                Width = 246,
                Background = BrushOf(0x18, 0x18, 0x1E),
                BorderBrush = BrLineHi,
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(14),
                Padding = new Thickness(5),
                Effect = new DropShadowEffect { ShadowDepth = 8, BlurRadius = 26, Opacity = 0.72, Color = System.Windows.Media.Colors.Black }
            };
            var host = new Grid();
            var pillLayer = new Canvas { IsHitTestVisible = false };
            var list = new StackPanel();
            host.Children.Add(pillLayer);
            host.Children.Add(list);
            _fileMenuGlide = new GlideMenuController(menuCard, pillLayer, 234);

            _photoOpen=MakeMenuItem("单张照片 · 通用柔焦","RGB");
            _photoOpen.Click+=(s,e)=>OpenPhoto();
            _photoRead=MakeMenuItem("从 PS 单图层打开柔焦","PS");
            _photoRead.Click+=(s,e)=>{HideFileMenu();BeginReadFromPhotoshop(true);};
            _labMenu=MakeMenuItem("单张原图 · 反卷积与去星","Lab");
            _labMenu.Click+=(s,e)=>ShowLab(null,false);
            _btnReadPs = MakeMenuItem("从 Photoshop 读取当前文档", "PS");
            _btnReadPs.Click += (s, e) => { HideFileMenu(); BeginReadFromPhotoshop(); };
            _btnOpenTiff = MakeMenuItem("打开双 TIFF（原图 + 去星）", "16-bit");
            _btnOpenTiff.Click += (s, e) => { HideFileMenu(); PromptOpenTiffPair(); };
            _btnMenuOpenProj = MakeMenuItem("打开 .msf 工程…", "");
            _btnMenuOpenProj.Click += (s, e) => { HideFileMenu(); OpenProjectDialog(); };
            _btnMenuSaveProj = MakeMenuItem("保存 .msf 工程…", "");
            _btnMenuSaveProj.Click += (s, e) => { HideFileMenu(); BeginSaveProject(); };

            _presetMenu=MakeMenuItem("个人预设…","Ctrl Shift P");
            _presetMenu.Click+=(s,e)=>{HideFileMenu();ShowPersonalPresets();};
            _btnNewPsDoc = MakeMenuItem("新建独立 PS 分层文档", "↗");
            _btnNewPsDoc.Click += (s, e) => { HideFileMenu(); BeginWriteToPhotoshop(true); };
            _btnExportTiff = MakeMenuItem("导出 16 位成片 TIFF…", "TIF");
            _btnExportTiff.Click += (s, e) => { HideFileMenu(); BeginExportTiff(); };

            var btnSetPs = MakeMenuItem("指定 Photoshop 路径…", "…");
            btnSetPs.Click += (s, e) => { HideFileMenu(); BrowsePhotoshopExe(); };
            var resources = MakeMenuItem("性能与临时目录…", "…");
            resources.Click += (s, e) => ShowPerformance();

            foreach (var it in new[] { _photoOpen, _photoRead, _labMenu, _btnReadPs, _btnOpenTiff, _btnMenuOpenProj, _btnMenuSaveProj, _presetMenu })
            {
                list.Children.Add(it);
                _fileMenuGlide.AttachItem(it, list);
            }
            list.Children.Add(new Border { Height = 6, Background = Brushes.Transparent });
            foreach (var it in new[] { _btnNewPsDoc, _btnExportTiff })
            {
                list.Children.Add(it);
                _fileMenuGlide.AttachItem(it, list);
            }
            list.Children.Add(new Border { Height = 6, Background = Brushes.Transparent });
            foreach (var it in new[] { resources, btnSetPs })
            {
                list.Children.Add(it);
                _fileMenuGlide.AttachItem(it, list);
            }

            menuCard.Child = host;
            _fileMenu = menuCard;
            menuCard.HorizontalAlignment = HorizontalAlignment.Left;
            menuCard.VerticalAlignment = VerticalAlignment.Top;
            menuCard.Visibility = Visibility.Collapsed;
            Grid.SetRowSpan(menuCard, 5); Panel.SetZIndex(menuCard, 9000);
            _rootGrid.Children.Add(menuCard);
            PreviewMouseDown += (s, e) =>
            {
                if (menuCard.IsVisible && !menuCard.IsMouseOver && !_btnFileMenu.IsMouseOver) HideFileMenu();
            };
        }

        private Border BuildFloatingViewDock()
        {
            var dock = new Border
            {
                Background = BrOverlay,
                BorderBrush = BrLineHi,
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(12),
                Padding = new Thickness(4),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Bottom,
                Margin = new Thickness(0, 0, 0, 14),
                Effect = new DropShadowEffect { ShadowDepth = 6, BlurRadius = 20, Opacity = 0.58, Color = System.Windows.Media.Colors.Black }
            };
            var row = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };

            _viewModeSeg = new RubberSegmentControl(new[] { "原图", "处理后", "左右分屏" }, 1, 26, 11.5, 9, 2)
            {
                Width = 186,
                Margin = new Thickness(0),
                BorderThickness = new Thickness(0),
                Background = Brushes.Transparent
            };
            _viewModeSeg.SelectedIndexChanged += idx => SetViewMode(idx == 0 ? 1 : (idx == 1 ? 0 : 2));

            _btnPrevStar = MakeDockBtn("‹", false);
            _btnPrevStar.Padding = new Thickness(7, 4, 7, 4);
            _btnPrevStar.Click += (s, e) => JumpBrightStar(-1);
            _lblStarNav = new TextBlock { Text = "0/0", Foreground = BrMuted, FontSize = 11, FontFamily = MonoFont, Margin = new Thickness(4, 0, 4, 0), VerticalAlignment = VerticalAlignment.Center };
            _btnNextStar = MakeDockBtn("›", false);
            _btnNextStar.Padding = new Thickness(7, 4, 7, 4);
            _btnNextStar.Click += (s, e) => JumpBrightStar(1);

            var bFit = MakeDockBtn("适合", false); bFit.Click += (s, e) => FitViewport();
            var b100 = MakeDockBtn("100%", false); b100.Click += (s, e) => SetZoomCentered(1.0 * _divisor);
            var b200 = MakeDockBtn("200%", false); b200.Click += (s, e) => SetZoomCentered(2.0 * _divisor);
            var b400 = MakeDockBtn("400%", false); b400.Click += (s, e) => SetZoomCentered(4.0 * _divisor);
            _lblZoom = new TextBlock { Text = "100%", Foreground = BrPorcelain, FontSize = 11, FontFamily = MonoFont, FontWeight = FontWeights.SemiBold, Width = 40, TextAlignment = TextAlignment.Right, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(4, 0, 6, 0) };

            Action addSep = () => row.Children.Add(new Border { Width = 1, Height = 16, Background = BrLine, Margin = new Thickness(5, 0, 5, 0) });

            row.Children.Add(_viewModeSeg);
            addSep();
            _starNavigation=new StackPanel{Orientation=Orientation.Horizontal};
            _starNavigation.Children.Add(_btnPrevStar);
            _starNavigation.Children.Add(new TextBlock { Text = "亮星", Foreground = BrDim, FontSize = 11, Margin = new Thickness(2, 0, 2, 0), VerticalAlignment = VerticalAlignment.Center });
            _starNavigation.Children.Add(_lblStarNav);
            _starNavigation.Children.Add(_btnNextStar);
            _starNavigation.Children.Add(new Border { Width=1,Height=16,Background=BrLine,Margin=new Thickness(5,0,5,0) });
            row.Children.Add(_starNavigation);
            row.Children.Add(bFit);
            row.Children.Add(b100);
            row.Children.Add(b200);
            row.Children.Add(b400);
            row.Children.Add(_lblZoom);

            dock.Child = row;
            return dock;
        }

        private void OpenProjectDialog()
        {
            var picker = new OpenFileDialog { Filter = "MingStarSoft 工程 (*.msf;*.starsoft)|*.msf;*.starsoft|MSF 工程 (*.msf)|*.msf|旧版 StarSoft 工程 (*.starsoft)|*.starsoft" };
            if (picker.ShowDialog(this) == true) BeginOpenProject(picker.FileName);
        }

        private Border MakeCard(string title, string tip)
        {
            var stack = new StackPanel();
            var titleTb = new TextBlock
            {
                Text = title,
                FontSize = 12.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = BrText,
                HorizontalAlignment = HorizontalAlignment.Left,
                Margin = new Thickness(0, 0, 0, 9)
            };
            if (!string.IsNullOrEmpty(tip)) AttachTip(titleTb, tip, "left");
            stack.Children.Add(titleTb);
            return new Border
            {
                Background = BrMod,
                BorderBrush = BrLine,
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(16),
                Padding = new Thickness(12, 11, 12, 11),
                Margin = new Thickness(0, 0, 0, 10), // Strict 10px equal gutter!
                Child = stack
            };
        }

        private Border MakeCompactCard()
        {
            return new Border
            {
                Background = BrMod,
                BorderBrush = BrLine,
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(16),
                Padding = new Thickness(12, 10, 12, 10),
                Margin = new Thickness(0, 0, 0, 10) // Strict 10px equal gutter!
            };
        }

        private Button MakePrimaryCta(string text)
        {
            return new Button
            {
                Content = text,
                Height = 36,
                Background = BrPorcelain,
                Foreground = BrObsidian,
                BorderBrush = BrPorcelain,
                BorderThickness = new Thickness(1),
                Padding = new Thickness(16, 0, 16, 0),
                FontSize = 12.5,
                FontWeight = FontWeights.Bold,
                Cursor = Cursors.Hand
            };
        }

        private Button MakeMenuTriggerButton(string text)
        {
            return new Button
            {
                Content = text,
                Height = 34,
                Background = BrMod2,
                Foreground = BrText,
                BorderBrush = BrLine,
                BorderThickness = new Thickness(1),
                Padding = new Thickness(12, 0, 12, 0),
                FontSize = 12,
                FontWeight = FontWeights.Medium,
                Cursor = Cursors.Hand
            };
        }

        private Button MakeMenuItem(string text, string hint)
        {
            var dp = new DockPanel { Width = 216 };
            if (!string.IsNullOrEmpty(hint))
            {
                var h = new TextBlock { Text = hint, Foreground = BrDim, FontSize = 10, FontFamily = MonoFont, VerticalAlignment = VerticalAlignment.Center };
                DockPanel.SetDock(h, Dock.Right);
                dp.Children.Add(h);
            }
            dp.Children.Add(new TextBlock { Text = text, Foreground = BrText, FontSize = 12, VerticalAlignment = VerticalAlignment.Center });
            var btn = new Button
            {
                Content = dp,
                Height = 34,
                Background = Brushes.Transparent,
                Foreground = BrText,
                BorderBrush = Brushes.Transparent,
                BorderThickness = new Thickness(0),
                Padding = new Thickness(10, 0, 10, 0),
                HorizontalContentAlignment = HorizontalAlignment.Stretch,
                Cursor = Cursors.Hand
            };
            return btn;
        }

        private Button MakeButton(string text, Brush bg, Brush fg, bool bold)
        {
            return new Button
            {
                Content = text,
                Background = bg,
                Foreground = fg,
                BorderBrush = BrLine,
                BorderThickness = new Thickness(1),
                Padding = new Thickness(12, 6, 12, 6),
                FontSize = 12,
                FontWeight = bold ? FontWeights.SemiBold : FontWeights.Normal,
                Cursor = Cursors.Hand
            };
        }

        private Button MakeSmallButton(string text, bool active)
        {
            var b = new Button
            {
                Content = text,
                BorderThickness = new Thickness(1),
                Padding = new Thickness(8, 5, 8, 5),
                FontSize = 11.5,
                Cursor = Cursors.Hand
            };
            StyleChipBtn(b, active);
            return b;
        }

        private Button MakeSegmentButton(string text, bool active)
        {
            var b = new Button
            {
                Content = text,
                BorderThickness = new Thickness(0),
                Padding = new Thickness(6, 5, 6, 5),
                FontSize = 11.5,
                Cursor = Cursors.Hand
            };
            StyleSegmentBtn(b, active);
            return b;
        }

        private Button MakeDockBtn(string text, bool active)
        {
            var b = new Button
            {
                Content = text,
                Height = 28,
                BorderThickness = new Thickness(0),
                Padding = new Thickness(10, 0, 10, 0),
                Margin = new Thickness(1, 0, 1, 0),
                FontSize = 11.5,
                Cursor = Cursors.Hand
            };
            StyleSegmentBtn(b, active);
            return b;
        }

        private SquishSwitchControl MakeSquishToggle()
        {
            return new SquishSwitchControl(40, 22);
        }

        private void StyleChipBtn(Button b, bool active)
        {
            if (b == null) return;
            b.Background = active ? BrPorcelain : BrMod2;
            b.Foreground = active ? BrObsidian : BrMuted;
            b.BorderBrush = active ? BrPorcelain : BrLine;
            b.FontWeight = active ? FontWeights.SemiBold : FontWeights.Normal;
        }

        private void StyleSegmentBtn(Button b, bool active)
        {
            if (b == null) return;
            b.Background = active ? BrPorcelain : Brushes.Transparent;
            b.Foreground = active ? BrObsidian : BrMuted;
            b.BorderBrush = Brushes.Transparent;
            b.FontWeight = active ? FontWeights.SemiBold : FontWeights.Normal;
        }

        private void StyleModeBtn(Button b, bool active)
        {
            StyleSegmentBtn(b, active);
        }

        private void AddSliderRow(Panel parent, string label, double min, double max, double val, string unit, string tip,
            out Slider slider, out TextBlock valLbl, Action<int> setter, int precision = 1)
        {
            var rowWrap = new StackPanel { Margin = new Thickness(0, 0, 0, 5) };
            var hdr = new DockPanel { Margin = new Thickness(0, 0, 0, 2) };

            var valPill = new Border
            {
                Background = BrMod2,
                BorderBrush = BrLine,
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(6),
                Padding = new Thickness(7, 2, 7, 2),
                MinWidth = 44
            };
            var vl = new TextBlock
            {
                Text = val + unit,
                Foreground = BrPorcelain,
                FontSize = 11,
                FontFamily = MonoFont,
                TextAlignment = TextAlignment.Center
            };
            valPill.Child = vl;
            DockPanel.SetDock(valPill, Dock.Right);
            hdr.Children.Add(valPill);

            var nameTb = new TextBlock
            {
                Text = label,
                Foreground = BrMuted,
                FontSize = 12,
                VerticalAlignment = VerticalAlignment.Center,
                HorizontalAlignment = HorizontalAlignment.Left
            };
            if (!string.IsNullOrEmpty(tip)) AttachTip(nameTb, tip, "left");
            hdr.Children.Add(nameTb);
            rowWrap.Children.Add(hdr);

            var sl = new Slider
            {
                Minimum = min,
                Maximum = max,
                Value = val,
                IsSnapToTickEnabled = true,
                TickFrequency = 1.0 / precision,
                SmallChange = 1.0 / precision
            };
            SquishSliderBehavior.Attach(sl);
            WireNumber(valPill,vl,sl,unit=="×"||(unit==""&&label.Contains("门槛"))?10:1);
            sl.MouseEnter += (s, e) => nameTb.Foreground = BrPorcelain;
            sl.MouseLeave += (s, e) => nameTb.Foreground = BrMuted;
            // WPF's move-to-point clicks don't raise Thumb.DragStarted.
            sl.AddHandler(Mouse.PreviewMouseDownEvent,new MouseButtonEventHandler((s,e)=>{
                if(e.ChangedButton!=MouseButton.Left||_fineDrag==sl||(Keyboard.Modifiers&ModifierKeys.Shift)!=0)return;
                var track=sl.Template.FindName("PART_Track",sl) as Track;
                if(track==null || track.Thumb==null || track.Thumb.IsMouseOver)return;
                if(!sl.CaptureMouse())return;
                BeginAdjustment(sl);
                sl.Value=SnapNumber(sl,track.ValueFromPoint(e.GetPosition(track)));
                e.Handled=true;
            }),true);
            sl.PreviewMouseMove+=(s,e)=>{
                if(_fineDrag!=sl && sl.IsMouseCaptured && e.LeftButton==MouseButtonState.Pressed){
                    var track=sl.Template.FindName("PART_Track",sl) as Track;
                    if(track!=null)sl.Value=SnapNumber(sl,track.ValueFromPoint(e.GetPosition(track)));
                }
            };
            sl.AddHandler(Mouse.PreviewMouseUpEvent,new MouseButtonEventHandler((s,e)=>{
                if(e.ChangedButton==MouseButton.Left && sl.IsMouseCaptured)sl.ReleaseMouseCapture();
            }),true);
            sl.AddHandler(Thumb.DragStartedEvent, new DragStartedEventHandler((s, e) => BeginAdjustment(sl)), true);
            sl.AddHandler(Thumb.DragCompletedEvent, new DragCompletedEventHandler((s, e) => EndAdjustment(sl)), true);
            sl.LostMouseCapture += (s, e) => { if (!sl.IsMouseCaptureWithin) EndAdjustment(sl); };
            sl.ValueChanged += (s, e) =>
            {
                int iv = (int)Math.Round(sl.Value * precision, MidpointRounding.AwayFromZero);
                vl.Text = (iv / (double)precision).ToString("0.##") + unit;
                setter(iv);
                if (!_suppressSlider) ParametersChanged();
            };
            rowWrap.Children.Add(sl);
            parent.Children.Add(rowWrap);
            slider = sl;
            valLbl = vl;
        }

        private void UpdateQuickUiVisuals()
        {
            HighlightSegment(_quickCoreSeg, _params.coreStyle);
            UpdateQuickFilterCoreLocks();
            if(!_params.manual && _quickGradeSeg!=null && _spec!=null){
                int[] gf=ComputeGuidedFilter(_params.soft);
                HighlightSegment(_quickGradeSeg,Array.FindIndex(_spec.grades,g=>g[0]==gf[0] && g[1]==_params.range && g[2]==gf[2]));
            }
            if (_presetButtons != null)
            {
                int active = -1;
                if (!_params.follow)
                {
                    if (_params.shrink == 0 && _params.boost == 0 && _params.soft == 0) active = 0;
                    else if (_params.shrink == 35 && _params.boost == 35 && _params.soft == 35) active = 1;
                    else if (_params.shrink == 50 && _params.boost == 50 && _params.soft == 50) active = 2;
                    else if (_params.shrink == 65 && _params.boost == 75 && _params.soft == 80) active = 3;
                }
                else if (_params.shrink == 75 && _params.boost == 65 && _params.soft == 50) active = 4;
                for (int i = 0; i < _presetButtons.Length; i++) StyleChipBtn(_presetButtons[i], i == active);
            }
        }

        private void UpdateSourceBadge()
        {
            if (_lblDocBadge == null) return;
            if (_source == null)
            {
                _lblDocBadge.Text = "未载入图像";
                return;
            }
            _lblDocBadge.Text = string.Format("{0} · {1}-bit · {2}×{3}", _source.DocName, _source.Depth, _source.Width, _source.Height);
            string detail = string.Format("来源：{0}\n尺寸：{1} × {2}（{3} 位）\n色彩：{4}\n输入：{5}{6}",
                _source.FromPhotoshop ? ("Photoshop · " + _source.DocName) : (_source.ProjectPath == null ? (PhotoMode?"单张照片":"本地双 TIFF") : "工程 · " + _source.DocName),
                _source.Width, _source.Height, _source.Depth, _source.Profile, _source.InputName, PhotoMode?"":" + "+_source.BackgroundName);
            if (_source.AssumedSrgb || _source.IccBytes == null) detail += "\n未找到嵌入配置，预览按 sRGB 显示。";
            _lblDocBadge.ToolTip = detail;
        }

        private void SetDeviceStatus(string device, string error)
        {
            bool enabled = _useGpu.IsChecked == true;
            device = (device ?? "").Trim();
            if (!enabled)
            {
                _useGpu.Content = "CPU · GPU 已关闭";
                _useGpu.ToolTip = "勾选后尝试用显卡计算。";
            }
            else if (device.Length > 0)
            {
                _useGpu.Content = "GPU · " + device;
                _useGpu.ToolTip = device + "\n加速缩星曲线、星核强化、支持的柔焦镜绘制与分层合成。原始星表和复杂局部混合由 CPU 处理。";
            }
            else if (!string.IsNullOrWhiteSpace(error))
            {
                _useGpu.Content = "CPU · GPU 不可用";
                _useGpu.ToolTip = error;
            }
            else
            {
                _useGpu.Content = "使用 GPU 加速";
                _useGpu.ToolTip = "预览完成后显示实际参与计算的设备。";
            }
        }

        private Dictionary<string,object> WorkerSettings(RenderParams snap)
        {
            return new Dictionary<string,object>{
                        { "shrink", snap.shrink }, { "boost", snap.boost },
                        { "soft", snap.soft }, { "range", snap.range }, { "sat", snap.sat },
                        { "coreStyle", snap.coreStyle }, { "coreStrength", snap.coreStrength }, { "coreBlend", snap.coreBlend },
                        { "midResponse", snap.midResponse }, { "opticalKnee", snap.opticalKnee },
                        { "graded", snap.graded }, { "rescue", snap.rescue },
                        { "follow", snap.follow }, { "quickLimit", snap.quickLimit }, { "historyIndex", _historyIndex }, { "restoreEntry", _restoreFromEntry && _historyIndex>=0 },
                        { "compare", true }, { "deferHistory", true }, { "frame", _displayFrame },
                        { "gpu", _useGpu.IsChecked == true }, { "manual", snap.manual }, { "step", snap.step }, { "detail", snap.detail },
                        { "filters", FilterSettings(snap) },
                        { "inCurve", snap.Current(1)==null?snap.inCurve:null }, { "outCurve", snap.Current(1)==null?snap.outCurve:null },
                        { "localMasks", snap.Current(3)!=null || snap.localMasks == null ? null : snap.localMasks.Select(x => x.ToWorkerDict()).ToArray() },
                        { "picker", true }, { "rangeGuide", true }, { "localRange", _localRange },
                        { "boostMasks", snap.Current(2)!=null || snap.boostMasks == null ? null : snap.boostMasks.Select(x => x.ToWorkerDict()).ToArray() },
                        { "zoneMasks", snap.Current(1)==null?ZoneSettings(snap):null },
                        { "view", _maskView }
                    };
        }

        private void BeginAdjustment(FrameworkElement owner)
        {
            if (_dragOwner != null || _initial || _isBusyIo || _beforeBmp == null || _afterBmp == null) return;
            EndNative(false);
            if (_tooltip != null) _tooltip.HideImmediate();
            _dragOwner = owner;
            BeginRangeGesture();
            bool isShrink = owner == _slShrink || owner == _plot || (_params.manual && _params.step == 1);
            bool isBoost = owner == _slBoost || (_params.manual && _params.step == 2);
            if (isShrink) _dragStage = 0;
            else if (isBoost) _dragStage = _preBoostBmp != null ? 1 : 0;
            // At zero strength the accepted result already is the pre-soft image.
            else _dragStage = _softStage ? 2 : (_preBoostBmp != null ? 1 : 0);
            if(IsMaskAdjustment(owner))RequestLiveMask();
            _dragNeedsRender = _debounce.IsEnabled || _renderQueued || _isRendering;
            if(_isRendering)_revision++;
            _debounce.Stop();
            _renderQueued = false;
            UpdateImageVisibility();
            UpdateActionButtons();
        }

        private void EndAdjustment(FrameworkElement owner)
        {
            if (_dragOwner != owner) return;
            EndSoftPreview(_dragNeedsRender);
            FadeRangeChanges();
            _dragOwner = null;
            bool changed = _dragNeedsRender;
            EndRangeGesture(changed);
            _dragNeedsRender = false;
            EndMaskGesture(changed);
            if (changed)
            {
                _awaitDragResult = true;
                if (_viewMode == 1) SetViewMode(0);
                TriggerRender();
            }
            UpdateImageVisibility();
            UpdateActionButtons();
        }

        private void ParametersChanged()
        {
            if(!_suppressSlider)PropagateGroup();
            if (_source == null || _isBusyIo) return;
            _historyIndex = -1; _ready = false; _revision++;
            if(_localRange)UpdateRangeGesture();
            else if(!RangeAdjusting){_rangeGuide=null;_rangeSettling=false;}
            if (_dragOwner != null) {
                _dragNeedsRender = true;
                if(IsMaskAdjustment(_dragOwner))RequestLiveMask();
                else if(!MaskIsVisible){
                    if(_viewMode==1)SetViewMode(0);
                    RequestSoftPreview();
                }
                return;
            }
            _progressBar.Value = 0; _lblStatus.Text = "等待更新预览…";
            _debounce.Stop(); _debounce.Start(); UpdateActionButtons();
        }

        private void ApplyPreset(int sh, int bo, int so, int rg, int sa, bool follow = false, int historyIndex = -1, bool render = true)
        {
            _debounce.Stop();
            if (historyIndex < 0 && !_applyingSnapshot) _params.quickLimit = 0;
            _suppressSlider = true;
            _slShrink.Value = sh; _params.shrink = sh; _vShrink.Text = sh + "%";
            _slBoost.Value = bo; _params.boost = bo; _vBoost.Text = bo + "%";
            _slSoft.Value = so; _params.soft = so; _vSoft.Text = so + "%";
            _slCoreStrength.Value = _params.coreStrength; _vCoreStrength.Text = _params.coreStrength + "%";
            _slCoreBlend.Value = _params.coreBlend; _vCoreBlend.Text = _params.coreBlend + "%";
            _slMidResponse.Value = _params.midResponse; _vMidResponse.Text = _params.midResponse + "%";
            _slRange.Value = rg; _params.range = rg; _vRange.Text = rg + "%";
            _slSat.Value = sa; _params.sat = sa; _vSat.Text = sa + "%";
            _quickGraded.SetChecked(_params.graded,true,false);
            _quickRescue.SetChecked(_params.rescue,true,false);
            _follow.SetChecked(follow, true, false); _params.follow = follow;
            _suppressSlider = false;
            _historyIndex = historyIndex;
            _restoreFromEntry = _applyingSnapshot && historyIndex>=0;
            UpdateQuickUiVisuals();
            UpdateCollapsibleSummaries();
            if (render && _source != null && !_isBusyIo) { _revision++; _ready = false; TriggerRender(); }
        }

        private void RefreshHistory(HistoryList h)
        {

            var p = h.entries[h.active].settings;
            _suppressSlider = true;
            try {
                if(_history.Items.Count!=h.entries.Count ||
                   (_history.Items.Count>0 && ((HistoryEntry)_history.Items[_history.Items.Count-1]).at!=h.entries[h.entries.Count-1].at)){
                    if(h.active>0&&h.entries[h.active].parent.HasValue)
                        _redoBranch[h.entries[h.active].parent.Value]=h.active;
                    _history.ItemsSource=h.entries;
                }
                _history.SelectedIndex=h.active;
                _historyEmpty.Visibility=Visibility.Collapsed;
                if(_historyCard.IsExpanded)RevealSelection();
            }
            finally { _suppressSlider = false; }
            if (_historyCard != null) _historyCard.SetCount(h.entries.Count);
            RestoreAdjustment(p, h.active, false);
        }

        private void UpdateActionButtons()
        {
            bool busy = _isBusyIo || _isRendering || _dragOwner != null || _liveInFlight || _draggingUPoint;
            if(_undoButton!=null){
                _undoButton.IsEnabled=!busy&&_source!=null&&(HistoryTarget(false)>=0||_debounce.IsEnabled);
                _redoButton.IsEnabled=!busy&&_source!=null&&HistoryTarget(true)>=0;
            }
            RefreshViewportTools();
            UpdateInspectorState();
            SyncStatusMark();
            _photoOpen.IsEnabled=_photoRead.IsEnabled=_photoStart.IsEnabled=!busy;
            _labMenu.IsEnabled=_labLaunch.IsEnabled=_labStart.IsEnabled=!busy;
            _btnReadPs.IsEnabled = _btnOpenTiff.IsEnabled = _openProject.IsEnabled = _btnMenuOpenProj.IsEnabled = !busy;
            _useGpu.IsEnabled = !busy;
            if (_curveEditor != null) _curveEditor.IsEnabled = CanExport || _dragOwner == _plot;
            _btnCancelIo.Visibility = ShowIf(_isBusyIo && _source != null);
            _presetMenu.IsEnabled=CanExport;
            _btnWritePs.Content = LocalOutput
                ? (PhotoMode ? "导出到 PS  ↗" : "分层导出到 PS  ↗")
                : (PhotoMode ? "返回 PS 新图层  ↗" : "分层返回 PS  ↗");
            _btnWritePs.IsEnabled = CanExport;
            _btnNewPsDoc.IsEnabled = _btnExportTiff.IsEnabled = _saveProject.IsEnabled = _btnMenuSaveProj.IsEnabled = CanExport;
            _presetPanel.IsEnabled = _parameterPanel.IsEnabled = !_isBusyIo && !_initial;
            _history.IsEnabled = !busy && _source != null && _history.Items.Count > 0;
            if (!_isBusyIo && _closeAfterIo) Dispatcher.BeginInvoke(new Action(Close));
            _btnPrevStar.IsEnabled = _brightStars.Count > 0;
            _btnNextStar.IsEnabled = _brightStars.Count > 0;
        }

        private string CreateFreshJob()
        {
            return StartJob(null);
        }

        private string StartJob(string prepared)
        {
            ShutdownSession();
            _ioCts = new CancellationTokenSource();
            _source = null; _beforeBmp = null; _afterBmp = null;
            _params.quickLimit = 0; _params.opticalKnee = true; _maskPresets = null; _resolvedMaskOpt = null;
            SetDeviceStatus("", "");
            _lblStatus.Text = "正在打开图像…"; _progressBar.Value = 0;
            UpdateInspectorState();
            _ready = false; _initial = false; _revision++; _renderQueued = false; _historyIndex = -1;
            if (_imgBefore != null)
            {
                _imgBefore.Source = null; _imgAfter.Source = null; _history.ItemsSource = null; _historyEmpty.Visibility=Visibility.Visible;
                if (_historyCard != null) _historyCard.SetCount(0);
                _brightStars.Clear(); _lblStarNav.Text = "0/0"; _emptyHint.Visibility = Visibility.Collapsed;
                _lblCacheInfo.Text = ""; _lblDocBadge.Text = "正在打开…";
            }
            Directory.CreateDirectory(AppPaths.JobsRoot);
            Directory.CreateDirectory(AppPaths.CatalogRoot);
            _jobDir = prepared ?? LabEngine.NewJob();
            return _jobDir;
        }

        private void ShutdownSession()
        {
            _debounce.Stop();
            _dragOwner = null; _dragNeedsRender = false; _awaitDragResult = false;
            _redoBranch.Clear();
            EndNative(false);EndSoftPreview();
            _liveBmp=null;
            if(_imgLive!=null)_imgLive.Source=null;
            ClearPicker();
            _draggingUPoint = false; _upointDragAction = null; _upointDragSnapshot = null; _upointAddKind = null;
            _upointCounts.Clear();
            _holdBefore=false;_draggingPan=false;_draggingSplit=false;
            _preBoostBmp=null;_preBoostVersion=0;_displayFrame=0;
            _preSoftBmp=null;_preSoftVersion=0;_softStage=false;_renderStep=3;_divisor=1;
            CloseMaskPreview();
            _liveInFlight=false;_livePending=false;_liveTask=null;HideLiveCurve();
            if (_ioCts != null) { try { _ioCts.Cancel(); } catch { } }
            _worker.Stop();
            _ready = false; _revision++;
            if (!string.IsNullOrEmpty(_jobDir))
            {
                string old = _jobDir;
                _jobDir = null;
                try
                {
                    string af = System.IO.Path.Combine(old, "active.txt");
                    if (File.Exists(af)) File.WriteAllText(af, "closed", new UTF8Encoding(false));
                }
                catch { }
                try { if (Directory.Exists(old)) Directory.Delete(old, true); } catch { }
            }
        }

        internal static void CleanupOldJobs()
        {
            try
            {
                if (!Directory.Exists(AppPaths.JobsRoot)) return;
                foreach (var d in Directory.GetDirectories(AppPaths.JobsRoot))
                {
                    try
                    {
                        if (System.Text.RegularExpressions.Regex.IsMatch(System.IO.Path.GetFileName(d),@"^\d{8}-\d{6}-[a-f0-9]{6}$")
                            && (File.GetAttributes(d)&FileAttributes.ReparsePoint)==0
                            && (DateTime.Now - Directory.GetLastWriteTime(d)).TotalHours > 12)
                            Directory.Delete(d, true);
                    }
                    catch { }
                }
            }
            catch { }
        }

        private void BrowsePhotoshopExe()
        {
            var dlg = new OpenFileDialog
            {
                Title = "选择 Photoshop.exe",
                Filter = "Photoshop.exe|Photoshop.exe|可执行文件|*.exe"
            };
            if (dlg.ShowDialog(this) == true)
            {
                _ps.PhotoshopExe = dlg.FileName;
                Directory.CreateDirectory(AppPaths.DataRoot);
                File.WriteAllText(AppPaths.PsPathFile, dlg.FileName, new UTF8Encoding(false));
                _lblStatus.Text = "已记住 Photoshop 路径：" + dlg.FileName;
            }
        }

        private void PromptOpenTiffPair()
        {
            var sp = new StackPanel { Margin = new Thickness(18) };
            var tb1 = new TextBox { Background = BrMod, Foreground = BrText, BorderBrush = BrLineHi, Padding = new Thickness(8, 5, 8, 5) };
            var tb2 = new TextBox { Background = BrMod, Foreground = BrText, BorderBrush = BrLineHi, Padding = new Thickness(8, 5, 8, 5) };
            var cbStars = new CheckBox { Content = "第一张是「独立黑底星点层」（不勾则为「有星原图」）", Foreground = BrText, Margin = new Thickness(0, 10, 0, 4) };
            var cbScreen = new CheckBox { Content = "独立星点层使用滤色（Screen）合成（默认线性减淡）", Foreground = BrMuted, IsEnabled = false, Margin = new Thickness(0, 2, 0, 10) };
            cbStars.Checked += (s, e) => cbScreen.IsEnabled = true;
            cbStars.Unchecked += (s, e) => { cbScreen.IsEnabled = false; cbScreen.IsChecked = false; };

            Func<string, TextBox, Grid> makeRow = (lbl, tb) =>
            {
                var g = new Grid { Margin = new Thickness(0, 0, 0, 8) };
                g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(110) });
                g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                g.Children.Add(new TextBlock { Text = lbl, VerticalAlignment = VerticalAlignment.Center, Foreground = BrText, FontSize = 12 });
                Grid.SetColumn(tb, 1); g.Children.Add(tb);
                var b = MakeSmallButton("浏览…", false); b.Margin = new Thickness(8, 0, 0, 0);
                b.Click += (s, e) =>
                {
                    var ofd = new OpenFileDialog { Filter = "TIFF / 图像|*.tif;*.tiff;*.png|所有文件|*.*" };
                    if (ofd.ShowDialog(this) == true) tb.Text = ofd.FileName;
                };
                Grid.SetColumn(b, 2); g.Children.Add(b);
                return g;
            };

            sp.Children.Add(makeRow("有星原图 / 星点层：", tb1));
            sp.Children.Add(makeRow("去星背景 TIFF：", tb2));
            sp.Children.Add(cbStars);
            sp.Children.Add(cbScreen);

            var btns = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 8, 0, 0) };
            var bCancel = MakeButton("取消", BrMod, BrMuted, false);
            var invalid=new TextBlock {Foreground=BrDangerFg,Visibility=Visibility.Collapsed};
            sp.Children.Add(invalid);
            bCancel.Click += (s, e) => CloseSheet();
            var bOk = MakeButton("载入并处理", BrPorcelain, BrObsidian, true);
            bOk.Margin = new Thickness(8, 0, 0, 0);
            bOk.Click += (s, e) =>
            {
                if (!File.Exists(tb1.Text) || !File.Exists(tb2.Text))
                {
                    invalid.Text="请先选择两张有效的 TIFF 图像。"; invalid.Visibility=Visibility.Visible;
                    return;
                }
                CloseSheet();
                BeginLoadTiffPair(tb1.Text, tb2.Text, cbStars.IsChecked == true, cbScreen.IsChecked == true);
            };
            btns.Children.Add(bCancel); btns.Children.Add(bOk);
            sp.Children.Add(btns);
            ShowSheet("打开双 TIFF 图像",sp);
            tb1.Focus();
        }

        private async void BeginOpenProject(string path)
        {
            if (_isBusyIo || _isRendering) return;
            _isBusyIo = true; UpdateActionButtons();
            try
            {
                string dir = CreateFreshJob();
                var ct = _ioCts.Token;
                _lblStatus.Text = "正在读取工程快照与参数历史…";
                _source = await Task.Run(() => ProjectIO.Open(dir, path, ct));
                ct.ThrowIfCancellationRequested();
                StartWorkerAndInitialRender();
            }
            catch (OperationCanceledException) { _lblStatus.Text = "打开已取消。"; }
            catch (Exception ex) { _lblStatus.Text = "打开工程失败。"; ShowNotice(ex.Message, "MingStarSoft"); }
            finally { _isBusyIo = false; UpdateActionButtons(); }
        }

        private async void BeginSaveProject()
        {
            if (!CanExport) return;
            var dlg = new SaveFileDialog { FileName = System.IO.Path.GetFileNameWithoutExtension(_source.DocName) + ".msf", Filter = "MingStarSoft 工程 (*.msf)|*.msf", DefaultExt = ".msf" };
            if (dlg.ShowDialog(this) != true || !CanExport) return;
            _isBusyIo = true; _ioCts = new CancellationTokenSource(); UpdateActionButtons();
            try
            {
                string dest = dlg.FileName;
                if (!dest.EndsWith(".msf", StringComparison.OrdinalIgnoreCase) && !dest.EndsWith(".starsoft", StringComparison.OrdinalIgnoreCase)) throw new IOException("请使用 .msf 文件扩展名。");
                _lblStatus.Text = "正在保存源图像和调整历史…";
                await Task.Run(() => ProjectIO.Save(_jobDir, dest, _ioCts.Token));
                _source.ProjectPath = dest;
                _lblStatus.Text = "工程已保存  " + dest;
            }
            catch (OperationCanceledException) { _lblStatus.Text = "保存已取消。"; }
            catch (Exception ex) { _lblStatus.Text = "保存工程失败。"; ShowNotice(ex.Message, "MingStarSoft"); }
            finally { _isBusyIo = false; UpdateActionButtons(); }
        }

        private async void BeginReadFromPhotoshop(bool photo=false)
        {
            if (_isBusyIo || _isRendering) return;
            _isBusyIo = true;
            UpdateActionButtons();
            _progressBar.Value = 5;
            try
            {
                string dir = CreateFreshJob();
                var token = _ioCts.Token;
                var res = await _ps.RunActionAsync(dir, photo?"photo-read":"read", token,
                    msg => Dispatcher.BeginInvoke(new Action(() => _lblStatus.Text = msg)),
                    pct => ShowInputProgress(pct, photo?"正在读取照片图层…":pct <= 50 ? "正在读取 Photoshop 输入图层…" : "正在读取去星背景…"));

                ReturnFromPhotoshop();
                _source = new SourceInfo
                {
                    FromPhotoshop = true,
                    Dpi = res.ContainsKey("dpi") ? Convert.ToDouble(res["dpi"]) : 300,
                    DocId = Convert.ToInt32(res["docId"]),
                    DocName = Convert.ToString(res["name"]),
                    Width = Convert.ToInt32(res["w"]),
                    Height = Convert.ToInt32(res["h"]),
                    Depth = Convert.ToInt32(res["depth"]),
                    Profile = Convert.ToString(res["profile"]),
                    Mode = Convert.ToString(res["mode"]),
                    Screen = Convert.ToBoolean(res["screen"]),
                    InputName = Convert.ToString(res["input"]),
                    BackgroundName = Convert.ToString(res["background"])
                };
                string icc=System.IO.Path.Combine(dir,"icc.bin");
                if(res.ContainsKey("linked")&&Convert.ToBoolean(res["linked"]))
                    _source.IccBytes=File.Exists(icc)?File.ReadAllBytes(icc):null;
                else
                {
                    _source.IccBytes=Colors.Find(_source.Profile);
                    if(_source.IccBytes!=null)File.WriteAllBytes(icc,_source.IccBytes);
                }
                StartWorkerAndInitialRender();
            }
            catch (Exception ex)
            {
                _lblStatus.Text = "读取失败：" + ex.Message;
                _progressBar.Value = 0;
                if (!(ex is OperationCanceledException))
                    ShowNotice(ex.Message, "从 Photoshop 读取失败");
            }
            finally
            {
                _isBusyIo = false;
                UpdateActionButtons();
            }
        }

        private async void BeginLoadTiffPair(string firstPath, string bgPath, bool firstIsStars, bool screenMode)
        {
            if (_isBusyIo || _isRendering) return;
            _isBusyIo = true;
            UpdateActionButtons();
            _progressBar.Value = 5;
            try
            {
                string dir = CreateFreshJob();
                var token = _ioCts.Token;
                SourceInfo info = null;
                await Task.Run(() =>
                {
                    Action<int,string> report=(pct,msg)=>{token.ThrowIfCancellationRequested();
                        Dispatcher.BeginInvoke(new Action(()=>ShowInputProgress(pct,msg)));};
                    if(bgPath==null)info=TiffIO.LoadPhoto(firstPath,dir,report);
                    else TiffIO.LoadTiffPairToJob(firstPath,bgPath,firstIsStars,screenMode,dir,report,out info);
                });
                token.ThrowIfCancellationRequested();
                _source = info;
                StartWorkerAndInitialRender();
            }
            catch (Exception ex)
            {
                _lblStatus.Text = (bgPath==null?"载入照片失败：":"载入 TIFF 失败：") + ex.Message;
                _progressBar.Value = 0;
                if (!(ex is OperationCanceledException)) ShowNotice(ex.Message, bgPath==null?"打开照片失败":"打开 TIFF 失败");
            }
            finally
            {
                _isBusyIo = false;
                UpdateActionButtons();
            }
        }

        private void StartWorkerAndInitialRender()
        {
            _beforeBmp = null;
            _afterBmp = null;
            _brightStars.Clear();
            _starIdx = -1;
            _lblStarNav.Text = "0/0";
            UpdateSourceBadge();
            _maskView = 0;
            SetSourceMode();
            _worker.Start(_jobDir);
            _initial = true;
            TriggerRender(true);
        }

        private async void TriggerRender(bool fitAfter = false)
        {
            if (_source == null || string.IsNullOrEmpty(_jobDir)) return;
            if(_draggingUPoint){_resumeMaskRender=true;return;}
            if (_dragOwner != null) { _dragNeedsRender = true; return; }
            if (_isRendering) { _renderQueued = true; return; }
            _progressBar.Value = fitAfter ? 20 : 0;
            _lblStatus.Text = fitAfter ? "即将生成全尺寸预览…" : "正在更新预览…";
            EndNative(false);EndSoftPreview(_awaitDragResult);
            _isRendering = true;
            _ready = false;
            var revision = _revision;
            _renderQueued = false;
            UpdateActionButtons();

            var snap = _params.Clone();
            try
            {
                _livePending = false;
                if (_liveTask != null && !_liveTask.IsCompleted)
                {
                    try { await _liveTask; } catch { }
                }
                if (revision != _revision) return;
                var cmd = new Dictionary<string, object>
                {
                    { "cmd", "render" }, { "restore", fitAfter },
                    { "settings", WorkerSettings(snap) }
                };
                var clock=System.Diagnostics.Stopwatch.StartNew();
                var reply = await _worker.SendAsync(cmd);
                long workerMs=clock.ElapsedMilliseconds;

                if (revision != _revision) return;
                int divisor=Convert.ToInt32(reply["divisor"]);
                _divisor = divisor;
                int w = (_source.Width+divisor-1)/divisor, h = (_source.Height+divisor-1)/divisor;
                var dir = _jobDir; var source = _source;
                if (_beforeBmp == null)
                {
                    byte[] buf = await Task.Run(() => Colors.DisplaySize(dir,"before.rgb",source,w,h));
                    if (revision != _revision) return;
                    _beforeBmp = MakeRgb24Bitmap(w, h, buf); _imgBefore.Source = _beforeBmp;
                }
                int boostVer = reply.ContainsKey("preBoostVersion") ? Convert.ToInt32(reply["preBoostVersion"]) : 0;
                var preB = boostVer == 0 ? null : _preBoostBmp;
                if (boostVer != 0 && (boostVer != _preBoostVersion || preB == null))
                {
                    preB = await Task.Run(() =>
                    {
                        var bmp = MakeRgb24Bitmap(w, h, Colors.DisplaySize(dir, "preBoost.rgb", source, w, h));
                        bmp.Freeze();
                        return bmp;
                    });
                    if (revision != _revision) return;
                }
                int version=Convert.ToInt32(reply["preSoftVersion"]);
                var pre=version==0?null:_preSoftBmp;
                if(version!=0 && (version!=_preSoftVersion || pre==null)){
                    pre=await Task.Run(()=>{
                        var bmp=MakeRgb24Bitmap(w,h,Colors.DisplaySize(dir,"preSoft.rgb",source,w,h));
                        bmp.Freeze();
                        return bmp;
                    });
                    if(revision!=_revision)return;
                }
                var patch=reply.ContainsKey("patch")?reply["patch"] as IDictionary<string,object>:null;
                bool partial=patch!=null && _afterBmp!=null && _afterBmp.PixelWidth==w && _afterBmp.PixelHeight==h &&
                    Convert.ToInt32(patch["parent"])==_displayFrame;
                var area=partial?new Int32Rect(Convert.ToInt32(patch["x"]),Convert.ToInt32(patch["y"]),
                    Convert.ToInt32(patch["w"]),Convert.ToInt32(patch["h"])) : new Int32Rect(0,0,w,h);
                if(area.X<0 || area.Y<0 || area.Width<0 || area.Height<0 || area.X+area.Width>w || area.Y+area.Height>h)
                    throw new InvalidDataException("预览区域超出图像边界。");
                byte[] rgb=area.Width==0?null:await Task.Run(()=>Colors.DisplaySize(dir,partial?"patch.rgb":"after.rgb",source,area.Width,area.Height));
                long loadedMs=clock.ElapsedMilliseconds;
                if (revision != _revision) return;
                var accepted=await _worker.SendAsync(new Dictionary<string, object>{{"cmd","accept"}});
                if (revision != _revision) return;
                var history=await Task.Run(()=>HistoryList.Load(dir));
                if(revision!=_revision)return;
                _preBoostVersion = boostVer;
                _preBoostBmp = preB;
                _preSoftVersion=version;
                _preSoftBmp=pre;
                var applied = history.entries[history.active].settings;
                _renderStep = applied.manual ? applied.step : 3;
                _softStage = _renderStep == 3;
                if (_afterBmp == null)
                {
                    _afterBmp = MakeRgb24Bitmap(w, h, rgb); _imgAfter.Source = _afterBmp;
                }
                else if(rgb!=null)_afterBmp.WritePixels(area,rgb,area.Width*3,0);
                _displayFrame=Convert.ToInt32(reply["frame"]);
                _softPreview=false;HideLiveCurve();
                SetDeviceStatus(Convert.ToString(reply["gpu"]), Convert.ToString(reply["gpuError"]));
                _awaitDragResult = false;
                if(!PhotoMode)ReadMaskSettings(reply);
                ReadLocalMaskCounts(reply);
                ReadPicker(dir);
                MaskFrameAccepted();
                RefreshHistory(history);
                // A restored project can focus another filter or step.
                ReadRange(reply,dir,false);
                _emptyHint.Visibility = Visibility.Collapsed;
                if (fitAfter) FitViewport();
                else ApplyTransform();
                UpdateImageVisibility();

                _brightStars.Clear();
                if (reply.ContainsKey("points") && reply["points"] is System.Collections.IEnumerable)
                {
                    foreach (var item in (System.Collections.IEnumerable)reply["points"])
                    {
                        var pairEnum = item as System.Collections.IEnumerable;
                        if (pairEnum == null) continue;
                        var coords = new List<double>(2);
                        foreach (var v in pairEnum) coords.Add(Convert.ToDouble(v));
                        if (coords.Count >= 2)
                            _brightStars.Add(new Point((coords[0]+.5)/divisor-.5, (coords[1]+.5)/divisor-.5));
                    }
                }
                _lblStarNav.Text = _brightStars.Count > 0
                    ? ((_starIdx >= 0 && _starIdx < _brightStars.Count ? (_starIdx + 1) : 1) + "/" + _brightStars.Count)
                    : "0/0";

                _lblCacheInfo.Text = PhotoMode?"通用柔焦 · "+reply["soft"]+" 个滤镜 · CPU 16 位":string.Format("参考星 {0} · 强化 {1} · 柔焦 {2} · 缓存 {3}/{4}",
                    reply["refs"], reply["boost"], reply["soft"], reply["cache"], reply["scan"]);
                _ready = true;
                _lblStatus.Text = divisor>1 ? "1/" + divisor + " 近似预览 · 原尺寸输出" :
                    (Convert.ToBoolean(reply["stream"]) ? "分块模式 · 原尺寸" : "就绪");
                _lastPreviewTiming=string.Format("frame={0} area={1}x{2} workerMs={3} loadMs={4} acceptUiMs={5} totalMs={6}",
                    _displayFrame,area.Width,area.Height,workerMs,loadedMs-workerMs,clock.ElapsedMilliseconds-loadedMs,clock.ElapsedMilliseconds);
                _lblCacheInfo.ToolTip=_lastPreviewTiming;
                if (!Convert.ToBoolean(accepted["persistent"])) _lblStatus.Text += " · 请手动保存工程";
                else if (_source.ProjectPath != null) _lblStatus.Text += " · 如有修改请保存工程";
                _progressBar.Value = 100;
            }
            catch (Exception ex)
            {
                if (revision == _revision && !(ex is TaskCanceledException))
                {
                    _awaitDragResult = false;
                    EndSoftPreview();UpdateImageVisibility();
                    _lblStatus.Text = "计算失败：" + ex.Message;
                    ShowNotice(ex.Message, "MingStarSoft 计算错误");
                }
            }
            finally
            {
                _isRendering = false;
                _initial = false;
                ResumeMaskPreview();
                if(SoftDrag)RequestSoftPreview();
                UpdateActionButtons();
                if (_renderQueued)
                {
                    _renderQueued = false;
                    TriggerRender(false);
                }
            }
        }

        private async void BeginExportTiff()
        {
            if (!CanExport) return;
            var sfd = new SaveFileDialog
            {
                Title = "导出 16 位合成 TIFF",
                Filter = "16 位 TIFF (*.tif)|*.tif;*.tiff",
                FileName = (_source.DocName ?? "MingStarSoft") + "_Desktop.tif"
            };
            if (sfd.ShowDialog(this) != true || !CanExport) return;

            _ioCts = new CancellationTokenSource();
            _isBusyIo = true;
            UpdateActionButtons();
            _progressBar.Value = 20;
            try
            {
                await ExportTiffAsync(sfd.FileName, _ioCts.Token);
                _progressBar.Value = 100;
                _lblStatus.Text = "已导出 16 位 TIFF：" + sfd.FileName;
                ShowNotice("导出成功：\n" + sfd.FileName, "MingStarSoft Desktop");
            }
            catch (Exception ex)
            {
                _lblStatus.Text = "导出失败：" + ex.Message;
                _progressBar.Value = 0;
                if (!(ex is OperationCanceledException)) ShowNotice(ex.Message, "导出 TIFF 失败");
            }
            finally
            {
                _isBusyIo = false;
                UpdateActionButtons();
            }
        }

        private async Task ExportTiffAsync(string path, CancellationToken token)
        {
            var source = _source;
            ProjectIO.GuardOutput(path, source);
            if (source.IccBytes == null) throw new InvalidOperationException("找不到源 ICC 配置。请用新建 PS 文档，在 Photoshop 内嵌入原配置后导出。");
            string u16 = System.IO.Path.Combine(_jobDir, "composite.u16");
            _lblStatus.Text = "正在导出 16 位像素…";
            await PrepareOutputAsync("tiff", token);
            try
            {
                _lblStatus.Text = "正在写入 16 位无压缩 TIFF…";
                _progressBar.Value = 65;
                await Task.Run(() => TiffIO.WriteChecked(u16, path, source.Width, source.Height, source.Dpi, source.IccBytes, token));
            }
            finally { try { File.Delete(u16); } catch (IOException) { } catch (UnauthorizedAccessException) { } }
        }

        private static WriteableBitmap MakeRgb24Bitmap(int w, int h, byte[] rgb)
        {
            var wb = new WriteableBitmap(w, h, 96, 96, PixelFormats.Rgb24, null);
            wb.WritePixels(new Int32Rect(0, 0, w, h), rgb, w * 3, 0);
            return wb;
        }

        private void SetViewMode(int mode)
        {
            if(mode!=0)CloseMaskPreview();
            EndNative(false);
            _viewMode = mode;
            if (_viewModeSeg != null) _viewModeSeg.SetSelectedIndex(mode == 1 ? 0 : (mode == 0 ? 1 : 2), true);
            UpdateImageVisibility();
        }

        private void HideLiveCurve()
        {
            if (_imgLive != null) _imgLive.Visibility = Visibility.Collapsed;
        }

        private void ApplyLiveTransform()
        {
            if (_imgLive == null || _imgLive.Visibility != Visibility.Visible || _liveBmp == null || _liveBmp.PixelWidth < 1 || _liveBmp.PixelHeight < 1) return;
            double sx = (_liveW / _divisor) / _liveBmp.PixelWidth * _zoom;
            double sy = (_liveH / _divisor) / _liveBmp.PixelHeight * _zoom;
            double tx = _panX + (_liveX / _divisor) * _zoom;
            double ty = _panY + (_liveY / _divisor) * _zoom;
            var tg = new TransformGroup();
            tg.Children.Add(new ScaleTransform(sx, sy));
            tg.Children.Add(new TranslateTransform(tx, ty));
            _imgLive.RenderTransform = tg;
            RenderOptions.SetBitmapScalingMode(_imgLive, _zoom >= 2.0 && _liveW==_liveBmp.PixelWidth ? BitmapScalingMode.NearestNeighbor : BitmapScalingMode.HighQuality);
        }

        private int[] GetVisibleNativeRect()
        {
            if (_source == null || _afterBmp == null || _viewportHost == null || _viewportHost.ActualWidth < 10)
                return new[] { 0, 0, _source != null ? _source.Width : 1, _source != null ? _source.Height : 1 };
            double vx0 = Math.Max(0, (0 - _panX) / _zoom) * _divisor;
            double vy0 = Math.Max(0, (0 - _panY) / _zoom) * _divisor;
            double vx1 = Math.Min(_afterBmp.PixelWidth, (_viewportHost.ActualWidth - _panX) / _zoom) * _divisor;
            double vy1 = Math.Min(_afterBmp.PixelHeight, (_viewportHost.ActualHeight - _panY) / _zoom) * _divisor;
            int rx = Math.Max(0, Math.Min(_source.Width - 1, (int)Math.Floor(vx0)));
            int ry = Math.Max(0, Math.Min(_source.Height - 1, (int)Math.Floor(vy0)));
            int rw = Math.Max(1, Math.Min(_source.Width - rx, (int)Math.Ceiling(vx1 - rx)));
            int rh = Math.Max(1, Math.Min(_source.Height - ry, (int)Math.Ceiling(vy1 - ry)));
            return new[] { rx, ry, rw, rh };
        }

        private void UpdateImageVisibility()
        {
            if (_afterBmp == null) return;
            int stage = ActiveCompareStage;
            if (_viewModeSeg != null)
            {
                int segIdx = Comparing ? (stage == 0 ? 0 : -1) : (_viewMode == 1 ? 0 : (_viewMode == 0 ? 1 : 2));
                _viewModeSeg.SetSelectedIndex(segIdx, true);
            }
            if(Comparing||_viewMode!=0)
                _imgBefore.Source = stage == 2 ? (_preSoftBmp ?? _afterBmp) : (stage == 1 ? (_preBoostBmp ?? _beforeBmp) : _beforeBmp);
            if(_dragHintBorder!=null){
                _dragHint.Text = RangeAdjusting?RangeDragHint:_dragOwner!=null||_draggingUPoint?"实时预览  ·  松开精算":stage == 2 ? "柔焦前  ·  松开查看效果" : (stage == 1 ? "强化前  ·  松开查看效果" : "原图  ·  松开查看效果");
                _dragHintBorder.Visibility=ShowIf(!MaskIsVisible && !_isBusyIo && (_dragOwner!=null || _draggingPan || _draggingUPoint));
            }
            if (Comparing || _viewMode == 1)
            {
                _imgAfter.Visibility = Visibility.Collapsed;
                HideLiveCurve();
                _imgBefore.Visibility = Visibility.Visible;
                _imgBefore.Clip = null;
                _splitLine.Visibility = Visibility.Collapsed;
            }
            else if (_viewMode == 0)
            {
                _imgAfter.Visibility = Visibility.Visible;
                _imgBefore.Visibility = Visibility.Collapsed;
                _splitLine.Visibility = Visibility.Collapsed;
            }
            else
            {
                _imgAfter.Visibility = Visibility.Visible;
                _imgBefore.Visibility = Visibility.Visible;
                _splitLine.Visibility = Visibility.Visible;
                UpdateSplitVisual();
            }
            SyncMaskVisibility();
            LayoutComparison();
            RefreshViewportTools();
            DrawUPointOverlay();
        }

        private void UpdateSplitVisual()
        {
            if (_afterBmp == null || _viewMode != 2 || Comparing) return;
            double vw = _viewportHost.ActualWidth;
            double sx = vw * _splitRatio;
            _splitLine.Margin = new Thickness(sx - 1, 0, 0, 0);
            double imgCutX = Math.Max(0, Math.Min(_afterBmp.PixelWidth, (sx - _panX) / _zoom));
            _beforeClip.Rect = new Rect(0, 0, imgCutX, _afterBmp.PixelHeight);
            _imgBefore.Clip = _beforeClip;
            LayoutComparison();
        }

        private void FitViewport()
        {
            if (_afterBmp == null || _viewportHost.ActualWidth < 10 || _viewportHost.ActualHeight < 10) return;
            EndNative(false);
            double zx = (_viewportHost.ActualWidth - 20) / _afterBmp.PixelWidth;
            double zy = (_viewportHost.ActualHeight - 68) / _afterBmp.PixelHeight;
            _zoom = Math.Max(0.05, Math.Min(1.0, Math.Min(zx, zy)));
            _panX = (_viewportHost.ActualWidth - _afterBmp.PixelWidth * _zoom) * 0.5;
            _panY = (_viewportHost.ActualHeight - 48 - _afterBmp.PixelHeight * _zoom) * 0.5;
            ApplyTransform();
        }

        private void SetZoomCentered(double newZoom)
        {
            if (_afterBmp == null) return;
            double cx = _viewportHost.ActualWidth * 0.5;
            double cy = _viewportHost.ActualHeight * 0.5;
            ZoomAt(cx, cy, newZoom);
        }

        private void ZoomAt(double vx, double vy, double newZoom)
        {
            if (_afterBmp == null) return;
            newZoom = Math.Max(0.05, Math.Min(8.0, newZoom));
            EndNative(false);
            double ix = (vx - _panX) / _zoom;
            double iy = (vy - _panY) / _zoom;
            _zoom = newZoom;
            _panX = vx - ix * _zoom;
            _panY = vy - iy * _zoom;
            ApplyTransform();
        }

        private void JumpBrightStar(int delta)
        {
            if (_brightStars.Count == 0 || _afterBmp == null) return;
            EndNative(false);
            if (_starIdx < 0) _starIdx = delta > 0 ? 0 : _brightStars.Count - 1;
            else _starIdx = (_starIdx + delta + _brightStars.Count) % _brightStars.Count;

            var pt = _brightStars[_starIdx];
            if (_zoom < 1.5) _zoom = 2.0;
            _panX = _viewportHost.ActualWidth * 0.5 - pt.X * _zoom;
            _panY = _viewportHost.ActualHeight * 0.5 - pt.Y * _zoom;
            _lblStarNav.Text = (_starIdx + 1) + "/" + _brightStars.Count;
            ApplyTransform();
        }

        private void ApplyTransform()
        {
            if (_afterBmp == null) return;
            var tg = new TransformGroup();
            tg.Children.Add(new ScaleTransform(_zoom, _zoom));
            tg.Children.Add(new TranslateTransform(_panX, _panY));
            _imgAfter.RenderTransform = tg;
            _maskImage.RenderTransform=tg;
            _imgBefore.RenderTransform = tg;
            RenderOptions.SetBitmapScalingMode(_imgAfter, _zoom >= 2.0 ? BitmapScalingMode.NearestNeighbor : BitmapScalingMode.HighQuality);
            RenderOptions.SetBitmapScalingMode(_imgBefore, _zoom >= 2.0 ? BitmapScalingMode.NearestNeighbor : BitmapScalingMode.HighQuality);
            ApplyLiveTransform();
            _lblZoom.Text = Math.Round(_zoom * 100 / _divisor) + "%";
            UpdateSplitVisual();
            DrawUPointOverlay();
        }

        private void OnViewportWheel(object sender, MouseWheelEventArgs e)
        {
            if (_afterBmp == null) return;
            var pos = e.GetPosition(_viewportHost);
            double factor = e.Delta > 0 ? 1.25 : 0.8;
            ZoomAt(pos.X, pos.Y, _zoom * factor);
        }

        private void OnViewportDown(object sender, MouseButtonEventArgs e)
        {
            if (_afterBmp == null) return;
            if(e.OriginalSource==_viewportHost||e.OriginalSource==_splitLine)EndNative(false);
            var pos = e.GetPosition(_viewportHost);
            if (_viewMode == 2 && !Comparing && string.IsNullOrEmpty(_upointAddKind) && Math.Abs(pos.X - _viewportHost.ActualWidth * _splitRatio) <= 20)
            {
                _draggingSplit = _viewportHost.CaptureMouse();
                return;
            }
            if(_isBusyIo || (e.OriginalSource!=_viewportHost && e.OriginalSource!=_splitLine))return;
            if (TryBeginUPointGesture(pos)) return;
            if(!_viewportHost.CaptureMouse())return;
            BeginPan(pos);
        }

        private void BeginPan(Point pos)
        {
            _draggingPan = true;
            _dragStart = pos;
            _panStartX = _panX;
            _panStartY = _panY;
            UpdateImageVisibility();
        }

        private void OnViewportMove(object sender, MouseEventArgs e)
        {
            var pos = e.GetPosition(_viewportHost);
            if (_draggingSplit)
            {
                _splitRatio = Math.Max(0.05, Math.Min(0.95, pos.X / Math.Max(1, _viewportHost.ActualWidth)));
                UpdateSplitVisual();
                return;
            }
            if (_draggingUPoint)
            {
                UpdateUPointDrag(pos);
                return;
            }
            if (_draggingPan)
            {
                _panX = _panStartX + (pos.X - _dragStart.X);
                _panY = _panStartY + (pos.Y - _dragStart.Y);
                ApplyTransform();
                return;
            }
            UpdateUPointHoverCursor(pos);
        }

        private void OnViewportUp(object sender, MouseButtonEventArgs e)
        {
            if (_draggingUPoint)
            {
                FinishUPointDrag(true);
                return;
            }
            FinishPan();
        }

        private void FinishPan()
        {
            if (_draggingPan || _draggingSplit)
            {
                _draggingPan = false;
                _draggingSplit = false;
                if(_viewportHost.IsMouseCaptured)_viewportHost.ReleaseMouseCapture();
                UpdateImageVisibility();
            }
        }

        private void OnWindowKeyDown(object sender, KeyEventArgs e)
        {
            if (_sheet != null) {
                if(e.Key==Key.Escape){CloseSheet();e.Handled=true;}
                return;
            }
            if (Keyboard.FocusedElement is TextBoxBase || Keyboard.FocusedElement is PasswordBox) return;
            if(IsAltChange(e)){UpdatePlacementHint();if(_upointAddKind!=null)e.Handled=true;return;}
            if (e.Key == Key.Escape)
            {
                if (_nativeShown||_nativePending){EndNative(true);e.Handled=true;return;}
                if (_draggingUPoint) { FinishUPointDrag(false); e.Handled = true; return; }
                if (CancelPlacement()) { e.Handled = true; return; }
                if (_tooltip != null) _tooltip.HideImmediate();
                if(_fileMenu.IsVisible)HideFileMenu();
                else if(_historyCard.IsExpanded)_historyCard.IsExpanded=false;
                return;
            }
            if((Keyboard.Modifiers&ModifierKeys.Control)!=0){
                if(e.Key==Key.P&&(Keyboard.Modifiers&ModifierKeys.Shift)!=0){
                    if(CanExport&&!PhotoMode)ShowPersonalPresets();
                    e.Handled=true;return;
                }
                if(e.Key==Key.Z||e.Key==Key.Y){
                    BrowseHistory(e.Key==Key.Y||(Keyboard.Modifiers&ModifierKeys.Shift)!=0);
                    e.Handled=true;
                }
                return;
            }
            if((e.Key==Key.OemOpenBrackets||e.Key==Key.OemCloseBrackets)&&IsUPointModeActive()){
                ResizeActiveMask(e.Key==Key.OemCloseBrackets,(Keyboard.Modifiers&ModifierKeys.Shift)!=0);
                e.Handled=true;return;
            }
            if (e.Key == Key.M && !ZonePage && IsUPointModeActive()) {
                if(!_showStarHits){_showStarHits=true;DrawUPointOverlay();}
                e.Handled=true;return;
            }
            if (e.Key == Key.H && IsUPointModeActive() && !(Keyboard.FocusedElement is TextBox))
            {
                _upointShowOverlay = !_upointShowOverlay;
                RefreshUPointPanel();
                DrawUPointOverlay();
                e.Handled = true;
                return;
            }
            if ((e.Key == Key.Delete || e.Key == Key.Back) && IsUPointModeActive() && !(Keyboard.FocusedElement is TextBox))
            {
                var cur = ActiveUPoint();
                if (cur != null) { RemoveUPointById(cur.id); e.Handled = true; return; }
            }
            if (e.Key == Key.Space && !_holdBefore && _afterBmp != null)
            {
                EndNative(false);
                _holdBefore = true;
                UpdateImageVisibility();
                e.Handled = true;
            }
        }

        private void OnWindowKeyUp(object sender, KeyEventArgs e)
        {
            if(IsAltChange(e)){UpdatePlacementHint();if(_upointAddKind!=null)e.Handled=true;return;}
            if (e.Key == Key.M && _showStarHits){
                _showStarHits=false;DrawUPointOverlay();e.Handled=true;return;
            }
            if (e.Key == Key.Space && _holdBefore)
            {
                _holdBefore = false;
                UpdateImageVisibility();
                e.Handled = true;
            }
        }
    }

    public static class Program
    {
        [STAThread]
        public static void Main(string[] args)
        {
            var app = new Application();
            // Old scratch folders do not have to be scanned before the first frame.
            Task.Run((Action)MainWindow.CleanupOldJobs);
            var win = new MainWindow();
            win.HandleStartupArgs(args);
            app.Run(win);
        }
    }
}
