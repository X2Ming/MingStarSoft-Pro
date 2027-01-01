// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
using System;
using System.Collections;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace StarSoftDesktop
{
    public partial class MainWindow
    {
        private Button _presetMenu;
        private string _presetScope="both";
        private TextBlock SheetNote(string text)
        {
            return new TextBlock{Text=text,Foreground=BrMuted,FontSize=12,TextWrapping=TextWrapping.Wrap,
                LineHeight=19,Margin=new Thickness(0,6,0,8)};
        }
        private Button SheetButton(Panel parent,string caption,string name,bool primary,Action clicked)
        {
            var b=MakeSmallButton(caption,primary);b.Name=name;
            b.Margin=new Thickness(5,0,0,0);b.Padding=new Thickness(12,7,12,7);
            b.Click+=(s,e)=>{if(!_isBusyIo)clicked();};
            parent.Children.Add(b);return b;
        }
        private void ConfirmChange(string title,string message,string caption,string key,Action confirm,Action back)
        {
            var panel=new StackPanel{Margin=new Thickness(22)};
            panel.Children.Add(SheetNote(message));
            var buttons=new StackPanel{Orientation=Orientation.Horizontal,HorizontalAlignment=HorizontalAlignment.Right,
                Margin=new Thickness(0,15,0,0)};
            panel.Children.Add(buttons);
            var cancel=SheetButton(buttons,"取消","CancelChange",false,back);
            SheetButton(buttons,caption,key,true,confirm);
            ShowSheet(title,panel);cancel.Focus();
        }
        private void ShowPersonalPresets()
        {
            LoadPersonalPresets("");
        }
        private async void LoadPersonalPresets(string message)
        {
            if(!CanExport)return;
            try{
                var result=await PresetCommand(new Dictionary<string,object>{{"op","list"}});
                if(_source==null||_closeAfterIo)return;
                var rows=((IEnumerable)result["items"]).Cast<Dictionary<string,object>>().ToList();
                var ignored=Convert.ToInt32(result["ignored"]);
                if(ignored>0)message+="  已跳过 "+ignored+" 份损坏或版本不支持的预设。";
                BuildPersonalSheet(rows,message);
            }catch(Exception ex){ShowNotice(ex.Message,"预设加载失败");}
        }
        private async Task<Dictionary<string,object>> PresetCommand(Dictionary<string,object> fields)
        {
            if(!CanExport)throw new InvalidOperationException("请等待预览完成。");
            _isBusyIo=true;UpdateActionButtons();
            try{
                fields["cmd"]="preset";
                return await _worker.SendAsync(fields);
            }finally{_isBusyIo=false;UpdateActionButtons();}
        }
        private void BuildPersonalSheet(List<Dictionary<string,object>> rows,string message)
        {
            var panel=new StackPanel{Margin=new Thickness(22)};
            var field=new TextBox{Name="PresetName",MaxLength=48,Foreground=BrPorcelain,CaretBrush=BrPorcelain,
                Background=BrTrack,BorderBrush=BrLineHi,Padding=new Thickness(8,6,8,6),
                Text="我的预设 "+(rows.Count+1),VerticalContentAlignment=VerticalAlignment.Center};
            var header=new DockPanel();
            var saveHost=new StackPanel{Orientation=Orientation.Horizontal};
            DockPanel.SetDock(saveHost,Dock.Right);header.Children.Add(saveHost);header.Children.Add(field);
            panel.Children.Add(header);
            var positions=MakeSquishToggle();positions.Name="PresetPositions";
            var scope=new RubberSegmentControl(new[]{"全局与局部","仅全局","仅局部"},
                _presetScope=="local"?2:_presetScope=="global"?1:0,30,12,10,4){
                Background=BrTrack,Margin=new Thickness(0,10,0,10)
            };
            panel.Children.Add(scope);
            var line=new DockPanel();
            DockPanel.SetDock(positions,Dock.Right);line.Children.Add(positions);
            line.Children.Add(new TextBlock{Text="携带位置、取样与手选星点",Foreground=BrText,VerticalAlignment=VerticalAlignment.Center});
            panel.Children.Add(line);
            var note=SheetNote("");panel.Children.Add(note);
            Action hint=()=>{
                line.Visibility=ShowIf(_presetScope!="global");
                note.Text=_presetScope=="global"?"保存滤镜与参数，保留目标工程的子蒙版。":
                    positions.IsChecked?"同一素材保留点线、分组和取样。跨图先确认，迁移后停用并清除旧星点。":
                    "只带参数。按步骤和滤镜顺序匹配对应的点、线。没有对应位置时先创建停用区域。";
            };
            scope.SelectedIndexChanged+=i=>{_presetScope=i==1?"global":i==2?"local":"both";hint();};
            positions.Toggled+=v=>hint();hint();
            var status=SheetNote(message);
            status.Margin=new Thickness(0,4,0,0);
            SheetButton(saveHost,"保存当前","SavePersonal",true,async ()=>{
                try{
                    var r=await PresetCommand(new Dictionary<string,object>{{"op","save"},{"name",field.Text},
                        {"positions",positions.IsChecked},{"scope",_presetScope}});
                    if(r.ContainsKey("item"))LoadPersonalPresets("已保存「"+field.Text.Trim()+"」。");
                }catch(Exception ex){status.Text=ex.Message;}
            });
            panel.Children.Add(new Border{Height=1,Background=BrLine,Margin=new Thickness(0,3,0,4)});
            var list=new StackPanel();
            if(rows.Count==0)list.Children.Add(SheetNote("暂无个人预设。保存后可在其他照片中使用。"));
            foreach(var item in rows){
                var row=new DockPanel{Margin=new Thickness(0,7,0,7)};
                var actions=new StackPanel{Orientation=Orientation.Horizontal,VerticalAlignment=VerticalAlignment.Center};
                DockPanel.SetDock(actions,Dock.Right);row.Children.Add(actions);
                SheetButton(actions,"删除","DeletePersonal",false,()=>ConfirmChange("删除预设",
                    "删除「"+item["name"]+"」后，已经应用的工程和历史会保留。","删除","ConfirmPersonal",
                    ()=>UsePersonal(item,true),ShowPersonalPresets));
                SheetButton(actions,"应用","UsePersonal",false,()=>ConfirmPersonal(item));
                var label=new StackPanel();
                label.Children.Add(new TextBlock{Text=Convert.ToString(item["name"]),FontWeight=FontWeights.SemiBold,
                    TextTrimming=TextTrimming.CharacterEllipsis,Foreground=BrText,FontSize=12.5});
                label.Children.Add(new TextBlock{Text=PresetLabel(item),Foreground=BrMuted,FontSize=11,
                    TextTrimming=TextTrimming.CharacterEllipsis,Margin=new Thickness(0,4,0,0)});
                row.Children.Add(label);list.Children.Add(row);
            }
            panel.Children.Add(new ScrollViewer{Content=list,MaxHeight=184,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled});
            var bottom=new DockPanel{Margin=new Thickness(0,10,0,0)};
            var done=new StackPanel{Orientation=Orientation.Horizontal};
            SheetButton(done,"完成","DismissPersonal",false,CloseSheet);
            DockPanel.SetDock(done,Dock.Right);bottom.Children.Add(done);bottom.Children.Add(status);panel.Children.Add(bottom);
            ShowSheet("个人预设",panel);field.Focus();field.SelectAll();
        }
        private static string PresetLabel(IDictionary<string,object> item)
        {
            string scope=Convert.ToString(item["scope"]);
            string description=scope=="global"?"仅全局":scope=="local"?"仅局部":"全局与局部";
            string what=Convert.ToBoolean(item["positions"])?"带位置":"仅参数";
            string from=Convert.ToBoolean(item["same"])?"同一素材":"不同素材";
            return String.Format("{0}  ·  {1}  ·  {2} 个区域  ·  {3}×{4}  ·  {5}",description,what,
                item["count"],item["w"],item["h"],from);
        }
        private void ConfirmPersonal(Dictionary<string,object> item)
        {
            bool positions=Convert.ToBoolean(item["positions"]),different=!Convert.ToBoolean(item["same"]);
            string message=PresetLabel(item)+"\n当前画幅 "+_source.Width+"×"+_source.Height+"。";
            if(positions)message+=different?
                "\n来源与当前图像不同。将按画幅比例迁移两步的点线，并替换现有局部区域。全部迁移区域保持停用，旧取样和手选星已清除。请核对位置并重新选星。":
                "\n将恢复这张图像上保存的点线位置、取样和手选，替换当前两步的局部区域。";
            else if(Convert.ToString(item["scope"])!="global")
                message+="\n按类型顺序匹配现有控制点和线，保留目标位置与手选。新增区域先停用，待定位后再开启。";
            else message+="\n保留当前局部区域。";
            ConfirmChange("应用「"+item["name"]+"」",message+"\n可用 Ctrl+Z 撤销。",positions&&different?"迁移并停用":"应用",
                "ConfirmPersonal",()=>UsePersonal(item,false),ShowPersonalPresets);
        }
        private async void UsePersonal(Dictionary<string,object> item,bool remove)
        {
            try{
                var r=await PresetCommand(new Dictionary<string,object>{
                    {"op",remove?"delete":"apply"},{"id",item["id"]},{"revision",item["revision"]},
                    {"confirm",true},{"detail",_params.detail??FromQuick()}
                });
                if(_closeAfterIo)return;
                if(remove){LoadPersonalPresets("已删除预设。");return;}
                if(!r.ContainsKey("settings"))throw new InvalidOperationException("请重新选择预设。");
                var serializer=new JavaScriptSerializer{MaxJsonLength=16777216};
                string wrapped=serializer.Serialize(new{version=4,active=0,entries=new[]{new{settings=r["settings"]}}});
                var p=HistoryList.Parse(wrapped).entries[0].settings;
                CloseSheet();
                EndNative(false);
                Array.Clear(_scopeChoice,0,_scopeChoice.Length);
                _upointActiveId=null;
                RestoreAdjustment(p,-1,true);
                if(Convert.ToInt32(r["disabled"])>0)
                    ShowNotice("有 "+r["disabled"]+" 个区域尚未启用，请核对位置和手选星点。","预设已载入");
            }catch(Exception ex){ShowNotice(ex.Message,"无法使用预设");}
        }
    }
}
