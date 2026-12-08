using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using System.Diagnostics;
using System.Text.Json.Nodes;
using NAudio.Wave;
using Forms=System.Windows.Forms;

namespace PhraseFlow;
internal sealed partial class Workspace {
    WasapiOut? player;WaveFileReader? playing;
    void StopPlay(){var w=player;player=null;w?.Stop();w?.Dispose();playing?.Dispose();playing=null;}
    internal void EndPlayback()=>StopPlay();
    void Play(Take row){if(d.FileOnly)throw new InvalidOperationException("文件测试模式不播放声音。");StopPlay();var tracks=Chapters.Tracks(d.Store,row);int i=0;void Next(){if(i==tracks.Length){d.Note("播放结束");if(current=="历史")Build();return;}try{var f=playing=new WaveFileReader(tracks[i++]);var w=player=new WasapiOut();w.Init(f);w.PlaybackStopped+=(_,e)=>DispatcherQueue.TryEnqueue(()=>{if(player!=w)return;player=null;playing=null;w.Dispose();f.Dispose();if(e.Exception!=null)d.Note(e.Exception.Message);else Next();});w.Play();d.Note($"正在播放第 {i} / {tracks.Length} 节。");}catch(Exception e){StopPlay();d.Note(e.Message);}}Next();}
    ContentDialog? pendingConfirmation;
    async Task<bool> Confirm(string title,string body,string yes,string cancel="取消"){if(pendingConfirmation!=null)return false;var dialog=pendingConfirmation=new ContentDialog{XamlRoot=root.XamlRoot,Title=title,Content=body,PrimaryButtonText=yes,CloseButtonText=cancel,DefaultButton=ContentDialogButton.Close};try{return await dialog.ShowAsync()==ContentDialogResult.Primary;}finally{pendingConfirmation=null;}}
    void GuardIdle(){if(d.Busy)throw new InvalidOperationException("请先完成或取消当前听写或复核。");}
    string? downloading;
    void ModelPage(){page.Spacing=8;var intro=Column(T("本地识别模型",15,true),Row(FlowDrawing.Icon(FlowDrawing.Model,16,"Sub"),Hint("离线运行")));intro.Spacing=5;intro.Margin=new(0,0,0,3);Add(intro);
        foreach(var m in d.Models.All){Add(Rule());var present=d.Models.Present(m);var active=Opt.Model==m.id;
        var title=new StackPanel{Spacing=3,VerticalAlignment=VerticalAlignment.Center};title.Children.Add(T(m.title,14,true));
        string spec=m.id switch{"extended"=>"中英双语 · 960 毫秒","standard"=>"中英双语 · 480 毫秒","long"=>"中英双语 · 1.92 秒","precision"=>"中英双语 · 全精度","mandarinXL"=>"普通话 · Zipformer XL",_=>""};
        var summary=Hint(spec+" · "+(m.id=="extended"?"内置默认":present?"已安装":$"下载 {m.size/1_000_000d:F0} MB"));summary.FontSize=11.5;title.Children.Add(summary);FrameworkElement controls;
        if(active&&present){var checkedLabel=T("使用中",13,true);checkedLabel.Style=Skin("PFAccentText");controls=Row(FlowDrawing.Icon(FlowDrawing.Tick,16,"Accent"),checkedLabel);}else if(present){var row=Row(Act("使用",async()=>{GuardIdle();await d.Models.Valid(m.id,CancellationToken.None);GuardIdle();Opt.Model=m.id;d.Store.SaveOptions();Build();}));if(m.id!="extended")row.Children.Add(Act("移除…",async()=>{GuardIdle();if(await Confirm("移除模型？",m.title,"移除")){d.Models.Remove(m.id,Opt.Model);Build();}}));controls=row;}
        else if(m.id=="extended")controls=Hint("内置文件缺失");else if(downloading==m.id)controls=B("取消下载",()=>download?.Cancel());else{var menu=new MenuFlyout();menu.Items.Add(Command("从本地安装…",async()=>{GuardIdle();using var pick=new Forms.OpenFileDialog{Filter="模型归档|*.tar.bz2",FileName=m.archive+".tar.bz2"};if(pick.ShowDialog()==Forms.DialogResult.OK)await InstallModel(m,pick.FileName);}));
            var choices=B("下载",async()=>{try{await InstallModel(m,null);}catch(Exception e){d.Note(e.Message);}});Name(choices,"下载 "+m.title);choices.IsEnabled=download==null;var more=IconButton("\uE70D","模型安装选项："+m.title,()=>{});more.Flyout=menu;more.IsEnabled=choices.IsEnabled;var group=Row(choices,more);group.Spacing=0;controls=group;}controls.VerticalAlignment=VerticalAlignment.Center;var line=Sides(title,controls,230);line.MinHeight=39;Add(line);}}
    async Task InstallModel(ModelSpec m,string? archive){GuardIdle();if(download!=null)return;using var ct=new CancellationTokenSource();download=ct;downloading=m.id;Build();
        try{int previous=-1;await d.Models.Install(m,new Progress<double>(p=>{int n=(int)(100*p);if(download==ct&&n!=previous){previous=n;d.Note($"{m.title} · {n}%");}}),ct.Token,archive);d.Note("模型已就绪");}catch(OperationCanceledException){d.Note("已取消安装");}finally{download=null;downloading=null;Build();}}
    internal bool InstallingModel=>download!=null;
    void AppearancePage(){var c=Opt.Look;void Repaint()=>d.ChangedLook();Glazes(c);Pick("铺色",["单色","斜渐变","晕染"],c.Wash,v=>{c.Wash=v;Repaint();});Pick("表面",["半透明","实色"],c.Material=="实色"?"实色":"半透明",v=>{c.Material=v;Repaint();});Pick("字体",["Segoe UI Variable Text","Microsoft YaHei UI","Microsoft JhengHei UI","Segoe UI"],c.Font,v=>{c.Font=v;Repaint();});Range("字号",13,25,c.Size,v=>c.Size=v);Range("面板宽度",300,720,c.Width,v=>c.Width=v);Range("圆角",8,32,c.Radius,v=>c.Radius=v);Range("背景不透明度 (%)",65,100,c.Tint*100,v=>c.Tint=v/100);
        Toggle("置于屏幕上方",c.Top,v=>{c.Top=v;Repaint();});Toggle("显示实时音量",c.Wave,v=>{c.Wave=v;Repaint();});Toggle("使用过渡动画",c.Motion,v=>{c.Motion=v;Repaint();});Add(B("恢复默认外观",()=>{Opt.Look=new();d.Store.SaveOptions();Build();Repaint();}));}
    void Range(string label,double min,double max,double value,Action<double> set){var n=new NumberBox{Style=Skin("PFStepper"),Minimum=min,Maximum=max,Value=value};n.ValueChanged+=(_,e)=>{if(!double.IsFinite(e.NewValue))return;set(Math.Clamp(e.NewValue,min,max));d.Store.SaveOptions();d.ChangedLook();};Name(n,label);Add(Sides(T(label),n));}
    void Settings(){var shortcut=Act(DesktopHost.Label(Opt.Mods,Opt.Key,Opt.Side),EditShortcut);Name(shortcut,"更改全局快捷键");ToolTipService.SetToolTip(shortcut,"更改快捷键");Add(Sides(T("听写快捷键"),shortcut));Toggle("显示悬浮窗",Opt.Overlay,v=>Opt.Overlay=v);Toggle("写入原输入框",Opt.AutoInsert,v=>Opt.AutoInsert=v);Toggle("短按结束后审阅",Opt.TapReview,v=>Opt.TapReview=v);Toggle("长按松开后审阅",Opt.HoldReview,v=>Opt.HoldReview=v);Toggle("语境校对与候选词",Opt.Proof,v=>Opt.Proof=v);Toggle("关联连续听写",Opt.Context,v=>Opt.Context=v);Pick("默认文本整理",LevelNames,LevelNames[Math.Max(0,Array.IndexOf(Levels,Opt.Level))],v=>Opt.Level=Levels[Array.IndexOf(LevelNames,v)]);
        if(Distribution.Packaged)Add(Act("登录时启动…",async()=>{await Distribution.ConfigureStartup();d.Note(await Distribution.StartupEnabled()?"已开启登录启动":"已关闭登录启动");}));else Toggle("登录时启动",DesktopHost.IsStartup,DesktopHost.Startup);}
    async Task EditShortcut(){
        var keys=Enum.GetValues<Forms.Keys>().Where(k=>(int)k!=0x7b&&((int)k is >=0x30 and <=0x39 or >=0x41 and <=0x5a or >=0x70 and <=0x87 or 0x20 or >=0x21 and <=0x28 or >=0x60 and <=0x6f or >=0xba and <=0xc0 or >=0xdb and <=0xde)).Distinct().Select(k=>k.ToString()).ToArray();
        var key=Combo("主键",keys,((Forms.Keys)Opt.Key).ToString());string[] sides=["任一侧","左侧","右侧"];var lr=Combo("修饰键位置",sides,sides[Math.Clamp(Opt.Side,0,2)]);
        var form=new StackPanel{Spacing=10};var modifiers=Row();var bits=new List<(uint bit,CheckBox box)>();foreach(var (bit,name) in new[]{(2u,"Ctrl"),(1u,"Alt"),(4u,"Shift"),(8u,"Win")}){var c=new CheckBox{Content=name,MinWidth=0,IsChecked=(Opt.Mods&bit)!=0};bits.Add((bit,c));modifiers.Children.Add(c);}form.Children.Add(modifiers);form.Children.Add(Row(key,lr));
        var error=Hint("");error.Visibility=Visibility.Collapsed;form.Children.Add(error);
        var editor=new ContentDialog{XamlRoot=root.XamlRoot,Title="听写快捷键",Content=form,PrimaryButtonText="保存",CloseButtonText="取消",DefaultButton=ContentDialogButton.Primary};
        editor.PrimaryButtonClick+=(_,e)=>{uint m=bits.Where(x=>x.box.IsChecked==true).Aggregate(0u,(v,x)=>v|x.bit),k=(uint)Enum.Parse<Forms.Keys>(key.SelectedItem.ToString()!);
            if(host.Bind(m,k,lr.SelectedIndex) is string message){error.Text=message;error.Visibility=Visibility.Visible;e.Cancel=true;return;}Opt.Mods=m;Opt.Key=k;Opt.Side=lr.SelectedIndex;d.Store.SaveOptions();};
        if(await editor.ShowAsync()==ContentDialogResult.Primary)Build();
    }
    void Privacy(){Toggle("保存今后的听写文字",Opt.KeepText,v=>Opt.KeepText=v);Toggle("保存今后的分节录音",Opt.KeepAudio,v=>Opt.KeepAudio=v);Toggle("压缩录音中的长静音",Opt.Compact,v=>Opt.Compact=v);Range("最多保存文字条数",0,500,Opt.TextLimit,v=>{Opt.TextLimit=(int)v;d.Store.Change(_=>{});});Range("最多保存录音条数",0,500,Opt.AudioLimit,v=>{Opt.AudioLimit=(int)v;d.Store.Change(_=>{});});Toggle("记住已确认的纠错",Opt.Memory,v=>Opt.Memory=v);Toggle("从独立听写中收录常用词",Opt.Collect,v=>Opt.Collect=v);Add(Act("清除本机学习记录…",async()=>{GuardIdle();if(await Confirm("清除学习记录","保留个人词条和历史，清除纠错记忆及常用词计数。","清除")){d.Store.Change(s=>{s.Learned=[];s.Words=[];s.Frequency=null;});d.Note("已清除本机学习记录。");}}),B("麦克风权限",()=>StartUri("ms-settings:privacy-microphone")));}
    void About(){
        const string repo="https://github.com/BurntRoses/PhraseFlow";
        var name=Column(T("如流 · PhraseFlow",17,true),Hint("BurntRoses"));var identity=Row(BrandTile(48),name);identity.Spacing=12;
        var actions=new Grid{ColumnSpacing=8};var links=new[]{B("GitHub 项目",()=>StartUri(repo)),B("复制链接",()=>Copy(repo)),B("组件许可",()=>StartUri(Path.Combine(AppContext.BaseDirectory,"Licenses")))};
        for(int i=0;i<links.Length;i++){actions.ColumnDefinitions.Add(new(){Width=new(1,GridUnitType.Star)});var b=links[i];b.Style=Skin("PFAuxiliary");string title=(string)b.Content;b.Content=Row(FlowDrawing.Icon(new[]{FlowDrawing.External,FlowDrawing.Link,FlowDrawing.Page}[i],15),T(title,13,true));b.HorizontalAlignment=HorizontalAlignment.Stretch;Grid.SetColumn(b,i);actions.Children.Add(b);}
        var top=Column(identity,actions);top.Spacing=14;Add(new Border{Style=Skin("PFLeaf"),Padding=new(20),Child=top});
        var version=Hint("当前版本 "+Distribution.Version);var button=Distribution.Packaged?Act("检查更新",()=>Distribution.CheckUpdate(d.Note)):B("版本发布页",()=>StartUri(repo+"/releases"));
        var updates=Column(Sides(T("软件更新",15,true),version,210),button);button.HorizontalAlignment=HorizontalAlignment.Right;updates.Spacing=6;Add(new Border{Style=Skin("PFLeaf"),Padding=new(20),Child=updates});}
}
