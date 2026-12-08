using System.Diagnostics;
using System.Drawing;
using System.Runtime.InteropServices;
using Forms=System.Windows.Forms;
using Microsoft.Win32;

namespace PhraseFlow;
internal sealed class DesktopHost : Forms.NativeWindow,IDisposable {
    [DllImport("user32",SetLastError=true)] static extern bool RegisterHotKey(nint w,int id,uint mod,uint key);
    [DllImport("user32")] static extern bool UnregisterHotKey(nint w,int id);
    [DllImport("user32")] static extern short GetAsyncKeyState(int key);
    [DllImport("user32")] static extern bool SetForegroundWindow(nint w);
    [DllImport("user32",CharSet=CharSet.Unicode)] static extern uint RegisterWindowMessage(string name);
    [DllImport("wtsapi32")] static extern bool WTSRegisterSessionNotification(nint hwnd,int flags);
    [DllImport("wtsapi32")] static extern bool WTSUnRegisterSessionNotification(nint hwnd);
    [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)] struct TrayData {
        public uint size;public nint hwnd;public uint id,flags,message;public nint icon;
        [MarshalAs(UnmanagedType.ByValTStr,SizeConst=128)]public string tip;public uint state,mask;
        [MarshalAs(UnmanagedType.ByValTStr,SizeConst=256)]public string body;public uint version;
        [MarshalAs(UnmanagedType.ByValTStr,SizeConst=64)]public string title;public uint infoFlags;public Guid guid;public nint balloonIcon;
    }
    [DllImport("shell32",EntryPoint="Shell_NotifyIconW")] static extern bool Tray(uint op,ref TrayData data);
    const uint Callback=0x8001,NoSound=0x10;readonly uint restart=RegisterWindowMessage("TaskbarCreated");readonly bool quietQA;
    readonly Icon icon;readonly Forms.ContextMenuStrip menu=new();readonly Forms.Timer release=new(){Interval=16};readonly Stopwatch clock=new();int bound;uint mods,key;int side;bool disposed;
    public event Action? Down,Show,Exit,Interrupted;public event Action<long>? Up;
    TrayData Data()=>new(){size=(uint)Marshal.SizeOf<TrayData>(),hwnd=Handle,id=1,tip="如流 · 离线听写",body="",title=""};
    void AddTray(){var data=Data();data.flags=1|2|4;data.icon=icon.Handle;data.message=Callback;Tray(0,ref data);}
    public DesktopHost(bool quietQA=false){this.quietQA=quietQA;icon=new Icon(Path.Combine(AppContext.BaseDirectory,"brand.ico"));CreateHandle(new Forms.CreateParams{Caption="PhraseFlow.Dispatch",Style=0,ExStyle=0x80});if(!quietQA){WTSRegisterSessionNotification(Handle,0);AddTray();}
        menu.Items.Add("打开如流",null,(_,_)=>Show?.Invoke());menu.Items.Add("退出",null,(_,_)=>Exit?.Invoke());release.Tick+=(_,_)=>{if(clock.IsRunning&&!Held()){long elapsed=clock.ElapsedMilliseconds;Reset();Up?.Invoke(elapsed);}};}
    static bool IsDown(int vk)=>(GetAsyncKeyState(vk)&0x8000)!=0;
    bool Held()=>IsDown((int)key)&&ModifiersHeld();
    bool ModifiersHeld(){foreach(var (bit,left,right) in new[]{(1u,0xa4,0xa5),(2u,0xa2,0xa3),(4u,0xa0,0xa1),(8u,0x5b,0x5c)})if((mods&bit)!=0 && !(side==1?IsDown(left):side==2?IsDown(right):IsDown(left)||IsDown(right)))return false;return true;}
    public string? Bind(uint m,uint k,int s){if(quietQA)return "文件测试模式不注册全局快捷键。";if(clock.IsRunning)return "请先松开快捷键。";if(k<0x20||k>0xfe||k==0x7b||k is >=0xa0 and <=0xa5||k is 0xe5 or 0xe7||k is >=0x5b and <=0x5d||m>15||s is <0 or >2||m==0&&!(k is >=0x70 and <=0x87))return "请选择修饰键与普通键，或单独使用功能键；F12 为系统保留。";
        if(bound!=0&&mods==m&&key==k){side=s;return null;}var id=bound==1?2:1;if(!RegisterHotKey(Handle,id,m|0x4000,k))return "快捷键已被占用；原设置未变。";if(bound!=0)UnregisterHotKey(Handle,bound);bound=id;mods=m;key=k;side=s;return null;}
    public static string Label(uint m,uint k,int side=0)=>string.Join(" + ",new[]{(m&2)!=0?"Ctrl":null,(m&1)!=0?"Alt":null,(m&4)!=0?"Shift":null,(m&8)!=0?"Win":null,((Forms.Keys)k).ToString()}.OfType<string>())+(side==0?"":side==1?"（左侧）":"（右侧）");
    public static bool IsStartup {get{using var k=Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run");return k?.GetValue("PhraseFlow") is string v&&v==StartupCommand;}}
    static string StartupCommand=>$"\"{Environment.ProcessPath}\" --tray";
    public static void Startup(bool on){using var k=Registry.CurrentUser.CreateSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run",true);if(on)k.SetValue("PhraseFlow",StartupCommand);else k.DeleteValue("PhraseFlow",false);}
    public void Notice(string detail){if(quietQA)return;var n=Data();n.flags=0x10;n.infoFlags=NoSound;n.title="如流";n.body=detail.Length<256?detail:detail[..254];Tray(1,ref n);}
    void Reset(){release.Stop();clock.Reset();}
    protected override void WndProc(ref Forms.Message m){if(!quietQA&&!disposed&&m.Msg==restart&&restart!=0)AddTray();if(m.Msg==Callback&&m.WParam==1){int action=(int)m.LParam;if(action==0x205){SetForegroundWindow(Handle);menu.Show(Forms.Cursor.Position);}else if(action is 0x203 or 0x405 or 0x401)Show?.Invoke();}
        if(m.Msg==0x312&&bound!=0&&m.WParam==bound&&!clock.IsRunning&&(side==0||ModifiersHeld())){clock.Restart();release.Start();Down?.Invoke();}if((m.Msg==0x218&&m.WParam==4)||(m.Msg==0x2b1&&m.WParam==7)||m.Msg==0x11){Reset();Interrupted?.Invoke();}base.WndProc(ref m);}
    public void Dispose(){if(disposed)return;disposed=true;Reset();release.Dispose();if(bound!=0)UnregisterHotKey(Handle,bound);if(!quietQA){WTSUnRegisterSessionNotification(Handle);var n=Data();Tray(2,ref n);}menu.Dispose();icon.Dispose();DestroyHandle();}
}
