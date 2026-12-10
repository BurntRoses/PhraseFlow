using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Input;
using Windows.System;
using Windows.UI.Text;
using System.Text.Json.Nodes;
using Forms=System.Windows.Forms;

namespace PhraseFlow;
internal sealed partial class Workspace {
    ScrollViewer? liveScroll;TextBox? editor; Func<string>? readDraft; TextBlock? live, clock, delta, historyLevel; Button? undo,confirm;
    StackPanel? alternatives,comparison; Microsoft.UI.Dispatching.DispatcherQueueTimer? diffTimer; bool showDiff,composing; string? compared; readonly List<CheckBox> candidates=[]; ToggleButton? compareToggle; MenuFlyoutSubItem? formatMenu; string choiceKey=""; bool syncing,editingText;
    void ResetStudio(){d.EndManualEdit();editor=null;readDraft=null;liveScroll=null;live=clock=delta=historyLevel=null;amplitudes=null;undo=confirm=null;compareToggle=null;formatMenu=null;diffTimer?.Stop();diffTimer=null;comparison=null;compared=null;composing=false;alternatives=null;candidates.Clear();choiceKey="";}
    void Studio(){
        Heading("听写");var ph=d.Phase;
        if(d.HistorySession){Heading("听写",B("返回历史",()=>Navigate("历史")));return;}
        if(ph==Phase.Review){Review();return;}
        if(ph==Phase.Idle){DeskIdle();return;}
        if(ph is Phase.Listening or Phase.Finishing or Phase.Arming){DeskCapture(ph);return;}
        var state=ph switch{Phase.Listening=>"正在听写",Phase.Arming=>"准备听写",Phase.Finishing=>"正在校对",Phase.Replaying=>"增强识别",Phase.Saving=>"正在保存",_=>"最近定稿"};
        clock=Hint("");Add(Sides(T(state,16,true),clock));live=T(d.Text,19);live.IsTextSelectionEnabled=true;Add(live);
        if(ph==Phase.Result){Heading("听写",B("开始听写",()=>d.Begin(),true));Add(Row(IconButton("\uE8C8","复制定稿",()=>Copy(d.Text)),B("修改",d.EditResult)));}
        else if(ph is Phase.Replaying or Phase.Arming)dock.Content=Sides(new Grid(),B("取消",d.Cancel));UpdateStudio();
    }
    void ImportWave(){using var f=new Forms.OpenFileDialog{Filter="16 kHz 单声道 PCM WAV|*.wav"};if(f.ShowDialog()==Forms.DialogResult.OK)d.Begin(wave:f.FileName);}
    internal async void RequestDiscard(){ShowDesk();Activate();await Discard();}
    async Task Discard(){if(composing)return;bool history=d.HistorySession;
        if(history&&!d.HasTextChanges&&d.Mark.Length==0){d.Cancel();return;}
        if(await Confirm(history?"放弃修改？":"放弃这次听写？",history?"原定稿会保留。":"本段不会保存或输入。","放弃",history?"继续修改":"继续审阅"))d.Cancel();}
    void Review(bool history=false){
        confirm=Act(d.CanReplace?"确认替换":d.CanDeliver?"确认并输入":d.EditingHistory?"保存修改":"确认定稿",AcceptEditor,true);
        var commit=Row(Act("取消",Discard),confirm);if(!history){var title=T(d.EditingHistory?"修改定稿":"待审阅",15,true);title.VerticalAlignment=VerticalAlignment.Center;insetHeader.Content=Sides(title,commit,225);insetHeader.Margin=new(0,0,0,12);}
        // WinUI's native text buffer can surface CR instead of LF. Match the saved draft's newline convention.
        string newline=System.Text.RegularExpressions.Regex.Match(d.Text,@"\r\n|\r|\n").Value;if(newline.Length==0)newline="\n";
        string EditorText()=>editor!.Text.ReplaceLineEndings(newline);
        readDraft=EditorText;
        editor=new TextBox{Style=Skin("PFEditor"),Text=d.Text,TextAlignment=TextAlignment.Left,AcceptsReturn=true,MinHeight=history?114:108,MaxHeight=history?114:250,TextWrapping=TextWrapping.Wrap,FontSize=16,FontWeight=Microsoft.UI.Text.FontWeights.Medium,CornerRadius=new(8),Padding=new(7,5,7,5),HorizontalAlignment=HorizontalAlignment.Stretch};
        FitEditor();Name(editor,"审阅定稿");Add(editor);var input=editor;
        void ReadEditor(){if(syncing||rebuilding||composing||editor!=input)return;editingText=true;try{d.Edit(EditorText());}finally{editingText=false;}}
        input.TextCompositionStarted+=(_,_)=>{if(editor==input){composing=true;confirm!.IsEnabled=false;}};
        input.TextCompositionEnded+=(_,_)=>{if(editor==input){composing=false;ReadEditor();UpdateStudio();}};
        input.TextChanging+=(_,_)=>ReadEditor();input.LostFocus+=(_,_)=>{if(editor==input)d.EndManualEdit();};
        // Scoped to this editor: ordinary Enter inserts a line; it never confirms or sends a chat message.
        foreach(var (key,mods) in new[]{(VirtualKey.Enter,VirtualKeyModifiers.Control),(VirtualKey.S,VirtualKeyModifiers.Control),(VirtualKey.Escape,VirtualKeyModifiers.None)}){
            var shortcut=new KeyboardAccelerator{Key=key,Modifiers=mods,ScopeOwner=input};input.KeyboardAccelerators.Add(shortcut);
            shortcut.Invoked+=async(_,e)=>{if(composing||editor!=input||pendingConfirmation!=null||d.Phase!=Phase.Review)return;e.Handled=true;try{if(key==VirtualKey.Escape)await Discard();else await AcceptEditor();}catch(Exception ex){d.Note(ex.Message);}};
        }
        ToolTipService.SetToolTip(confirm,"Ctrl + Enter / Ctrl + S");alternatives=new(){Spacing=4};var menu=new MenuFlyout();
        if(d.CanFormat){var format=formatMenu=new MenuFlyoutSubItem{Text="整理方式"};for(int i=0;i<Levels.Length;i++){var level=Levels[i];var item=new ToggleMenuFlyoutItem{Text=LevelNames[i],Tag=level,IsChecked=level==d.ReviewLevel};item.Click+=(_,_)=>d.Format(level);format.Items.Add(item);}menu.Items.Add(format);}
        if(d.CanReplay)menu.Items.Add(Command("增强识别",d.Replay));
        showDiff=history;
        if(history){
            var toggle=compareToggle=new ToggleButton{Style=(Style)Application.Current.Resources["PFCompareToggle"],MinWidth=36,MinHeight=34,IsChecked=true};
            Name(toggle,"删改对照");ToolTipService.SetToolTip(toggle,"删改对照");toggle.Checked+=(_,_)=>{showDiff=true;UpdateComparison();};toggle.Unchecked+=(_,_)=>{showDiff=false;UpdateComparison();};
            commit.Children.Insert(0,toggle);
        }else{var trace=new ToggleMenuFlyoutItem{Text="删改对照",IsChecked=showDiff};trace.Click+=(_,_)=>{showDiff=trace.IsChecked;UpdateComparison();};menu.Items.Add(trace);}
        void InvokeUndo(){int caret=input.SelectionStart;d.Undo();input.Focus(FocusState.Programmatic);input.Select(Math.Min(caret,input.Text.Length),0);}
        undo=Quiet("\uE7A7","撤销上次校订",InvokeUndo);
        var copy=Quiet("\uE8C8","复制定稿",()=>Copy(input.Text));var more=More("更多审阅操作",menu);
        var tools=Row(copy,more);if(history){var revert=Command("撤销上次校订",()=>{InvokeUndo();return Task.CompletedTask;},"\uE7A7");menu.Items.Insert(0,revert);menu.Opening+=(_,_)=>revert.IsEnabled=d.CanUndo;}
        else tools.Children.Insert(0,undo);tools.Spacing=2;
        delta=T("",13);delta.LineHeight=21;delta.IsTextSelectionEnabled=true;var ink=delta;delta.ActualThemeChanged+=(_,_)=>{if(delta==ink){compared=null;UpdateComparison();}};comparison=new(){Spacing=8,Visibility=Visibility.Collapsed};Name(comparison,"删改对照");var legend=Hint("删改对照");legend.FontSize=11;legend.FontWeight=Microsoft.UI.Text.FontWeights.SemiBold;comparison.Children.Add(Rule());comparison.Children.Add(legend);comparison.Children.Add(new ScrollViewer{Content=delta,MaxHeight=86,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled,HorizontalContentAlignment=HorizontalAlignment.Stretch});
        if(history)dock.Content=Footer(tools,commit,268);else{dock.Content=Footer(tools,new Grid());}Add(comparison,alternatives);
        diffTimer=DispatcherQueue.CreateTimer();diffTimer.Interval=TimeSpan.FromMilliseconds(150);diffTimer.IsRepeating=false;diffTimer.Tick+=(_,_)=>UpdateComparison();UpdateStudio();
    }
    async Task AcceptEditor(){if(composing||pendingConfirmation!=null||d.Phase!=Phase.Review||editor==null)return;var text=readDraft!();bool history=d.HistorySession;d.Edit(text);await d.Accept(true);
        if(history&&d.Phase==Phase.Idle&&historyFilter.Length>0&&!text.Contains(historyFilter,StringComparison.CurrentCultureIgnoreCase)){historyFilter="";Build();}}
    void UpdateComparison(){if(comparison==null||delta==null)return;bool visible=showDiff&&d.HasTextChanges;comparison.Visibility=visible?Visibility.Visible:Visibility.Collapsed;
        if(!visible||compared==d.Text)return;bool color=!new Windows.UI.ViewManagement.AccessibilitySettings().HighContrast;
        var palette=(ResourceDictionary)Application.Current.Resources.ThemeDictionaries[root.ActualTheme==ElementTheme.Dark?"Default":"Light"];
        delta.Inlines.Clear();var pieces=d.Diff().OfType<JsonObject>().ToArray();for(int i=0;i<pieces.Length;i++){
            var r=pieces[i];int kind=r["kind"]!.GetValue<int>();string text=r["text"]!.ToString();
            if(kind==0)text=DiffContext(text,i>0,i+1<pieces.Length);
            var run=new Run{Text=text};if(kind!=0){run.TextDecorations=kind<0?TextDecorations.Strikethrough:TextDecorations.Underline;if(color)run.Foreground=(Microsoft.UI.Xaml.Media.Brush)palette[kind<0?"PFRemovedInk":"PFAddedInk"];}delta.Inlines.Add(run);}compared=d.Text;}
    // Short revisions read as sentences. In long unchanged spans, keep context beside the edits,
    // expanding the cutoff to a whole grapheme and a whole Latin word/identifier.
    internal static string DiffContext(string text,bool head,bool tail){
        var starts=System.Globalization.StringInfo.ParseCombiningCharacters(text);int n=starts.Length;
        if(n<=96||(!head&&!tail))return text;
        bool Word(int i){var u=System.Text.Rune.GetRuneAt(text,starts[i]);int c=u.Value;return c is '\'' or '-' or '_' || ((c<0x530||c is >=0x1e00 and <=0x1eff||c is >=0xff10 and <=0xff5a)&&System.Text.Rune.IsLetterOrDigit(u));}
        int l=head?24:0,r=tail?n-24:n;while(l>0&&l<n&&Word(l-1)&&Word(l))l++;while(r>0&&r<n&&Word(r-1)&&Word(r))r--;
        if(l>=r)return text;
        return (head?text[..starts[l]].TrimEnd()+" ":"")+"…"+(tail?" "+text[starts[r]..].TrimStart():"");}
    void FitEditor(){if(editor==null)return;bool tight=root.ActualHeight is >0 and <446;
        if(d.HistorySession){double height=tight?Math.Clamp((root.ActualHeight-290)*.75,54,80):114;editor.MinHeight=height;editor.MaxHeight=height;page.Spacing=tight?6:12;}
        else{editor.MinHeight=tight?58:76;editor.MaxHeight=tight?110:180;}}
    void UpdateStudio(){if(live!=null&&live.Text!=d.Text){live.Text=d.Text;if(liveScroll is {} viewer)DispatcherQueue.TryEnqueue(()=>{if(liveScroll==viewer)viewer.ChangeView(null,viewer.ScrollableHeight,null,true);});}if(clock!=null)clock.Text=d.Phase is Phase.Listening or Phase.Result?TimeSpan.FromSeconds(d.Seconds).ToString(@"m\:ss"):"";WaveReading();
        if(editor==null||d.Phase!=Phase.Review)return;
        if(!composing&&editor.Text.ReplaceLineEndings("\n")!=d.Text.ReplaceLineEndings("\n")){syncing=true;try{editor.Text=d.Text;}finally{syncing=false;}}
        if(confirm!=null){confirm.IsEnabled=!composing&&!string.IsNullOrWhiteSpace(d.Text);string label=d.CanReplace?"确认替换":d.CanDeliver?"确认并输入":d.EditingHistory?"保存修改":"确认定稿";confirm.Content=label;Name(confirm,label);}if(undo!=null)undo.IsEnabled=d.CanUndo;
        if(historyLevel!=null){int mode=Array.IndexOf(Levels,d.ReviewLevel);historyLevel.Text=mode>=0?LevelNames[mode]:d.ReviewLevel;}
        if(formatMenu!=null)foreach(var item in formatMenu.Items.OfType<ToggleMenuFlyoutItem>())item.IsChecked=Equals(item.Tag,d.ReviewLevel);
        if(compareToggle!=null)compareToggle.Visibility=d.HasTextChanges?Visibility.Visible:Visibility.Collapsed;
        if(showDiff){if(editingText){diffTimer?.Stop();diffTimer?.Start();}else UpdateComparison();}var key=d.Choices.ToJsonString();if(key==choiceKey||alternatives==null)return;choiceKey=key;candidates.Clear();alternatives.Children.Clear();alternatives.Visibility=d.Choices.Count==0?Visibility.Collapsed:Visibility.Visible;
        if(d.Choices.Count==0)return;alternatives.Children.Add(T("可选写法",14,true));foreach(var c in d.Choices.OfType<JsonObject>()){var chk=new CheckBox{Content=$"{c["left"]}〔{c["heard"]} → {c["word"]}〕{c["right"]}",Tag=c};alternatives.Children.Add(chk);candidates.Add(chk);}var use=Act("采用",()=>{d.Choose(candidates.Where(x=>x.IsChecked==true).Select(x=>(JsonNode)x.Tag).ToArray());return Task.CompletedTask;});use.HorizontalAlignment=HorizontalAlignment.Right;alternatives.Children.Add(use);
    }
}
