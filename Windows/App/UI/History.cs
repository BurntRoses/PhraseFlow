using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;

namespace PhraseFlow;
internal sealed partial class Workspace {
    static Brush ResourceBrush(string key)=>(Brush)Application.Current.Resources[key];
    static Button Quiet(string glyph,string label,Action click) {
        return IconButton(glyph,label,click);
    }
    static TextBox SearchBox(string prompt,string value="") {
        var field=new TextBox{PlaceholderText=prompt,Text=value,Width=174,Style=Skin("PFSearchBar")};Name(field,prompt);return field;
    }
    static Grid SearchSurface(TextBox field){var g=new Grid();g.Children.Add(field);var glass=FlowDrawing.Icon(FlowDrawing.Find,15,"Sub");glass.HorizontalAlignment=HorizontalAlignment.Left;glass.Margin=new(12,0,0,0);g.Children.Add(glass);return g;}
    MenuFlyoutItem Command(string label,Func<Task> run,string? glyph=null) {
        var item=new MenuFlyoutItem{Text=label};if(glyph!=null)item.Icon=new FontIcon{Glyph=glyph,FontSize=15};
        item.Click+=async(_,_)=>{try{await run();}catch(Exception e){d.Note(e.Message);}};return item;
    }
    static Button More(string name,MenuFlyout menu) {
        var b=Quiet(FlowDrawing.MoreCircle,name,()=>{});b.Flyout=menu;return b;
    }
    static string Duration(double seconds){var t=TimeSpan.FromSeconds(seconds);return t.TotalHours>=1?t.ToString(@"h\:mm\:ss"):t.ToString(@"m\:ss");}

