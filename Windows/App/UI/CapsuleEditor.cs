using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Input;
using System.Windows.Interop;
using C=System.Windows.Controls;
using M=System.Windows.Media;
using W=System.Windows;

namespace PhraseFlow;
// Listening, preview and one-click actions stay nonactivating. Only the pencil opts into keyboard focus.
internal sealed partial class Capsule {
    const long NoActivate=0x08000000, ToolWindow=0x80;
    [DllImport("user32")] static extern bool SetForegroundWindow(nint window);
    readonly C.TextBox field=new(){AcceptsReturn=true,TextWrapping=W.TextWrapping.Wrap,MinLines=2,MaxLines=5,
        VerticalScrollBarVisibility=C.ScrollBarVisibility.Auto,Visibility=W.Visibility.Collapsed,Margin=new(2,7,1,0),Padding=new(9,2,4,3),BorderThickness=new(2,0,0,0)};
    Guid? editId; string openingText=""; nint returnWindow; bool composingText;
    internal bool EditingInline=>editId.HasValue;
    void PrepareEditor(){
        var template=new C.ControlTemplate(typeof(C.TextBox)){VisualTree=EditorHost()};field.Template=template;
        AutomationProperties.SetName(field,"胶囊草稿"); stack.Children.Add(field);
        PreviewKeyDown+=(_,e)=>{
            if(!EditingInline||composingText||e.Key==Key.ImeProcessed)return;
            bool ctrl=Keyboard.Modifiers==ModifierKeys.Control;
            if(ctrl&&(e.Key==Key.Enter||e.Key==Key.S)){e.Handled=true;FinishInline(true);}
            else if(e.Key==Key.Escape&&Keyboard.Modifiers==ModifierKeys.None){e.Handled=true;FinishInline(false);}
        };
        field.AddHandler(TextCompositionManager.PreviewTextInputStartEvent,new TextCompositionEventHandler((_,_)=>composingText=true),true);
        field.AddHandler(TextCompositionManager.TextInputEvent,new TextCompositionEventHandler((_,_)=>composingText=false),true);
    }
    static W.FrameworkElementFactory EditorHost(){
        // Keep WPF's TextBox editor, IME, selection, and scrolling. Only the chrome is shared with the capsule.
        var chrome=new W.FrameworkElementFactory(typeof(C.Border));chrome.SetValue(C.Border.CornerRadiusProperty,new W.CornerRadius(0));
        foreach(var property in new[]{C.Border.BackgroundProperty,C.Border.BorderBrushProperty,C.Border.BorderThicknessProperty,C.Border.PaddingProperty})
            chrome.SetBinding(property,new System.Windows.Data.Binding(property.Name){RelativeSource=System.Windows.Data.RelativeSource.TemplatedParent});
        var host=new W.FrameworkElementFactory(typeof(C.ScrollViewer),"PART_ContentHost");chrome.AppendChild(host);return chrome;
    }
    void EditorStyle(bool editing){
        var style=Get(handle,-20).ToInt64(); Set(handle,-20,(nint)(editing?style&~NoActivate:style|NoActivate));
        SetWindowPos(handle,0,0,0,0,0,0x37); // FRAMECHANGED | NOACTIVATE | NOZORDER | NOMOVE | NOSIZE
        Focusable=editing;
    }
    void BeginInline(){
        if(EditingInline)return;
        if(d.Phase==Phase.Result)d.EditResult();
        if(d.Phase!=Phase.Review||d.HistorySession||d.EditingId is not {} id||handle==0)return;
        editId=id;openingText=field.Text=d.Text;composingText=false;returnWindow=TargetInput.GetForegroundWindow();
        // Never choose a new destination for this dictation or force focus back to an unrelated window.
        if(returnWindow!=d.ScreenWindow&&returnWindow!=deskWindow)returnWindow=0;
        EditorStyle(true);Refresh();
        Activate();if(TargetInput.GetForegroundWindow()!=handle)SetForegroundWindow(handle);
        if(TargetInput.GetForegroundWindow()!=handle||!field.Focus()){EndInline(true);Refresh();d.Note("未取得编辑焦点，请在听写页修改。");return;}
        field.CaretIndex=field.Text.Length;field.ScrollToEnd();
    }
    void FinishInline(bool apply){
        if(!EditingInline||composingText)return;
        if(apply&&d.Text!=openingText){d.Note("草稿已在别处修改，请复制需要保留的文字。");return;}
        if(apply&&string.IsNullOrWhiteSpace(field.Text)){field.Focus();return;}
        var id=editId;var edited=field.Text;
        // WPF exposes paragraph breaks as CRLF; keep the spelling of an unchanged draft intact.
        if(edited.ReplaceLineEndings("\n")==openingText.ReplaceLineEndings("\n"))edited=openingText;
        else edited=edited.ReplaceLineEndings("\n");
        EndInline(true);
        if(apply&&d.Phase==Phase.Review&&d.EditingId==id){d.EndManualEdit();d.Edit(edited);d.EndManualEdit();}
        Refresh(); // Still in Review. Only the separate confirmation can save or deliver.
    }
    void EndInline(bool restore){
        var back=returnWindow;returnWindow=0;editId=null;composingText=false;openingText="";
        var foreground=TargetInput.GetForegroundWindow()==handle;EditorStyle(false);field.Visibility=W.Visibility.Collapsed;field.Text="";
        if(restore&&foreground&&back!=0)SetForegroundWindow(back); // No fallback: never activate another editor.
    }
    void PaintEditor(){field.FontFamily=body.FontFamily;field.FontSize=body.FontSize;field.FontWeight=body.FontWeight;field.Foreground=field.CaretBrush=Foreground;
        field.SelectionBrush=W.SystemColors.HighlightBrush;field.BorderBrush=head.Foreground;field.Background=W.SystemParameters.HighContrast?W.SystemColors.WindowBrush:M.Brushes.Transparent;}
}
