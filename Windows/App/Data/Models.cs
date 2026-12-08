using System.Diagnostics;
using System.Security.Cryptography;
using System.Text.Json;
namespace PhraseFlow;
internal sealed record ModelFile(string member,string sha256);
internal sealed record ModelSpec(string id,string title,string archive,long assetId,long size,string sha256,Dictionary<string,ModelFile> files);
internal sealed class Models {
    public readonly ModelSpec[] All=JsonSerializer.Deserialize<ModelSpec[]>(File.ReadAllText(Path.Combine(AppContext.BaseDirectory,"models.json")))!;
    readonly string root;readonly SemaphoreSlim install=new(1); readonly HashSet<string> verified=[];
    public Models(string home){root=Path.Combine(home,"Models");}
    public string Dir(string id)=>id=="extended"?Path.Combine(AppContext.BaseDirectory,"Speech"):Path.Combine(root,All.Single(x=>x.id==id).id);
    public bool Present(ModelSpec m)=>m.files.Keys.All(k=>File.Exists(Path.Combine(Dir(m.id),k)));
    static async Task Check(string p,string sha,CancellationToken ct){using var f=File.OpenRead(p);var actual=Convert.ToHexStringLower(await SHA256.HashDataAsync(f,ct));if(actual!=sha)throw new InvalidDataException("文件校验失败："+Path.GetFileName(p));}
    public async Task<string> Valid(string id,CancellationToken ct){var m=All.Single(x=>x.id==id);var d=Dir(id);if(!Present(m))throw new FileNotFoundException(m.title+"未完整安装。");lock(verified){if(verified.Contains(id))return d;}foreach(var (k,v) in m.files)await Check(Path.Combine(d,k),v.sha256,ct);lock(verified)verified.Add(id);return d;}
    // Release assets can be hundreds of MiB. A bounded range can be retried without
    // downloading the prefix again; a host without range support may return 200 on the first request.
    static async Task Download(ModelSpec m,string path,IProgress<double> progress,CancellationToken ct){
        const int rangeBytes=8*1024*1024;long done=0;var buffer=new byte[131072];var browserUrl="https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/"+m.archive+".tar.bz2";
        var assetUrl=$"https://api.github.com/repos/k2-fsa/sherpa-onnx/releases/assets/{m.assetId}";Uri? transfer=null;
        using var http=new HttpClient{Timeout=TimeSpan.FromSeconds(30)};http.DefaultRequestHeaders.UserAgent.ParseAdd("PhraseFlow/1.2");http.DefaultRequestHeaders.Accept.ParseAdd("application/octet-stream");using var dst=File.Create(path);
        while(done<m.size){var start=done;long end=Math.Min(m.size-1,start+rangeBytes-1);for(int attempt=0;;attempt++){
            ct.ThrowIfCancellationRequested();try{using var req=new HttpRequestMessage(HttpMethod.Get,transfer??new Uri(attempt==1?browserUrl:assetUrl));req.Headers.Range=new System.Net.Http.Headers.RangeHeaderValue(start,end);
                using var res=await http.SendAsync(req,HttpCompletionOption.ResponseHeadersRead,ct);res.EnsureSuccessStatusCode();if(res.Content.Headers.ContentType?.MediaType?.Contains("json")==true)throw new IOException("下载服务未返回模型文件。");long expected;
                if(res.StatusCode==System.Net.HttpStatusCode.PartialContent){var r=res.Content.Headers.ContentRange;if(r?.From!=start||r.To!=end||r.Length!=m.size)throw new InvalidDataException("服务器返回的模型分段不符。");expected=end-start+1;}
                else if(res.StatusCode==System.Net.HttpStatusCode.OK&&start==0)expected=m.size;else throw new InvalidDataException("此服务器不能续传模型。");
                if(res.RequestMessage?.RequestUri is {Scheme:"https"} final && final.Host.EndsWith(".githubusercontent.com",StringComparison.OrdinalIgnoreCase))transfer=final;
                if(res.Content.Headers.ContentLength is long len&&len!=expected)throw new InvalidDataException("模型分段大小不符。");
                using var src=await res.Content.ReadAsStreamAsync(ct);using var idle=CancellationTokenSource.CreateLinkedTokenSource(ct);long read=0;
                while(read<expected){idle.CancelAfter(TimeSpan.FromSeconds(40));int n=await src.ReadAsync(buffer.AsMemory(0,(int)Math.Min(buffer.Length,expected-read)),idle.Token);if(n==0)throw new EndOfStreamException("模型下载不完整。");await dst.WriteAsync(buffer.AsMemory(0,n),ct);read+=n;progress.Report((start+read)/(double)m.size*.86);}
                done=start+read;break;
            }catch(Exception e) when(attempt<2&&!ct.IsCancellationRequested&&e is HttpRequestException or IOException or OperationCanceledException){transfer=null;dst.SetLength(start);dst.Position=start;await Task.Delay((attempt+1)*500,ct);}
        }}
    }
    public async Task Install(ModelSpec m,IProgress<double> progress,CancellationToken ct,string? archive=null){if(m.id=="extended")throw new InvalidOperationException("内置模型随安装包提供。");await install.WaitAsync(ct);var work=Path.Combine(root,".install-"+Guid.NewGuid().ToString("N"));try{if(Present(m)){await Valid(m.id,ct);return;}Directory.CreateDirectory(work);var a=Path.Combine(work,"archive");var stage=Path.Combine(work,"files");Directory.CreateDirectory(stage);
        if(archive==null)await Download(m,a,progress,ct);else{
            // Copy into our own staging directory: validate and extract exactly the same bytes.
            using var input=new FileStream(archive,FileMode.Open,FileAccess.Read,FileShare.Read);if(input.Length!=m.size)throw new InvalidDataException("不是此模型的完整归档。");
            using var output=File.Create(a);await input.CopyToAsync(output,ct);progress.Report(.86);
        }
        await Check(a,m.sha256,ct);var pi=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,"tar.exe")){UseShellExecute=false,CreateNoWindow=true};foreach(var s in new[]{"-xjf",a,"-C",stage,"--strip-components","1"})pi.ArgumentList.Add(s);foreach(var f in m.files.Values)pi.ArgumentList.Add(m.archive+"/"+f.member);
        using(var proc=Process.Start(pi)??throw new IOException("无法展开模型。")){try{await proc.WaitForExitAsync(ct);}catch(OperationCanceledException){if(!proc.HasExited)proc.Kill();await proc.WaitForExitAsync();throw;}if(proc.ExitCode!=0)throw new InvalidDataException("模型解包失败。");}
        foreach(var(k,v) in m.files){var source=Path.Combine(stage,v.member);await Check(source,v.sha256,ct);if(k!=v.member)File.Move(source,Path.Combine(stage,k));}ct.ThrowIfCancellationRequested();Directory.Move(stage,Dir(m.id));lock(verified)verified.Add(m.id);progress.Report(1);
    }finally{try{if(Directory.Exists(work))Directory.Delete(work,true);}finally{install.Release();}}}
    public void Remove(string id,string active){if(id=="extended"||id==active||!install.Wait(0))throw new InvalidOperationException("请先切换到其他模型并等待下载结束。");try{var path=Dir(id);if(Directory.Exists(path))Directory.Delete(path,true);lock(verified)verified.Remove(id);}finally{install.Release();}}
}
