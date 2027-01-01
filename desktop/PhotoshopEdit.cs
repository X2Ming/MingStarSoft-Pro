// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming

using System;
using System.Collections.Generic;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;

namespace StarSoftDesktop
{
    internal sealed class ReeditException : InvalidOperationException
    {
        public ReeditException(string message) : base(message) {}
    }

    public partial class MainWindow
    {
        private void BeginWriteToPhotoshop(bool newDoc)
        {
            if(!CanExport)return;
            if(newDoc){WritePhotoshopResult("new");return;}
            if(!_source.FromPhotoshop)return;
            if(PhotoMode){WritePhotoshopResult("photo-write");return;}
            if(!File.Exists(Path.Combine(_jobDir,"ps-link.json"))){WritePhotoshopResult("write");return;}
            ShowResultChoices(null);
        }
        private void ShowResultChoices(string warning)
        {
            var panel=new StackPanel{Margin=new Thickness(22)};
            if(warning!=null)panel.Children.Add(SheetNote(warning));
            panel.Children.Add(SheetNote(warning==null
                ? "更新时会检查原始图层和结果组，只改动有变化的柔焦或保色层。保留手刷蒙版、用户调整、显隐和层序。"
                : "可以将当前配方输出到独立结果组。写入前仍会核验原始图层。"));
            panel.Children.Add(SheetNote("新建结果组会保留原组。返回 Photoshop 后，用 Ctrl+Z 可一次撤销本次写入。"));
            var buttons=new StackPanel{Orientation=Orientation.Horizontal,HorizontalAlignment=HorizontalAlignment.Right,
                Margin=new Thickness(0,15,0,0)};
            panel.Children.Add(buttons);
            var cancel=SheetButton(buttons,"取消","CancelReturn",false,CloseSheet);
            SheetButton(buttons,"新建结果组","NewResultGroup",warning!=null,()=>{CloseSheet();WritePhotoshopResult("write");});
            if(warning==null)SheetButton(buttons,"更新柔焦","UpdateHalos",true,()=>{CloseSheet();WritePhotoshopResult("update");});
            ShowSheet(warning==null?"返回 Photoshop":"未更新原结果组",panel);cancel.Focus();
        }

        // A long tiled export runs synchronously in the worker. A per-request
        // marker allows cooperative cancellation without killing that session.
        private async Task PrepareOutputAsync(string kind,CancellationToken token,bool update=false)
        {
            var key=Guid.NewGuid().ToString("N");
            var path=Path.Combine(_jobDir,"cancel-"+key);
            using(token.Register(()=>{try{File.WriteAllText(path,"cancel");}catch(IOException){}catch(UnauthorizedAccessException){}}))
            {
                try{
                    token.ThrowIfCancellationRequested();
                    await _worker.SendAsync(new Dictionary<string,object>{{"cmd",kind},{"track",kind=="ps"},{"update",update},{"cancelId",key}});
                    token.ThrowIfCancellationRequested();
                }catch(Exception){token.ThrowIfCancellationRequested();throw;}
                finally{try{if(File.Exists(path))File.Delete(path);}catch(IOException){}catch(UnauthorizedAccessException){}}
            }
        }

        private async void WritePhotoshopResult(string action)
        {
            if(!CanExport || (action!="new"&&!_source.FromPhotoshop))return;
            _isBusyIo=true;
            _ioCts=new CancellationTokenSource();
            UpdateActionButtons();_progressBar.Value=5;
            try
            {
                _lblStatus.Text=PhotoMode?"正在准备照片合成结果…":"正在准备 Photoshop 分层数据…";
                await PrepareOutputAsync("ps",_ioCts.Token,action=="update");
                var res=await _ps.RunActionAsync(_jobDir,action,_ioCts.Token,
                    msg=>Dispatcher.BeginInvoke(new Action(()=>_lblStatus.Text=msg)),
                    pct=>Dispatcher.BeginInvoke(new Action(()=>{
                        _progressBar.Value=Math.Max(15,Math.Min(99,15+pct*84/100));
                        string status=action=="new"?"正在写入新建 Photoshop 文档":pct<=20?"正在核验 Photoshop 原始图层":
                            action=="update"?"正在核验并更新柔焦层":"正在向 Photoshop 写回分层结果";
                        _lblStatus.Text=status+"… ("+pct+"%)";
                    })));
                _progressBar.Value=100;
                if(action=="new"&&PhotoMode)_lblStatus.Text="已在 Photoshop 中新建 16 位文档并写入照片合成结果。";
                else if(action=="photo-write")_lblStatus.Text="通用柔焦已写入 Photoshop 新图层。";
                else if(action=="update"){
                    int n=Convert.ToInt32(res["updated"]);
                    _lblStatus.Text=n==0?"图层像素和混合模式均未变化，未重复写入。":
                        "已更新 "+n+" 个图层，保留 "+res["kept"]+" 个未变的柔焦或保色层。可一次撤销。";
                }else{
                    _lblStatus.Text=action=="new"?"已创建 16 位分层文档。选中结果组重新读取，可继续调整。":
                        "已分层返回原 Photoshop 文档。再次返回可更新柔焦，或另建结果组。";
                }
            }
            catch(ReeditException ex)
            {
                _lblStatus.Text="未更新原结果组。";_progressBar.Value=0;ShowResultChoices(ex.Message);
            }
            catch(OperationCanceledException)
            {
                _lblStatus.Text="已取消返回 Photoshop。";_progressBar.Value=0;
            }
            catch(Exception ex)
            {
                _lblStatus.Text="返回 Photoshop 失败。";_progressBar.Value=0;ShowNotice(ex.Message,"返回 Photoshop 失败");
            }
            finally{_isBusyIo=false;UpdateActionButtons();}
        }
    }
}
