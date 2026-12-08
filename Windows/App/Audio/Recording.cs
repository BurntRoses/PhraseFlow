using NAudio.Wave;
using NAudio.CoreAudioApi;
using NAudio.CoreAudioApi.Interfaces;
using System.Threading.Channels;
namespace PhraseFlow;

// WASAPI shared-mode format conversion happens before the bounded producer queue.
// No model, disk operation or UI dispatcher is called by DataAvailable.
internal sealed class Capture : IAudioSource, IMMNotificationClient {
    readonly MMDeviceEnumerator devices=new();readonly MMDevice device;readonly WasapiCapture mic;
    readonly Channel<float[]> queue=Channel.CreateBounded<float[]>(new BoundedChannelOptions(192){SingleReader=true,SingleWriter=false,FullMode=BoundedChannelFullMode.Wait});
    public ChannelReader<float[]> Reader=>queue.Reader;public string? Fault {get;private set;}int stopped;public string DeviceName=>device.FriendlyName;
    public Capture(){device=devices.GetDefaultAudioEndpoint(DataFlow.Capture,Role.Console);mic=new WasapiCapture(device,true,40){WaveFormat=WaveFormat.CreateIeeeFloatWaveFormat(16000,1)};
        mic.DataAvailable+=(_,e)=>{if(e.BytesRecorded==0)return;var a=new float[e.BytesRecorded/4];Buffer.BlockCopy(e.Buffer,0,a,0,a.Length*4);if(!queue.Writer.TryWrite(a)&&Volatile.Read(ref stopped)==0)EndWith("解码跟不上录音，已停止；本段只能审阅。");};
        mic.RecordingStopped+=(_,e)=>{if(e.Exception!=null)Fault="麦克风已中断："+e.Exception.Message;queue.Writer.TryComplete();};
    }
    public void Start(){devices.RegisterEndpointNotificationCallback(this);mic.StartRecording();}
    void EndWith(string reason){if(Interlocked.Exchange(ref stopped,1)!=0)return;Fault=reason;queue.Writer.TryComplete();ThreadPool.QueueUserWorkItem(_=>{try{mic.StopRecording();}catch(ObjectDisposedException){}});}
    public void Stop(){if(Interlocked.Exchange(ref stopped,1)==0)mic.StopRecording();}
    public void Dispose(){try{devices.UnregisterEndpointNotificationCallback(this);}finally{mic.Dispose();device.Dispose();devices.Dispose();queue.Writer.TryComplete();}}
    public void OnDefaultDeviceChanged(DataFlow flow,Role role,string id){if(flow==DataFlow.Capture && role==Role.Console && id!=device.ID)EndWith("输入设备已切换。本次听写保留，下一段使用新麦克风。");}
    public void OnDeviceStateChanged(string id,DeviceState state){if(id==device.ID && state!=DeviceState.Active)EndWith("麦克风已断开，本次听写保留。");}
    public void OnDeviceRemoved(string id){if(id==device.ID)EndWith("麦克风已移除。");} public void OnDeviceAdded(string id){}public void OnPropertyValueChanged(string id,PropertyKey key){}
}
// Upstream QuietRun: once silence reaches four seconds keep its first .75 s and last .5 s.
internal sealed class QuietRun(bool enabled) {
    readonly List<float> prefix=[];readonly float[] ring=new float[8000];int cursor;bool shorted;float floor=.00012f;
    public void Feed(float[] input,Action<float[],int,int> output){if(!enabled){output(input,0,input.Length);return;}for(int i=0;i<input.Length;i+=320){int end=Math.Min(input.Length,i+320);float sum=0,peak=0;for(int j=i;j<end;j++){float v=input[j];sum+=v*v;peak=Math.Max(peak,Math.Abs(v));}float rms=MathF.Sqrt(sum/(end-i)),threshold=Math.Clamp(floor*1.65f,.00016f,.0008f);
        if(rms<threshold && peak<threshold*3){floor=.985f*floor+.015f*rms;if(shorted){for(int j=i;j<end;j++){ring[cursor]=input[j];cursor=(cursor+1)%ring.Length;}}else{for(int j=i;j<end;j++)prefix.Add(input[j]);if(prefix.Count>=64000){var a=prefix.ToArray();output(a,0,12000);Array.Copy(a,a.Length-ring.Length,ring,0,ring.Length);shorted=true;cursor=0;prefix.Clear();}}}
        else{Flush(output);output(input,i,end-i);}}}
    public void Flush(Action<float[],int,int> output){if(shorted){output(ring,cursor,ring.Length-cursor);if(cursor!=0)output(ring,0,cursor);shorted=false;cursor=0;}else if(prefix.Count>0){var a=prefix.ToArray();output(a,0,a.Length);prefix.Clear();}}
}
internal sealed partial class Chapters : IDisposable {
    public readonly Guid Id;readonly Store store;readonly string spool;readonly FileStream lease;readonly QuietRun quiet;readonly int limit;WaveFileWriter? writer;int frames;bool moved;
    public int Count {get;private set;}
    public Chapters(Store store,Guid id,bool compact,int limit=16000*300){this.store=store;Id=id;this.limit=limit;quiet=new(compact);spool=Path.Combine(store.Root,"Spool",id.ToString("N"));Directory.CreateDirectory(spool);lease=new FileStream(Path.Combine(spool,".active"),FileMode.CreateNew,FileAccess.ReadWrite,FileShare.None);}
    public void Feed(float[] samples)=>quiet.Feed(samples,Write);
    void Write(float[] a,int i,int count){while(count>0){writer??=new WaveFileWriter(Path.Combine(spool,$"{Count+1:00000}.partial"),new WaveFormat(16000,16,1));int n=Math.Min(count,limit-frames);writer.WriteSamples(a,i,n);i+=n;count-=n;frames+=n;if(frames==limit)Seal();}}
    void Seal(){if(writer==null)return;var name=writer.Filename;writer.Dispose();writer=null;File.Move(name,Path.ChangeExtension(name,".wav"));Count++;frames=0;}
    public void Finish(){quiet.Flush(Write);Seal();}
    public int Publish(){if(Count==0)return 0;lease.Dispose();var destination=store.AudioDir(Id);Directory.CreateDirectory(Path.GetDirectoryName(destination)!);Directory.Move(spool,destination);moved=true;return Count;}
    public void Unpublish(){if(!moved)return;Directory.Move(store.AudioDir(Id),spool);moved=false;}
    public void MarkCommitted(){if(moved){var flag=Path.Combine(store.AudioDir(Id),".recover");try{File.Delete(flag);}catch(Exception e)when(IsFileError(e)){store.Warn("录音已保存，待下次清理恢复标记。");}}}
    public void Dispose(){writer?.Dispose();lease.Dispose();if(!moved&&Directory.Exists(spool))Directory.Delete(spool,true);}
    public static string[] Tracks(Store s,Take t){if(t.Chapters<1)throw new IOException("没有保存录音。");var files=Enumerable.Range(1,t.Chapters).Select(i=>Path.Combine(s.AudioDir(t.Id),$"{i:00000}.wav")).ToArray();if(files.Any(f=>!File.Exists(f)))throw new IOException("录音分节缺失；未更改原稿。");return files;}
}
