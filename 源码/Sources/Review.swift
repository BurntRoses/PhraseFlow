import AppKit
import SwiftUI

struct ReviewCard: View {
  @ObservedObject var d: Desk
  let available:CGSize
  @LocalState private var compare = true
  @LocalState private var discard = false
  private var changing:Bool {d.editing && !d.panelEditing}
  private var live:Bool {d.recordingBusy}
  private var inline:Rehearing? {d.rehearing.flatMap{$0.origin == .dictate && !$0.inCapsule ? $0:nil}}
  var body:some View {
    let source=changing ? d.last:d.raw, showDiff=source != d.reviewText && (changing ? compare:d.showEdits)
    let showPicks = !live && !d.editing && (!d.readingChoices.isEmpty || d.canUndoReading)
    let maxRows = available.height<234 ? 1:2
    let picksHeight:CGFloat=showPicks ? 30 + 30*CGFloat(min(maxRows,d.readingChoices.count)):0
    let room=max(48,available.height-68-(inline == nil ? 0:46)-picksHeight-(showDiff ? 32:18))
    let measured=CapsuleMetrics.inkHeight(String(d.reviewText.prefix(600)),width:available.width,font:.systemFont(ofSize:14))+14
    let editorHeight=min(changing ? 114:118, max(34,min(measured,room*(showDiff ? 0.48:1))))
    Surface(inset:14,spacing:6) {
      HStack(spacing:7) {
        PanelTitle(title:d.awaitingReview ? "待审阅" : changing ? "修改定稿":"最近定稿");Spacer(minLength:2)
        if d.confirming { ProgressView().controlSize(.small); Text("正在输入…").font(.callout).foregroundStyle(.secondary) }
        else if changing {
          CompareAction(shown:$compare)
          Button("取消",action:d.cancelEdit).deskAction()
          Button(d.canSendReviewed ? "确认并输入":d.awaitingReview ? "确认定稿":"保存修改",action:d.confirmReview).deskAction(primary:true).disabled(d.draft.trimmed.isEmpty)
        } else if !live && !d.last.isEmpty && !d.panelEditing {
          Button("增强识别"){d.rehear()}.deskAction().disabled(inline?.stage == .working)
          if d.awaitingReview {Button("放弃…"){discard=true}.deskAction();Button(d.canSendReviewed ? "确认并输入":"确认定稿",action:d.confirmReview).deskAction(primary:true)}
          IconAction(symbol:d.copied ? "checkmark":"doc.on.doc",title:d.copyLabel){d.copyCurrent()}
        }
      }.frame(minHeight:30)
      if let r=inline {RehearingInline(d:d,review:r)}
      if d.last.isEmpty {Label("暂无定稿",systemImage:"text.cursor").font(.callout).foregroundStyle(.secondary).frame(maxWidth:.infinity,minHeight:42)}
      else if let id=d.lastID {
        PassageEditor(id:id,value:d.reviewText,label:"本次定稿，可编辑",editable:!live && !d.confirming,editing:changing,
          begin:{d.editLast(open:false);return changing},change:{d.draft=$0},save:d.confirmReview,cancel:d.cancelEdit)
          .padding(4).frame(height:editorHeight).background(Color.inkMint.opacity(changing ? 0.055:0),in:RoundedRectangle(cornerRadius:8)).help("点按文字修改")
        if showDiff {
          EditComparison(original:source,revised:d.reviewText,maxHeight:max(20,min(88,room-editorHeight)))
        }
        if showPicks {ReadingPicker(text:d.reviewText,choices:d.readingChoices,choose:d.chooseReading,undo:d.canUndoReading ? d.undoReading:nil,compact:true,maxRows:maxRows,remove:d.removeReadingChoice).id(id).disabled(d.confirming)}
        if !changing && !d.confirming && !d.awaitingReview && !d.status.isEmpty {Text(d.status).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(d.status)}
      }
    }.onChange(of:d.lastID){_,_ in compare=true}
      .alert("放弃这次听写？",isPresented:$discard){Button("继续审阅",role:.cancel){};Button("放弃",role:.destructive){d.discardReview()}} message:{Text("这次的文字和录音不会保存，也不会输入。")}
  }
}

struct CompareAction:View {
  @Binding var shown:Bool
  var body:some View {IconAction(symbol:shown ? "rectangle.split.2x1.fill":"rectangle.split.2x1",title:shown ? "隐藏删改对照":"显示删改对照",size:26){shown.toggle()}}
}