    string historyFilter="";Guid? selectedTake;
    void History() {
        bool editing=d.HistorySession;Guid? pinned=editing?d.EditingId:null;
        var find=SearchBox("查找文字",historyFilter);var clear=B("清空历史",()=>{});clear.Style=Skin("PFPicker");clear.Content=Row(T("清空…",13),FlowDrawing.Icon("\uE70D",12));clear.IsEnabled=!d.Busy;
        var eraseMenu=new MenuFlyout();foreach(var (label,part) in new[]{("仅文字…",1),("仅录音…",2),("文字和录音…",0)}){var option=Command(label,()=>EraseHistory(null,part));option.IsEnabled=d.Store.Data.History.Any(r=>part==0||part==1&&r.Text!=null||part==2&&r.Chapters>0);eraseMenu.Items.Add(option);}clear.Flyout=eraseMenu;
        clear.Visibility=d.Store.Data.History.Count>0?Visibility.Visible:Visibility.Collapsed;
        var topTools=Row(SearchSurface(find),clear);topTools.Spacing=10;Heading("历史",topTools);
        void FitSearch()=>find.Width=root.ActualWidth<550?116:184;FitSearch();header.SizeChanged+=Resized;void Resized(object _,SizeChangedEventArgs e)=>FitSearch();topTools.Unloaded+=(_,_)=>header.SizeChanged-=Resized;
        Take[] Filtered(){var q=historyFilter.Trim();return d.Store.Data.History.Where(r=>r.Id==pinned||q.Length==0||(r.Text??"").Contains(q,StringComparison.CurrentCultureIgnoreCase)).ToArray();}
        Action? syncPager=null;
        void Render(){
            syncPager=null;page.Children.Clear();dock.Content=null;
            var rows=Filtered();if(rows.Length==0){Add(EmptyLeaf("\uE81C",historyFilter.Trim().Length==0?"暂无听写记录":"没有匹配的记录"));return;}
            int index=Math.Max(0,Array.FindIndex(rows,r=>r.Id==(pinned??selectedTake)));var row=rows[index];selectedTake=row.Id;
            void Select(Guid id){if(editing)return;StopPlay();selectedTake=id;scroll.ChangeView(null,0,null,true);Render();}
            void Move(int step){int to=index+step;if(!editing&&to>=0&&to<rows.Length)Select(rows[to].Id);}
            var prev=Quiet("\uE70E","上一条",()=>Move(-1));var next=Quiet("\uE70D","下一条",()=>Move(1));prev.MinWidth=next.MinWidth=28;
            var count=T("",13,true);var picker=B("选择听写记录",()=>{});picker.Style=Skin("PFPicker");picker.HorizontalAlignment=HorizontalAlignment.Left;picker.VerticalAlignment=VerticalAlignment.Center;picker.Content=Row(count,FlowDrawing.Icon("\uE70D",12));
            var records=new MenuFlyout();picker.Flyout=records;records.Opening+=(_,_)=>{records.Items.Clear();foreach(var r in rows){var id=r.Id;var item=Command(RecordLabel(r),()=>{Select(id);return Task.CompletedTask;});if(id==row.Id)item.Icon=new FontIcon{Glyph="\uE73E"};records.Items.Add(item);}};
            syncPager=()=>{rows=Filtered();index=Array.FindIndex(rows,r=>r.Id==row.Id);count.Text=$"第 {index+1} / {rows.Length} 条";picker.IsEnabled=!editing&&rows.Length>1;prev.IsEnabled=!editing&&index>0;next.IsEnabled=!editing&&index+1<rows.Length;};syncPager();
            var pages=Row(prev,next);pages.Spacing=6;Add(Sides(picker,pages,170),Rule());
            var shownLevel=editing?d.ReviewLevel:row.Level;var level=Array.IndexOf(Levels,shownLevel);
            var stamp=Hint($"{row.At.LocalDateTime:M月d日 HH:mm}   ·   {Duration(row.Seconds)}"+(row.Chapters>1?$"   ·   {row.Chapters} 节录音":""));stamp.FontSize=11;
            var caption=Hint(level>=0?LevelNames[level]:shownLevel);caption.FontSize=11;caption.FontWeight=Microsoft.UI.Text.FontWeights.SemiBold;if(editing)historyLevel=caption;Add(Sides(stamp,caption,180));
            if(editing){
                if(d.Phase==Phase.Review)Review(history:true);
                else{Add(T(d.Text,16));dock.Content=Footer(Hint(d.Phase==Phase.Replaying?"增强识别":"正在保存"),d.Phase==Phase.Replaying?B("取消复核",d.Cancel):new Grid());}
                return;
            }
            Task Edit(){GuardIdle();StopPlay();var latest=d.Store.Data.History.FirstOrDefault(x=>x.Id==row.Id);
                if(latest==null){Build();throw new InvalidOperationException("这条记录已移除。");}d.Open(latest);return Task.CompletedTask;}
            var text=T(row.Text??"这条记录只保留了录音。",16);text.IsTextSelectionEnabled=true;text.LineHeight=24;Name(text,"历史定稿");
            text.Tapped+=async(_,_)=>{if(row.Text!=null&&text.SelectedText.Length==0&&!d.Busy)try{await Edit();}catch(Exception e){d.Note(e.Message);}};Add(text);
            var menu=new MenuFlyout();menu.Items.Add(Command("删除这条…",()=>EraseHistory(row.Id),"\uE74D"));
            var tools=Row();tools.Spacing=2;
            if(row.Chapters>0)tools.Children.Add(Quiet(player==null?"\uE768":"\uE71A",player==null?"播放录音":"停止播放",()=>{try{GuardIdle();if(player!=null)StopPlay();else Play(row);Render();}catch(Exception e){d.Note(e.Message);}}));
            if(row.Text!=null)tools.Children.Add(Quiet("\uE8C8","复制定稿",()=>Copy(row.Text)));tools.Children.Add(More("历史操作",menu));
            dock.Content=Footer(tools,Act(row.Text==null?"审阅录音":"修改定稿",Edit,true));
        }
        find.TextChanged+=(_,_)=>{StopPlay();historyFilter=find.Text;if(editing){syncPager?.Invoke();return;}selectedTake=null;Render();};Render();
    }
    static string RecordLabel(Take row){var text=(row.Text??"仅录音").ReplaceLineEndings(" ").Trim();var starts=System.Globalization.StringInfo.ParseCombiningCharacters(text);
        return $"{row.At.LocalDateTime:M月d日 HH:mm}   {(starts.Length>20?text[..starts[20]]+"…":text)}";}
    async Task EraseHistory(Guid? id,int? requestedPart=null) {
        GuardIdle();var ids=d.Store.Data.History.Where(x=>id==null||x.Id==id).Select(x=>x.Id).ToHashSet();
        string[] parts=["文字和录音","仅文字","仅录音"];var mode=Combo("删除内容",parts,"文字和录音");
        var dialog=new ContentDialog{XamlRoot=root.XamlRoot,Title=id==null?$"清空 {ids.Count} 条历史？":"删除这条记录？",Content=requestedPart is {} part?T(part switch{1=>"删除文字，保留录音。",2=>"删除录音，保留文字。",_=>"文字和录音都会删除。"}):mode,PrimaryButtonText="删除",CloseButtonText="保留",DefaultButton=ContentDialogButton.Close};
        if(await dialog.ShowAsync()!=ContentDialogResult.Primary)return;GuardIdle();StopPlay();
        d.Store.Change(s=>{foreach(var x in s.History.Where(x=>ids.Contains(x.Id))){if((requestedPart??mode.SelectedIndex)!=2){x.Text=x.Raw=x.Source=null;x.Group=null;x.Choices=[];}if((requestedPart??mode.SelectedIndex)!=1)x.Chapters=0;}});Build();
    }
}
