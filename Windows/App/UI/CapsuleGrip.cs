using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using W=System.Windows;
using C=System.Windows.Controls;
using M=System.Windows.Media;
using D=System.Drawing;
using Forms=System.Windows.Forms;

namespace PhraseFlow;
internal sealed partial class Capsule {
    // The visible mark is 26 x 3 DIPs; the full strip above the controls receives the drag.
    readonly Thumb grip=new(){Height=13,Margin=new(12,0,12,0),Focusable=false,IsTabStop=false,Cursor=Cursors.Hand,ToolTip="拖动定位，双击复位"};
    W.Point gripStart,gripInWindow;
    string? manualDisplay,displayBeforeDrag;
    Guid? placementTake; bool placementTop,placing;
    (string Key,CapsuleAnchor Anchor)? pendingAnchor;

    void InstallGrip(){
        grip.Template=(C.ControlTemplate)W.Markup.XamlReader.Parse("""
<ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" TargetType="Thumb"><Grid Background="Transparent"><Border Width="26" Height="3" CornerRadius="1.5" HorizontalAlignment="Center" VerticalAlignment="Center" Background="{TemplateBinding Foreground}"/></Grid></ControlTemplate>
""");
        AutomationProperties.SetName(grip,"移动悬浮窗");AutomationProperties.SetHelpText(grip,"拖动定位，双击恢复当前屏幕的默认位置");
        var frame=new C.DockPanel();C.DockPanel.SetDock(grip,C.Dock.Top);frame.Children.Add(grip);
        stack.Margin=new(16,0,14,9);frame.Children.Add(stack);surface.Child=frame;
        grip.PreviewMouseLeftButtonDown+=(_,e)=>{if(e.ClickCount==2){ResetGrip();e.Handled=true;}};
        grip.DragStarted+=(_,e)=>{
            gripStart=new(e.HorizontalOffset,e.VerticalOffset);gripInWindow=grip.TranslatePoint(gripStart,this);
            displayBeforeDrag=manualDisplay;pendingAnchor=null;if(d.Phase==Phase.Result)dismiss.Stop();
        };
        grip.DragDelta+=(_,e)=>{
            if(handle==0||!IsVisible)return;
            // WPF gives the displacement relative to the moving thumb, not a desktop delta.
            var p=grip.PointToScreen(new(gripStart.X+e.HorizontalChange,gripStart.Y+e.VerticalChange));
            var screen=Forms.Screen.FromPoint(new(Px(p.X),Px(p.Y)));var scale=Scale(screen);var room=Travel(screen,scale);
            static double Fraction(double pixel,int span)=>span==0?0:Math.Clamp(pixel/span,0,1);
            var anchor=new CapsuleAnchor(Fraction(p.X-gripInWindow.X*scale-room.Left,room.Width),Fraction(p.Y-gripInWindow.Y*scale-room.Top,room.Height));
            manualDisplay=screen.DeviceName;pendingAnchor=(AnchorKey(screen),anchor);Place();
        };
        grip.DragCompleted+=(_,e)=>{
            var position=pendingAnchor;pendingAnchor=null;
            if(e.Canceled)manualDisplay=displayBeforeDrag;
            else if(position is {} saved)StoreAnchor(saved.Key,saved.Anchor);
            Place();if(IsVisible&&d.Phase==Phase.Result)dismiss.Start();
        };
    }
    void PaintGrip(bool highContrast,bool night){
        grip.Foreground=highContrast?W.SystemColors.WindowTextBrush:new M.SolidColorBrush(night?M.Color.FromArgb(96,228,241,234):M.Color.FromArgb(85,46,74,62));
    }
    void StoreAnchor(string key,CapsuleAnchor? next){
        var anchors=d.Store.Options.Look.Anchors;var before=anchors.GetValueOrDefault(key);if(next==before)return;
        if(next==null)anchors.Remove(key);else anchors[key]=next;
        try{d.Store.SaveOptions();}catch(Exception ex)when(ex is IOException or UnauthorizedAccessException){
            if(before==null)anchors.Remove(key);else anchors[key]=before;d.Note("未能保存悬浮窗位置。");
        }
    }
    internal void ResetGrip(){if(handle==0||!IsVisible)return;var screen=Forms.Screen.FromHandle(handle);pendingAnchor=null;manualDisplay=screen.DeviceName;StoreAnchor(AnchorKey(screen),null);Place();}
    string AnchorKey(Forms.Screen screen)=>screen.DeviceName+(d.Store.Options.Look.Top?":top":":bottom");
    static int Px(double value)=>(int)Math.Round(value);
    [DllImport("user32")] static extern nint MonitorFromPoint(D.Point point,uint flags);
    [StructLayout(LayoutKind.Sequential)] struct Frame {public int left,top,right,bottom;}
    [DllImport("user32")] static extern bool GetWindowRect(nint hwnd,out Frame rect);
    double Scale(Forms.Screen screen){var b=screen.Bounds;var monitor=MonitorFromPoint(new(b.Left+b.Width/2,b.Top+b.Height/2),2);
        return monitor==MonitorFromWindow(handle,2)?Math.Max(96,GetDpiForWindow(handle))/96d:GetDpiForMonitor(monitor,0,out var dpi,out _)==0&&dpi>0?dpi/96d:1;}
    double FittedWidth(Forms.Screen screen,double scale)=>Math.Min(Math.Clamp(d.Store.Options.Look.Width,300,720),Math.Max(1,screen.WorkingArea.Width/scale-16));
    D.Rectangle Travel(Forms.Screen screen,double scale){var a=screen.WorkingArea;int gap=Px(8*scale);int width=Px(FittedWidth(screen,scale)*scale),height=(int)Math.Ceiling(ActualHeight*scale);
        return new(a.Left+gap,a.Top+gap,Math.Max(0,a.Width-width-2*gap),Math.Max(0,a.Height-height-2*gap));}
    void Place(){
        if(handle==0||!IsVisible||placing)return;placing=true;
        try{var look=d.Store.Options.Look;
            if(placementTake!=d.EditingId||placementTop!=look.Top){placementTake=d.EditingId;placementTop=look.Top;manualDisplay=null;pendingAnchor=null;}
            var screen=(manualDisplay==null?null:Forms.Screen.AllScreens.FirstOrDefault(s=>s.DeviceName==manualDisplay))??Forms.Screen.FromHandle(d.ScreenWindow!=0?d.ScreenWindow:deskWindow);
            var scale=Scale(screen);Width=FittedWidth(screen,scale);var room=Travel(screen,scale);var key=AnchorKey(screen);
            var anchor=pendingAnchor is {} pending&&pending.Key==key?pending.Anchor:look.Anchors.GetValueOrDefault(key);
            int inset=Math.Min(room.Height/2,Px(16*scale));int x=room.Left+room.Width/2,y=look.Top?room.Top+inset:room.Bottom-inset;
            if(anchor!=null&&double.IsFinite(anchor.X)&&double.IsFinite(anchor.Y)){x=room.Left+Px(Math.Clamp(anchor.X,0,1)*room.Width);y=room.Top+Px(Math.Clamp(anchor.Y,0,1)*room.Height);}
            if(!GetWindowRect(handle,out var r)||r.left!=x||r.top!=y)SetWindowPos(handle,0,x,y,0,0,0x15); // NOSIZE | NOZORDER | NOACTIVATE
        }finally{placing=false;}
    }
}