struct EditComparison:View {
  let original:String, revised:String, maxHeight:CGFloat
  var body:some View {
    Divider()
    Text("删改对照").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
    if original == revised {
      Text("尚未修改").font(.callout).foregroundStyle(.secondary)
    } else {
      let ink=ReviewRuns.excerpt(original,revised)
      ViewThatFits(in:.vertical) {
        Text(ink).fixedSize(horizontal:false,vertical:true)
        ScrollView {Text(ink).frame(maxWidth:.infinity,alignment:.topLeading)}
      }.font(.callout).lineSpacing(3).textSelection(.enabled)
        .frame(maxWidth:.infinity,maxHeight:maxHeight,alignment:.topLeading)
    }
  }
}

struct ReadingPicker: View {
  let text:String, choices:[ReadingChoice], choose:([ReadingChoice])->Void, undo:(()->Void)?
  var compact=false
  var maxRows=3
  var heading="可选写法"
  var waiting=Set<ReadingChoice>()
  let remove:(ReadingChoice)->Void
  @LocalState private var multiple=false
  @LocalState private var picked=Set<ReadingChoice>()
  private struct Row: Identifiable { let id:Range<String.Index>; var values:[ReadingChoice] }
  private static func groups(_ choices:[ReadingChoice],in text:String)->[Row] {
    var rows=[Row]()
    for c in choices {
      guard let r=c.range(in:text) else {continue}
      if let i=rows.firstIndex(where:{$0.id==r}) {rows[i].values.append(c)} else {rows.append(Row(id:r,values:[c]))}
    };return rows.sorted{$0.id.lowerBound<$1.id.lowerBound}
  }
  static func compactHeight(_ choices:[ReadingChoice],in text:String,maxRows:Int,hasUndo:Bool=false)->CGFloat {
    let count=groups(choices,in:text).count
    return count == 0 ? (hasUndo ? 24:0) : 24 + CGFloat(min(maxRows,count))*30
  }
  private func reset() {multiple=false;picked.removeAll()}
  private func tap(_ c:ReadingChoice, at r:Range<String.Index>) {
    guard multiple else {choose([c]);return}
    if picked.remove(c) == nil {
      picked=picked.filter{$0.range(in:text).map{!$0.overlaps(r)} == true};picked.insert(c)
    }
  }
  private func chip(_ c:ReadingChoice, at r:Range<String.Index>) -> some View {
    ReadingChoiceChip(choice:c,selected:picked.contains(c),waiting:waiting.contains(c),multiple:multiple,compact:compact,
      choose:{tap(c,at:r)},remove:{remove(c)},
      help:String(text[..<r.lowerBound].suffix(5))+c.heard+String(text[r.upperBound...].prefix(5))+" → "+c.word)
  }
  @ViewBuilder private func entries(_ rows:[Row]) -> some View {
    Grid(alignment:.leading,horizontalSpacing:6,verticalSpacing:compact ? 3:5) {
      ForEach(rows) { row in
        GridRow {
          Text(String(text[row.id])).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
          Image(systemName:"arrow.right").font(.caption2).foregroundStyle(.tertiary).accessibilityHidden(true)
          ViewThatFits(in:.horizontal) {
            HStack(spacing:4){ForEach(row.values){chip($0,at:row.id)}}.fixedSize()
            if compact {
              ScrollView(.horizontal) { HStack(spacing:4){ForEach(row.values){chip($0,at:row.id)}}.fixedSize() }.frame(height:28)
            } else { VStack(alignment:.leading,spacing:3){ForEach(row.values){chip($0,at:row.id)}} }
          }
        }
      }
    }.frame(maxWidth:.infinity,alignment:.leading)
  }
  @ViewBuilder var body:some View {
    let rows=Self.groups(choices,in:text)
    Group {
      if !rows.isEmpty || undo != nil {
        VStack(alignment:.leading,spacing:compact ? 2:5) {
          HStack(spacing:8) {
            if !rows.isEmpty {Text(heading).foregroundStyle(.secondary).lineLimit(1)}
            Spacer(minLength:2)
            if multiple {
              Button("取消",action:reset)
              Button("替换 \(picked.count) 处") {let edits=choices.filter(picked.contains); reset();choose(edits)}.disabled(picked.isEmpty)
            } else {
              if rows.contains(where:{r in rows.contains(where:{!$0.id.overlaps(r.id)})}) {
                Button("多选"){multiple=true}
              }
              if let undo {Button("撤销替换",action:undo)}
            }
          }.buttonStyle(.borderless).frame(minHeight:compact ? 22:24)
          if compact {if !rows.isEmpty {ScrollView(.vertical){entries(rows)}.frame(height:CGFloat(min(maxRows,rows.count))*30)}}
          else {entries(rows)}
        }.font(compact ? .system(size:12) : .callout).frame(maxWidth:.infinity,alignment:.leading)
      }
    }.onChange(of:text){_,_ in reset()}.onChange(of:choices){_,next in
      picked.formIntersection(Set(next));if next.isEmpty {reset()}
    }
  }

}

