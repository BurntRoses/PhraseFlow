using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Automation.Provider;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using System.Runtime.InteropServices.WindowsRuntime;
using Windows.Graphics.Imaging;

namespace PhraseFlow;
// Explicit opt-in; isolated Store, file input only, no tray/hotkey registration or playback.
internal sealed partial class Workspace {
    [System.Runtime.InteropServices.DllImport("user32")] static extern bool SetForegroundWindow(nint window);
    async Task CapturePage(string name){
        // Render this application's tree only. Use the page's own canvas color behind the DWM title strip.
        var bmp=new Microsoft.UI.Xaml.Media.Imaging.RenderTargetBitmap();var original=root.Background;
        try{root.Background=shell.Background;await bmp.RenderAsync(root);}finally{root.Background=original;}
        var pixels=await bmp.GetPixelsAsync();using var fs=File.Create(Path.Combine(d.Store.Root,name+".png"));using var stream=fs.AsRandomAccessStream();
        var enc=await BitmapEncoder.CreateAsync(BitmapEncoder.PngEncoderId,stream);enc.SetPixelData(BitmapPixelFormat.Bgra8,BitmapAlphaMode.Premultiplied,(uint)bmp.PixelWidth,(uint)bmp.PixelHeight,96,96,pixels.ToArray());await enc.FlushAsync();
    }
    static T? Child<T>(DependencyObject node,Func<T,bool> test) where T:DependencyObject {
        if(node is T match&&test(match))return match;
        for(int i=0;i<VisualTreeHelper.GetChildrenCount(node);i++){var result=Child(VisualTreeHelper.GetChild(node,i),test);if(result!=null)return result;}return null;
    }
    Button Control(string name)=>Child<Button>(root,c=>AutomationProperties.GetName(c)==name)??throw new Exception("missing button: "+name);
    async Task ClickNamed(string name){await Until(()=>Child<Button>(root,c=>AutomationProperties.GetName(c)==name) is {IsEnabled:true,IsLoaded:true},name+" ready");InvokeControl(Control(name));}
    static void InvokeControl(Button b){if(!b.IsEnabled)throw new Exception("disabled: "+AutomationProperties.GetName(b));((IInvokeProvider)new ButtonAutomationPeer(b).GetPattern(PatternInterface.Invoke)).Invoke();}
    static async Task Until(Func<bool> predicate,string label,int ms=12000){var clock=System.Diagnostics.Stopwatch.StartNew();while(!predicate()){if(clock.ElapsedMilliseconds>=ms)throw new TimeoutException(label);await Task.Delay(50);}}
    // Invoke the WPF control peer in this isolated application; never send keys or mouse messages to the desktop.
    static System.Windows.Controls.Button? CapsuleControl(Capsule capsule,string name){
        var root=(System.Windows.FrameworkElement)capsule.Content;
        System.Windows.Controls.Button? Find(System.Windows.DependencyObject node){
            if(node is System.Windows.Controls.Button b&&System.Windows.Automation.AutomationProperties.GetName(b)==name)return b;
            for(int i=0;i<System.Windows.Media.VisualTreeHelper.GetChildrenCount(node);i++)if(Find(System.Windows.Media.VisualTreeHelper.GetChild(node,i)) is {} hit)return hit;
            return null;
        }
        return Find(root);
    }
    static void ClickCapsule(Capsule capsule,string name){
        var button=CapsuleControl(capsule,name)??throw new InvalidOperationException("missing capsule button: "+name);
        var peer=new System.Windows.Automation.Peers.ButtonAutomationPeer(button);
        ((System.Windows.Automation.Provider.IInvokeProvider)peer.GetPattern(System.Windows.Automation.Peers.PatternInterface.Invoke)).Invoke();
    }
    void CheckCapsuleGrip(Capsule capsule,nint deskHwnd,Action<bool,string> check){
        // Route gestures only to this test window's own WPF thumb. Never move the desktop pointer.
        T? Part<T>(System.Windows.DependencyObject node) where T:System.Windows.DependencyObject {
            if(node is T match)return match;
            for(int i=0;i<System.Windows.Media.VisualTreeHelper.GetChildrenCount(node);i++)
                if(Part<T>(System.Windows.Media.VisualTreeHelper.GetChild(node,i)) is {} child)return child;
            return null;
        }
        var thumb=Part<System.Windows.Controls.Primitives.Thumb>((System.Windows.DependencyObject)capsule.Content)!;
        var mark=Part<System.Windows.Controls.Border>(thumb)!;
        // An odd number of DIPs may round by half a physical pixel on a fractional-DPI monitor.
        var dpi=System.Windows.Media.VisualTreeHelper.GetDpi(thumb);
        check(mark.Width==26&&mark.Height==3&&thumb.Height==13&&!thumb.Focusable&&Math.Abs(mark.ActualWidth-26)*dpi.DpiScaleX<=1&&Math.Abs(mark.ActualHeight-3)*dpi.DpiScaleY<=1&&Math.Abs(thumb.ActualHeight-13)*dpi.DpiScaleY<=1,"the capsule grip separates a 26 by 3 mark from a non-focusing drag strip");
        var original=capsule.PointToScreen(new(0,0));var root=d.Store.Root;
        void Start()=>thumb.RaiseEvent(new System.Windows.Controls.Primitives.DragStartedEventArgs(32,6));
        void Shift(int x,int y)=>thumb.RaiseEvent(new System.Windows.Controls.Primitives.DragDeltaEventArgs(x,y));
        void End(bool cancel)=>thumb.RaiseEvent(new System.Windows.Controls.Primitives.DragCompletedEventArgs(0,0,cancel));
        Start();Shift(28,-24);var moving=capsule.PointToScreen(new(0,0));
        check((moving-original).Length>8&&new Store(root).Options.Look.Anchors.Count==0&&TargetInput.GetForegroundWindow()==deskHwnd,"drag moves the capsule only and does not write settings mid-gesture");
        End(true);check((capsule.PointToScreen(new(0,0))-original).Length<=2&&Opt.Look.Anchors.Count==0,"cancelling a drag returns to the former position");
        Start();Shift(-28,-22);End(false);var placed=capsule.PointToScreen(new(0,0));capsule.Refresh();
        var anchors=new Store(root).Options.Look.Anchors;
        check(anchors.Count==1&&anchors.Single().Value is { X:>=0 and <=1,Y:>=0 and <=1 }&&(placed-original).Length>8&&(capsule.PointToScreen(new(0,0))-placed).Length<=2&&TargetInput.GetForegroundWindow()==deskHwnd,"drop persists a relative work-area anchor and refresh does not snap the capsule back");
        var draft=d.Text;capsule.ResetGrip();check(new Store(root).Options.Look.Anchors.Count==0&&(capsule.PointToScreen(new(0,0))-original).Length<=2&&d.Text==draft&&TargetInput.GetForegroundWindow()==deskHwnd,"reset restores the default anchor without changing the draft or focus");
    }
    internal void LoadedSmoke(Capsule capsule,Action done){
        async void Check(){var results=new List<string>();void Assert(bool ok,string label,string? details=null){if(!ok)throw new InvalidOperationException(label+" · "+d.Status+(details==null?"":" · "+details));results.Add(label);}
            async Task Choose(Button button,int index){var flyout=(MenuFlyout)button.Flyout;flyout.ShowAt(button);var item=(RadioMenuFlyoutItem)flyout.Items[index];
                await Until(()=>item.IsLoaded,"open choice menu");var peer=FrameworkElementAutomationPeer.CreatePeerForElement(item);
                if(peer.GetPattern(PatternInterface.SelectionItem) is ISelectionItemProvider selected)selected.Select();else if(peer.GetPattern(PatternInterface.Toggle) is IToggleProvider toggle)toggle.Toggle();else if(peer.GetPattern(PatternInterface.Invoke) is IInvokeProvider invoke)invoke.Invoke();else throw new InvalidOperationException("no selection pattern: "+peer.GetClassName());
                flyout.Hide();await Task.Delay(100);}
            async Task WaitFor(Phase p)=>await Until(()=>d.Phase==p,$"waiting for {p}",150000);
            bool Inside(FrameworkElement c){var at=c.TransformToVisual(root).TransformPoint(default);return c.ActualWidth>0&&at.X>=0&&at.Y>=0&&at.X+c.ActualWidth<=root.ActualWidth+1&&at.Y+c.ActualHeight<=root.ActualHeight+1;}
            T? Named<T>(string label) where T:FrameworkElement=>Child<T>(root,c=>AutomationProperties.GetName(c)==label);
            double Top(FrameworkElement c)=>c.TransformToVisual(root).TransformPoint(default).Y;
            async Task CaptureTheme(string name,ElementTheme theme){var previous=root.RequestedTheme;try{root.RequestedTheme=theme;await Task.Delay(200);await CapturePage(name);}finally{root.RequestedTheme=previous;await Task.Delay(140);}}
            try{await Task.Delay(550);Assert(loaded&&!pageError&&rail.Visibility==Visibility.Collapsed&&AppWindow.IsVisible,"offline first launch");await CapturePage("welcome");var consent=Child<ToggleSwitch>(root,x=>AutomationProperties.GetName(x)=="保留录音")!;var beforeAudio=consent.IsOn;var cp=new ToggleSwitchAutomationPeer(consent);var toggler=(IToggleProvider)cp.GetPattern(PatternInterface.Toggle);toggler.Toggle();await Until(()=>Opt.KeepAudio!=beforeAudio,"drawn switch off");toggler.Toggle();await Until(()=>Opt.KeepAudio==beforeAudio,"restore QA consent");Assert(new Store(d.Store.Root).Options.KeepAudio==beforeAudio,"drawn privacy switch retains OS toggle semantics and persists");
                await ClickNamed("进入听写");await Until(()=>Opt.Welcomed&&rail.Visibility==Visibility.Visible,"first-run consent");Assert(new Store(d.Store.Root).Options.Welcomed,"first-run choice persisted without recording");
                Assert(sections.Keys.SequenceEqual(new[]{"听写","历史","词库","设置"}),"four macOS workspace destinations");
                foreach(var section in sections){Navigate(section.Key);await Task.Delay(180);Assert(!pageError&&page.Children.Count>0,section.Key+" page");
                    if(section.Key=="听写"){var start=Control("在此试说");Assert(Inside(start)&&Inside(Control("导入录音…")),"idle actions on screen");InvokeControl(start);await Task.Delay(75);Assert(d.Phase==Phase.Idle&&d.FileOnly,"test mode cannot open microphone");await CapturePage("studio");var mark=Named<Grid>("听写声纹")!;Assert(mark.IsLoaded&&mark.ActualWidth==68&&Inside(mark)&&Child<StackPanel>(mark,b=>b.Children.OfType<Microsoft.UI.Xaml.Shapes.Rectangle>().Count()==9)!=null,"idle signature is a small nine-bar mark, not a panel-sized illustration");
                        Assert(Inside(Control("默认整理方式"))&&Top(Control("导入录音…"))>Top(start),"file import stays secondary to the dictation action");var beforeSkin=root.RequestedTheme;
                        double Luma(Windows.UI.Color c){double L(byte b){var v=b/255d;return v<=.04045?v/12.92:Math.Pow((v+.055)/1.055,2.4);}return .2126*L(c.R)+.7152*L(c.G)+.0722*L(c.B);}
                        foreach(var theme in new[]{ElementTheme.Light,ElementTheme.Dark}){root.RequestedTheme=theme;await Task.Delay(220);var navInk=Child<Microsoft.UI.Xaml.Shapes.Path>(sections["历史"],x=>x.Stroke!=null)!.Stroke as SolidColorBrush;var paperInk=(SolidColorBrush)rail.Background;var x=Luma(navInk!.Color);var y=Luma(paperInk.Color);Assert((Math.Max(x,y)+.05)/(Math.Min(x,y)+.05)>=4.5,"navigation ink remains legible after theme change: "+theme);await CapturePage(theme==ElementTheme.Light?"studio-light":"studio-dark");}
                        root.RequestedTheme=beforeSkin;var size=AppWindow.Size;double zoom=root.XamlRoot.RasterizationScale;AppWindow.Resize(new((int)(490*zoom),(int)(390*zoom)));await Task.Delay(260);Assert(Inside(start)&&Inside(Control("导入录音…"))&&Named<Grid>("听写声纹")?.Visibility==Visibility.Collapsed,"compact dictation keeps both actions without the idle mark");await CapturePage("studio-compact");AppWindow.Resize(size);await Task.Delay(170);
                        var formatButton=Control("默认整理方式");await Choose(formatButton,2);await Until(()=>Opt.Level==Levels[2],"selected format applies");Assert(new Store(d.Store.Root).Options.Level==Levels[2],"desk arrangement changes the stored default");}
                    if(section.Key=="词库"){await Choose(Control("内置分类"),2);await Until(()=>shelf==Collections[1]&&Child<ListView>(root,c=>AutomationProperties.GetName(c)=="词条列表")?.Items.Count>0,"filtered lexicon");await Choose(Control("内置分类"),0);await Until(()=>shelf=="全部分类","all lexicon groups");Assert(shelf=="全部分类","drawn lexicon selector applies the chosen catalog and restores all");var find=Child<TextBox>(root,c=>AutomationProperties.GetName(c)=="查找词条")!;find.Text="北京市";
                        var list=Child<ListView>(root,c=>AutomationProperties.GetName(c)=="词条列表")!;await Until(()=>list.IsLoaded&&list.Visibility==Visibility.Visible&&list.Items.Count==1&&list.Items[0] is WordEntry {Word:"北京市"},"live catalog filtered to 北京市",40000);
                        Assert(ReferenceEquals(find,Child<TextBox>(root,c=>AutomationProperties.GetName(c)=="查找词条")),"live dictionary search retains input");list.SelectedIndex=0;await Task.Delay(300);await CapturePage("wordbook");
                        await ClickNamed("移除词条");await Until(()=>pendingConfirmation?.IsLoaded==true,"dictionary hide confirmation");await CloseDialog(true);await Until(()=>Opt.Hidden.Contains("北京市"),"hide applied");removedWords=true;Build();
                        await Until(()=>Child<ListView>(root,c=>AutomationProperties.GetName(c)=="词条列表") is {} l&&l.Items.Count==1&&l.Items[0] is WordEntry {Word:"北京市"},"removed catalog entry");
                        Child<ListView>(root,c=>AutomationProperties.GetName(c)=="词条列表")!.SelectedIndex=0;await ClickNamed("还原词条");await Until(()=>!Opt.Hidden.Contains("北京市"),"restore applied");Assert(!new Store(d.Store.Root).Options.Hidden.Contains("北京市"),"hidden builtin can be restored and persists");removedWords=false;}
                    if(section.Key=="设置")foreach(var cat in SettingsSections){var tab=Child<RadioButton>(categoryTabs!,b=>AutomationProperties.GetName(b)==cat)!;((ISelectionItemProvider)new RadioButtonAutomationPeer(tab).GetPattern(PatternInterface.SelectionItem)).Select();await Task.Delay(110);Assert(!pageError&&settingsSection==cat&&page.Children.Count>0,"settings / "+cat);if(cat=="模型"){Assert(d.Models.All.Length==5&&Child<TextBlock>(page,t=>t.Text=="中英双语 · 960 毫秒 · 内置默认")!=null&&Child<TextBlock>(page,t=>t.Text.Contains("Zipformer XL"))!=null,"model sheet labels the real language, window and built-in model");await CaptureTheme("models",ElementTheme.Dark);}if(cat=="关于")await CaptureTheme("about-light",ElementTheme.Light);if(cat=="悬浮窗"){var old=Opt.Look.Palette;async Task Glaze(string color){var item=Child<RadioButton>(page,b=>AutomationProperties.GetName(b)==color)!;((ISelectionItemProvider)new RadioButtonAutomationPeer(item).GetPattern(PatternInterface.SelectionItem)).Select();await Until(()=>Opt.Look.Palette==color,"choose glaze");}await Glaze("潮蓝");Assert(new Store(d.Store.Root).Options.Look.Palette=="潮蓝","drawn glaze swatch persists the actual capsule palette");var size=Child<NumberBox>(page,b=>AutomationProperties.GetName(b)=="字号")!;size.ApplyTemplate();var startSize=Opt.Look.Size;
                            async Task Step(string part,double destination){var button=Child<Microsoft.UI.Xaml.Controls.Primitives.RepeatButton>(size,b=>b.Name==part)!;var p=FrameworkElementAutomationPeer.CreatePeerForElement(button);((IInvokeProvider)p.GetPattern(PatternInterface.Invoke)).Invoke();await Until(()=>Opt.Look.Size==destination,"size step "+part);}
                            await Step("UpSpinButton",startSize+1);Assert(new Store(d.Store.Root).Options.Look.Size==startSize+1,"drawn stepper increases the saved capsule type size");await Step("DownSpinButton",startSize);var range=(IRangeValueProvider)FrameworkElementAutomationPeer.CreatePeerForElement(size).GetPattern(PatternInterface.RangeValue);Assert(range.Value==startSize&&range.Minimum==13&&range.Maximum==25&&new Store(d.Store.Root).Options.Look.Size==startSize,"number editor retains range semantics and decrement");await CapturePage("glazes");await Glaze(old);}}}
                async Task CloseDialog(bool commit){var dlg=pendingConfirmation!;var part=commit?"PrimaryButton":"CloseButton";await Until(()=>Child<Button>(dlg,b=>b.Name==part) is {IsLoaded:true},part);InvokeControl(Child<Button>(dlg,b=>b.Name==part)!);await Until(()=>pendingConfirmation==null,"dialog closed");}
                ShowDesk();var wav=Environment.GetEnvironmentVariable("PHRASEFLOW_QA_WAV");if(!string.IsNullOrEmpty(wav)){
                    var deskHwnd=WinRT.Interop.WindowNative.GetWindowHandle(this);AppWindow.Show();Activate();bool activated=SetForegroundWindow(deskHwnd);
                    await Until(()=>TargetInput.GetForegroundWindow()==deskHwnd,$"isolated workspace foreground before WAV (foreground={TargetInput.GetForegroundWindow()}, main={deskHwnd}, request={activated})");
                    bool sawContinuous=false;
                    void CheckContinuous(){
                        if(d.Phase!=Phase.Listening||sawContinuous)return;
                        sawContinuous=true;capsule.Refresh();
                        Assert(d.HandsFree&&d.ReviewOnStop==(Opt.Overlay&&Opt.TapReview),"continuous recording uses tap review preference");
                        Assert(CapsuleControl(capsule,d.ReviewOnStop?"结束并审阅":"结束听写")!=null,"continuous recording exposes its matching stop action");
                    }
                    d.Changed+=CheckContinuous;
                    d.Begin(wave:wav);await WaitFor(Phase.Review);d.Changed-=CheckContinuous;
                    Assert(sawContinuous,"continuous recording tools were rendered");
                    await Task.Delay(250);Assert(editor!=null&&d.Text.Length>0&&capsule.IsVisible,"WAV enters review");await CapturePage("review");var priorTheme=root.RequestedTheme;root.RequestedTheme=ElementTheme.Light;await Task.Delay(180);await CapturePage("review-light");root.RequestedTheme=priorTheme;await Task.Delay(150);capsule.SavePreview(Path.Combine(d.Store.Root,"capsule.png"));
                    var firstGlyph=editor!.GetRectFromCharacterIndex(0,false);Assert(firstGlyph.Height>0&&firstGlyph.X>=0&&firstGlyph.X<=editor.Padding.Left+5,"review text starts at the left paper inset, not centered on its content",$"glyph={firstGlyph}; padding={editor.Padding}; width={editor.ActualWidth}");
                    var original=d.Text;
                    Assert(TargetInput.GetForegroundWindow()==deskHwnd&&!capsule.EditingInline,"audio review did not activate the capsule");
                    CheckCapsuleGrip(capsule,deskHwnd,(ok,label)=>Assert(ok,label));
                    async Task<System.Windows.Controls.TextBox> OpenPencil(){ClickCapsule(capsule,"编辑定稿");await Until(()=>capsule.EditingInline&&System.Windows.Input.Keyboard.FocusedElement is System.Windows.Controls.TextBox,"focus inline editor");return (System.Windows.Controls.TextBox)System.Windows.Input.Keyboard.FocusedElement;}
                    var inline=await OpenPencil();inline.Text=original+"未采纳";ClickCapsule(capsule,"取消胶囊修改");await Until(()=>!capsule.EditingInline&&TargetInput.GetForegroundWindow()==deskHwnd,"return from inline cancel");
                    Assert(d.Text==original&&!d.CanUndo&&d.Phase==Phase.Review,"cancelling capsule edit restores original and previous workspace focus");
                    inline=await OpenPencil();
                    Assert(inline.CaretIndex==inline.Text.Length&&inline.IsUndoEnabled,"inline editor preserves native caret and undo");
                    inline.Text=original+"\r\n补记";
                    capsule.SavePreview(Path.Combine(d.Store.Root,"capsule-edit.png"));
                    ClickCapsule(capsule,"取消胶囊修改");
                    await Until(()=>!capsule.EditingInline,"cancel multiline capsule draft");
                    inline=await OpenPencil();inline.Text=original+"胶囊版本";d.Edit(original+"主窗口版本");ClickCapsule(capsule,"确认定稿");await Until(()=>d.Notice.Contains("已在别处修改"),"stale inline guard");
                    Assert(capsule.EditingInline&&inline.Text.EndsWith("胶囊版本")&&d.Text.EndsWith("主窗口版本"),"stale capsule edit retains both drafts");ClickCapsule(capsule,"取消胶囊修改");await Until(()=>!capsule.EditingInline,"close stale capsule");InvokeControl(undo!);await Until(()=>d.Text==original&&!d.CanUndo,"undo changed workspace draft");
                    var edit=editor!;edit.Focus(FocusState.Programmatic);foreach(var suffix in new[]{"校","校订","校订稿"}){edit.Text=original+suffix;await Task.Delay(40);}Assert(ReferenceEquals(editor,edit)&&d.Text==original+"校订稿"&&undo!.IsEnabled,"editing retains textbox");
                    InvokeControl(undo!);await Until(()=>d.Text==original,"undo from toolbar");Assert(editor!.Text==original&&!d.CanUndo&&ReferenceEquals(FocusManager.GetFocusedElement(root.XamlRoot),edit),"one undo; keyboard focus returns to editor");
                    var initial=AppWindow.Size;var hwnd=WinRT.Interop.WindowNative.GetWindowHandle(this);double factor=Math.Max(96,NativeDpi(hwnd))/96d;AppWindow.Resize(new((int)(490*factor),(int)(390*factor)));await Task.Delay(350);
                    Assert(confirm!.IsEnabled&&Inside(confirm)&&Inside(Control("取消")),"both compact review actions remain visible");await CapturePage("review-compact");AppWindow.Resize(initial);await Task.Delay(150);
                    await ClickNamed("取消");await Until(()=>pendingConfirmation?.IsLoaded==true,"discard confirmation");Assert(pendingConfirmation!.DefaultButton==ContentDialogButton.Close,"discard defaults to keeping draft");await CloseDialog(false);Assert(d.Phase==Phase.Review&&d.Text==original,"dismissing discard preserves draft");
                    var expected=original+"\n\n记录待校订。";inline=await OpenPencil();inline.Text=expected;
                    ClickCapsule(capsule,"确认定稿");await WaitFor(Phase.Result);
                    Assert(!capsule.IsVisible&&!capsule.EditingInline,"inline confirmation saves and dismisses the capsule");
                    var row=new Store(d.Store.Root).Data.History.Single();Assert(row.Text==expected&&d.Text==expected&&row.Chapters>0&&row.Raw!=null,"confirmed history and audio survive reload");
                    Navigate("历史");await Task.Delay(180);await CapturePage("history");double pagerY=Top(Control("选择听写记录")),stampY=Top(Child<TextBlock>(page,t=>t.Text.Contains(" · ")&&t.Text.Contains(":"))!);Assert(Inside(Control("修改定稿")),"history has one contextual toolbar");async Task OpenSaved(){await ClickNamed("修改定稿");await Until(()=>d.Phase==Phase.Review&&current=="历史"&&editor is {IsLoaded:true}&&confirm is {IsLoaded:true},"inline history editor");}
                    await OpenSaved();Assert(Inside(Control("保存修改"))&&!capsule.IsVisible&&sections["历史"].IsChecked==true,"history edits in place without a floating window");
                    Assert(Inside(Control("选择听写记录"))&&!Control("上一条").IsEnabled&&!Control("下一条").IsEnabled&&!Control("清空历史").IsEnabled&&Math.Abs(Top(Control("选择听写记录"))-pagerY)<1&&Math.Abs(Top(historyLevel!)-stampY)<2,"history header and metadata do not jump on entering a one-record draft");
                    var box=Named<TextBox>("查找文字")!;var pinnedEditor=editor!;box.Text="不匹配的查找";await Task.Delay(100);Assert(box.IsEnabled&&Inside(box)&&ReferenceEquals(editor,pinnedEditor)&&d.EditingId==row.Id&&d.Text==row.Text,"search during editing pins the real record without replacing the text buffer");box.Text="";
                    Assert(compareToggle?.Visibility==Visibility.Collapsed,"unchanged history has no comparison button");
                    var second=original+"\n\n记录已校订并归档。";editor!.Text=second;await Until(()=>comparison?.Visibility==Visibility.Visible&&delta!.Inlines.OfType<Microsoft.UI.Xaml.Documents.Run>().Any(r=>r.TextDecorations.HasFlag(Windows.UI.Text.TextDecorations.Underline)),"history diff highlights inserted words");
                    void ToggleComparison(){var peer=new ToggleButtonAutomationPeer(compareToggle!);((IToggleProvider)peer.GetPattern(PatternInterface.Toggle)).Toggle();}
                    // TogglePattern changes IsChecked without requiring a pointer, just as keyboard and accessibility clients can.
                    Assert(compareToggle!.Visibility==Visibility.Visible&&Inside(compareToggle),"changed history exposes one comparison control beside Save");
                    ToggleComparison();await Until(()=>comparison!.Visibility==Visibility.Collapsed,"hide changes");ToggleComparison();await Until(()=>comparison!.Visibility==Visibility.Visible,"show changes");Assert(editor!.Text.ReplaceLineEndings("\n")==second,"toggling comparison keeps the draft");
                    Assert(editor.KeyboardAccelerators.Any(a=>a.Key==Windows.System.VirtualKey.Enter&&a.Modifiers==Windows.System.VirtualKeyModifiers.Control&&a.ScopeOwner==editor)&&editor.AcceptsReturn,"save shortcut is editor-scoped; plain Enter remains a newline");Assert(delta!.Inlines.OfType<Microsoft.UI.Xaml.Documents.Run>().Any(r=>r.TextDecorations.HasFlag(Windows.UI.Text.TextDecorations.Strikethrough)),"the revision also marks removed text, independently of color");Assert(string.Concat(delta!.Inlines.OfType<Microsoft.UI.Xaml.Documents.Run>().Select(r=>r.Text)).Contains(original),"short mixed-language corrections keep the entire original sentence");
                    Assert(DiffContext(new string('甲',105)+" frequently updated today",false,true).Contains("frequently")&&DiffContext("前"+new string('e',125),false,true).EndsWith(new string('e',125)),"long comparison does not slice a Latin word or identifier");
                    await CaptureTheme("history-edit",ElementTheme.Dark);await CaptureTheme("history-edit-light",ElementTheme.Light);
                    AppWindow.Resize(new((int)(490*factor),(int)(390*factor)));await Task.Delay(300);Assert(Inside(Control("取消"))&&Inside(Control("保存修改"))&&Inside(Control("更多审阅操作"))&&Inside(compareToggle!),"compact history editor keeps footer actions visible");Assert(Inside(comparison!.Children.OfType<TextBlock>().First()),"compact history keeps the comparison heading above the fixed actions");await CapturePage("history-edit-compact");AppWindow.Resize(initial);await Task.Delay(160);
                    await d.Replay();bool sameRecord=d.Store.Data.History.Single().Text==row.Text;
                    Assert(d.Phase==Phase.Review&&d.Mark=="增强预览"&&current=="历史"&&sameRecord,"independent replay preserves original",$"phase={d.Phase}; mark={d.Mark}; section={current}; savedUnchanged={sameRecord}");
                    await ClickNamed("取消");await Until(()=>pendingConfirmation?.IsLoaded==true,"discard replay");await CloseDialog(true);Assert(d.Phase==Phase.Idle&&current=="历史"&&d.Store.Data.History.Single().Text==row.Text,"discard returns to the same saved record");
                    Opt.KeepText=false;await OpenSaved();editor!.Text=second;InvokeControl(confirm!);await WaitFor(Phase.Idle);var saved=new Store(d.Store.Root).Data.History.Single();Assert(saved.Id==row.Id&&saved.Text==second&&saved.Chapters==row.Chapters&&current=="历史","last edit saved in place with new text retention disabled");
                    // The row changed after display, and has no stored formatting source. Open its current saved snapshot.
                    const string verse="春眠不觉晓\n处处闻啼鸟。",arranged="春眠不觉晓，处处闻啼鸟。";
                    d.Store.Change(s=>{var h=s.History.Single();h.Text=verse;h.Source=null;});await OpenSaved();Assert(d.Text==verse&&d.CanFormat,"history opens current record even when the displayed row has changed");var previousMode=Array.IndexOf(Levels,d.ReviewLevel);d.Format(Levels[0]);
                    Assert(d.Text==arranged&&historyLevel!.Text==LevelNames[0]&&d.Store.Data.History.Single().Text==verse,"history reformat uses saved text and previews decoder punctuation without committing");
                    d.Undo();Assert(d.Text==verse&&historyLevel!.Text==LevelNames[previousMode]&&formatMenu!.Items.OfType<ToggleMenuFlyoutItem>().Single(x=>x.IsChecked).Text==LevelNames[previousMode],"undo restores previous format and checked menu item");
                    d.Format(Levels[1]);InvokeControl(confirm!);await WaitFor(Phase.Idle);var rerendered=new Store(d.Store.Root).Data.History.Single();Assert(rerendered.Text==arranged&&rerendered.Source==verse,"saving arranged history preserves its source for future levels");
                    await OpenSaved();editor!.Text=second+"！";d.Store.Change(s=>s.History[0].Text="另一份已保存的定稿");await ClickNamed("保存修改");await Until(()=>d.Phase==Phase.Review&&d.Notice.Contains("原记录已变化"),"stale edit guard");Assert(d.Text==second+"！"&&new Store(d.Store.Root).Data.History.Single().Text=="另一份已保存的定稿","stale history edit preserves both versions");d.Cancel();ShowDesk();
                    Opt.KeepAudio=Opt.KeepText=false;
                    bool sawHeld=false;
                    void CheckHeld(){
                        if(d.Phase!=Phase.Listening||sawHeld)return;
                        sawHeld=true;capsule.Refresh();
                        Assert(!d.HandsFree&&d.ReviewOnStop==(Opt.Overlay&&Opt.HoldReview),"held recording uses hold review preference");
                        Assert(CapsuleControl(capsule,"结束听写")==null&&CapsuleControl(capsule,"结束并审阅")==null&&CapsuleControl(capsule,"复制听写文字")==null,"held recording has no continuous recording tools");
                    }
                    d.Changed+=CheckHeld;
                    d.Begin(wave:wav,held:true);await WaitFor(Phase.Review);d.Changed-=CheckHeld;
                    Assert(sawHeld,"held recording tools were rendered");
                    await d.Accept(false);Assert(d.Store.Data.History.Count==1&&Directory.GetDirectories(Path.Combine(d.Store.Root,"Audio")).Length==1,"disabled history retains no new audio or text");
                    d.EditResult();d.Choices.Add(new System.Text.Json.Nodes.JsonObject{["heard"]="校订",["word"]="校对"});
                    await d.Accept(false,closeCapsule:false);
                    Assert(capsule.IsVisible&&d.Choices.Count>0,"candidate result starts visible");
                    await Task.Delay(3600);
                    Assert(!capsule.IsVisible&&d.Phase==Phase.Result,"candidate result automatically dismisses");
                    capsule.Refresh(force:true);ClickCapsule(capsule,"收起悬浮窗");
                    await Until(()=>!capsule.IsVisible,"close result from its button",1000);
                    Assert(!capsule.IsVisible,"result has an immediate close action");
                    d.Cancel();}
                // A second real, separately decoded file recording exercises record navigation. No fixture rows enter the app.
                if(!string.IsNullOrEmpty(wav)){Opt.KeepText=true;Opt.KeepAudio=false;d.Begin(wave:wav);await WaitFor(Phase.Review);await d.Accept(false);Navigate("历史");await Until(()=>Control("选择听写记录").IsEnabled,"two recorded entries");
                    var ids=d.Store.Data.History.Select(r=>r.Id).ToArray();Assert(ids.Length==2,"record chooser uses two independent file dictations");
                    if(selectedTake!=ids[0])await ClickNamed("上一条");await Until(()=>selectedTake==ids[0],"first record");await ClickNamed("下一条");await Until(()=>selectedTake==ids[1],"second record");
                    var picker=Control("选择听写记录");var list=(MenuFlyout)picker.Flyout;list.ShowAt(picker);await Until(()=>list.Items.Count==2&&list.Items[0].IsLoaded,"open record chooser");
                    ((IInvokeProvider)FrameworkElementAutomationPeer.CreatePeerForElement(list.Items[0]).GetPattern(PatternInterface.Invoke)).Invoke();await Until(()=>selectedTake==ids[0],"choose first record");Assert(d.Store.Data.History.Count==2,"arrows and record menu select existing records without editing");d.Cancel();}
                File.WriteAllLines(Path.Combine(d.Store.Root,"ui-pass"),results);Environment.ExitCode=0;
            }catch(Exception e){File.WriteAllText(Path.Combine(d.Store.Root,"ui-error"),string.Join("\n",results)+"\n"+e);Environment.ExitCode=1;}finally{done();}}
        if(root.IsLoaded)Check();else root.Loaded+=(_,_)=>Check();
    }
}
