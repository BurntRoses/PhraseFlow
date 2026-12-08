using System.Text.Json;
using System.Text.Json.Nodes;
namespace PhraseFlow;
internal sealed record CapsuleAnchor(double X,double Y);
internal sealed record Appearance {
    // Fractions of the remaining work area, keyed by display and top/bottom placement.
    public Dictionary<string,CapsuleAnchor> Anchors {get;set;} = [];
    public string Palette {get;set;}="青瓷";public string Wash {get;set;}="晕染";public string Material {get;set;}="磨砂";public string Font {get;set;}="Segoe UI Variable Text";
    public double Width {get;set;}=472;public double Size {get;set;}=18;public double Radius {get;set;}=24;public double Tint {get;set;}=.88;public bool Top {get;set;}public bool Motion {get;set;}=true;public bool Wave {get;set;}=true;
}
internal sealed class Config {
    public string Level {get;set;}="自然表达";public string Model {get;set;}="extended";public bool Welcomed {get;set;}
    public bool Proof {get;set;}=true;public bool KeepText {get;set;}=true;public bool KeepAudio {get;set;}=true;public bool Compact {get;set;}=true;public bool Memory {get;set;}=true;public bool Collect {get;set;}=true;public bool Context {get;set;}=true;
    public bool AutoInsert {get;set;}=true;public bool Overlay {get;set;}=true;public bool HoldReview {get;set;}=true;public bool TapReview {get;set;}public uint Key {get;set;}=0x77;public uint Mods {get;set;}=6;public int Side {get;set;}
    public int TextLimit {get;set;}=20;public int AudioLimit {get;set;}=20;public Appearance Look {get;set;}=new();public List<string> Disabled {get;set;}=[]; public List<string> Hidden {get;set;}=[]; public List<string> Blocked {get;set;}=[];
}
internal sealed record Take {
    public Guid Id {get;init;}=Guid.NewGuid();public DateTimeOffset At {get;init;}=DateTimeOffset.Now;
    public string? Text {get;set;}public string? Raw {get;set;}public string? Source {get;set;}public string Level {get;set;}="自然表达";public Guid? Group {get;set;}public int Chapters {get;set;}public double Seconds {get;set;}public JsonArray Choices {get;set;}=[];
}
internal sealed class Shelf {
    public List<Take> History {get;set;}=[]; public JsonArray Terms {get;set;}=[];public JsonArray Learned {get;set;}=[];public JsonObject? Frequency {get;set;}public JsonArray Words {get;set;}=[];
}
internal sealed class Store {
    public readonly string Root;public string? CleanupWarning {get;private set;} public Config Options {get;private set;} public Shelf Data {get;private set;}
    internal void Warn(string message)=>CleanupWarning=message;
    static readonly JsonSerializerOptions ReadOptions=new(){RespectNullableAnnotations=true};
    public Store(string? root=null){Root=root??Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"PhraseFlow");Directory.CreateDirectory(Root); Options=Load<Config>("settings");Data=Load<Shelf>("library");if(Data.History.Any(r=>r==null||r.Id==Guid.Empty||r.Chapters<0||r.Seconds<0||!double.IsFinite(r.Seconds))||Data.History.Select(r=>r.Id).Distinct().Count()!=Data.History.Count)throw new InvalidDataException("历史索引不完整；原文件未改动。");}
    T Load<T>(string name) where T:new(){var p=Path.Combine(Root,name+".json");if(!File.Exists(p))return new();using var f=File.OpenRead(p);return JsonSerializer.Deserialize<T>(f,ReadOptions)??throw new InvalidDataException(name+" 内容为空；原文件未改动。");}
    void Write<T>(string name,T obj){var p=Path.Combine(Root,name+".json");var tmp=p+"."+Guid.NewGuid().ToString("N")+".tmp";try{using(var f=new FileStream(tmp,FileMode.CreateNew,FileAccess.Write,FileShare.None)){JsonSerializer.Serialize(f,obj);f.Flush(true);}File.Move(tmp,p,true);}finally{if(File.Exists(tmp))File.Delete(tmp);}}
    public void SaveOptions()=>Write("settings",Options);
    // Persist the next snapshot before switching live state or unlinking audio.
    public void Change(Action<Shelf> edit){var next=JsonSerializer.Deserialize<Shelf>(JsonSerializer.Serialize(Data))!;edit(next);int t=0,a=0;foreach(var row in next.History){if(row.Text!=null && ++t>Options.TextLimit){row.Text=row.Raw=row.Source=null;row.Choices=[];row.Group=null;}if(row.Chapters>0 && ++a>Options.AudioLimit)row.Chapters=0;}next.History.RemoveAll(x=>x.Text==null&&x.Chapters==0);Write("library",next);var old=Data;Data=next;foreach(var x in old.History.Where(r=>r.Chapters>0&&!next.History.Any(y=>y.Id==r.Id&&y.Chapters>0))){try{DeleteAudio(x.Id);}catch(Exception e)when(e is IOException or UnauthorizedAccessException){CleanupWarning="部分旧录音正在使用；将于下次启动清理。";}}}
    public string AudioDir(Guid id)=>Path.Combine(Root,"Audio",id.ToString("N")+".clips");
    public void DeleteAudio(Guid id){var dir=AudioDir(id);if(Directory.Exists(dir))Directory.Delete(dir,true);}
    public static string[] Previous(IEnumerable<Take> rows,Guid? group)=>group==null?[]:rows.Take(8).Where(x=>x.Group==group&&x.Text!=null).Take(3).Select(x=>string.Concat(System.Globalization.StringInfo.ParseCombiningCharacters(x.Text!) is var offsets && offsets.Length>700 ? x.Text![offsets[^700]..]:x.Text)).ToArray();
}
