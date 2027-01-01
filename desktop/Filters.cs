// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;

namespace StarSoftDesktop
{
    public sealed class FilterLayer
    {
        public string id, name;
        public int step, opacity = 100;
        public bool on = true, selected, legacy;
        public Dictionary<string,int> detail;
        public List<LocalMask> masks;
        public int[][] inCurve, outCurve;

        public FilterLayer Clone()
        {
            var copy=(FilterLayer)MemberwiseClone();
            copy.detail=new Dictionary<string,int>(detail);
            copy.masks=RenderParams.CloneLocalMasks(masks);
            copy.inCurve=RenderParams.CloneCurve(inCurve);
            copy.outCurve=RenderParams.CloneCurve(outCurve);
            return copy;
        }
    }

    public partial class RenderParams
    {
        public List<FilterLayer> filters;
        internal static List<FilterLayer> CopyFilters(List<FilterLayer> rows)
        {
            return rows==null?null:rows.Select(f=>f.Clone()).ToList();
        }
        internal FilterLayer Current(int stage)
        {
            return filters==null?null:filters.FirstOrDefault(f=>f.step==stage&&f.selected);
        }
        // Use the same control bank for the selected row, old projects and
        // snapshots. Serialize each row once, including inactive rows.
        internal void CaptureFilters()
        {
            if(filters==null||detail==null)return;
            foreach(var row in filters.Where(f=>f.selected)){
                foreach(string key in row.detail.Keys.ToArray())row.detail[key]=detail[key];
                row.masks=row.step==1?zoneMasks:row.step==2?boostMasks:localMasks;
                if(row.step==1){row.inCurve=inCurve;row.outCurve=outCurve;}
            }
        }
        internal void ProjectFilter(FilterLayer row)
        {
            foreach(var pair in row.detail)detail[pair.Key]=pair.Value;
            if(row.step==1){zoneMasks=row.masks;inCurve=row.inCurve;outCurve=row.outCurve;}
            else if(row.step==2)boostMasks=row.masks;
            else localMasks=row.masks;
        }
        internal void ProjectFilters()
        {
            if(filters!=null)foreach(var row in filters.Where(f=>f.selected))ProjectFilter(row);
        }
    }

