using System.Diagnostics;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Forms=System.Windows.Forms;
using WinRT.Interop;

namespace PhraseFlow;
internal sealed partial class Workspace : Window {
    readonly Dictation d; readonly DesktopHost host; Config Opt => d.Store.Options;
    readonly Grid root=new(), shell=new(), column=new();
    readonly Border rail=new(),paper=new();readonly Grid leaf=new();readonly StackPanel navigation=new(){Spacing=4},brandRow=new(){Orientation=Orientation.Horizontal,Spacing=8},statusRow=new(){Orientation=Orientation.Horizontal,Spacing=7};
    readonly TextBlock brandLabel=T("如流",16,true),localLabel=Hint("本机听写");readonly TextBlock localDot=T("●",10);
    Border? categoryTabs;FrameworkElement? compactPicker;
    readonly StackPanel page=new(){Spacing=12,MaxWidth=850,HorizontalAlignment=HorizontalAlignment.Stretch};
    readonly ScrollViewer scroll=new(){HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled,HorizontalContentAlignment=HorizontalAlignment.Stretch};
    readonly ContentControl header=new(){HorizontalContentAlignment=HorizontalAlignment.Stretch};
    readonly ContentControl insetHeader=new(){HorizontalContentAlignment=HorizontalAlignment.Stretch};
    readonly ContentControl dock=new(){HorizontalContentAlignment=HorizontalAlignment.Stretch};
    readonly TextBlock feedback=new(){TextWrapping=TextWrapping.Wrap,FontSize=13,IsTextSelectionEnabled=true};
    readonly Dictionary<string,RadioButton> sections=[]; readonly List<TextBlock> railLabels=[];
    string current="听写",settingsSection="听写"; Phase? shown; bool rebuilding,loaded,compact;
    bool pageError; CancellationTokenSource? download;
    static readonly string[] Levels=["原样记录","自然表达","去繁就简","分段整理"], LevelNames=["原样记录","轻度整理","精简口语","分点整理"];
    static readonly string[] SettingsSections=["听写","悬浮窗","模型","权限与记录","关于"];