private struct ReadingChoiceChip: View {
  let choice:ReadingChoice
  let selected,waiting,multiple,compact:Bool
  let choose,remove:()->Void
  let help:String
  @LocalState private var hovering=false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var height:CGFloat {compact ? 24:26}
  private var wordButton:some View {
    Button(action:choose) {
      HStack(spacing:4) {
        if waiting {Image(systemName:"clock").accessibilityHidden(true)}
        else if multiple {Image(systemName:selected ? "checkmark.circle.fill":"circle").accessibilityHidden(true)}
        Text(choice.word).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
      }.padding(.horizontal,8).frame(height:height).contentShape(Rectangle())
        .background(Color.inkMint.opacity(selected ? 0.26:0.10),in:Capsule())
    }.buttonStyle(.plain).keyCue().foregroundStyle(Color.inkMint)
      .accessibilityLabel("把“\(choice.heard)”替换为“\(choice.word)”")
      .accessibilityAddTraits(selected ? .isSelected:[]).accessibilityValue(waiting ? "待应用":"")
      .accessibilityAction(named:Text("移除此建议")){remove()}
      .onKeyPress(KeyEquivalent.delete,action:{self.remove();return KeyPress.Result.handled}).help(help)
  }
  private var closeButton:some View {
    Button(action:remove) {
      Image(systemName:"xmark").font(.system(size:8,weight:.bold)).foregroundStyle(.secondary)
        .frame(width:14,height:14).background(Color.primary.opacity(0.08),in:Circle())
        .frame(width:18,height:height).contentShape(Rectangle())
    }.buttonStyle(.plain).focusable(false).opacity(hovering ? 1:0).allowsHitTesting(hovering)
      .accessibilityHidden(!hovering).accessibilityLabel("移除“\(choice.word)”建议").help("移除此建议")
  }
  var body:some View {
    HStack(spacing:0) {wordButton;closeButton}.fixedSize(horizontal:true,vertical:false)
      .contentShape(Rectangle()).onHover{hovering=$0}
      .animation(reduceMotion ? nil : .easeOut(duration:0.12),value:hovering)
  }
}

struct MemoryPane: View {
  @ObservedObject var d: Desk
  @Environment(\.dismiss) private var dismiss
  @LocalState private var removing: Term?
  @LocalState private var confirm = false
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("修改记忆").font(.title2.bold())
        Spacer()
        Button("完成") { dismiss() }.deskAction()
      }

      if d.memories.isEmpty {
        Spacer()
        Text("暂无改词记录").foregroundStyle(.secondary).frame(maxWidth: .infinity)
        Spacer()
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: 0) {
            ForEach(d.memories.reversed()) { pair in
              HStack {
                VStack(alignment: .leading, spacing: 3) {
                  Text(pair.spelling).font(.headline)
                  Text("原写法：" + pair.spoken).font(.callout).foregroundStyle(.secondary)
                  Text(pair.scope?.label ?? "待再次确认")
                    .font(.caption).foregroundStyle(Color.inkMint)
                }
                Spacer()
                IconAction(symbol: "trash", title: "删除这条修改记忆") {
                  removing = pair
                  confirm = true
                }
              }.padding(.vertical, 8)
              Divider()
            }
          }
        }
        Button("清空修改记忆…", role: .destructive) {
          removing = nil
          confirm = true
        }.deskAction()
      }
    }.padding(22).frame(width: 430, height: 360).workspaceKeyboard().tint(.inkMint)
      .alert(removing == nil ? "清空修改记忆？" : "删除这条修改记忆？", isPresented: $confirm) {
        Button("取消", role: .cancel) {}
        Button("删除", role: .destructive) {
          d.saveMemories(removing.map { item in d.memories.filter { $0.id != item.id } } ?? [])
        }
      } message: {
        Text("删除后不再套用这些写法，以往定稿不变。")
      }
  }
}

