// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Threading;

namespace StarSoftDesktop
{
    public partial class MainWindow
    {
        private ListBox _history;
        private TextBlock _historyEmpty;
        private Grid _sheet;
        private Border _fileMenu;
        private IInputElement _previousFocus;

        private void MountDrawer(Grid main,ScrollViewer inspector,StackPanel body)
        {
            // The footer stays within the inspector. Its expanding row pushes the
            // tools up. Only the list scrolls when the project has many edits.
            var column=new Grid{ClipToBounds=true};
            column.RowDefinitions.Add(new RowDefinition());
            column.RowDefinitions.Add(new RowDefinition{Height=GridLength.Auto});
            column.Children.Add(inspector);
            Grid.SetRow(_historyCard,1);
            _historyCard.Margin=new Thickness(0,10,0,0);
            column.Children.Add(_historyCard);
            Grid.SetColumn(column,2);
            main.Children.Add(column);

            _history=(ListBox)XamlReader.Parse(@"
<ListBox xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'
 xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'
 Background='Transparent' BorderThickness='0' Padding='0' HorizontalContentAlignment='Stretch'
 ScrollViewer.HorizontalScrollBarVisibility='Disabled' ScrollViewer.VerticalScrollBarVisibility='Auto'
 ScrollViewer.CanContentScroll='True' VirtualizingPanel.ScrollUnit='Pixel'
 VirtualizingPanel.IsVirtualizing='True' VirtualizingPanel.VirtualizationMode='Recycling'>
 <ListBox.ItemContainerStyle>
  <Style TargetType='ListBoxItem'>
   <Setter Property='Height' Value='50'/>
   <Setter Property='Cursor' Value='Hand'/>
   <Setter Property='Template'>
    <Setter.Value>
     <ControlTemplate TargetType='ListBoxItem'>
      <Border x:Name='tile' Background='Transparent' CornerRadius='9' Margin='0,1,3,1' Padding='10,7'>
       <StackPanel>
        <DockPanel>
         <TextBlock Text='{Binding TimeLabel}' DockPanel.Dock='Right' Foreground='#A6A6B1' FontFamily='Consolas' FontSize='11' VerticalAlignment='Center'/>
         <TextBlock x:Name='stage' Text='{Binding StageLabel}' Foreground='#F4F4F1' FontWeight='SemiBold' FontSize='12'/>
        </DockPanel>
        <TextBlock Text='{Binding ValuesLabel}' Margin='0,3,0,0' FontSize='11.5' Foreground='#BEBEC8' TextTrimming='CharacterEllipsis'/>
       </StackPanel>
      </Border>
      <ControlTemplate.Triggers>
       <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='tile' Property='Background' Value='#222229'/></Trigger>
       <Trigger Property='IsSelected' Value='True'>
        <Setter TargetName='tile' Property='Background' Value='#193630'/>
        <Setter TargetName='stage' Property='Foreground' Value='#65E6BD'/>
       </Trigger>
      </ControlTemplate.Triggers>
     </ControlTemplate>
    </Setter.Value>
   </Setter>
  </Style>
 </ListBox.ItemContainerStyle>
</ListBox>");
            _history.SelectionChanged+=(s,e)=>{
                var entry=_history.SelectedItem as HistoryEntry;
                if(entry==null || _suppressSlider || _isBusyIo || _isRendering)return;
                RestoreAdjustment(entry.settings,_history.SelectedIndex,true);
            };
            _historyEmpty=new TextBlock{Text="完成首次预览后，调整记录会显示在这里。",Foreground=BrMuted,
                FontSize=12,Margin=new Thickness(4,12,0,10)};
            body.Children.Add(_historyEmpty);
            body.Children.Add(_history);
            column.SizeChanged+=(s,e)=>_history.MaxHeight=50*Math.Min(8,Math.Max(2,Math.Floor((column.ActualHeight-70)/100)));
            double startOffset=0,startHeight=0;
            bool following=false,nearEnd=false;
            _historyCard.ExpandedChanged+=open=>{
                if(open){
                    following=true;
                    nearEnd=inspector.ScrollableHeight-inspector.VerticalOffset<24;
                    startOffset=inspector.VerticalOffset;
                    startHeight=inspector.ViewportHeight;
                    RevealSelection();
                }
            };
            inspector.PreviewMouseWheel+=(s,e)=>following=false;
            inspector.PreviewMouseDown+=(s,e)=>following=false;
            inspector.ScrollChanged+=(s,e)=>{
                if(!following||e.OriginalSource!=inspector||e.ViewportHeightChange==0)return;
                inspector.ScrollToVerticalOffset(nearEnd && _historyCard.IsExpanded ? inspector.ScrollableHeight : Math.Min(inspector.ScrollableHeight,
                    Math.Max(0,startOffset+startHeight-inspector.ViewportHeight)));
                if(!_historyCard.IsExpanded&&inspector.ViewportHeight>=startHeight-.5)following=false;
            };
        }
        private void RevealSelection()
        {
            Dispatcher.BeginInvoke(DispatcherPriority.Loaded,new Action(()=>{
                if(_historyCard.IsExpanded&&_history.SelectedItem!=null)
                    _history.ScrollIntoView(_history.SelectedItem);
            }));
        }
        private void ToggleFileMenu()
        {
            if(_fileMenu.IsVisible){HideFileMenu();return;}
            var p=_btnFileMenu.TranslatePoint(new Point(0,_btnFileMenu.ActualHeight+6),_rootGrid);
            _fileMenu.Margin=new Thickness(p.X,p.Y,0,0);
            if(_fileMenuGlide!=null)_fileMenuGlide.Open();
            else _fileMenu.Visibility=Visibility.Visible;
        }
        private void HideFileMenu()
        {
            if(_fileMenuGlide!=null)_fileMenuGlide.CloseImmediate();
            else if(_fileMenu!=null)_fileMenu.Visibility=Visibility.Collapsed;
        }
        private void ShowSheet(string title,StackPanel body)
        {
            HideFileMenu();
            if(_tooltip!=null)_tooltip.HideImmediate();
            if(_sheet!=null)CloseSheet();
            _previousFocus=Keyboard.FocusedElement;
            body.Children.Insert(0,new TextBlock{Text=title,FontSize=16,FontWeight=FontWeights.SemiBold,
                Foreground=BrText,Margin=new Thickness(0,0,0,16)});
            var card=new Border{Width=550,Background=BrMod,BorderThickness=new Thickness(1),BorderBrush=BrLineHi,
                VerticalAlignment=VerticalAlignment.Center,CornerRadius=new CornerRadius(16),Child=body};
            _sheet=new Grid{Background=BrushOfA(155,0,0,0),Focusable=true};
            _sheet.Children.Add(card);
            KeyboardNavigation.SetTabNavigation(_sheet,KeyboardNavigationMode.Cycle);
            Grid.SetRowSpan(_sheet,5);Panel.SetZIndex(_sheet,10000);
            _rootGrid.Children.Add(_sheet);
            _sheet.Focus();
        }
        private void CloseSheet()
        {
            if(_sheet==null)return;
            _rootGrid.Children.Remove(_sheet);_sheet=null;
            if(_previousFocus!=null)Keyboard.Focus(_previousFocus);
            _previousFocus=null;
        }
        private string PickScratchFolder(string currentPath)
        {
            var dlg=new Microsoft.Win32.OpenFileDialog{
                Title="选择临时目录（进入目标文件夹后点击“打开”）",
                ValidateNames=false,
                CheckFileExists=false,
                CheckPathExists=true,
                FileName="选择此文件夹"
            };
            if(!String.IsNullOrWhiteSpace(currentPath)&&System.IO.Directory.Exists(currentPath))
                dlg.InitialDirectory=currentPath;
            if(dlg.ShowDialog(this)!=true)return null;
            var picked=dlg.FileName;
            if(System.IO.Directory.Exists(picked))return picked;
            return System.IO.Path.GetDirectoryName(picked);
        }
        private void ShowPerformance()
        {
            var body=new StackPanel{Margin=new Thickness(22)};
            var low=new CheckBox{Content="优先节省内存",Foreground=BrText,IsChecked=AppPaths.PreferLowMemory};
            var external=Environment.GetEnvironmentVariable("STARSOFT_LOW_MEMORY");
            if(external=="1"){low.IsChecked=true;low.IsEnabled=false;}
            body.Children.Add(low);
            body.Children.Add(new TextBlock{Foreground=BrMuted,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,8,0,18),
                Text="默认按内存和图像大小自动选择。勾选后始终分块处理，扫星最多用两个线程，降低预览分辨率。导出仍使用原尺寸。"});
            var field=new TextBox{Foreground=BrText,Background=BrMod,CaretBrush=BrText,BorderBrush=BrLineHi,
                Padding=new Thickness(8,6,8,6),Margin=new Thickness(0,8,0,8)};
            var config=System.IO.Path.Combine(AppPaths.DataRoot,"scratch.txt");
            var flag=System.IO.Path.Combine(AppPaths.DataRoot,"low-memory.flag");
            var forced=Environment.GetEnvironmentVariable("STARSOFT_SCRATCH");
            if(!String.IsNullOrWhiteSpace(forced)){field.Text=forced;field.IsReadOnly=true;}
            else if(System.IO.File.Exists(config))field.Text=System.IO.File.ReadAllText(config).Trim();
            var status=new TextBlock{Foreground=BrMuted,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,8)};
            var headerRow=new DockPanel{LastChildFill=true};
            var actions=new StackPanel{Orientation=Orientation.Horizontal};
            DockPanel.SetDock(actions,Dock.Right);
            var browse=MakeSmallButton("选择文件夹…",false);
            browse.IsEnabled=!field.IsReadOnly;
            browse.Click+=(s,e)=>{
                var folder=PickScratchFolder(field.Text.Trim());
                if(folder==null)return;
                if(folder.Length<3||folder[1]!=':'||(folder[2]!='\\'&&folder[2]!='/')){
                    status.Text="请先进入本机磁盘（如 D:\\）后再点击“打开”。";
                    return;
                }
                field.Text=folder;
            };
            var clear=MakeSmallButton("恢复默认",false);
            clear.Margin=new Thickness(8,0,0,0);
            clear.IsEnabled=!field.IsReadOnly;
            clear.Click+=(s,e)=>{field.Text="";};
            actions.Children.Add(browse);
            actions.Children.Add(clear);
            headerRow.Children.Add(actions);
            headerRow.Children.Add(new TextBlock{Foreground=BrText,VerticalAlignment=VerticalAlignment.Center,Text="临时目录 · 留空使用系统盘"});
            body.Children.Add(headerRow);
            body.Children.Add(field);
            Action report=()=>{
                try{
                    var path=field.Text.Trim().Length==0?AppPaths.DataRoot:field.Text.Trim();
                    var disk=new System.IO.DriveInfo(System.IO.Path.GetPathRoot(path));
                    status.Text=String.Format("{0} 可用 {1:0.0} GB",disk.Name,disk.AvailableFreeSpace/1073741824.0);
                }catch{status.Text="请输入或选择本地文件夹的完整路径。";}
            };
            field.TextChanged+=(s,e)=>report();report();
            body.Children.Add(status);
            body.Children.Add(new TextBlock{Text="临时目录会存放原图分块。建议使用本机 SSD，300 MP 分层输出建议预留 20 GB。设置从下次打开图像起生效。",
                TextWrapping=TextWrapping.Wrap,Foreground=BrMuted});
            var bar=new StackPanel{Orientation=Orientation.Horizontal,HorizontalAlignment=HorizontalAlignment.Right,Margin=new Thickness(0,18,0,0)};
            var cancel=MakeSmallButton("取消",false);cancel.Click+=(s,e)=>CloseSheet();bar.Children.Add(cancel);
            var save=MakeSmallButton("保存",true);save.Margin=new Thickness(10,0,0,0);bar.Children.Add(save);
            save.Click+=(s,e)=>{
                try{
                    var root=field.Text.Trim();
                    if(root.Length>0&&!field.IsReadOnly){
                        if(root.Length<3||root[1]!=':'||(root[2]!='\\'&&root[2]!='/'))
                            throw new ArgumentException("请输入本地文件夹的完整路径。");
                        root=System.IO.Path.GetFullPath(root);
                        var dir=System.IO.Path.Combine(root,"MingStarSoftDesktop","jobs");
                        System.IO.Directory.CreateDirectory(dir);
                        using(var probe=new System.IO.FileStream(System.IO.Path.Combine(dir,Guid.NewGuid().ToString("N")),
                            System.IO.FileMode.CreateNew,System.IO.FileAccess.Write,System.IO.FileShare.None,4096,System.IO.FileOptions.DeleteOnClose)){}
                    }
                    System.IO.Directory.CreateDirectory(AppPaths.DataRoot);
                    if(!field.IsReadOnly)System.IO.File.WriteAllText(config,root);
                    if(low.IsEnabled){
                        if(low.IsChecked==true)System.IO.File.WriteAllText(flag,"1");
                        else if(AppPaths.PreferLowMemory)System.IO.File.Delete(flag);
                        AppPaths.PreferLowMemory=low.IsChecked==true;
                    }
                    AppPaths.JobsRoot=AppPaths.ResolveJobsRoot();
                    CloseSheet();
                }catch(Exception ex){status.Text=ex.Message;}
            };
            var footer=new DockPanel();
            DockPanel.SetDock(bar,Dock.Right);
            footer.Children.Add(bar);
            footer.Children.Add(MakeCredit(status));
            body.Children.Add(footer);
            ShowSheet("性能与临时目录",body);
        }
        private TextBlock MakeCredit(TextBlock status)
        {
            var credit=new TextBlock{FontSize=11,Foreground=BrMuted,Margin=new Thickness(0,18,0,0),VerticalAlignment=VerticalAlignment.Center};
            credit.Inlines.Add(ProductCredit.Copyright+"    ");
            var profile=new Uri(ProductCredit.Profile);
            var link=new System.Windows.Documents.Hyperlink(new System.Windows.Documents.Run(profile.Host+profile.AbsolutePath+" ↗")){
                NavigateUri=profile,ToolTip=ProductCredit.Profile,Foreground=BrMuted,TextDecorations=null
            };
            link.MouseEnter+=(s,e)=>link.Foreground=BrText;
            link.MouseLeave+=(s,e)=>link.Foreground=BrMuted;
            link.RequestNavigate+=(s,e)=>{
                e.Handled=true;
                try{
                    using(var process=System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(ProductCredit.Profile){UseShellExecute=true})){}
                }catch(Exception){status.Text="无法打开浏览器，请访问 "+ProductCredit.Profile;}
            };
            credit.Inlines.Add(link);
            return credit;
        }
        private void ShowAbout()
        {
            var body=new StackPanel{Margin=new Thickness(20)};
            var header=new StackPanel{Orientation=Orientation.Horizontal};
            var icon=MakeBrandIconImage(48);
            if(icon!=null){icon.Margin=new Thickness(0,0,14,0);header.Children.Add(icon);}
            var info=new StackPanel{VerticalAlignment=VerticalAlignment.Center};
            var version=System.Diagnostics.FileVersionInfo.GetVersionInfo(typeof(MainWindow).Assembly.Location).ProductVersion;
            info.Children.Add(new TextBlock{Text="MingStarSoft Desktop",Foreground=BrText,FontSize=18,FontWeight=FontWeights.SemiBold});
            info.Children.Add(new TextBlock{Text=version,Foreground=BrMuted,FontSize=12});
            header.Children.Add(info);
            body.Children.Add(header);
            var status=new TextBlock{Foreground=BrMuted,TextWrapping=TextWrapping.Wrap};
            body.Children.Add(MakeCredit(status));
            body.Children.Add(status);
            var license=new TextBlock{Foreground=BrMuted,TextWrapping=TextWrapping.Wrap,FontSize=12,Margin=new Thickness(0,8,12,0)};
            try{license.Text=System.IO.File.ReadAllText(System.IO.Path.Combine(AppPaths.BaseDir,"LICENSE"));}
            catch(System.IO.IOException){license.Text="无法读取安装目录中的 LICENSE 文件。";}
            catch(UnauthorizedAccessException){license.Text="无权读取安装目录中的 LICENSE 文件。";}
            body.Children.Add(new Expander{Header="许可协议 · MITNC-1.0",Foreground=BrText,Margin=new Thickness(0,14,0,0),
                Content=new ScrollViewer{Content=license,MaxHeight=180,VerticalScrollBarVisibility=ScrollBarVisibility.Auto}});
            var close=MakeSmallButton("关闭",true);
            close.HorizontalAlignment=HorizontalAlignment.Right;
            close.Margin=new Thickness(0,16,0,0);
            close.Click+=(s,e)=>CloseSheet();
            body.Children.Add(close);
            ShowSheet("关于 MingStarSoft",body);
            close.Focus();
        }
        private void ShowNotice(string text,string title)
        {
            var body=new StackPanel{Margin=new Thickness(20)};
            var message=new TextBlock{Text=text,TextWrapping=TextWrapping.Wrap,Foreground=BrText};
            body.Children.Add(new ScrollViewer{Content=message,MaxHeight=260,VerticalScrollBarVisibility=ScrollBarVisibility.Auto});
            var ok=MakeSmallButton("确定",true);
            ok.HorizontalAlignment=HorizontalAlignment.Right;
            ok.Margin=new Thickness(0,16,0,0);ok.Click+=(s,e)=>CloseSheet();
            body.Children.Add(ok);
            ShowSheet(title,body);
            ok.Focus();
        }
    }
}
