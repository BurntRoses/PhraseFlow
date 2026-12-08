using System.Globalization;
using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Forms=System.Windows.Forms;

namespace PhraseFlow;
internal sealed partial class Workspace {
    static readonly string[] Collections=["生活与出行","科学与技术","人文与社会"];
    static readonly string[] Subjects=["日常生活","地点名称","自然科学","技术工程","人文艺术","社会事务"];
    static readonly string[] WordViews=["内置词库","我的词库","屏蔽词"];
    const int WordsPerPage=32;
    string wordView="内置词库",shelf="全部分类",mine="个人词条",wordFilter="";
    int wordPage,catalogGeneration;bool removedWords;
    sealed record WordEntry(string Label,string Word,string? Detail=null,JsonObject? Source=null){public override string ToString()=>string.IsNullOrEmpty(Detail)?Label:$"{Label}    ·    {Detail}";}
    sealed record ImportBatch(bool Blocked,JsonArray Rows);
    readonly Stack<ImportBatch> wordImports=[];

    void Lexicon() {
        var search=SearchBox("查找词条",wordFilter);
        var import=IconButton("\uE8B5","导入词库…",async()=>await WordAction(ImportWords));
        var add=IconButton("\uE710",wordView=="屏蔽词"?"添加屏蔽词":"添加词条",async()=>await WordAction(()=>EditWord(null)));
        Heading("词库",Row(SearchSurface(search),import,add));
        Add(Segments("词库类别",WordViews,wordView,chosen=>{if(chosen==wordView)return;wordView=chosen;wordPage=0;wordFilter="";Build();}));
        Button? filter=null;var options=new MenuFlyout();
        void Filter(string selected){if(wordView=="内置词库")shelf=selected;else mine=selected;wordPage=0;Build();}
        if(wordView=="内置词库"){
            filter=Choice("内置分类",["全部分类",..Collections],shelf,Filter);
            var groups=new MenuFlyoutSubItem{Text="参与听写的分类"};foreach(var subject in Subjects){var toggle=new ToggleMenuFlyoutItem{Text=subject,IsChecked=!Opt.Disabled.Contains(subject)};toggle.Click+=(_,_)=>{if(toggle.IsChecked)Opt.Disabled.Remove(subject);else if(!Opt.Disabled.Contains(subject))Opt.Disabled.Add(subject);d.Store.SaveOptions();};groups.Items.Add(toggle);}options.Items.Add(groups);
            var hidden=new ToggleMenuFlyoutItem{Text="查看已移除词条",IsChecked=removedWords};hidden.Click+=(_,_)=>{removedWords=hidden.IsChecked;wordPage=0;Build();};options.Items.Add(hidden);
        }else if(wordView=="我的词库")filter=Choice("词条来源",["个人词条","纠错记忆","常用词"],mine,Filter);
        if(wordImports.Count>0)options.Items.Add(Command("撤销上次导入",()=>{UndoWordImport();return Task.CompletedTask;},"\uE7A7"));
        var leading=filter as FrameworkElement??new Grid();if(options.Items.Count>0)Add(Sides(leading,More("词库选项",options)));else if(filter!=null)Add(leading);
        var list=new ListView{ItemContainerStyle=Skin("PFWordRow"),SelectionMode=ListViewSelectionMode.Single,MaxHeight=316,HorizontalAlignment=HorizontalAlignment.Stretch};Name(list,"词条列表");
        var count=Hint("");
        var prev=Quiet("\uE76B","上一页词条",()=>{});var next=Quiet("\uE76C","下一页词条",()=>{});
        var edit=Quiet("\uE70F","修改词条",async()=>await WordAction(async()=>{if(list.SelectedItem is WordEntry w)await EditWord(w);}));
        var remove=Quiet(removedWords&&wordView=="内置词库"?"\uE7A7":"\uE74D",removedWords&&wordView=="内置词库"?"还原词条":"移除词条",async()=>await WordAction(async()=>{if(list.SelectedItem is WordEntry w)await RemoveWord(w);}));
        edit.Visibility=wordView=="我的词库"&&mine=="个人词条"?Visibility.Visible:Visibility.Collapsed;
        list.SelectionChanged+=(_,_)=>{var w=list.SelectedItem as WordEntry;edit.IsEnabled=remove.IsEnabled=w!=null;};
        Add(list);var foot=Row(count,prev,next);dock.Content=Footer(foot,Row(edit,remove));
        bool Match(string w)=>w.Contains(wordFilter,StringComparison.CurrentCultureIgnoreCase);
        async void Load(bool debounce){int run=++catalogGeneration;int offset=wordPage*WordsPerPage;
            list.ItemsSource=null;list.Visibility=Visibility.Collapsed;prev.IsEnabled=next.IsEnabled=edit.IsEnabled=remove.IsEnabled=false;count.Text="";
            try{if(debounce){await Task.Delay(170);if(run!=catalogGeneration)return;}int total;WordEntry[] words;
                if(wordView=="内置词库"){
                    var req=new{op="catalog",text=wordFilter,group=shelf=="全部分类"?null:shelf,hidden=Opt.Hidden.ToArray(),removed=removedWords,overrides=d.Store.Data.Terms.Where(x=>x?["pack"]!=null).Select(x=>x!["spelling"]!.ToString()).ToArray(),offset,limit=WordsPerPage};
                    var r=await Task.Run(()=>d.Query(req));if(run!=catalogGeneration)return;
                    total=r["count"]!.GetValue<int>();words=r["items"]!.AsArray().OfType<JsonObject>().Select(x=>new WordEntry(x["label"]!.ToString(),x["word"]!.ToString(),x["topic"]?.ToString())).ToArray();
                }else{IEnumerable<WordEntry> query;
                    if(wordView=="屏蔽词")query=Opt.Blocked.Select(w=>new WordEntry(w,w));
                    else {var data=d.Store.Data;var nodes=mine=="常用词"?data.Words:mine=="纠错记忆"?data.Learned:data.Terms;query=nodes.OfType<JsonObject>().Select(x=>{var w=x["spelling"]!.ToString();var say=x["spoken"]?.ToString();return new WordEntry(w,w,!string.IsNullOrEmpty(say)?say:x["count"] is {} n?n+" 次":x["pack"]?.ToString(),x);});}
                    var found=query.Where(x=>Match(x.Word)||Match(x.Detail??"")).ToArray();total=found.Length;words=found.Skip(offset).Take(WordsPerPage).ToArray();}
                if(offset>=total&&wordPage!=0){wordPage=Math.Max(0,(total-1)/WordsPerPage);Load(false);return;}
                list.ItemsSource=words;list.Visibility=words.Length==0?Visibility.Collapsed:Visibility.Visible;
                count.Text=total==0?(wordFilter.Length==0?"暂无词条":"没有匹配的词条"):total<=WordsPerPage?$"{total:N0} 条":$"{offset+1:N0}–{offset+words.Length:N0} / {total:N0}";prev.Visibility=next.Visibility=total<=WordsPerPage?Visibility.Collapsed:Visibility.Visible;prev.IsEnabled=wordPage>0;next.IsEnabled=offset+words.Length<total;
            }catch(Exception e){if(run==catalogGeneration)d.Note(e.Message);}}
        prev.Click+=(_,_)=>{wordPage--;Load(false);};next.Click+=(_,_)=>{wordPage++;Load(false);};
        search.TextChanged+=(_,_)=>{wordFilter=search.Text;wordPage=0;Load(true);};Load(false);
    }
    async Task WordAction(Func<Task> action){try{await action();}catch(Exception e){d.Note(e.Message);}}
    static bool Same(string? a,string? b)=>string.Equals(a,b,StringComparison.OrdinalIgnoreCase);
    static bool WordOK(string word)=>StringInfo.ParseCombiningCharacters(word).Length<=96&&!word.Any(char.IsControl);
    async Task EditWord(WordEntry? previous){
        bool blocked=wordView=="屏蔽词";var spell=new TextBox{Header=blocked?"屏蔽词":"写法",Text=previous?.Word??""};
        var reading=new TextBox{Header="读音或别名（可选）",Text=previous?.Source?["spoken"]?.ToString()??""};
        var pack=Combo("归入",["我的词库",..Collections],previous?.Source?["pack"]?.ToString()??(wordView=="内置词库"&&shelf!="全部分类"?shelf:"我的词库"));
        var form=new StackPanel{Spacing=9};form.Children.Add(spell);if(!blocked){form.Children.Add(reading);form.Children.Add(pack);}var error=Hint("");error.Visibility=Visibility.Collapsed;form.Children.Add(error);
        var dialog=new ContentDialog{XamlRoot=root.XamlRoot,Title=blocked?"添加屏蔽词":previous==null?"添加词条":"修改词条",Content=form,PrimaryButtonText=previous==null?"添加":"保存",CloseButtonText="取消",DefaultButton=ContentDialogButton.Primary};
        dialog.PrimaryButtonClick+=(_,e)=>{string w=spell.Text.Trim(),s=reading.Text.Trim();bool dupe=blocked?Opt.Blocked.Any(k=>Same(k,w)):d.Store.Data.Terms.OfType<JsonObject>().Where(x=>previous?.Source==null||x["id"]?.ToString()!=previous.Source["id"]?.ToString()).Any(x=>new[]{x["spelling"]?.ToString(),x["spoken"]?.ToString()}.Any(a=>Same(a,w)||s.Length>0&&Same(a,s)));
            if(w.Length==0||!WordOK(w)||!WordOK(s)||dupe){e.Cancel=true;error.Text=dupe?"此写法或读音已存在。":"请填写写法，每栏最多 96 字，不含控制字符。";error.Visibility=Visibility.Visible;}};
        if(await dialog.ShowAsync()!=ContentDialogResult.Primary)return;
        var w=spell.Text.Trim();if(blocked){Opt.Blocked.Add(w);d.Store.SaveOptions();}else{var id=previous?.Source?["id"]?.ToString()??Guid.NewGuid().ToString();d.Store.Change(data=>{var term=data.Terms.OfType<JsonObject>().FirstOrDefault(x=>Same(x["id"]?.ToString(),id));if(term==null){term=new(){["id"]=id};data.Terms.Add(term);}term["spelling"]=w;term["spoken"]=reading.Text.Trim();term["pack"]=pack.SelectedIndex>0?pack.SelectedItem?.ToString():null;});wordView="我的词库";mine="个人词条";}
        wordPage=0;wordFilter=w;Build();
    }
    async Task RemoveWord(WordEntry row){if(wordView=="内置词库"&&removedWords){Opt.Hidden.RemoveAll(w=>Same(w,row.Word));d.Store.SaveOptions();Build();return;}
        if(!await Confirm("移除词条？",row.Word,"移除"))return;
        if(wordView=="内置词库"){if(!Opt.Hidden.Contains(row.Word))Opt.Hidden.Add(row.Word);d.Store.SaveOptions();}
        else if(wordView=="屏蔽词"){Opt.Blocked.RemoveAll(w=>Same(w,row.Word));d.Store.SaveOptions();}
        else if(mine=="常用词"){var r=d.Query(new{op="forget",text=row.Word,frequency=d.Store.Data.Frequency});d.Store.Change(s=>{s.Frequency=(JsonObject)r["frequency"]!.DeepClone();s.Words=(JsonArray)r["words"]!.DeepClone();});}
        else d.Store.Change(s=>{var a=mine=="个人词条"?s.Terms:s.Learned;var x=a.FirstOrDefault(i=>Same(i?["id"]?.ToString(),row.Source?["id"]?.ToString()));if(x!=null)a.Remove(x);});Build();
    }
    async Task ImportWords(){bool blocked=wordView=="屏蔽词";using var pick=new Forms.OpenFileDialog{Filter="词库文件|*.txt;*.tsv;*.csv;*.plist;*.json;*.yaml;*.yml|所有文件|*.*"};if(pick.ShowDialog()!=Forms.DialogResult.OK)return;
        var before=d.Store.Data.Terms.DeepClone();var blocks=Opt.Blocked.ToArray();var existing=blocked?new JsonArray(blocks.Select(x=>(JsonNode)new JsonObject{["id"]=Guid.NewGuid().ToString(),["spelling"]=x,["spoken"]=""}).ToArray()):before;
        var r=await Task.Run(()=>d.Query(new{op="import",path=pick.FileName,terms=existing,plainOnly=blocked}));var rows=r["terms"]!.AsArray();if(rows.Count==0){d.Note("没有可导入的新词条。");return;}
        var target=Combo("归入",["我的词库",..Collections],wordView=="内置词库"&&shelf!="全部分类"?shelf:"我的词库");var body=new StackPanel{Spacing=10};body.Children.Add(T($"{rows.Count} 条新词 · 重复 {r["duplicates"]} · 跳过 {r["skipped"]}"));body.Children.Add(Hint(string.Join("、",rows.Take(10).Select(x=>x!["spelling"]))));if(!blocked)body.Children.Add(target);
        var dlg=new ContentDialog{XamlRoot=root.XamlRoot,Title=blocked?"导入屏蔽词":"预览导入",Content=body,PrimaryButtonText="导入",CloseButtonText="取消",DefaultButton=ContentDialogButton.Close};if(await dlg.ShowAsync()!=ContentDialogResult.Primary)return;
        if(blocked){if(!blocks.SequenceEqual(Opt.Blocked))throw new InvalidOperationException("屏蔽词已变化，请重新导入。");Opt.Blocked.AddRange(rows.Select(x=>x!["spelling"]!.ToString()));d.Store.SaveOptions();}
        else{if(!JsonNode.DeepEquals(before,d.Store.Data.Terms))throw new InvalidOperationException("词库已变化，请重新导入。");foreach(var x in rows.OfType<JsonObject>()){x["imported"]=true;if(target.SelectedIndex>0)x["pack"]=target.SelectedItem.ToString();}d.Store.Change(s=>{foreach(var x in rows)s.Terms.Add(x!.DeepClone());});wordView="我的词库";mine="个人词条";}
        wordImports.Push(new(blocked,rows));wordFilter="";wordPage=0;Build();
    }
    void UndoWordImport(){var batch=wordImports.Peek();if(batch.Blocked){var names=batch.Rows.Select(x=>x!["spelling"]!.ToString()).ToHashSet();Opt.Blocked.RemoveAll(names.Contains);d.Store.SaveOptions();}
        else{var old=batch.Rows.ToDictionary(x=>x!["id"]!.ToString());d.Store.Change(s=>{for(int i=s.Terms.Count-1;i>=0;i--){var x=s.Terms[i]!;if(old.TryGetValue(x["id"]!.ToString(),out var r)&&JsonNode.DeepEquals(x,r))s.Terms.RemoveAt(i);}});}wordImports.Pop();wordPage=0;Build();}
}