struct ModelPane: View {
  @ObservedObject var d: Desk
  @ObservedObject var shelf: ModelShelf
  @LocalState private var removing:SpeechModel?
  var body: some View {
    Surface(spacing:8) {
      PanelTitle(title:"本地识别模型")
      Label("离线运行",systemImage:"internaldrive").font(.callout).foregroundStyle(.secondary)
      ForEach(SpeechModel.allCases,id:\.self) { model in
        Divider().padding(.vertical,3)
        HStack(spacing:10) {
          VStack(alignment:.leading,spacing:4) { Text(model.title).font(.headline); HStack(spacing:4) { Text(model.caption).font(.caption).foregroundStyle(.secondary)
            if model != .bundled { Image(systemName:"info.circle").font(.caption).foregroundStyle(.secondary).help(model.cost).accessibilityLabel(model.cost) } }
          }.fixedSize(horizontal:false,vertical:true)
          Spacer(minLength:4)
          if d.loadingModel == model { ProgressView().controlSize(.small) }
          else if model == d.activeModel && d.ready { Label("使用中",systemImage:"checkmark").font(.callout).foregroundStyle(Color.inkMint) }
          else if shelf.installed.contains(model) {
            Button("使用") { d.selectModel(model,remember:true) }.deskAction().disabled(d.recordingBusy || d.preparing)
            if model != .bundled { IconAction(symbol:"trash",title:"移除"+model.title) { removing=model }.disabled(d.preparing || shelf.installing != nil) }
          } else if shelf.installing != model {
            Button("下载") { shelf.install(model) }.deskAction().disabled(shelf.installing != nil).help(model.cost)
          }
        }
        if shelf.installing == model, let value=shelf.progress { HStack { ProgressView(value:value).tint(.inkMint); Text(shelf.verifying ? "校验中" : "\(Int(value*100))%").font(.caption.monospacedDigit()); Button("取消") { shelf.cancel() }.deskAction() } }
      }
      if !shelf.note.isEmpty { Text(shelf.note).font(.callout).foregroundStyle(.secondary) }
    }.alert("移除这个模型？",isPresented:Binding(get:{removing != nil},set:{if !$0 { removing=nil }}),presenting:removing) { model in
      Button("取消",role:.cancel) {}; Button("移除",role:.destructive) { if d.activeModel != model { shelf.remove(model) } }
    } message:{ model in Text("将删除“"+model.title+"”的下载文件。听写记录不变，之后可重新安装。") }
  }
}

// Keep streaming text in a fixed-height surface. The previous finalized passage stays
// mounted below, with its own selection, undo state and scroll position.
private struct StreamTail: View {
  let d: Desk
  var body: some View {
    let text = String((d.stable + d.tail).suffix(240))
    if let before = d.inkBefore(text) { Text(ReviewRuns.styled(before,text)) }
    else { Text(text.isEmpty ? "正在听…" : text).foregroundStyle(text.isEmpty ? .secondary : .primary) }
  }
}
struct LiveLine: View {
  @ObservedObject var d: Desk
  var body: some View {
    HStack(alignment:.top,spacing:9) {
      Image(systemName:"quote.opening").font(.caption).foregroundStyle(Color.inkMint).padding(.top,3)
      if d.recordingBusy {
        ScrollViewReader { reader in
          ScrollView { VStack(alignment:.leading,spacing:0) { StreamTail(d:d); Color.clear.frame(height:1).id("end") }.frame(maxWidth:.infinity,alignment:.leading) }
            .scrollIndicators(.hidden).onChange(of:d.stable+d.tail,initial:true) { _,_ in reader.scrollTo("end",anchor:.bottom) }
        }
      } else { Text("等待听写").foregroundStyle(.secondary); Spacer() }
    }.font(.body).frame(maxWidth:.infinity,minHeight:32,maxHeight:32,alignment:.topLeading)
  }
}
struct CaptureWave: View {
  let live: LiveCapture, active: Bool
  var body: some View { WaveMark(power:live.level,active:active,history:live.meterHistory) }
}
struct CaptureCaption: View {
  @ObservedObject var d:Desk
  private var instruction:String {
    if d.awaitingReview { return d.status == "待审阅" ? d.reviewKeyHint : d.status }
    if !d.allowMic {return "允许使用麦克风，就能试说第一句。"}
    if d.preparing {return "正在准备听写…"}
    if !d.keyConnected {return "点下方麦克风开始，再点一次结束。"}
    if !d.options.autoInsert || !d.allowInsert {return "按住说话，松开后在如流查看文字。"}
    return d.options.needsReview(continuous:false) ? "按住说话，松开审阅，再短按确认输入。" : "点进输入框，按住说话，松开即输入。"
  }
  var body:some View {
    Text(d.phase == .listen ? clockText(d.seconds) + (d.handsFree ? (d.reviewBeforeStopping ? " · 再按审阅" : " · 再按结束") : "") : instruction)
      .font(.callout).foregroundStyle(.secondary).monospacedDigit()
  }
}
