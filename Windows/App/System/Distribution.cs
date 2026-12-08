using System.Runtime.InteropServices;
using System.Text;
using Windows.ApplicationModel;
namespace PhraseFlow;
internal static class Distribution {
    [DllImport("kernel32",CharSet=CharSet.Unicode)] static extern int GetCurrentPackageFullName(ref uint length,StringBuilder? name);
    static bool HasIdentity(){uint len=0;return GetCurrentPackageFullName(ref len,null)==122;}
    public static readonly bool Packaged=HasIdentity();
    public static string Version=>typeof(Distribution).Assembly.GetName().Version!.ToString(3);
    public static bool IsStartupLaunch(string[] args)=>args.Contains("--tray")||(Packaged&&Microsoft.Windows.AppLifecycle.AppInstance.GetCurrent().GetActivatedEventArgs().Kind==Microsoft.Windows.AppLifecycle.ExtendedActivationKind.StartupTask);
    public static async Task ConfigureStartup(){var task=await StartupTask.GetAsync("PhraseFlowStartup");if(task.State==StartupTaskState.Enabled){task.Disable();return;}if(task.State==StartupTaskState.Disabled){if(await task.RequestEnableAsync()==StartupTaskState.Enabled)return;}throw new InvalidOperationException("请在 Windows 的「设置 → 应用 → 启动」中更改。");}
    public static async Task<bool> StartupEnabled()=>(await StartupTask.GetAsync("PhraseFlowStartup")).State is StartupTaskState.Enabled or StartupTaskState.EnabledByPolicy;
    public static async Task CheckUpdate(Action<string> note){if(!Packaged)throw new InvalidOperationException("便携版请从版本发布页手动更新。");
        var pkg=Package.Current;var feed=pkg.GetAppInstallerInfo()?.Uri;if(feed==null){note("此安装未关联更新源。");return;}var result=await pkg.CheckUpdateAvailabilityAsync();
        if(result.Availability==PackageUpdateAvailability.NoUpdates){note("当前版本已是最新。");return;}if(result.Availability is not (PackageUpdateAvailability.Available or PackageUpdateAvailability.Required)){note("暂时无法检查更新。");return;}
        // Only use the feed registered by Windows for the installed package, not arbitrary asset URLs.
        if(feed.Scheme!="https"||!await Windows.System.Launcher.LaunchUriAsync(new Uri("ms-appinstaller:?source="+Uri.EscapeDataString(feed.AbsoluteUri))))note("请用原 .appinstaller 文件打开 Windows 应用安装程序。");}
}
