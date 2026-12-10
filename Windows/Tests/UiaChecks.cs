using System.Diagnostics;
using System.IO.Pipes;
using System.Text;
using System.Text.Json;
using W=System.Windows;
using C=System.Windows.Controls;
using A=System.Windows.Automation;

namespace PhraseFlow;
internal static partial class Checks {
    // A second process owns real WPF providers (its controls share one HWND). Do not target user applications.
    static void UiaEditor(string pipe) {
        using var client=new NamedPipeClientStream(".",pipe,PipeDirection.InOut);client.Connect(10000);
        using var output=new StreamWriter(client,new UTF8Encoding(false),leaveOpen:true){AutoFlush=true};using var input=new StreamReader(client,Encoding.UTF8,leaveOpen:true);
        var panel=new C.StackPanel();var first=new C.TextBox();var other=new C.TextBox();var secret=new C.PasswordBox();var readOnly=new C.TextBox{IsReadOnly=true,Text="只读"};
        foreach(var c in new C.Control[]{first,other,secret,readOnly}){c.Margin=new(4);panel.Children.Add(c);}
        var app=new W.Application();var w=new W.Window{Title="如流 · 隔离输入验收",Width=280,Height=180,Topmost=true,ShowInTaskbar=false,Content=panel};
        int enter=0;w.PreviewKeyDown+=(_,e)=>{if(e.Key==System.Windows.Input.Key.Enter)enter++;};
        w.ContentRendered+=(_,_)=>{w.Activate();first.Focus();output.WriteLine("READY");_=Task.Run(()=>{
            try{string? cmd;while((cmd=input.ReadLine())!=null){if(cmd=="CLOSE")break;w.Dispatcher.Invoke(()=>{switch(cmd){case "OTHER":other.Focus();break;case "FIRST":first.Focus();break;case "SECRET":secret.Focus();break;case "READONLY":readOnly.Focus();break;}
                output.WriteLine(JsonSerializer.Serialize(new{first=first.Text,other=other.Text,enter}));});}}catch(IOException){}finally{w.Dispatcher.BeginInvoke(new Action(w.Close));}});};app.Run(w);
    }
    static void UiaExternal(){string pipe="PhraseFlow.UIA."+Guid.NewGuid().ToString("N");using var server=new NamedPipeServerStream(pipe,PipeDirection.InOut,1,PipeTransmissionMode.Byte,PipeOptions.Asynchronous|PipeOptions.CurrentUserOnly);
        var pi=new ProcessStartInfo(Environment.ProcessPath!){UseShellExecute=false,CreateNoWindow=true};pi.ArgumentList.Add("--uia-editor");pi.ArgumentList.Add(pipe);using var child=Process.Start(pi)!;
        try{using var limit=new CancellationTokenSource(15000);server.WaitForConnectionAsync(limit.Token).GetAwaiter().GetResult();using var read=new StreamReader(server,Encoding.UTF8,leaveOpen:true);using var write=new StreamWriter(server,new UTF8Encoding(false),leaveOpen:true){AutoFlush=true};if(read.ReadLine()!="READY")throw new IOException("WPF editor did not start");
            JsonElement Send(string command){write.WriteLine(command);return JsonSerializer.Deserialize<JsonElement>(read.ReadLine()!);}
            FocusKey Key(){var key=TargetInput.Foreground();if(key.Pid!=child.Id)throw new Exception("Isolated WPF editor not foreground; no input sent.");return key;}
            EditorAnchor? Snap()=>TargetInput.Capture(Key());bool Rejected(Action act){try{act();return false;}catch(InvalidOperationException){return true;}}
            var anchor=Snap();Ok(anchor!=null&&!anchor.Runtime.StartsWith("HWND:")&&anchor.Start==0&&anchor.End==0,"UIA captures WPF empty edit and its runtime identity");
            Send("OTHER");var neighbor=Snap();Ok(neighbor!=null&&neighbor.Focus==anchor!.Focus&&neighbor.Runtime!=anchor.Runtime&&Rejected(()=>TargetInput.Write(anchor,"勿写")),"UIA rejects same HWND with another focused control");
            Send("FIRST");var receipt=TargetInput.Write(Snap(),"定稿与 AI");var state=Send("READ");Ok(receipt.Text=="定稿与 AI"&&state.GetProperty("first").GetString()==receipt.Text&&state.GetProperty("other").GetString()==""&&state.GetProperty("enter").GetInt32()==0,"UIA inserts into verified empty field, without Enter or sibling change");
            Ok(Rejected(()=>TargetInput.Write(Snap(),"保留已有内容"))&&Send("READ").GetProperty("first").GetString()==receipt.Text,"UIA refuses whole-value overwrite in a nonempty control");
            var updated=TargetInput.Write(receipt.After,"修订稿与 AI",receipt);
            Ok(Send("READ").GetProperty("first").GetString()==updated.Text,"UIA replaces the exact complete text from its previous write");
            Send("READONLY");Ok(Snap()==null,"UIA refuses read-only field");Send("SECRET");Ok(Snap()==null&&!TargetInput.AllowedToRecord(Key()),"UIA password blocks recording and delivery");write.WriteLine("CLOSE");}
        finally{if(!child.WaitForExit(2000))child.Kill();}}
}
