using Microsoft.UI.Xaml;
using Microsoft.UI.Dispatching;
using System.Windows.Forms;
namespace PhraseFlow;
public partial class App : Microsoft.UI.Xaml.Application {
    Mutex? instance;EventWaitHandle? signal;RegisteredWaitHandle? listener;Workspace? window;DesktopHost? desktop;Capsule? capsule;Dictation? desk;bool exiting;
    public App(){InitializeComponent();ElementSoundPlayer.State=ElementSoundPlayerState.Off;}
    protected override void OnLaunched(LaunchActivatedEventArgs args){bool smoke=Environment.GetCommandLineArgs().Contains("--ui-smoke");string suffix=smoke?".QA."+Environment.ProcessId:"";instance=new Mutex(true,@"Local\PhraseFlow.Windows.1"+suffix,out bool first);if(!first){try{using var ping=EventWaitHandle.OpenExisting(@"Local\PhraseFlow.Show.1");ping.Set();}catch(WaitHandleCannotBeOpenedException){}Exit();return;}
        try{signal=new EventWaitHandle(false,EventResetMode.AutoReset,@"Local\PhraseFlow.Show.1"+suffix);var queue=DispatcherQueue.GetForCurrentThread();var s=new Store(smoke?Path.Combine(Path.GetTempPath(),"PhraseFlow-QA",(Guid.TryParseExact(Environment.GetEnvironmentVariable("PHRASEFLOW_QA_RUN"),"N",out var run)?run:Guid.NewGuid()).ToString("N")):null);desk=new Dictation(s,queue,fileOnly:smoke);desktop=new DesktopHost(smoke);window=new Workspace(desk,desktop);capsule=new(desk,WinRT.Interop.WindowNative.GetWindowHandle(window),window.RequestDiscard);
            desktop.Show+=()=>{window.Activate();window.AppWindow.Show();};desktop.Exit+=Quit;desktop.Down+=()=>{if(s.Options.Welcomed&&!capsule.EditingInline)desk.Press(window.ShortcutAvailable,window.OwnShortcutSurface);};desktop.Up+=elapsed=>desk.Release(elapsed,!capsule.EditingInline&&window.ShortcutAvailable);desktop.Interrupted+=desk.Interrupt;
            desk.Changed+=()=>{capsule.Refresh();window.Refresh();if(!smoke&&!window.AppWindow.IsVisible&&!s.Options.Overlay&&(desk.Phase==Phase.Review||desk.Phase==Phase.Result))desktop.Notice(desk.Status);};
            window.AppWindow.Closing+=(sender,e)=>{if(!exiting){e.Cancel=true;window.AppWindow.Hide();}};listener=ThreadPool.RegisterWaitForSingleObject(signal,(_,_)=>queue.TryEnqueue(()=>{window.AppWindow.Show();window.Activate();}),null,Timeout.Infinite,false);
            var conflict=smoke?null:desktop.Bind(s.Options.Mods,s.Options.Key,s.Options.Side);if(conflict!=null)desk.Note(conflict);
            if(!Distribution.IsStartupLaunch(Environment.GetCommandLineArgs())||!s.Options.Welcomed){window.Activate();}else window.AppWindow.Hide();
            if(smoke)window.LoadedSmoke(capsule,()=>{if(desk.Phase is Phase.Review or Phase.Result)desk.Cancel();Quit();});
        }catch(Exception e){if(smoke){Console.Error.WriteLine(e);Environment.ExitCode=1;Exit();return;}System.Windows.Forms.MessageBox.Show("如流无法打开。没有覆盖原有数据。\n"+e.Message,"如流 · 启动失败");Exit();}}
    void Quit(){if(desk==null)return;if(window?.InstallingModel==true){desk.Note("请先等待或取消模型安装。");window.Activate();return;}if(desk.Busy||desk.Running){desktop?.ShowNoticeBusy();desk.Note("请先确认或取消本次听写，再退出。");window?.Activate();return;}exiting=true;listener?.Unregister(null);signal?.Dispose();window?.EndPlayback();desktop?.Dispose();capsule?.Close();desk.Dispose();window?.Close();instance?.ReleaseMutex();instance?.Dispose();Exit();}
}
internal static class HostMessage {public static void ShowNoticeBusy(this DesktopHost host)=>host.Notice("有尚未结束的听写或复核。");}
