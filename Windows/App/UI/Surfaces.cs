using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;

namespace PhraseFlow;
internal sealed partial class Workspace {
    static StackPanel Column(params UIElement[] children){var p=new StackPanel{Spacing=5,VerticalAlignment=VerticalAlignment.Center};foreach(var c in children)p.Children.Add(c);return p;}
    static Border Rule()=>new(){Height=1,Style=Skin("PFRule")};
    static FrameworkElement Footer(FrameworkElement leading,FrameworkElement trailing,double threshold=280){var p=Column(Rule(),Sides(leading,trailing,threshold));p.Spacing=10;return p;}
    static Border Segments(string name,IEnumerable<string> labels,string selected,Action<string> select){var grid=new Grid{ColumnSpacing=1};string group="Tabs"+name;
        foreach(var label in labels){int i=grid.ColumnDefinitions.Count;grid.ColumnDefinitions.Add(new(){Width=new(80)});var b=new RadioButton{MinHeight=25,Padding=new(3,0,3,0),Style=Skin("PFSegment"),GroupName=group,Content=label,IsChecked=label==selected};Name(b,label);Grid.SetColumn(b,i);grid.Children.Add(b);b.Checked+=(_,_)=>select(label);}
        var wrap=new Border{Child=grid,Style=Skin("PFTabs"),Padding=new(2),HorizontalAlignment=HorizontalAlignment.Left};Name(wrap,name);return wrap;}
    static FrameworkElement EmptyLeaf(string glyph,string text){var ink=FlowDrawing.Icon(glyph,32);ink.HorizontalAlignment=HorizontalAlignment.Center;var msg=Hint(text);msg.HorizontalAlignment=HorizontalAlignment.Center;var p=Column(ink,msg);p.Spacing=12;p.Margin=new(0,52,0,32);return p;}
    static FrameworkElement TextWithIcon(string icon,string label){var text=T(label,13,true);text.Style=Skin("PFActionLabel");var stack=Row(FlowDrawing.Icon(icon,16,"Primary"),text);stack.Spacing=7;return stack;}
    // Original WaveMark proportions, shared by the still signature and the real input meter.
    static readonly double[] envelope=[.21,.32,.61,.82,1,.76,.53,.36,.21];
    Rectangle[]? amplitudes;double lastLevelTime=-1;readonly double[] meterTrail=new double[9];
    FrameworkElement DeskMark(bool listening){
        if(!Opt.Look.Wave)return FlowDrawing.Icon(FlowDrawing.Mic,31,"Accent");
        var row=Row();row.Spacing=2.5;row.HorizontalAlignment=HorizontalAlignment.Center;
        var bars=envelope.Select(v=>new Rectangle{Width=4.5,Height=listening?2:42*v*.78,RadiusX=2.25,RadiusY=2.25,Style=Skin("PFAmplitude"),VerticalAlignment=VerticalAlignment.Center}).ToArray();
        foreach(var bar in bars)row.Children.Add(bar);
        if(listening){amplitudes=bars;lastLevelTime=-1;Array.Clear(meterTrail);}
        var box=new Grid{Width=68,Height=48,VerticalAlignment=VerticalAlignment.Center,IsHitTestVisible=false};box.Children.Add(row);Name(box,listening?"实时音量":"听写声纹");
        AutomationProperties.SetAccessibilityView(box,Microsoft.UI.Xaml.Automation.Peers.AccessibilityView.Raw);return box;
    }
    void WaveReading(){if(amplitudes==null||d.Phase!=Phase.Listening||d.Seconds==lastLevelTime)return;lastLevelTime=d.Seconds;
        Array.Copy(meterTrail,1,meterTrail,0,meterTrail.Length-1);meterTrail[^1]=Math.Clamp(d.Meter*1.4,0,1);
        for(int i=0;i<amplitudes.Length;i++)amplitudes[i].Height=Math.Max(2,42*envelope[i]*(.09+.91*meterTrail[i]));}
    void Glazes(Appearance appearance){var colors=Capsule.Palettes;var tray=Row();tray.Spacing=3;var swatches=new List<(string key,RadioButton button,Grid grid,Viewbox check)>();
        var system=new Windows.UI.ViewManagement.AccessibilitySettings();void Paint(){foreach(var (key,button,grid,check) in swatches){bool chosen=key==appearance.Palette;var inks=colors[key];var palette=root.ActualTheme==ElementTheme.Dark?inks.night:inks.day;
            Windows.UI.Color Pigment(int ix){uint rgb=palette[ix];return Windows.UI.Color.FromArgb(255,(byte)(rgb>>16),(byte)(rgb>>8),(byte)rgb);}
            if(system.HighContrast)grid.Background=null;else{var glaze=new LinearGradientBrush{StartPoint=new(0,0),EndPoint=new(.76,1)};glaze.GradientStops.Add(new(){Color=Pigment(3),Offset=0});glaze.GradientStops.Add(new(){Color=Pigment(1),Offset=.46});glaze.GradientStops.Add(new(){Color=Pigment(0),Offset=1});grid.Background=glaze;}check.Visibility=chosen?Visibility.Visible:Visibility.Collapsed;FlowDrawing.Tone(check,system.HighContrast?"Active":root.ActualTheme==ElementTheme.Dark||key=="墨夜"?"SwatchLight":"SwatchDark");}}
        foreach(var key in colors.Keys){var check=FlowDrawing.Icon(FlowDrawing.Tick,15);var pigment=new Grid{CornerRadius=new(10),Width=21,Height=21};pigment.Children.Add(check);var b=new RadioButton{GroupName="CapsuleGlazes",IsChecked=key==appearance.Palette,Style=Skin("PFSegment"),Content=pigment,Padding=new(4),HorizontalContentAlignment=HorizontalAlignment.Center};Name(b,key);ToolTipService.SetToolTip(b,key);swatches.Add((key,b,pigment,check));tray.Children.Add(b);b.Checked+=(_,_)=>{appearance.Palette=key;d.Store.SaveOptions();d.ChangedLook();Paint();};}
        Paint();tray.ActualThemeChanged+=(_,_)=>Paint();var strip=new Border{Style=Skin("PFTabs"),Child=tray,Padding=new(3)};Name(strip,"釉色");Add(Sides(T("釉色"),strip));}
    void DeskIdle()=>DictateCard(Phase.Idle);
    void DeskCapture(Phase phase)=>DictateCard(phase);
    void DictateCard(Phase phase){
        bool idle=phase==Phase.Idle,listening=phase==Phase.Listening;
        var recent=d.Store.Data.History.FirstOrDefault(r=>r.Text!=null);
        string state=phase switch{Phase.Arming=>"准备听写",Phase.Listening=>"正在听写",Phase.Finishing=>"正在校对",_=>recent==null?"第一次听写":"开始听写"};
        var title=T(state,13,true);title.Style=Skin("PFAccentText");
        var chord=DesktopHost.Label(Opt.Mods,Opt.Key,Opt.Side);var keys=T(chord.Replace(" + "," + "),30,true);keys.FontFamily=new("Segoe UI Variable Display, Noto Sans SC, Microsoft YaHei UI");Name(keys,chord);
        var caption=listening?(clock=Hint(Duration(d.Seconds))):Hint(idle?(Opt.HoldReview?"按住说话，松开审阅。":"短按开始，再按结束。"):phase==Phase.Arming?"正在准备…":"正在整理文字…");
        var trigger=Column(title,keys,caption);trigger.Spacing=4;
        var stage=new Grid{ColumnSpacing=12};stage.ColumnDefinitions.Add(new(){Width=new(1,GridUnitType.Star)});stage.ColumnDefinitions.Add(new(){Width=GridLength.Auto});stage.Children.Add(trigger);
        var mark=DeskMark(listening);Grid.SetColumn(mark,1);stage.Children.Add(mark);mark.Margin=new(0,0,6,0);
        stage.SizeChanged+=(_,e)=>{bool fits=e.NewSize.Width>=365;mark.Visibility=fits?Visibility.Visible:Visibility.Collapsed;keys.FontSize=e.NewSize.Width<365?25:30;};
        var line=new Grid{ColumnSpacing=8,MinHeight=30};line.ColumnDefinitions.Add(new(){Width=GridLength.Auto});line.ColumnDefinitions.Add(new(){Width=new(1,GridUnitType.Star)});
        var quote=FlowDrawing.Icon(FlowDrawing.Quote,14,"Accent");quote.VerticalAlignment=VerticalAlignment.Top;quote.Margin=new(0,4,0,0);line.Children.Add(quote);
        var words=idle?Hint("等待听写"):(live=T(d.Text,16));words.VerticalAlignment=VerticalAlignment.Top;
        FrameworkElement output=words;if(!idle){words.IsTextSelectionEnabled=true;Name(words,"实时听写");output=liveScroll=new ScrollViewer{Content=words,MaxHeight=58,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled,HorizontalContentAlignment=HorizontalAlignment.Stretch,VerticalScrollBarVisibility=ScrollBarVisibility.Auto};}
        Grid.SetColumn(output,1);line.Children.Add(output);
        var action=B(listening?"结束听写":phase==Phase.Arming?"取消":phase==Phase.Finishing?"正在校对":"在此试说",()=>{if(listening)d.Stop();else if(phase==Phase.Arming)d.Cancel();else d.Begin();},true);
        if(idle||listening){action.Content=TextWithIcon(listening?"\uE71A":FlowDrawing.Mic,listening?"结束听写":"在此试说");}
        action.IsEnabled=phase!=Phase.Finishing;action.MinWidth=96;
        int n=Array.IndexOf(Levels,Opt.Level);var format=Choice("默认整理方式",LevelNames,n>=0?LevelNames[n]:Opt.Level,value=>{Opt.Level=Levels[Array.IndexOf(LevelNames,value)];d.Store.SaveOptions();});format.Style=Skin("PFPicker");format.IsEnabled=idle;
        var modeLabel=Hint("整理方式");var mode=Row(modeLabel,format);var controls=Sides(action,mode,196);
        controls.SizeChanged+=(_,e)=>modeLabel.Visibility=e.NewSize.Width>=345?Visibility.Visible:Visibility.Collapsed;
        var layout=Column(stage,line,controls);layout.Spacing=13;
        var hero=new Border{Style=Skin("PFHero"),Padding=new(19,15,19,16),Child=layout};Name(hero,"听写台");
        void Tight(){bool tight=root.ActualHeight<455||hero.ActualWidth is >0 and <402;hero.Padding=tight?new(14,10,14,11):new(19,15,19,16);layout.Spacing=tight?7:13;line.MinHeight=tight?21:30;}
        SizeChangedEventHandler resized=(_,_)=>Tight();hero.Loaded+=(_,_)=>{root.SizeChanged+=resized;Tight();};hero.Unloaded+=(_,_)=>root.SizeChanged-=resized;Add(hero);
        if(listening){var drop=Act("放弃…",Discard);Add(Sides(new Grid(),drop));}
        if(idle)RecentPaper(recent);UpdateStudio();
    }
    void RecentPaper(Take? last){
        var import=IconButton(FlowDrawing.SoundFile,"导入录音…",ImportWave);ToolTipService.SetToolTip(import,"从录音听写 · 16 kHz 单声道 WAV");
        var tools=Row();tools.Spacing=2;
        if(last?.Text is {} saved){tools.Children.Add(Quiet("\uE8C8","复制最近定稿",()=>Copy(saved)));tools.Children.Add(Quiet("\uE76C","在历史中查看最近定稿",()=>{selectedTake=last.Id;historyFilter="";Navigate("历史");}));}
        // A file is another input source, not a second primary action or a large promotional tile.
        import.Content=Row(FlowDrawing.Icon(FlowDrawing.SoundFile,15),T("导入录音",13));tools.Children.Insert(0,import);
        var title=T("最近定稿",14,true);title.VerticalAlignment=VerticalAlignment.Center;
        var preview=last?.Text is {} text?T(text,15):Hint("暂无定稿");preview.IsTextSelectionEnabled=last!=null;preview.TextTrimming=TextTrimming.CharacterEllipsis;preview.MaxLines=4;
        var body=new Grid{MinHeight=38};preview.HorizontalAlignment=last==null?HorizontalAlignment.Center:HorizontalAlignment.Left;preview.VerticalAlignment=VerticalAlignment.Center;body.Children.Add(preview);
        var content=Column(Sides(title,tools,236),body);content.Spacing=4;Add(new Border{Style=Skin("PFLeaf"),Padding=new(14,8,14,10),Child=content});}
}