    public partial class MainWindow
    {
        private static readonly string[] FilterTitles={"","分区缩星","亮星强化","光学柔焦"};
        private const double FilterRowPitch=40; // 38 DIP plus a one-DIP gap above and below.
        private static readonly Brush FilterHighlight=BrushOf(0x26,0x31,0x3A);
        private static readonly Brush FilterAccent=BrushOf(0x9E,0xDF,0xF5);
        private StackPanel _filterRows;
        private Button _addGentle;
        private Slider _filterOpacity;
        private TextBlock _filterOpacityValue;
        private ScrollViewer _filterScroll;
        private string _filterViewKey;
        private bool _drawingFilters;
        private FilterLayer CurrentFilter {get{return _params.Current(_params.step);}}
        private bool LegacyMasks {
            get{
                var row=CurrentFilter;
                return row!=null?row.legacy:ActiveMasks!=null&&ActiveMasks.Count!=0;
            }
        }
        private List<FilterLayer> StepFilters()
        {
            return _params.filters==null?new List<FilterLayer>():_params.filters.Where(f=>f.step==_params.step).ToList();
        }
        private FilterLayer InitialFilter()
        {
            int step=_params.step;
            return new FilterLayer{step=step,id="base-"+step,name=(PhotoMode?"通用柔焦":FilterTitles[step])+" 1",selected=true,
                legacy=ActiveMasks!=null&&ActiveMasks.Count!=0,masks=ActiveMasks,
                detail=FilterKeys(step).ToDictionary(k=>k,k=>_params.detail[k]),
                inCurve=step==1?_params.inCurve:null,outCurve=step==1?_params.outCurve:null};
        }
        private FilterLayer EnsureFilter()
        {
            if(CurrentFilter!=null)return CurrentFilter;
            var row=InitialFilter();
            if(_params.filters==null)_params.filters=new List<FilterLayer>();
            _params.filters.Add(row);
            return row;
        }
        private object FilterSettings(RenderParams p)
        {
            if(p.filters==null)return null;
            p.CaptureFilters();
            return p.filters.Select(f=>new {f.id,f.name,f.step,f.opacity,f.selected,f.on,f.legacy,f.detail,
                f.inCurve,f.outCurve,masks=f.step==1?ZoneData(f.masks):f.masks==null?null:(object)f.masks.Select(m=>f.legacy?m.ToWorkerDict():m.ScopeData()).ToArray()}).ToArray();
        }
        private void FocusFilter(FilterLayer target,bool local)
        {
            CloseMaskPreview();
            EndSoftPreview();
            foreach(var f in StepFilters())f.selected=f==target;
            _params.ProjectFilter(target);
            _upointActiveId=null;_upointAddKind=null;_upointCounts.Clear();
            _showStarHits=false;_marks.Clear();_unmatched.Clear();
            _scopeChoice[_params.step]=local;
            _maskView=0;_filterViewKey=null;
            RefreshControls();ParametersChanged();
        }
        private void SelectFilter(string id)
        {
            var target=StepFilters().FirstOrDefault(f=>f.id==id);
            if(target==null||target.selected)return;
            _params.CaptureFilters();
            FocusFilter(target,_scopeChoice[_params.step]==true);
        }
        private void AddFilter(bool duplicate)
        {
            var source=EnsureFilter();
            _params.CaptureFilters();
            var row=source.Clone();
            row.id=Guid.NewGuid().ToString("N");
            var rows=StepFilters();
            int n=rows.Count+1;
            do{row.name=(PhotoMode?"通用柔焦":FilterTitles[_params.step])+" "+n++;}while(rows.Any(f=>f.name==row.name));
            if(duplicate){
                row.name=source.name.Substring(0,Math.Min(43,source.name.Length))+" 副本";
                if(row.masks!=null)foreach(var m in row.masks)m.id=Guid.NewGuid().ToString("N");
            }else{
                row.masks=null;row.legacy=false;row.on=true;row.opacity=100;
                if(row.step>1&&!HasRange(row.detail,row.step))DefaultRange(row.detail,row.step);
                if(row.step==3){
                    row.detail["model"]=2;
                    // A regular layer after the fine-star preset must be able
                    // to select the same stars as any preceding layer.
                    int gentle;
                    if(row.detail.TryGetValue("softGentle",out gentle)&&gentle!=0){
                        row.detail["softFine"]=0;
                        row.detail["softCount"]=-1;
                        row.detail["softRange"]=10000;
                    }
                    row.detail["softGentle"]=0;
                    row.detail["softSmall"]=0;
                    row.detail["softRest"]=0;
                }
            }
            _params.filters.Insert(_params.filters.IndexOf(source)+1,row);
            FocusFilter(row,false);
        }
        private void AddGentleFilter()
        {
            if(PhotoMode||!_params.manual||_params.step!=3)return;
            EnsureFilter();_params.CaptureFilters();
            var list=StepFilters();
            var d=FilterKeys(3).ToDictionary(k=>k,k=>_spec.controls[k][2]);
            d["model"]=2;d["softFine"]=1;d["softSmall"]=1;d["softRange"]=10000;d["softRest"]=2;d["softFade"]=0;d["softGentle"]=1;
            d["amount"]=110;d["size"]=95;d["swell"]=72;d["coreStrength"]=18;d["rescue"]=0;
            string name="细星轻柔";int n=2;
            while(list.Any(f=>f.name==name))name="细星轻柔 "+n++;
            var row=new FilterLayer{step=3,id=Guid.NewGuid().ToString("N"),name=name,detail=d};
            _params.filters.Insert(_params.filters.IndexOf(list.Last())+1,row);
            FocusFilter(row,false);
        }
        private void RemoveFilter(string id)
        {
            var list=StepFilters();
            int index=list.FindIndex(f=>f.id==id);
            if(index<0||list.Count==1)return;
            _params.CaptureFilters();
            var row=list[index];
            list.RemoveAt(index);_params.filters.Remove(row);
            FocusFilter(row.selected?list[Math.Min(index,list.Count-1)]:CurrentFilter,false);
        }
        private void MoveFilter(string id,int target)
        {
            var list=StepFilters();
            int index=list.FindIndex(f=>f.id==id);
            if(index<0||index==target||target<0||target>=list.Count)return;
            int dest=_params.filters.IndexOf(list[target]);
            _params.filters.Remove(list[index]);_params.filters.Insert(dest,list[index]);
            RefreshFilterRows();ParametersChanged();
        }
        private void RenameFilter(FilterLayer f)
        {
            var panel=new StackPanel{Margin=new Thickness(22)};
            var field=new TextBox{Text=f.name,MaxLength=48,Foreground=BrPorcelain,CaretBrush=BrPorcelain,
                Background=BrTrack,BorderBrush=BrLineHi,Padding=new Thickness(9,7,9,7)};
            panel.Children.Add(field);
            var actions=new StackPanel{Orientation=Orientation.Horizontal,HorizontalAlignment=HorizontalAlignment.Right,Margin=new Thickness(0,14,0,0)};
            panel.Children.Add(actions);
            Action save=()=>{
                string value=field.Text.Trim();if(value.Length==0)return;
                CloseSheet();if(f.name==value)return;
                f.name=value;RefreshFilterRows();ParametersChanged();
            };
            SheetButton(actions,"取消","CancelFilterName",false,CloseSheet);
            SheetButton(actions,"确定","SaveFilterName",true,save);
            field.KeyDown+=(s,e)=>{if(e.Key==Key.Enter){e.Handled=true;save();}};
            ShowSheet("重命名滤镜",panel);field.Focus();field.SelectAll();
        }
        private void FilterMenu(Button button,string id)
        {
            var current=EnsureFilter();
            var list=StepFilters();int index=list.FindIndex(f=>f.id==id);
            if(index<0)return;
            var row=list[index];
            var menu=new ContextMenu{PlacementTarget=button,Placement=PlacementMode.Bottom};
            Action<string,bool,Action> item=(name,enabled,action)=>{
                var command=new MenuItem{Header=name,IsEnabled=enabled};
                command.Click+=(s,e)=>action();menu.Items.Add(command);
            };
            item("重命名",true,()=>RenameFilter(row));
            item("复制滤镜和子蒙版",true,()=>{if(row!=current)SelectFilter(row.id);AddFilter(true);});
            item("上移",index>0,()=>MoveFilter(id,index-1));
            item("下移",index<list.Count-1,()=>MoveFilter(id,index+1));
            item("删除滤镜",list.Count>1,()=>RemoveFilter(id));
            menu.IsOpen=true;
        }
        private void BuildFilterPanel()
        {
            var panel=new StackPanel();
            var card=MakeCompactCard();card.Child=panel;card.Padding=new Thickness(10,7,10,5);
            var header=new DockPanel();
            var plus=MakeSmallButton("＋ 添加滤镜",false);
            plus.Padding=new Thickness(7,3,7,3);plus.Click+=(s,e)=>AddFilter(false);
            AttachTip(plus,"沿用当前参数新建滤镜，子蒙版从空白开始。复制整个滤镜请点右侧菜单。","left");
            DockPanel.SetDock(plus,Dock.Right);header.Children.Add(plus);
            _addGentle=MakeSmallButton("＋ 细星轻柔",false);
            _addGentle.Padding=plus.Padding;_addGentle.Margin=new Thickness(0,0,6,0);
            _addGentle.Click+=(s,e)=>AddGentleFilter();
            AttachTip(_addGentle,"保留当前亮星效果，追加一层轻柔，补足未选的极细星和微小星。","left");
            DockPanel.SetDock(_addGentle,Dock.Right);header.Children.Add(_addGentle);
            header.Children.Add(new TextBlock{Text="滤镜",Foreground=BrPorcelain,FontWeight=FontWeights.SemiBold,
                FontSize=12.5,VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(3,0,0,0)});
            panel.Children.Add(header);
            _filterRows=new StackPanel();
            _filterScroll=new ScrollViewer{MaxHeight=4*FilterRowPitch,Content=_filterRows,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled,Margin=new Thickness(0,4,0,4)};
            panel.Children.Add(_filterScroll);
            AddSliderRow(panel,"滤镜不透明度",0,100,100,"%","调整整个滤镜的效果。子蒙版的不透明度只影响该区域。",
                out _filterOpacity,out _filterOpacityValue,v=>{
                    if(_drawingFilters||_suppressSlider)return;
                    var f=EnsureFilter();if(f.opacity==v)return;
                    f.opacity=v;
                });
            _manualPane.Children.Add(card);
        }
        private void RefreshFilterRows()
        {
            if(!_params.manual||_params.detail==null||_filterRows==null)return;
            var list=StepFilters();
            _addGentle.Visibility=ShowIf(_params.step==3&&!PhotoMode);
            if(list.Count==0)list.Add(InitialFilter());
            var active=list.First(f=>f.selected);
            active.masks=ActiveMasks;
            bool prev=_suppressSlider;
            _suppressSlider=_drawingFilters=true;
            try{
                _filterOpacity.Value=active.opacity;
                _filterOpacityValue.Text=active.opacity+"%";
            }finally{_drawingFilters=false;_suppressSlider=prev;}
            var key=String.Join("|",list.Select(f=>f.id+":"+f.selected+":"+f.on+":"+f.name+":"+FilterRange(f)));
            if(key==_filterViewKey)return;
            _filterViewKey=key;
            _filterRows.Children.Clear();
            int selected=0;
            for(int i=0;i<list.Count;i++){
                var row=list[i];int index=i;
                if(row.selected)selected=i;
                var bar=new DockPanel{AllowDrop=true,Background=Brushes.Transparent};
                var toggle=MakeSquishToggle();toggle.SetChecked(row.on,true,false);
                toggle.VerticalAlignment=VerticalAlignment.Center;toggle.Margin=new Thickness(5,0,10,0);
                toggle.Toggled+=value=>{
                    var f=StepFilters().FirstOrDefault(r=>r.id==row.id)??EnsureFilter();
                    f.on=value;RefreshFilterRows();ParametersChanged();
                };
                DockPanel.SetDock(toggle,Dock.Right);bar.Children.Add(toggle);
                var menu=MakeSegmentButton("•••",false);
                menu.Padding=new Thickness(7,2,7,2);menu.Click+=(s,e)=>FilterMenu(menu,row.id);
                AttachTip(menu,"重命名、复制、排序或删除","left");
                DockPanel.SetDock(menu,Dock.Right);bar.Children.Add(menu);
                var select=MakeSegmentButton("",row.selected);select.HorizontalContentAlignment=HorizontalAlignment.Stretch;
                select.Padding=new Thickness(11,2,4,2);
                select.Background=Brushes.Transparent;
                select.Foreground=row.selected?BrPorcelain:BrMuted;
                select.FontSize=12.5;
                var content=new DockPanel();
                var icon=new System.Windows.Shapes.Path{
                    Data=Geometry.Parse("M1,6 L9,1 L17,6 L9,11 Z M1,10 L9,15 L17,10"),
                    Width=18,Height=16,Stroke=row.selected?FilterAccent:BrMuted,StrokeThickness=1.35,
                    StrokeLineJoin=PenLineJoin.Round,StrokeStartLineCap=PenLineCap.Round,StrokeEndLineCap=PenLineCap.Round,
                    Margin=new Thickness(0,0,10,0),VerticalAlignment=VerticalAlignment.Center,IsHitTestVisible=false};
                DockPanel.SetDock(icon,Dock.Left);content.Children.Add(icon);
                var scope=new TextBlock{Text=FilterRange(row),FontSize=10.5,FontWeight=FontWeights.Normal,
                    Foreground=row.selected?FilterAccent:BrMuted,VerticalAlignment=VerticalAlignment.Center,Opacity=.90};
                DockPanel.SetDock(scope,Dock.Right);content.Children.Add(scope);
                string shown=PhotoMode&&row.name.StartsWith("通用柔焦 ",StringComparison.Ordinal)?RenderParams.Looks[row.detail["pfStyle"]]+"  "+row.name.Substring(5):row.name;
                content.Children.Add(new TextBlock{Text=shown,TextTrimming=TextTrimming.CharacterEllipsis,
                    VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(0,0,5,0)});
                select.Content=content;select.Click+=(s,e)=>SelectFilter(row.id);
                AttachTip(select,row.name+" · 自上而下处理，拖动可排序。","left");
                Point start=new Point();
                select.PreviewMouseLeftButtonDown+=(s,e)=>start=e.GetPosition(_filterRows);
                select.PreviewMouseMove+=(s,e)=>{
                    if(select.IsMouseCaptured&&e.LeftButton==MouseButtonState.Pressed&&list.Count>1&&
                        Math.Abs(e.GetPosition(_filterRows).Y-start.Y)>SystemParameters.MinimumVerticalDragDistance){
                        select.ReleaseMouseCapture();
                        DragDrop.DoDragDrop(select,new DataObject("StarSoft.Filter",row.id),DragDropEffects.Move);
                    }
                };
                bar.Drop+=(s,e)=>{
                    var id=e.Data.GetData("StarSoft.Filter") as string;
                    if(id!=null){MoveFilter(id,index);e.Handled=true;}
                };
                bar.Children.Add(select);
                _filterRows.Children.Add(new Border{
                    Child=bar,Height=FilterRowPitch-2,Margin=new Thickness(0,1,0,1),CornerRadius=new CornerRadius(8),
                    Background=row.selected?FilterHighlight:Brushes.Transparent});
            }
            double top=selected*FilterRowPitch;
            if(top<_filterScroll.VerticalOffset)_filterScroll.ScrollToVerticalOffset(top);
            else if(top+FilterRowPitch>_filterScroll.VerticalOffset+_filterScroll.MaxHeight)
                _filterScroll.ScrollToVerticalOffset(top+FilterRowPitch-_filterScroll.MaxHeight);
        }
        private static string FilterRange(FilterLayer f)
        {
            if(!f.on)return "已关闭";
            if(f.legacy)return "旧版蒙版";
            if(f.masks==null||!f.masks.Any(m=>m.on))return "全图";
            int plus=f.masks.Count(m=>m.on&&m.polarity!="exclude"),minus=f.masks.Count(m=>m.on&&m.polarity=="exclude");
            return (plus==0?"全图":"局部 ＋"+plus)+(minus==0?"":"  −"+minus);
        }
    }
}
