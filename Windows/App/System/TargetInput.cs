using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Windows.Automation;
using System.Windows.Automation.Text;

namespace PhraseFlow;

// Snapshot a single explicit dictation destination. Persist neither surrounding text nor window titles.
internal sealed record EditorAnchor(nint Window,nint Focus,uint Pid,string Runtime,string Digest,int Start,int End);
internal sealed record Insertion(EditorAnchor After,int Start,string Text);
internal readonly record struct FocusKey(nint Window,nint Focus,uint Pid);
internal static class TargetInput {
    const int MaxText = 131072;
    const uint EM_GETPASSWORDCHAR = 0x00D2; // Not EM_GETMODIFY (0x00B8); edited documents are valid destinations.
    [StructLayout(LayoutKind.Sequential)] struct Gui {public int size,flags;public nint active,focus,capture,menu,move,caret;public int l,t,r,b;}
    [DllImport("user32")] internal static extern nint GetForegroundWindow();
    [DllImport("user32")] static extern uint GetWindowThreadProcessId(nint h,out uint pid);
    [DllImport("user32")] static extern bool GetGUIThreadInfo(uint thread,ref Gui info);
    [DllImport("user32")] static extern nint GetAncestor(nint h,uint flags);
    [DllImport("user32",CharSet=CharSet.Unicode)] static extern int GetClassName(nint h,StringBuilder s,int n);
    [DllImport("user32",EntryPoint="GetWindowLongPtrW")] static extern nint Style(nint h,int i);
    [DllImport("user32",EntryPoint="SendMessageTimeoutW",SetLastError=true)] static extern nint Send(nint h,uint msg,nint wp,nint lp,uint flags,uint timeout,out nuint result);
    [DllImport("user32")] static extern bool IsWindowEnabled(nint h);
    [DllImport("user32")] static extern bool IsWindowUnicode(nint h);
    [DllImport("imm32")] static extern nint ImmGetContext(nint h);
    [DllImport("imm32")] static extern bool ImmReleaseContext(nint h,nint c);
    [DllImport("imm32",EntryPoint="ImmGetCompositionStringW")] static extern int Composition(nint c,uint index,nint b,uint n);
    internal static FocusKey Foreground(){var w=GetForegroundWindow();var thread=GetWindowThreadProcessId(w,out var pid);if(w==0||thread==0||pid==Environment.ProcessId)return default;var g=new Gui{size=Marshal.SizeOf<Gui>()};
        if(!GetGUIThreadInfo(thread,ref g)||g.focus==0||GetAncestor(g.focus,2)!=w)return new(w,0,pid);GetWindowThreadProcessId(g.focus,out var fp);return new(w,fp==pid?g.focus:0,pid);}
    static string Class(nint h){var s=new StringBuilder(128);GetClassName(h,s,s.Capacity);return s.ToString();}
    static bool Classic(string c)=>c.Equals("Edit",StringComparison.OrdinalIgnoreCase)||c.StartsWith("RichEdit",StringComparison.OrdinalIgnoreCase)||c.StartsWith("WindowsForms10.EDIT.",StringComparison.OrdinalIgnoreCase);
    static nuint Msg(nint h,uint msg,nint wp=0,nint lp=0){if(Send(h,msg,wp,lp,0x23,300,out var result)==0)throw new InvalidOperationException("目标应用未响应或限制写入。");return result;}
    static string Hash(string text)=>Convert.ToHexString(SHA256.HashData(Encoding.Unicode.GetBytes(text)));
    static unsafe (string text,int start,int end) Native(nint h){var style=Style(h,-16).ToInt64();if((style&(0x20|0x800))!=0||!IsWindowEnabled(h)||!IsWindowUnicode(h)||Msg(h,EM_GETPASSWORDCHAR)!=0)throw new InvalidOperationException("受保护或只读的输入框。");
        var raw=Msg(h,0xE);if(raw>MaxText)throw new InvalidOperationException("目标内容过长。");var buf=new char[(int)raw+1];int n;fixed(char* p=buf)n=(int)Msg(h,0xD,(nint)buf.Length,(nint)p);if(n!=(int)raw)throw new InvalidOperationException("目标内容正在变化。");int start=-1,end=-1;Msg(h,0xB0,(nint)(&start),(nint)(&end));if(start<0||end<start||end>n)throw new InvalidOperationException("不能确定光标位置。");return(new string(buf,0,n),start,end);}
    static bool Composing(nint h){var c=ImmGetContext(h);try{return c!=0&&Composition(c,8,0,0)>0;}finally{if(c!=0)ImmReleaseContext(h,c);}}
    // Called only at a user-requested hotkey onset; protected fields are rejected before opening WASAPI.
    internal static bool AllowedToRecord(FocusKey key){
        if(key.Window==0||key!=Foreground())return false;
        if(key.Focus!=0&&Classic(Class(key.Focus)))return (Style(key.Focus,-16).ToInt64()&0x20)==0&&Msg(key.Focus,EM_GETPASSWORDCHAR)==0;
        var el=AutomationElement.FocusedElement;if(el==null||el.Current.ProcessId!=key.Pid)return false;
        for(int depth=0;el!=null&&depth<32;depth++){
            if(el.Current.ProcessId!=key.Pid)break;
            if(el.Current.IsPassword)return false;
            if(el.Current.NativeWindowHandle==(int)key.Window)break;
            el=TreeWalker.RawViewWalker.GetParent(el);
        }
        return key==Foreground();
    }
    static (EditorAnchor anchor,string body,ValuePattern? value) Inspect(FocusKey key){if(key.Focus==0||key!=Foreground()||Composing(key.Focus)||!AllowedToRecord(key))throw new InvalidOperationException("输入位置或输入法状态已改变。");
        string body,id;int start,end;ValuePattern? value=null;
        if(Classic(Class(key.Focus))){(body,start,end)=Native(key.Focus);id="HWND:"+Class(key.Focus);}else{
            var el=AutomationElement.FocusedElement??throw new InvalidOperationException("没有输入焦点。");var a=el.Current;
            if(a.ProcessId!=key.Pid||a.IsPassword||!a.IsEnabled||!a.HasKeyboardFocus||a.ControlType!=ControlType.Edit||!el.TryGetCurrentPattern(ValuePattern.Pattern,out var v)||((ValuePattern)v).Current.IsReadOnly||!el.TryGetCurrentPattern(TextPattern.Pattern,out var t))throw new InvalidOperationException("此控件不能安全写入。");
            var doc=((TextPattern)t).DocumentRange;body=doc.GetText(MaxText+1);if(body.Length>MaxText)throw new InvalidOperationException("目标内容过长。");value=(ValuePattern)v;
            if(value.Current.Value!=body)throw new InvalidOperationException("目标不是纯文本编辑框。");var ranges=((TextPattern)t).GetSelection();if(ranges.Length!=1)throw new InvalidOperationException("不能确认唯一选区。");
            var prefix=doc.Clone();prefix.MoveEndpointByRange(TextPatternRangeEndpoint.End,ranges[0],TextPatternRangeEndpoint.Start);start=prefix.GetText(MaxText+1).Length;var selected=ranges[0].GetText(MaxText+1);end=start+selected.Length;
            if(end>body.Length||body.Substring(start,selected.Length)!=selected)throw new InvalidOperationException("选区与原文不一致。");id=string.Join('.',el.GetRuntimeId());if(id.Length==0)throw new InvalidOperationException("控件身份未知。");}
        if(key!=Foreground())throw new InvalidOperationException("前台窗口已改变。");return(new(key.Window,key.Focus,key.Pid,id,Hash(body),start,end),body,value);}
    internal static EditorAnchor? Capture(FocusKey key){try{return Inspect(key).anchor;}catch(Exception){return null;}}
    internal static unsafe Insertion Write(EditorAnchor? anchor,string text,Insertion? replacing=null){if(anchor is null||string.IsNullOrEmpty(text)||text.Contains('\0'))throw new InvalidOperationException("没有可验证的输入位置。");
        var key=new FocusKey(anchor.Window,anchor.Focus,anchor.Pid);var (now,body,value)=Inspect(key);var expected=replacing==null?anchor:anchor with{Start=now.Start,End=now.End};
        if(now!=expected)throw new InvalidOperationException("窗口、光标或原文已变化，未写入。");
        int from=anchor.Start,to=anchor.End;
        if(replacing!=null){from=replacing.Start;to=from+replacing.Text.Length;if(anchor!=replacing.After||to>body.Length||body[from..to]!=replacing.Text)throw new InvalidOperationException("原位文字已改变。");}
        string inserted=text;if(value!=null){
            // Only write an empty field or the exact complete text previously written by us.
            if(from!=0||to!=body.Length||(replacing==null&&body.Length!=0))throw new InvalidOperationException("该应用无法定点插入；请复制定稿。");
            if(Inspect(key).anchor!=expected)throw new InvalidOperationException("输入位置已变化。");
            value.SetValue(text);
        }else{
            if(text.Contains('\n')||text.Contains('\r')){if((Style(key.Focus,-16).ToInt64()&4)==0)throw new InvalidOperationException("单行输入框不能接收多段文字。");inserted=text.ReplaceLineEndings("\r\n");}
            if(replacing!=null){Msg(key.Focus,0xB1,from,to);var check=Inspect(key).anchor;if(check!=(anchor with{Start=from,End=to}))throw new InvalidOperationException("不能确认原位选区。");}
            if(Inspect(key).anchor!=(anchor with{Start=from,End=to}))throw new InvalidOperationException("输入位置或原文已改变。");fixed(char* p=inserted)Msg(key.Focus,0xC2,1,(nint)p);}
        var after=Inspect(key).anchor;if(after.Digest!=Hash(body[..from]+inserted+body[to..]))throw new InvalidOperationException("未能确认写入结果，请检查原窗口；不会自动重试。");return new(after,from,inserted);
    }
}
