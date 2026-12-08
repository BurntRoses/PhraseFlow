using NAudio.Wave;
using System.Threading.Channels;
namespace PhraseFlow;

internal interface IAudioSource:IDisposable {
    ChannelReader<float[]> Reader{get;} string? Fault{get;} string DeviceName{get;}
    void Start(); void Stop();
}
// Import native dictation WAVs through exactly the same bounded PCM consumer as the microphone.
internal sealed class WaveSource : IAudioSource {
    readonly WaveFileReader file;readonly Channel<float[]> pcm=Channel.CreateBounded<float[]>(12);readonly CancellationTokenSource stop=new(); Task? read;
    public ChannelReader<float[]> Reader=>pcm.Reader;public string? Fault{get;private set;}public string DeviceName=>"本地 WAV";
    public WaveSource(string path){file=new WaveFileReader(path);if(file.WaveFormat.Encoding!=WaveFormatEncoding.Pcm||file.WaveFormat.SampleRate!=16000||file.WaveFormat.Channels!=1||file.WaveFormat.BitsPerSample!=16||file.Length==0||file.Length%2!=0){file.Dispose();throw new InvalidDataException("请选择 16 kHz、单声道、16 位 PCM WAV 文件。");}}
    public void Start(){var ct=stop.Token;read=Task.Run(async()=>{try{var bytes=new byte[2560];long seen=0;for(int n;(n=await file.ReadAsync(bytes,ct))>0;){var a=new float[n/2];for(int i=0;i<a.Length;i++)a[i]=BitConverter.ToInt16(bytes,i*2)/32768f;await pcm.Writer.WriteAsync(a,ct);seen+=n;}if(seen!=file.Length)throw new EndOfStreamException("WAV 提前结束。");}catch(OperationCanceledException)when(ct.IsCancellationRequested){}catch(Exception e){Fault=e.Message;}finally{pcm.Writer.TryComplete();}});}
    public void Stop()=>stop.Cancel();public void Dispose(){stop.Cancel();read?.GetAwaiter().GetResult();file.Dispose();stop.Dispose();}
}
