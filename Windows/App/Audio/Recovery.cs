using System.Text.Json;
using NAudio.Wave;
namespace PhraseFlow;
internal sealed partial class Chapters {
    // Only a user's explicit confirmation creates the journal; a draft has no text journal.
    // Publish journal → move sealed clips → replace library.json → clear journal.
    public void Recoverable(Take? confirmed=null){
        if(Count==0)return;var row=confirmed??new Take{Id=Id,Chapters=Count};
        if(row.Id!=Id||row.Chapters!=Count)throw new InvalidOperationException("确认信息与录音不匹配。");
        if(!store.Options.KeepText||store.Options.TextLimit<=0)row=row with{Text=null,Raw=null,Source=null,Choices=[],Group=null};
        var marker=Path.Combine(spool,".recover");using(var f=new FileStream(marker+".new",FileMode.Create,FileAccess.Write,FileShare.None)){JsonSerializer.Serialize(f,row);f.Flush(true);}File.Move(marker+".new",marker,true);
    }
    static bool IsFileError(Exception e)=>e is IOException or UnauthorizedAccessException or InvalidDataException or FormatException or JsonException or ArgumentException;
    static (int count,double seconds) ReadSealed(string dir){int count=Directory.GetFiles(dir,"*.wav").Length;long samples=0;if(count==0)throw new InvalidDataException("缺少录音");
        for(int i=1;i<=count;i++){var path=Path.Combine(dir,$"{i:00000}.wav");using var input=File.OpenRead(path);if(input.Length<44)throw new InvalidDataException("分节不完整");using var header=new BinaryReader(input,System.Text.Encoding.ASCII,leaveOpen:true);if(header.ReadUInt32()!=0x46464952||header.ReadUInt32()!=input.Length-8||header.ReadUInt32()!=0x45564157)throw new InvalidDataException("分节容器不完整");input.Position=0;using var wave=new WaveFileReader(input);if(wave.WaveFormat.Encoding!=WaveFormatEncoding.Pcm||wave.WaveFormat.SampleRate!=16000||wave.WaveFormat.Channels!=1||wave.WaveFormat.BitsPerSample!=16||wave.Length<2||(wave.Length&1)!=0||wave.Length>input.Length-input.Position)throw new InvalidDataException("分节损坏");samples+=wave.Length/2;}return(count,samples/16000d);
    }
    public static void Recover(Store s){
        var staging=Path.Combine(s.Root,"Spool");var audio=Path.Combine(s.Root,"Audio");bool retain=s.Options.KeepAudio&&s.Options.AudioLimit>0;
        void Isolate(Action act){try{act();}catch(Exception e)when(IsFileError(e)){s.Warn("有一条录音未能恢复，原文件已保留。");}}
        if(Directory.Exists(staging))foreach(var dir in Directory.GetDirectories(staging))Isolate(()=>{
            if(!Guid.TryParseExact(Path.GetFileName(dir),"N",out var id))return;
            try{using var lease=new FileStream(Path.Combine(dir,".active"),FileMode.OpenOrCreate,FileAccess.ReadWrite,FileShare.None);}catch(IOException){return;}
            if(!retain||!File.Exists(Path.Combine(dir,".recover"))){Directory.Delete(dir,true);return;}
            var dest=s.AudioDir(id);if(Directory.Exists(dest)){s.Warn("录音目录冲突，原文件已保留。");return;}foreach(var f in Directory.GetFiles(dir,"*.partial"))File.Delete(f);Directory.CreateDirectory(audio);Directory.Move(dir,dest);
        });
        if(!Directory.Exists(audio))return;foreach(var dir in Directory.GetDirectories(audio,"*.clips"))Isolate(()=>{
            if(!Guid.TryParseExact(Path.GetFileNameWithoutExtension(dir),"N",out var id))return;var marker=Path.Combine(dir,".recover");var existing=s.Data.History.FirstOrDefault(r=>r.Id==id);
            if(existing?.Chapters>0){File.Delete(marker);return;} // Already committed; never replay its text or learning.
            if(existing!=null||!retain||!File.Exists(marker)){Directory.Delete(dir,true);return;}
            var (count,seconds)=ReadSealed(dir);Take row;
            using(var f=File.OpenRead(marker))row=f.Length==0?new(){Id=id,Chapters=count,Seconds=seconds,At=Directory.GetCreationTimeUtc(dir)}:JsonSerializer.Deserialize<Take>(f)??throw new InvalidDataException("空的恢复记录");
            if(row.Id!=id||row.Chapters!=count||row.Choices==null||row.Seconds<0||!double.IsFinite(row.Seconds))throw new InvalidDataException("录音与恢复记录不符");
            if(!s.Options.KeepText||s.Options.TextLimit<1)row=row with{Text=null,Raw=null,Source=null,Choices=[],Group=null};if(row.Seconds==0)row.Seconds=seconds;
            s.Change(data=>{int idx=data.History.FindIndex(x=>x.At<row.At);data.History.Insert(idx<0?data.History.Count:idx,row);});
            // If an old recovered row was immediately expired by the retention limit, it has no live owner.
            if(!s.Data.History.Any(x=>x.Id==id&&x.Chapters>0))Directory.Delete(dir,true);else File.Delete(marker);
        });
    }
}