    public Workspace(Dictation desk,DesktopHost desktop){
        d=desk;host=desktop;Title="如流 · PhraseFlow";AppWindow.SetIcon(Path.Combine(AppContext.BaseDirectory,"brand.ico"));
        SizeWindow(!Opt.Welcomed);
        SystemBackdrop=new MicaBackdrop();ExtendsContentIntoTitleBar=true;
        var titlebar=new Grid{Height=32,Background=new SolidColorBrush(Microsoft.UI.Colors.Transparent)};
        root.RowDefinitions.Add(new(){Height=GridLength.Auto});root.RowDefinitions.Add(new(){Height=new(1,GridUnitType.Star)});root.Children.Add(titlebar);Grid.SetRow(shell,1);root.Children.Add(shell);
        shell.Style=Skin("PFCanvasStyle");shell.ColumnDefinitions.Add(new(){Width=GridLength.Auto});shell.ColumnDefinitions.Add(new(){Width=new(1,GridUnitType.Star)});
        var side=new Grid();side.RowDefinitions.Add(new(){Height=GridLength.Auto});side.RowDefinitions.Add(new(){Height=new(1,GridUnitType.Star)});side.RowDefinitions.Add(new(){Height=GridLength.Auto});
        brandRow.VerticalAlignment=VerticalAlignment.Center;brandRow.Children.Add(BrandTile(32));brandLabel.VerticalAlignment=VerticalAlignment.Center;brandRow.Children.Add(brandLabel);side.Children.Add(brandRow);
        Grid.SetRow(navigation,1);navigation.Margin=new(0,20,0,0);navigation.VerticalAlignment=VerticalAlignment.Top;side.Children.Add(navigation);Name(navigation,"导航");
        foreach(var (label,glyph) in new[]{("听写",FlowDrawing.Voice),("历史","\uE81C"),("词库","\uE82D"),("设置","\uE713")}){
            var caption=T(label,13);caption.VerticalAlignment=VerticalAlignment.Center;railLabels.Add(caption);var symbol=FlowDrawing.Icon(glyph,18);var content=Row(symbol,caption);content.Spacing=10;
            var item=new RadioButton{Tag=label,GroupName="WorkspaceNavigation",Style=Skin("PFNavItem"),Content=content};Name(item,label);ToolTipService.SetToolTip(item,label);sections.Add(label,item);navigation.Children.Add(item);
            item.Unchecked+=(_,_)=>{caption.Style=Skin("PFBody");caption.FontWeight=Microsoft.UI.Text.FontWeights.Normal;FlowDrawing.Tone(symbol,"Ink");};item.Checked+=(_,_)=>{caption.Style=Skin("PFNavLabelOn");caption.FontWeight=Microsoft.UI.Text.FontWeights.SemiBold;FlowDrawing.Tone(symbol,"Active");StopPlay();current=label;Build();};
        }
        localDot.Style=Skin("PFAccentText");localDot.VerticalAlignment=VerticalAlignment.Center;localLabel.FontSize=11;localLabel.VerticalAlignment=VerticalAlignment.Center;statusRow.Children.Add(localDot);statusRow.Children.Add(localLabel);Grid.SetRow(statusRow,2);side.Children.Add(statusRow);
        rail.Style=Skin("PFSidebar");rail.Margin=new(10,0,0,10);rail.Padding=new(7,12,7,10);brandRow.Height=36;statusRow.Height=26;rail.Child=side;shell.Children.Add(rail);
        Grid.SetColumn(column,1);shell.Children.Add(column);column.MaxWidth=852;column.HorizontalAlignment=HorizontalAlignment.Stretch;
        foreach(var h in new[]{GridLength.Auto,new GridLength(1,GridUnitType.Star),GridLength.Auto})column.RowDefinitions.Add(new(){Height=h});
        leaf.RowDefinitions.Add(new(){Height=GridLength.Auto});leaf.RowDefinitions.Add(new(){Height=new(1,GridUnitType.Star)});leaf.RowDefinitions.Add(new(){Height=GridLength.Auto});leaf.Children.Add(insetHeader);scroll.Content=page;Grid.SetRow(scroll,1);leaf.Children.Add(scroll);Grid.SetRow(dock,2);leaf.Children.Add(dock);
        header.MinHeight=38;header.Margin=new(0,0,0,18);paper.Child=leaf;Grid.SetRow(paper,1);column.Children.Add(header);column.Children.Add(paper);Grid.SetRow(feedback,2);column.Children.Add(feedback);feedback.Margin=new(0,8,0,0);feedback.Visibility=Visibility.Collapsed;
        AutomationProperties.SetLiveSetting(feedback,Microsoft.UI.Xaml.Automation.Peers.AutomationLiveSetting.Polite);
        Content=root;SetTitleBar(titlebar);root.SizeChanged+=(_,e)=>{Fit(e.NewSize.Width);FitEditor();};Navigate("听写");
        root.Loaded+=(_,_)=>{loaded=true;Fit(root.ActualWidth);Refresh();};
    }
    [System.Runtime.InteropServices.DllImport("user32",EntryPoint="GetDpiForWindow")] static extern uint NativeDpi(nint h);
    void SizeWindow(bool welcome){var hwnd=WindowNative.GetWindowHandle(this);double scale=Math.Max(96,NativeDpi(hwnd))/96d;var area=Forms.Screen.FromHandle(hwnd).WorkingArea;
        AppWindow.Resize(new(Math.Min(area.Width,(int)Math.Round((welcome?510:864)*scale)),Math.Min(area.Height,(int)Math.Round((welcome?408:584)*scale))));}
    static Style Skin(string key)=>(Style)Application.Current.Resources[key];
    static Image BrandTile(int size)=>new(){Width=size,Height=size,Source=new Microsoft.UI.Xaml.Media.Imaging.BitmapImage(new Uri("ms-appx:///brand.png"))};
    void Navigate(string label)=>sections[label].IsChecked=true;
    void Fit(double width){compact=width<716;rail.Width=compact?54:148;var v=compact?Visibility.Collapsed:Visibility.Visible;foreach(var t in railLabels)t.Visibility=v;brandLabel.Visibility=localLabel.Visibility=v;
        brandRow.HorizontalAlignment=statusRow.HorizontalAlignment=compact?HorizontalAlignment.Center:HorizontalAlignment.Left;brandRow.Margin=new(compact?0:8,0,0,0);statusRow.Margin=new(compact?0:12,0,0,0);
        foreach(var item in sections.Values){item.HorizontalContentAlignment=compact?HorizontalAlignment.Center:HorizontalAlignment.Left;item.Padding=new(compact?0:10,0,compact?0:7,0);}
        var gap=width<540?12:compact?18:26;column.Padding=new(gap,compact?2:6,gap,compact?10:16);header.Margin=new(0,0,0,compact?10:18);
        if(categoryTabs!=null&&compactPicker!=null){bool tabs=width>=690;categoryTabs.Visibility=tabs?Visibility.Visible:Visibility.Collapsed;compactPicker.Visibility=tabs?Visibility.Collapsed:Visibility.Visible;}
        SizeLeaf();}
    bool AboutPaper=>Opt.Welcomed&&current=="设置"&&settingsSection=="关于";
    bool OpenDesk=>Opt.Welcomed&&current=="听写"&&d.Phase is Phase.Idle or Phase.Listening or Phase.Arming or Phase.Finishing;
    void SizeLeaf(){var inset=root.ActualWidth>0&&root.ActualWidth<540?10:19;paper.Padding=OpenDesk||AboutPaper||!Opt.Welcomed?new(0):new(inset);}
    static TextBlock T(string s,double size=14,bool semibold=false)=>new(){Style=Skin("PFBody"),Text=s,FontSize=size,TextWrapping=TextWrapping.Wrap,FontWeight=semibold?Microsoft.UI.Text.FontWeights.SemiBold:Microsoft.UI.Text.FontWeights.Normal};
    static TextBlock Hint(string s){var t=T(s,13);t.Style=(Style)Application.Current.Resources["PFHint"];return t;}
    static void Name(DependencyObject c,string name)=>AutomationProperties.SetName(c,name);
    static Button B(string label,Action go,bool accent=false){var b=new Button{Content=label,Style=Skin(accent?"PFPrimaryButton":"PFCommand")};Name(b,label);b.Click+=(_,_)=>go();return b;}
    Button Act(string label,Func<Task> fn,bool accent=false)=>B(label,async()=>{try{await fn();}catch(Exception e){d.Note(e.Message);}},accent);
    static Button IconButton(string glyph,string name,Action go){var b=B(name,go);b.Content=FlowDrawing.Icon(glyph,17);b.Style=Skin("PFIconButton");b.MinWidth=34;b.Padding=new(6,3,6,3);ToolTipService.SetToolTip(b,name);return b;}
    static StackPanel Row(params UIElement[] items){var r=new StackPanel{Orientation=Orientation.Horizontal,Spacing=8,VerticalAlignment=VerticalAlignment.Center};foreach(var i in items)r.Children.Add(i);return r;}
    // Preserve the last (primary) action at the trailing edge, even in a narrow window.
    static Grid Sides(FrameworkElement leading,FrameworkElement trailing,double stackBelow=280){var grid=new Grid{ColumnSpacing=8,RowSpacing=0};grid.ColumnDefinitions.Add(new(){Width=new(1,GridUnitType.Star)});grid.ColumnDefinitions.Add(new(){Width=GridLength.Auto});grid.RowDefinitions.Add(new(){Height=GridLength.Auto});grid.RowDefinitions.Add(new(){Height=GridLength.Auto});Grid.SetColumn(trailing,1);grid.Children.Add(leading);grid.Children.Add(trailing);
        trailing.HorizontalAlignment=HorizontalAlignment.Right;
        grid.SizeChanged+=(_,e)=>{bool wrap=e.NewSize.Width<Math.Max(stackBelow,leading.MinWidth+trailing.DesiredSize.Width+12);grid.RowSpacing=wrap?4:0;Grid.SetRow(trailing,wrap?1:0);Grid.SetColumn(trailing,wrap?0:1);Grid.SetColumnSpan(leading,wrap?2:1);Grid.SetColumnSpan(trailing,wrap?2:1);};return grid;}
    void Add(params UIElement[] items){foreach(var i in items)page.Children.Add(i);}
    void Heading(string title,FrameworkElement? end=null){var text=T(title,26,true);text.FontWeight=Microsoft.UI.Text.FontWeights.Bold;text.VerticalAlignment=VerticalAlignment.Center;text.MinWidth=74;AutomationProperties.SetHeadingLevel(text,Microsoft.UI.Xaml.Automation.Peers.AutomationHeadingLevel.Level1);header.Content=end==null?text:Sides(text,end);}
    static void StartUri(string uri)=>Process.Start(new ProcessStartInfo(uri){UseShellExecute=true});
    internal bool OwnShortcutSurface=>TargetInput.GetForegroundWindow()==WindowNative.GetWindowHandle(this);
    internal bool ShortcutAvailable{get{
        if(composing||pendingConfirmation!=null||root.XamlRoot==null)return false;
        if(OwnShortcutSurface)return current=="听写"&&d.Phase!=Phase.Review&&!VisualTreeHelper.GetOpenPopupsForXamlRoot(root.XamlRoot).Any(p=>p.IsOpen&&p.Child is not ToolTip);
        return TargetInput.Foreground().Window!=0; // Do not start from our file picker or a desktop without a foreground target.
    }}
    public void ShowDesk(){Navigate(d.HistorySession?"历史":"听写");AppWindow.Show();}
    void Build(){if(rebuilding)return;rebuilding=true;try{++catalogGeneration;categoryTabs=null;compactPicker=null;ResetStudio();header.Content=insetHeader.Content=dock.Content=null;insetHeader.Margin=new(0);page.Children.Clear();scroll.ChangeView(null,0,null,true);shown=d.Phase;pageError=false;rail.Visibility=Opt.Welcomed?Visibility.Visible:Visibility.Collapsed;
        paper.Style=OpenDesk||AboutPaper||!Opt.Welcomed?null:Skin("PFLeaf");column.MaxWidth=Opt.Welcomed?852:506;column.VerticalAlignment=Opt.Welcomed?VerticalAlignment.Stretch:VerticalAlignment.Center;header.Visibility=Opt.Welcomed?Visibility.Visible:Visibility.Collapsed;paper.VerticalAlignment=(current=="设置"&&settingsSection=="模型"||current=="听写"&&d.Phase==Phase.Review&&!d.HistorySession)?VerticalAlignment.Top:VerticalAlignment.Stretch;SizeLeaf();dock.Margin=new(0,0,0,0);page.Spacing=12;
        var installed=d.Models.All.FirstOrDefault(m=>m.id==Opt.Model) is {} model&&d.Models.Present(model);localLabel.Text=installed?"本机听写":"模型未就绪";localDot.Text=installed?"●":"○";ToolTipService.SetToolTip(statusRow,localLabel.Text);Name(statusRow,localLabel.Text);
        if(!Opt.Welcomed)Welcome();else switch(current){case "历史":History();break;case "词库":Lexicon();break;case "设置":Preferences();break;default:Studio();break;}
        if(dock.Content!=null)dock.Margin=new(0,10,0,0);UpdateFeedback();}catch(Exception e){pageError=true;feedback.Text="此页未能打开："+e.Message;feedback.Visibility=Visibility.Visible;}finally{rebuilding=false;}}
    void UpdateFeedback(){if(pageError)return;var text=d.Notice;feedback.Text=text;feedback.Visibility=text.Length>0?Visibility.Visible:Visibility.Collapsed;}
    public void Refresh(){if(!loaded||rebuilding)return;if(Opt.Welcomed&&(current is "听写" or "历史")&&shown!=d.Phase){Build();return;}UpdateFeedback();if(Opt.Welcomed&&(current=="听写"||current=="历史"&&d.HistorySession))UpdateStudio();}
    void Welcome(){
        // A compact first-use sheet, not an empty workspace-sized form. No device is opened here.
        var title=T("欢迎使用如流",22,true);AutomationProperties.SetHeadingLevel(title,Microsoft.UI.Xaml.Automation.Peers.AutomationHeadingLevel.Level1);
        var intro=Row(BrandTile(48),Column(title,Hint("离线听写 · 本地存储")));intro.Spacing=12;Add(intro);
        var chord=DesktopHost.Label(Opt.Mods,Opt.Key,Opt.Side);var panel=Column(Row(FlowDrawing.Icon(FlowDrawing.Keys,20,"Accent"),T(chord,22,true)),Hint(Opt.HoldReview?"按住说话，松开审阅。":"短按开始，再按结束。"),Rule());panel.Spacing=12;
        panel.Children.Add(SwitchRow("保留文字",Opt.KeepText,b=>Opt.KeepText=b));panel.Children.Add(SwitchRow("保留录音",Opt.KeepAudio,b=>Opt.KeepAudio=b));Add(new Border{Style=Skin("PFLeaf"),Padding=new(18),Child=panel});
        var enter=B("进入听写",()=>{Opt.Welcomed=true;d.Store.SaveOptions();SizeWindow(false);Build();},true);enter.MinWidth=100;
        dock.Content=Sides(B("麦克风权限",()=>StartUri("ms-settings:privacy-microphone")),enter,185);}
    void Copy(string text){try{if(text.Length!=0){Forms.Clipboard.SetText(text);d.Note("已复制");}}catch(Exception e){d.Note("未能复制："+e.Message);}}
    static ComboBox Combo(string label,string[] values,string selected){var c=new ComboBox{Header=label,MinWidth=130};foreach(var x in values)c.Items.Add(x);c.SelectedItem=selected;Name(c,label);return c;}
    void Toggle(string label,bool currentValue,Action<bool> set)=>Add(SwitchRow(label,currentValue,set));
    FrameworkElement SwitchRow(string label,bool currentValue,Action<bool> set){var t=new ToggleSwitch{Style=Skin("PFLever"),IsOn=currentValue,OnContent="",OffContent="",MinWidth=48,HorizontalAlignment=HorizontalAlignment.Right};Name(t,label);var text=T(label);text.VerticalAlignment=VerticalAlignment.Center;t.Toggled+=(_,_)=>{try{set(t.IsOn);d.Store.SaveOptions();}catch(Exception e){d.Note(e.Message);}};return Sides(text,t);}
    // Compact command surface; the flyout retains native selection and keyboard navigation.
    Button Choice(string label,string[] choices,string value,Action<string> select){
        var caption=T(value,13,true);var button=B(label,()=>{});button.Content=Row(caption,FlowDrawing.Icon("\uE70D",12));
        var menu=new MenuFlyout();foreach(var v in choices){var item=new RadioMenuFlyoutItem{Text=v,GroupName="Options"+label,IsChecked=v==value};
            item.RegisterPropertyChangedCallback(RadioMenuFlyoutItem.IsCheckedProperty,(_,_)=>{if(!item.IsChecked||caption.Text==v)return;try{select(v);caption.Text=v;}catch(Exception e){d.Note(e.Message);}});menu.Items.Add(item);}
        button.Flyout=menu;ToolTipService.SetToolTip(button,label);return button;
    }
    void Pick(string label,string[] choices,string value,Action<string> set)=>Add(Sides(T(label),Choice(label,choices,value,v=>{set(v);d.Store.SaveOptions();})));
    void Preferences(){void Select(string cat){if(cat==settingsSection)return;settingsSection=cat;Build();}
        categoryTabs=Segments("设置类别",SettingsSections,settingsSection,Select);var pick=Choice("设置类别",SettingsSections,settingsSection,Select);compactPicker=pick;
        var chooser=new Grid();chooser.Children.Add(categoryTabs);chooser.Children.Add(pick);Fit(root.ActualWidth);Heading("设置",chooser);
        switch(settingsSection){case "模型":ModelPage();break;case "悬浮窗":AppearancePage();break;case "权限与记录":Privacy();break;case "关于":About();break;default:Settings();break;}}
}
