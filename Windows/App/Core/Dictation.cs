using System.Diagnostics;
using System.Text.Json.Nodes;
using Microsoft.UI.Dispatching;
using NAudio.Wave;

namespace PhraseFlow;
internal enum Phase { Idle, Arming, Listening, Finishing, Review, Saving, Result, Replaying }
internal sealed class Dictation : IDisposable {
    public readonly Store Store; public readonly Models Models; readonly Kernel kernel; readonly DispatcherQueue ui;readonly bool fileOnly;
    public Phase Phase {get;private set;} public string Text {get;private set;}=""; public string Status {get;private set;}="就绪";public string Notice {get;private set;}=""; public bool CanReplace=>receipt!=null&&allowDelivery; public bool HideResult {get;private set;} public bool CanDeliver=>allowDelivery&&(receipt!=null||target!=null); public string ReviewLevel=>record?.Level??Store.Options.Level; public bool EditingHistory=>fromHistory; public bool HistorySession {get;private set;} public bool HasTextChanges=>original!=Text; public bool FileOnly=>fileOnly; string? FormatSource=>record?.Source??(fromHistory?record?.Text:null); public bool CanFormat=>FormatSource!=null; public bool CanReplay=>record?.Chapters>0; public string Mark {get;private set;}="";
    public bool HandsFree {get;private set;}
    public bool ReviewOnStop=>Store.Options.Overlay&&(HandsFree?Store.Options.TapReview:Store.Options.HoldReview);
    public float Meter {get;private set;} public double Seconds {get;private set;} public JsonArray Choices {get;private set;}=[];
    public nint ScreenWindow {get;private set;} public Guid? EditingId=>record?.Id; public bool Busy=>Phase is not (Phase.Idle or Phase.Result); public event Action? Changed;
    readonly ReviewTap reviewTap=new(); bool externalReview;
    Take? record; Chapters? spool; IAudioSource? mic; CancellationTokenSource? job; EditorAnchor? target;Insertion? receipt; FocusKey focus;string destination="",baseline="",original="";
    (Guid id,string app,DateTimeOffset at)? last; bool stopWhenReady,heldOrigin,forceReview,fromHistory,allowDelivery;readonly HashSet<string> picks=[];
    sealed record Snapshot(string Text,JsonArray Choices,string[] Picks,string Level,string? Source);
    readonly List<Snapshot> undos=[]; bool manualGroup; Task? worker;public bool Running=>worker is {IsCompleted:false};
    public Dictation(Store s,DispatcherQueue q,bool fileOnly=false){this.fileOnly=fileOnly;Store=s;ui=q;Models=new(s.Root);kernel=new();Chapters.Recover(s);if(s.CleanupWarning!=null)Note(s.CleanupWarning);}
    public void ChangedLook()=>Changed?.Invoke();
    public void Note(string s){Notice=Status=s;Changed?.Invoke();}
    void Set(Phase phase,string status,bool notice=false){Phase=phase;Status=status;Notice=notice?status:"";Meter=0;Changed?.Invoke();}
    JsonObject Options(string op,string[] context){var c=Store.Options;return new(){["op"]=op,["level"]=record?.Level??c.Level,["proof"]=c.Proof,["terms"]=Store.Data.Terms.DeepClone(),["learned"]=c.Memory?Store.Data.Learned.DeepClone():new JsonArray(),["frequency"]=c.KeepText&&c.Collect?Store.Data.Frequency?.DeepClone():null,["previous"]=ArrayOf(context),["disabled"]=ArrayOf(c.Disabled),["hidden"]=ArrayOf(c.Hidden),["blocked"]=ArrayOf(c.Blocked)};}
    static JsonArray ArrayOf(IEnumerable<string> values)=>new(values.Select(x=>(JsonNode?)JsonValue.Create(x)).ToArray());
    static JsonArray List(JsonObject o,string k)=>(JsonArray?)o[k]?.DeepClone()??[];
    static string Str(JsonObject o,string k)=>o[k]?.GetValue<string>()??"";
    void Clean(){HideResult=false;reviewTap.Reset();externalReview=false;spool?.Dispose();spool=null;job?.Dispose();job=null;target=null;receipt=null;record=null;Choices=[];picks.Clear();undos.Clear();manualGroup=false;HistorySession=fromHistory=false;Mark=Text=baseline=original="";Seconds=0;}
    bool CanApprove=>externalReview&&!fromHistory&&(Phase==Phase.Review||Phase==Phase.Finishing&&forceReview);
    public void Press(bool available,bool workspace=false){reviewTap.Press(record?.Id,available&&CanApprove);if(!available)return;
        if(Phase is Phase.Arming or Phase.Listening){heldOrigin=false;Stop(ReviewOnStop);return;}
        if(Phase is Phase.Review or Phase.Finishing){heldOrigin=false;return;}
        if(!Busy){heldOrigin=true;Begin(!workspace,held:true);}}
    public void Release(long elapsed,bool available){
        reviewTap.Release(record?.Id,elapsed,available&&CanApprove);
        if(heldOrigin&&Phase is (Phase.Listening or Phase.Arming)){
            if(elapsed>=230)Stop(ReviewOnStop);
            else{HandsFree=true;Changed?.Invoke();}
        }
        heldOrigin=false;if(Phase==Phase.Review&&reviewTap.Take(record?.Id))_ = ApproveShortcut();}
    async Task ApproveShortcut(){
        if(!CanApprove||Phase!=Phase.Review)return;
        // A shortcut must not turn a request to type into silently saving the draft instead.
        if(allowDelivery&&target==null){Note("原输入位置不可用，可复制定稿。");return;}
        await Accept(true);
    }
    public async void Begin(bool external=false,string? wave=null,bool held=false){if(Busy||!Store.Options.Welcomed||fileOnly&&wave==null)return;Clean();HandsFree=!held;externalReview=external;stopWhenReady=false;var c=Store.Options;focus=external?TargetInput.Foreground():default;ScreenWindow=focus.Window;
        destination=external&&focus.Pid!=0?focus.Pid.ToString():"workspace";var now=DateTimeOffset.Now;Guid? group=null;
        if(c.KeepText&&c.Context)group=last is {} l&&l.app==destination&&(now-l.at).TotalSeconds is >=0 and <=180&&Store.Data.History.FirstOrDefault(x=>x.Text!=null)?.Group==l.id?l.id:Guid.NewGuid();
        record=new(){Group=group,Level=c.Level};allowDelivery=external&&c.AutoInsert;forceReview=!external;var key=focus;
        var q=Options("open",Store.Previous(Store.Data.History,group));var model=c.Model;q["model"]=model;job=new();var token=job.Token;
        try{if(external){Set(Phase.Arming,"正在确认原输入位置…");
                var inspection=await Task.Run(()=>{bool ok=TargetInput.AllowedToRecord(key);return (ok,anchor:ok&&allowDelivery?TargetInput.Capture(key):null);}).WaitAsync(TimeSpan.FromSeconds(2),token);
                if(token.IsCancellationRequested||stopWhenReady){Clean();Set(Phase.Idle,"听写尚未开始；没有录音。");return;}
                if(!inspection.ok){Clean();Set(Phase.Idle,"此窗口不支持全局听写。可从听写页开始。",true);return;}target=inspection.anchor;
            }mic=wave==null?new Capture():new WaveSource(wave);if(c.KeepAudio&&c.AudioLimit>0)spool=new(Store,record.Id,c.Compact);mic.Start();Set(Phase.Listening,"正在听写 · "+mic.DeviceName);worker=Listen(mic,spool,q,model,token);}
        catch(Exception e){mic?.Dispose();mic=null;Clean();Set(Phase.Idle,token.IsCancellationRequested?"已取消听写。":"无法开始听写："+e.Message,true);}}
    async Task Listen(IAudioSource capture,Chapters? clips,JsonObject q,string model,CancellationToken token){long frames=0;string preview="";string? fault=null;JsonObject? h=null;
        try{h=await Task.Run(async()=>{q["path"]=await Models.Valid(model,token);token.ThrowIfCancellationRequested();kernel.Call(q);var tick=Stopwatch.StartNew();string mark="";
            await foreach(var a in capture.Reader.ReadAllAsync(token)){token.ThrowIfCancellationRequested();clips?.Feed(a);frames+=a.Length;var r=kernel.Feed(a,true);if(r!=null){preview=Str(r,"stable")+Str(r,"tail");if(r["from"]!=null)mark=Str(r,"from")+" → "+Str(r,"to");}
                if(tick.ElapsedMilliseconds>=75){tick.Restart();string text=preview,m=mark;double sec=frames/16000d;float energy=a.Length==0?0:Math.Clamp(MathF.Sqrt(a.Sum(x=>x*x)/a.Length)*6,0,1);ui.TryEnqueue(()=>{if(Phase==Phase.Listening){Text=text;Meter=energy;Seconds=sec;Mark=m;Changed?.Invoke();}});}}
            clips?.Finish();return kernel.Call(new{op="end"});},token);fault=capture.Fault;}
        catch(OperationCanceledException) when(token.IsCancellationRequested){}catch(Exception e){fault=e.Message;}
        finally{capture.Dispose();mic=null;}
        if(token.IsCancellationRequested){Clean();Set(Phase.Idle,"已取消；本段未保存。");return;}
        Seconds=frames/16000d;Text=h!=null?Str(h,"text"):preview;original=baseline=Text;Mark="";Choices=h!=null?List(h,"choices"):[];record!.Raw=h!=null?Str(h,"raw"):null;record.Source=h!=null?Str(h,"source"):null;record.Seconds=Seconds;
        if(string.IsNullOrWhiteSpace(Text)){Clean();Set(Phase.Idle,fault??"没有听清，本段未保存。",true);return;}
        if(!string.IsNullOrWhiteSpace(record.Raw))original=record.Raw;
        if(fault!=null){externalReview=false;reviewTap.Reset();}forceReview|=fault!=null||!allowDelivery||target==null;
        Set(Phase.Review,fault??(allowDelivery&&target==null?"未取得可验证的输入位置；定稿可复制。":"待审阅"),fault!=null||allowDelivery&&target==null);if(!forceReview)await Accept(true,closeCapsule:false);else if(reviewTap.Take(record.Id))await ApproveShortcut();}
    public void Stop(bool review=true){if(Phase==Phase.Arming){stopWhenReady=true;forceReview|=review;return;}if(Phase!=Phase.Listening)return;forceReview|=review;Set(Phase.Finishing,"正在整理最后一句…");mic?.Stop();}
    public void Interrupt(){reviewTap.Reset();externalReview=false;if(Phase==Phase.Arming)job?.Cancel();else if(Phase==Phase.Listening)Stop(true);else if(Phase==Phase.Replaying)job?.Cancel();allowDelivery=false;target=null;receipt=null;}
    public void Cancel(){if(Phase is Phase.Arming or Phase.Listening or Phase.Finishing or Phase.Replaying){job?.Cancel();mic?.Stop();return;}if(Phase==Phase.Saving)return;Clean();Set(Phase.Idle,"已关闭草稿。");}
    public void Edit(string next){if(Phase!=Phase.Review||next==Text)return;if(!manualGroup){Remember();manualGroup=true;}Text=next;Choices=[];picks.Clear();Mark="手动校订";Changed?.Invoke();}
    public void EndManualEdit()=>manualGroup=false;
    void Remember(){manualGroup=false;if(undos.Count==32)undos.RemoveAt(0);undos.Add(new(Text,(JsonArray)Choices.DeepClone(),picks.ToArray(),ReviewLevel,record?.Source));}
    public void Choose(JsonNode[] selected){if(Phase!=Phase.Review||selected.Length==0)return;var r=kernel.Call(new{op="choose",text=Text,choices=Choices,picked=selected});Remember();Text=Str(r,"text");Choices=List(r,"choices");foreach(var s in selected)picks.Add(s["word"]!.ToString());Mark="已采用候选";Changed?.Invoke();}
    public void Undo(){if(Phase==Phase.Review&&undos.Count>0&&record!=null){var state=undos[^1];undos.RemoveAt(undos.Count-1);manualGroup=false;Text=state.Text;Choices=state.Choices;record.Level=state.Level;record.Source=state.Source;picks.Clear();picks.UnionWith(state.Picks);Mark="已撤销";Changed?.Invoke();}}
    public bool CanUndo=>undos.Count>0; public JsonArray Diff()=>List(kernel.Call(new{op="diff",before=original,text=Text}),"pieces");
    public void EditResult(){if(Phase!=Phase.Result||record==null)return;reviewTap.Reset();externalReview=false;fromHistory=Store.Data.History.Any(x=>x.Id==record.Id);baseline=original=Text;undos.Clear();manualGroup=false;Set(Phase.Review,"修改定稿");}
    public void CancelResultEdit(){
        if(Phase!=Phase.Review||record==null||Text!=original)return;
        Set(Phase.Result,"定稿未改动。");
    }
    public void ChooseResult(JsonNode choice){
        if(Phase==Phase.Result)EditResult();
        Choose([choice]);
    }
    public async Task Accept(bool deliver,bool closeCapsule=true){if(Phase!=Phase.Review||record==null||string.IsNullOrWhiteSpace(Text))return;var take=record;var c=Store.Options;var text=Text;Set(Phase.Saving,"正在保存定稿…");
        try{var q=Options("learn",[]);q["id"]=take.Id.ToString();q["before"]=baseline;q["text"]=text;q["source"]=take.Raw??baseline;q["collect"]=c.KeepText&&c.Collect;q["learning"]=c.Memory;q["confirmed"]=ArrayOf(picks);
            var evidence=c.Memory||c.Collect?await Task.Run(()=>kernel.Call(q)):null;int count=take.Chapters;
            if(spool!=null&&c.KeepAudio&&c.AudioLimit>0){spool.Finish();spool.Recoverable(take with{Text=c.KeepText?text:null,Raw=c.KeepText?take.Raw:null,Source=c.KeepText?take.Source:null,Group=c.KeepText&&c.Context?take.Group:null,Choices=c.KeepText?(JsonArray)Choices.DeepClone():[],Chapters=spool.Count});count=spool.Publish();}
            try{Store.Change(s=>{
                var i=s.History.FindIndex(x=>x.Id==take.Id);
                if(HistorySession){
                    if(i<0||s.History[i].Text!=take.Text||s.History[i].Chapters!=take.Chapters)throw new InvalidOperationException("原记录已变化，请取消后重新打开。");
                    if(s.History[i].Text==null&&!c.KeepText)throw new InvalidOperationException("文字保存已关闭；可复制复核结果。");
                }
                if(evidence!=null){if(c.Memory)s.Learned=List(evidence,"learned");if(c.KeepText&&c.Collect){s.Frequency=(JsonObject)evidence["frequency"]!.DeepClone();s.Words=List(evidence,"words");}}
                // Retention switches govern new dictation; editing an existing written entry must not erase it.
                bool keepText=c.KeepText||(i>=0&&s.History[i].Text!=null);
                var row=take with{Text=keepText?text:null,Raw=keepText?take.Raw:null,Source=keepText?take.Source:null,Group=keepText&&c.Context?take.Group:null,Choices=keepText?(JsonArray)Choices.DeepClone():[],Chapters=count};
                if(i>=0)s.History[i]=row;else if(!fromHistory)s.History.Insert(0,row);});}catch{spool?.Unpublish();throw;}
            take.Chapters=count;spool?.MarkCommitted();spool?.Dispose();spool=null;if(!fromHistory)last=c.KeepText&&c.Context&&take.Group is {} g?(g,destination,DateTimeOffset.Now):null;
        }catch(Exception e){Set(Phase.Review,"保存失败，草稿保留："+e.Message,true);return;}
        if(HistorySession){Clean();Set(Phase.Idle,"修改已保存。");return;}
        string note="定稿已就绪。";
        bool deliveryFailed=false;
        if(deliver&&CanDeliver){
            var anchor=receipt?.After??target;
            var previous=receipt;
            if(previous?.Text.ReplaceLineEndings("\n")==text.ReplaceLineEndings("\n")){
                note="原处文字未改动。";
            }else{
                // An ambiguous transmission must never be retried automatically.
                target=null;
                receipt=null;
                allowDelivery=false;
                try{
                    receipt=await Task.Run(()=>TargetInput.Write(anchor,text,previous));
                    allowDelivery=true;
                    note=previous==null?"已写入原输入位置。":"已替换原处文字。";
                }catch(Exception e){
                    deliveryFailed=true;
                    note=e.Message+" 定稿可复制。";
                }
            }
        }
        HideResult=closeCapsule&&!deliveryFailed;
        Set(Phase.Result,note+(Store.CleanupWarning??""),deliveryFailed||Store.CleanupWarning!=null);}
    public void Open(Take row){if(Busy)return;Clean();record=row with{};HistorySession=fromHistory=true;allowDelivery=false;original=baseline=Text=row.Text??"";Choices=(JsonArray)row.Choices.DeepClone();Seconds=row.Seconds;Set(Phase.Review,"正在审阅历史，不会自动写入其他应用。");}
    public void Format(string level){if(Phase!=Phase.Review||record==null||FormatSource is not {} source)return;var q=Options("render",[]);q["level"]=level;q["text"]=source;var r=kernel.Call(q);Remember();record.Source=source;record.Level=level;Text=Str(r,"text");Choices=[];picks.Clear();Mark="已整理";Changed?.Invoke();}
    public async Task Replay(){if(Phase!=Phase.Review||record==null||record.Chapters==0)return;var row=record;string[] files=Chapters.Tracks(Store,row);var model=Store.Options.Model;var previous=Store.Options.Context&&Store.Options.KeepText?Store.Previous(Store.Data.History.SkipWhile(x=>x.Id!=row.Id).Skip(1),row.Group):[];
        var q=Options("open",previous);q["deep"]=true;q["model"]=model;var old=Text;job?.Dispose();job=new();var ct=job.Token;Set(Phase.Replaying,"正在增强识别…");try{
            var result=await Task.Run(async()=>{var path=await Models.Valid(model,ct);var alternate=await Models.Valid("extended",ct);q["path"]=path;kernel.Call(q);
                var sizes=files.Select(f=>new FileInfo(f).Length).ToArray();long total=sizes.Sum(),done=0;int pct=-1;
                void Read(int pass){for(int i=0;i<files.Length;i++){using var w=new WaveFileReader(files[i]);if(w.WaveFormat.Encoding!=WaveFormatEncoding.Pcm||w.WaveFormat.BitsPerSample!=16||w.WaveFormat.Channels!=1||w.WaveFormat.SampleRate!=16000||w.Length<=0||w.Length%2!=0||new FileInfo(files[i]).Length!=sizes[i])throw new IOException("录音分节不完整，原稿未改动。");var buf=new byte[8192];int n;long actual=0;while((n=w.Read(buf,0,buf.Length))>0){ct.ThrowIfCancellationRequested();var a=new float[n/2];for(int j=0;j<a.Length;j++)a[j]=BitConverter.ToInt16(buf,2*j)/32768f;kernel.Feed(a,false);done+=n;actual+=n;var next=(int)(done*100/(2*total));if(next!=pct){pct=next;ui.TryEnqueue(()=>{if(Phase==Phase.Replaying)Note((pass==0?"上下文重听":"独立无提示复核")+$" · {next}%");});}}if(actual!=w.Length)throw new IOException("录音提前结束。");}}
                try{Read(0);kernel.Call(new{op="end"});ct.ThrowIfCancellationRequested();kernel.Call(new{op="witness",path=alternate,model="extended"});Read(1);ct.ThrowIfCancellationRequested();return kernel.Call(new{op="reconcile",text=old});}finally{kernel.Call(new{op="cancel"});}},ct);
            ct.ThrowIfCancellationRequested();Remember();Text=Str(result,"text");Choices=List(result,"choices");row.Source=Str(result,"source");Mark="增强预览";Set(Phase.Review,"复核完成；确认后才会更新历史。");
        }catch(OperationCanceledException){Set(Phase.Review,"已取消复核，原稿不变。",true);}catch(Exception e){Set(Phase.Review,e.Message,true);}}
    public JsonObject Query(object req)=>kernel.Call(req);
    public void Dispose(){if(Running||Phase is Phase.Replaying or Phase.Saving)throw new InvalidOperationException("请等待听写处理结束。");Clean();kernel.Dispose();}
}
