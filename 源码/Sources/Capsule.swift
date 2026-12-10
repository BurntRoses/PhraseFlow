import AppKit
import SwiftUI

extension Color {
  static let inkMint = Color(
    nsColor: NSColor(
      name: nil,
      dynamicProvider: { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
          ? NSColor(srgbRed: 0.43, green: 0.87, blue: 0.73, alpha: 1)
          : NSColor(srgbRed: 0.045, green: 0.42, blue: 0.335, alpha: 1)
      }))
}
struct WaveMark: View {
  var power: Double
  var active: Bool
  var color: Color = .inkMint
  var history: [Double] = []
  @Environment(\.accessibilityReduceMotion) var reduced
  var body: some View {
    HStack(alignment:.center,spacing:0) {
      GeometryReader { g in
        let count = 9, step = g.size.width / CGFloat(count)
        let silhouette = [0.21,0.32,0.61,0.82,1.0,0.76,0.53,0.36,0.21]
        HStack(alignment:.center, spacing:step*0.35) {
          ForEach(0..<count,id:\.self) { i in
            let loud = history.count == count ? history[i] : power
            let amp = active ? (0.09 + 0.91 * min(1,loud*1.4)) : 0.78
            Capsule().fill(color).frame(width:step*0.65, height:max(2,g.size.height*silhouette[i]*amp))
          }
        }.frame(maxWidth:.infinity,maxHeight:.infinity).animation(active && !reduced ? .easeOut(duration:0.13) : nil,value:history)
      }
    }.accessibilityHidden(true)
  }
}
struct ReviewRuns {
  struct Piece {
    var s: String
    var type: Int
  }
  static func diff(_ old: String, _ new: String, tail: Bool = true) -> [Piece] {
    let left = Array(tail ? String(old.suffix(320)) : old)
    let right = Array(tail ? String(new.suffix(320)) : new)
    var start = 0, endA = left.count, endB = right.count
    while start < min(endA,endB) && left[start] == right[start] { start += 1 }
    while endA > start, endB > start, left[endA-1] == right[endB-1] { endA -= 1; endB -= 1 }
    let prefix = String(left[..<start]), suffix = String(left[endA...]); let a = Array(left[start..<endA]), b = Array(right[start..<endB])
    if max(a.count,b.count) > 1800 { return [Piece(s:prefix,type:0),Piece(s:String(a),type:-1),Piece(s:String(b),type:1),Piece(s:suffix,type:0)].filter { !$0.s.isEmpty } }
    let diff = b.difference(from: a)
    let rm = Set(
      diff.removals.compactMap {
        if case .remove(let o, _, _) = $0 { return o }
        return nil
      })
    let add = Set(
      diff.insertions.compactMap {
        if case .insert(let o, _, _) = $0 { return o }
        return nil
      })
    var x = 0
    var y = 0
    var output: [Piece] = prefix.isEmpty ? [] : [Piece(s:prefix,type:0)]
    func append(_ c: Character, _ t: Int) {
      if output.last?.type == t {
        output[output.count - 1].s.append(c)
      } else {
        output.append(Piece(s: String(c), type: t))
      }
    }
    while x < a.count || y < b.count {
      if x < a.count && rm.contains(x) {
        append(a[x], -1)
        x += 1
      } else if y < b.count && add.contains(y) {
        append(b[y], 1)
        y += 1
      } else if x < a.count && y < b.count {
        append(b[y], 0)
        x += 1
        y += 1
      } else if x < a.count {
        append(a[x], -1)
        x += 1
      } else {
        append(b[y], 1)
        y += 1
      }
    }
    if !suffix.isEmpty { output.append(Piece(s:suffix,type:0)) }
    return output
  }
  // Recover unchanged clauses between distant edits without a quadratic whole-record diff.
  // Every hunk consumes original slices, so both columns reconstruct their own text exactly.
  static func transcriptDiff(_ old: String, _ new: String) -> [Piece] {
    guard max(old.utf16.count, new.utf16.count) > 1800 else { return diff(old,new,tail:false) }
    func clauses(_ text: String) -> [String] {
      var out = [String](), start = text.startIndex
      for i in text.indices where "，。！？；、,.!?;\n".contains(text[i]) {
        let end = text.index(after:i); out.append(String(text[start..<end])); start=end
      }
      if start < text.endIndex { out.append(String(text[start...])) }; return out
    }
    let a=clauses(old), b=clauses(new)
    var locations = [String:Int](), result = [Piece](), left=0, right=0
    for (i, clause) in b.enumerated() { locations[clause] = locations[clause] == nil ? i : -1 }
    func append(_ x: Int, _ y: Int) {
      guard left<x || right<y else { return }
      result += diff(a[left..<x].joined(), b[right..<y].joined(), tail:false)
    }
    for i in a.indices {
      guard let j=locations[a[i]], j >= right else { continue }
      append(i,j); result.append(Piece(s:a[i],type:0)); left=i+1; right=j+1
    }
    append(a.count,b.count); return result
  }
  static func excerpt(_ old:String,_ new:String)->AttributedString {
    let runs=transcriptDiff(old,new), n=14
    return styled(runs.enumerated().map{i,p in
      guard p.type==0,p.s.count>n*2 else{return p};let head=i>0 ? String(p.s.prefix(n)):"",tail=i+1<runs.count ? String(p.s.suffix(n)):""
      return Piece(s:head+" … "+tail,type:0)})
  }
  static func styled(_ a: String, _ b: String, tail: Bool = true) -> AttributedString {
    styled(diff(a, b, tail: tail))
  }
  static func styled(_ pieces: [Piece]) -> AttributedString {
    var result = AttributedString("")
    for part in pieces {
      var r = AttributedString(part.s)
      if part.type < 0 {
        r.foregroundColor = .red
        r.strikethroughStyle = .single
      } else if part.type > 0 {
        r.foregroundColor = .inkMint
        r.underlineStyle = .single
      }
      result.append(r)
    }
    return result
  }
}
private struct Frost: NSViewRepresentable {
  func makeNSView(context: Context) -> NSVisualEffectView {
    let n = NSVisualEffectView()
    n.material = .popover
    n.blendingMode = .behindWindow
    n.state = .active
    return n
  }
  func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}
private struct HandleArea: NSViewRepresentable {
  final class Handle: NSView {
    private var grip = NSPoint.zero
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.openHand) }
    override func mouseDown(with event: NSEvent) {
      guard let window else { return }; let p = NSEvent.mouseLocation; grip = NSPoint(x:p.x-window.frame.minX,y:p.y-window.frame.minY)
    }
    override func mouseUp(with event: NSEvent) { (window as? FloatPanel)?.endMove?() }
    override func mouseDragged(with event: NSEvent) { let p = NSEvent.mouseLocation; (window as? FloatPanel)?.moveByHand?(NSPoint(x:p.x-grip.x,y:p.y-grip.y),p) }
  }
  func makeNSView(context: Context) -> Handle { Handle() }
  func updateNSView(_ v: Handle, context: Context) {}
}
struct CapsuleView: View {
  @ObservedObject var desk: Desk
  var sample = false
  var lesson:DictationPractice?
  @Environment(\.accessibilityReduceMotion) var reduceMotion
  @Environment(\.accessibilityReduceTransparency) var opaque
  var preview: Bool { sample || (desk.previewing && desk.phase == .idle) }
  var active: Bool { preview || desk.phase == .listen }
  var headline: String {
    if preview { return "悬浮窗预览" }; if desk.panelEditing { return "修改定稿" }
    switch desk.phase {
    case .listen: return desk.handsFree ? "持续听写" : "正在听写"
    case .finish: return desk.confirming ? "正在输入" : "正在校对"
    case .notice, .result: return desk.status
    case .idle: return "正在听写"
    }
  }
  var stable: String { preview ? "明天下午开会，" : desk.stable }
  var tail: String { preview ? "请带上合同。" : desk.tail }
  var hasWords: Bool { !stable.isEmpty || !tail.isEmpty }
  @Environment(\.colorScheme) private var ambient
  @Environment(\.colorSchemeContrast) private var contrast
  var p: CapsuleAppearance { desk.options.appearance }
  private var scheme: ColorScheme { p.palette == .midnight ? .dark : ambient }
  private var inks: CapsulePalette.Inks { p.palette.inks(scheme) }
  @ViewBuilder func surface(_ rr: RoundedRectangle) -> some View {
    let solid = opaque || contrast == .increased || p.material == .solid
    let base = scheme == .dark ? Color(white:0.135) : Color(white:0.97)
    let pigment = CapsulePaint(inks:inks,wash:p.wash,moves:p.animate && p.light && !reduceMotion && !opaque && (sample || desk.phase != .idle || desk.previewing))
    ZStack {
      if solid {
        rr.fill(base)
        pigment.opacity(p.opacity)
      } else if #available(macOS 26,*), p.material == .glass {
        // Clear glass transmits the scene; pigment and edge treatment never fade the text.
        Color.clear.glassEffect(.clear,in:rr)
          .mask { rr.fill(.white.opacity(0.14+0.34*p.opacity)).overlay { rr.strokeBorder(.white,lineWidth:2) } }
        rr.fill(base.opacity((scheme == .dark ? 0.28 : 0.24) + 0.17*p.opacity))
        pigment.opacity(0.48*p.opacity)
        rr.strokeBorder(LinearGradient(colors:[.white.opacity(0.86),.white.opacity(0.09),inks.accent.opacity(0.26),.white.opacity(0.70)],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:1.15)
      } else {
        if sample { rr.fill(.regularMaterial) } else { Frost() }
        let porcelain = scheme == .dark ? Color(red:0.24,green:0.28,blue:0.29) : Color(white:0.97)
        rr.fill(porcelain.opacity(0.55 + 0.38*p.opacity))
        pigment.opacity(0.34*p.opacity)
        rr.strokeBorder((scheme == .dark ? Color.white:Color.black).opacity(0.08),lineWidth:0.5)
      }
    }.clipShape(rr).allowsHitTesting(false).accessibilityHidden(true)
  }
  var body: some View {
    let rr = RoundedRectangle(cornerRadius: p.radius, style: .continuous)
    VStack(alignment: .leading, spacing: CapsuleMetrics.gap) {
      if let lesson { PracticeInk(lesson:lesson,accent:inks.accent) }
      else if !preview, let replay=desk.capsuleReplay {
        CapsuleReplayView(desk:desk,review:replay)
      } else {
      HStack(spacing: p.width < 410 ? 4 : 7) {
        if active {
          if p.waveform && p.animate && !reduceMotion {
            Group {
              if preview { TimelineView(.periodic(from:.now, by:0.14)) { tick in
                let t = tick.date.timeIntervalSinceReferenceDate * 4
                WaveMark(power:0.5,active:true,color:inks.accent,history:(0..<9).map { 0.38 + 0.24 * sin(t + Double($0)*0.72) })
              } } else { WaveMark(power:desk.level,active:true,color:inks.accent,history:desk.meterHistory) }
            }.frame(width:24,height:17)
          } else { Image(systemName:"mic.fill").foregroundStyle(inks.accent).frame(width:24,height:17) }
        } else if desk.phase == .finish {
          ProgressView().controlSize(.small).frame(width: 24, height: 18)
        } else {
          Image(systemName: desk.panelEditing ? "pencil.line" : desk.icon).foregroundStyle(
            desk.phase == .notice ? Color.orange : Color.inkMint
          ).frame(width: 24, height: 18)
        }
        CapsuleHeading(title:headline,target:preview ? "示例输入框" : desk.deliveryHint,notice:desk.phase == .notice)
        if let hint=preview ? "再按结束" : desk.gestureHint { GestureHint(text:hint) }
        if !sample {
          Spacer(minLength: 0).frame(height: CapsuleMetrics.header).overlay { HandleArea() }.help(
            "拖动悬浮窗")
        } else {
          Spacer()
        }
        if active {
          Text(clockText(preview ? 4 : desk.seconds)).font(
            .system(size: 11, weight: .medium, design: .monospaced)
          ).foregroundStyle(.secondary).fixedSize(horizontal: true, vertical: false)
            .monospacedDigit()
          if preview && !sample { capsuleButton("xmark", "关闭预览") { desk.previewing = false } }
          if !preview && desk.handsFree && hasWords { copyButton }
          if desk.handsFree && !preview {
            capsuleButton("stop.fill", desk.reviewBeforeStopping ? "结束并审阅" : "结束听写") { desk.stopDictation() }
          }
        } else if desk.phase == .result && desk.panelEditing {
          PanelEditActions(d:desk)
        } else if desk.phase == .result {
          let followUp=desk.holdingSuggestions
          if !desk.choosingField {
            if desk.canRevisePanelResult {
              if p.width < 410 || followUp || desk.awaitingReview || desk.offersFieldChoice {
                capsuleButton("waveform.badge.magnifyingglass", "增强识别") {desk.rehear(inCapsule:true)}
              } else {
                Button { desk.rehear(inCapsule:true) } label: {
                  Text("增强识别").font(.system(size: 11, weight: .semibold)).fixedSize().padding(.horizontal, 8)
                    .frame(height: CapsuleMetrics.header).background(Color.inkMint.opacity(0.12), in: Capsule())
                }.buttonStyle(.plain).foregroundStyle(Color.inkMint).keyCue().help("在这里重听并校正用词")
              }
              if desk.offersFieldChoice { FieldChoice(d:desk) }
              else if desk.awaitingReview { ReviewAction(d:desk) }
              if !desk.awaitingReview && !desk.offersFieldChoice {
                capsuleButton("pencil", "修改正文"){desk.editPanelResult()}
              }
            }
            copyButton
          }
        }
        if !preview && desk.phase == .result { CapsuleClose(d:desk) }
        else if desk.phase == .notice {
          capsuleButton("xmark", "收起") { desk.dismiss() }
        }
      }.frame(minHeight: CapsuleMetrics.header)
      if !preview, desk.phase == .result, let id=desk.lastID {
        PanelWords(d:desk,id:id,original:desk.showEdits ? desk.raw : nil)
        CapsuleSuggestions(d:desk).id(id)
      } else if hasWords {
        let words = stable + tail
        PassageEditor(id:desk.capsuleTextID, value:words, label:"听写正文", size:p.typeSize,
          editable:false, bottomAtEntry:true, followsTail:true, compare:sample ? nil : desk.inkBefore(words),
          begin:{false}, change:{_ in}, save:{}, cancel:{})
          .modifier(CapsuleLineInk(size:p.typeSize,enabled:true))
      }
      }
    }.padding(.horizontal,CapsuleMetrics.insetX).padding(.top,CapsuleMetrics.dragHeight).padding(.bottom,CapsuleMetrics.insetY)
      .frame(maxWidth: .infinity, maxHeight: hasWords || desk.capsuleReplay != nil ? .infinity : nil, alignment: .leading)
      .background { surface(rr) }
      .overlay {
        if active && p.light && !opaque { rr.fill(LinearGradient(colors:[inks.accent.opacity(preview ? 0.10 : (p.animate && !reduceMotion ? 0.045 + 0.13*desk.level : 0.07)),.clear],startPoint:.leading,endPoint:.trailing)).allowsHitTesting(false) }
        if active && p.shimmer && p.animate && !reduceMotion && !opaque {
          TimelineView(.animation(minimumInterval:1/20)) { time in
            let pos = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:3.8)/3.8
            rr.strokeBorder(LinearGradient(colors:[.clear,inks.accent.opacity(0.32),.white.opacity(0.62),.clear],startPoint:UnitPoint(x:pos*1.7-0.7,y:0),endPoint:UnitPoint(x:pos*1.7,y:1)),lineWidth:1)
          }.allowsHitTesting(false).accessibilityHidden(true)
        }
      }.overlay(alignment:.top) {
        ZStack {
          Capsule().fill(.secondary.opacity(0.46)).frame(width:26,height:3).allowsHitTesting(false)
          if !sample { HandleArea().help("拖动定位") }
        }.frame(maxWidth:.infinity).frame(height:CapsuleMetrics.dragHeight).accessibilityHidden(true)
      }.overlay(alignment:.topTrailing) {
        if !sample { UpdateDot(updates:desk.updates).padding(.top,4).padding(.trailing,15) }
      }.environment(\.colorScheme,scheme).padding(CapsuleMetrics.outer).focusEffectDisabled()
      .accessibilityElement(children: .contain)
  }
  @ViewBuilder private var copyButton: some View {
    if p.width < 410 || desk.awaitingReview || desk.offersFieldChoice {
      capsuleButton(desk.copied ? "checkmark" : "doc.on.doc",desk.copyLabel){desk.copyCurrent()}.disabled(desk.copyText.isEmpty || desk.confirming)
    } else { Button { desk.copyCurrent() } label: {
      Label(desk.copied ? "已复制" : "复制", systemImage:desk.copied ? "checkmark" : "doc.on.doc")
        .font(.system(size:11,weight:.medium)).fixedSize().padding(.horizontal,8).frame(height:CapsuleMetrics.header)
        .background(Color.inkMint.opacity(0.10), in:Capsule())
    }.buttonStyle(.plain).foregroundStyle(Color.inkMint).keyCue().disabled(desk.copyText.isEmpty || desk.confirming)
      .accessibilityLabel(desk.copyLabel).help(desk.copyLabel)
    }
  }
  func capsuleButton(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View
  {
    IconAction(symbol: symbol, title: label, size: CapsuleMetrics.header, action: action)
      .background(.primary.opacity(0.065), in: Circle())
  }
}
private struct CapsuleHeading:View {
  let title:String, target:String?
  var notice=false
  var body:some View {
    HStack(spacing:4) {
      Text(title).font(.system(size:12,weight:.semibold)).lineLimit(notice ? 2 : 1).layoutPriority(1).help(title)
      if let target {
        Image(systemName:"arrow.right").font(.system(size:10,weight:.medium)).foregroundStyle(.secondary).accessibilityHidden(true)
        Text(target).font(.system(size:11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
          .accessibilityLabel("输入到"+target).help("输入到"+target)
      }
    }.layoutPriority(1)
  }
}
private struct GestureHint:View {
  let text:String
  var body:some View {Text(text).font(.system(size:10)).foregroundStyle(.secondary).lineLimit(1).fixedSize()}
}
private struct FieldChoice:View {
  @ObservedObject var d:Desk
  var body:some View { CapsuleAction("重选输入框",primary:true,action:d.chooseField).help("点回原窗口中的输入框，再短按听写键输入这段文字") }
}
private struct ReviewAction:View {
  @ObservedObject var d:Desk
  var body:some View {
    let insert=d.canSendReviewed, label=insert ? "确认并输入" : "确认定稿"
    CapsuleAction(d.options.appearance.width < 410 ? (insert ? "输入" : "定稿") : label,primary:true,action:d.confirmReview)
      .accessibilityLabel(label).help(d.reviewKeyHint)
  }
}
private struct CapsuleClose:View {
  @ObservedObject var d:Desk
  var body:some View { IconAction(symbol:"xmark",title:d.capsuleCloseLabel,size:CapsuleMetrics.header){d.closeResult()}
    .background(.primary.opacity(0.06),in:Circle()).disabled(d.confirming) }
}
private struct PracticeInk:View {
  let lesson:DictationPractice, accent:Color
  var body:some View {
    HStack(spacing:8) {
      WaveMark(power:0.55,active:lesson.stage != .review,color:accent).frame(width:22,height:16)
      CapsuleHeading(title:lesson.stage == .review ? "待审阅" : lesson.stage == .continuous ? "持续听写" : "正在听写",target:"练习输入框")
      GestureHint(text:lesson.gestureHint);Spacer(minLength:0)
      if lesson.stage == .review {
        CapsuleAction("确认并输入",primary:true){if !Desk.composing {lesson.confirm()}}
        IconAction(symbol:"xmark",title:"放弃本次练习",size:CapsuleMetrics.header){lesson.discard()}
      }
    }.frame(height:CapsuleMetrics.header)
    if lesson.stage == .review {TextField("修改练习文字",text:Binding(get:{lesson.draft},set:{lesson.draft=$0})).textFieldStyle(.plain).onSubmit { if !Desk.composing {lesson.confirm()} }}
    else {Text(lesson.draft).lineLimit(1)}
  }
}
private struct CapsuleAction: View {
  let title:String, primary:Bool, action:()->Void
  init(_ title:String,primary:Bool=false,action:@escaping()->Void){self.title=title;self.primary=primary;self.action=action}
  var body:some View {
    Button(action:action) {
      Text(title).font(.system(size:12,weight:.semibold)).lineLimit(1).fixedSize()
        .padding(.horizontal,10).frame(height:CapsuleMetrics.header)
        .foregroundStyle(primary ? Color.white : Color.inkMint)
        .background(primary ? Color(nsColor:NSColor(srgbRed:0.04,green:0.39,blue:0.30,alpha:1)) : Color.inkMint.opacity(0.10),in:Capsule())
    }.buttonStyle(.plain).keyCue().fixedSize()
  }
}
private struct CapsuleLineInk: ViewModifier {
  let size: CGFloat, enabled: Bool
  @Environment(\.colorSchemeContrast) private var contrast
  func body(content:Content) -> some View {
    content.mask {
      GeometryReader { g in
        if enabled, contrast != .increased, g.size.height > CapsuleMetrics.oneLine(size) + 6 {
          LinearGradient(stops:[.init(color:.black.opacity(0.66),location:0),.init(color:.black.opacity(0.76),location:0.42),
                                .init(color:.black,location:0.58)],startPoint:.top,endPoint:.bottom)
        } else {Color.black}
      }
    }
  }
}
private struct PanelWords: View {
  @ObservedObject var d: Desk
  let id: UUID, original: String?
  var available=true
  var body: some View {
    PassageEditor(id:id,value:d.reviewText,label:"悬浮窗正文，可编辑",size:d.options.appearance.typeSize,
      editable:available && d.canRevisePanelResult && !d.choosingField && !d.confirming && d.historyDraft == nil,editing:d.panelEditing,bottomAtEntry:original == nil,compare:original,
      begin:{d.editLast(open:false,inPanel:true);return d.panelEditing},change:{if d.panelEditing {d.draft=$0}},save:d.confirmReview,cancel:d.cancelEdit)
      .modifier(CapsuleLineInk(size:d.options.appearance.typeSize,enabled:!d.panelEditing && original == nil))
      .frame(maxWidth:.infinity,maxHeight:.infinity).help(d.canRevisePanelResult ? "点按文字修改" : "定稿已交给原应用")
  }
}
private struct PanelEditActions: View {
  @ObservedObject var d:Desk
  var body:some View {
    HStack(spacing:6) {
      CapsuleAction("取消",action:d.cancelEdit)
      CapsuleAction(d.canReplaceDelivered ? "确认替换" : d.canSendReviewed ? "确认并输入" : "保存",primary:true,action:d.confirmReview).help(d.reviewKeyHint).disabled(d.draft.trimmed.isEmpty || d.confirming)
    }.fixedSize()
  }
}
// Reading and candidate buttons do not acquire keyboard focus. Only a deliberate text edit does.
private struct CapsuleSuggestions:View {
  @ObservedObject var d:Desk
  var body:some View {
    switch d.suggestionView {
    case .prompt:
      HStack(spacing:6) {
        Text(d.onlyRevisesDraft ? "其他写法 · 仅改定稿" : "要看看其他写法吗？").font(.system(size:12)).foregroundStyle(.secondary).lineLimit(1)
        Spacer(minLength:2)
        CapsuleAction("查看建议",primary:true){d.setSuggestionView(.choices)}
        if !d.awaitingReview { CapsuleAction("完成"){d.dismiss()}.disabled(d.confirming).help("保留当前文字并收起浮窗") }
      }.frame(height:CapsuleMetrics.header)
    case .choices:
      ReadingPicker(text:d.reviewText,choices:d.readingChoices,choose:d.choosePanelReading,undo:d.canUndoReading ? d.undoReading:nil,
        compact:true,maxRows:2,heading:d.onlyRevisesDraft ? "可选写法 · 仅改定稿" : "可选写法",waiting:d.waitingChoices,remove:d.removeReadingChoice)
    case nil: EmptyView()
    }
  }
}
private struct CapsuleReplayView: View {
  @ObservedObject var desk: Desk
  @ObservedObject var review: Rehearing
  private var working: Bool { review.stage == .working }
  private var heading: String {
    switch review.stage {
    case .working: return (review.percent ?? 0)<49 ? "正在重听整段" : "正在逐句核对"
    case .done(let note): return Self.detail(review) == nil ? note : "复听结果"
    case .unavailable: return "无法复听"
    }
  }
  static func detail(_ r: Rehearing) -> String? {
    switch r.stage { case .unavailable(let s):return s; case .done(let s) where s.count>10:return s; default:return nil }
  }
  var body: some View {
    HStack(spacing:6) {
      Image(systemName:working ? "waveform.badge.magnifyingglass" : Self.isFailure(review) ? "exclamationmark.circle" : "checkmark.circle")
        .foregroundStyle(Self.isFailure(review) ? Color.orange : Color.inkMint).frame(width:20).accessibilityHidden(true)
      CapsuleHeading(title:desk.choosingField ? desk.status : desk.panelEditing ? "修改复听结果" : heading,target:desk.deliveryHint)
      if let hint=desk.gestureHint {GestureHint(text:hint)}
      if working, let n=review.percent { Text("\(n)%").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
      Spacer(minLength:4).frame(height:CapsuleMetrics.header).overlay { HandleArea() }.help("拖动悬浮窗")
      if desk.panelEditing { PanelEditActions(d:desk) }
      else if working {
        CapsuleCancel(action:desk.closeCapsuleReplay).frame(width:46,height:CapsuleMetrics.header)
      } else if !desk.choosingField {
        if desk.offersFieldChoice { FieldChoice(d:desk) } else if desk.awaitingReview {ReviewAction(d:desk)}
        IconAction(symbol:desk.copied ? "checkmark" : "doc.on.doc",title:desk.copyLabel,size:CapsuleMetrics.header){desk.copyCurrent()}
      }
      CapsuleClose(d:desk)
    }.frame(height:CapsuleMetrics.header)
    if working {
      ProgressView(value:Double(review.percent ?? 0),total:100).progressViewStyle(.linear).tint(.inkMint).frame(height:4)
    } else if !desk.panelEditing, let note=Self.detail(review) {
      Text(note).font(.system(size:12)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
    }
    PanelWords(d:desk,id:review.recordID,original:desk.options.appearance.review && !working ? review.original : nil,available:!working)
    CapsuleSuggestions(d:desk).id(review.recordID)
  }
  private static func isFailure(_ r:Rehearing)->Bool { if case .unavailable=r.stage{return true};return false }

}

// Keep AppKit's mouse tracking alive while progress changes redraw the title. The first
// click after ordering a non-key panel back onto the screen must cancel the running job.
private struct CapsuleCancel: NSViewRepresentable {
  let action:()->Void
  final class Control:NSButton {
    override func acceptsFirstMouse(for event:NSEvent?)->Bool { true }
    override var needsPanelToBecomeKey:Bool { false }
  }
  final class Target:NSObject { var act:()->Void = {}; @objc func cancel(){act()} }
  func makeCoordinator()->Target { Target() }
  func makeNSView(context:Context)->Control {
    let b=Control(title:"取消",target:context.coordinator,action:#selector(Target.cancel));b.bezelStyle = .accessoryBarAction
    b.controlSize = .small;b.refusesFirstResponder=true;b.focusRingType = .none;b.toolTip="取消增强识别";b.setAccessibilityLabel("取消增强识别");return b
  }
  func updateNSView(_ b:Control,context:Context){context.coordinator.act=action}
}

// One set of insets drives both the fitted panel and its SwiftUI content.
enum CapsuleMetrics {
  static let insetX: CGFloat = 16, insetY: CGFloat = 7, outer: CGFloat = 3
  static let header: CGFloat = 26, gap: CGFloat = 4, leading: CGFloat = 3
  static let dragHeight: CGFloat = 13
  static let shell = dragHeight + insetY + 2 * outer + header
  static func oneLine(_ size:CGFloat) -> CGFloat {
    inkHeight("汉Ag",width:320,font:.systemFont(ofSize:size,weight:.medium))
  }
  static func transcriptHeight(_ text:String, width:CGFloat, size:CGFloat) -> CGFloat {
    // CJK-only lines can be shorter than mixed Latin/CJK lines at the same point
    // size. Measure the real TextKit fragments so a third line never peeks out.
    let tail=String(text.suffix(400)), w=max(1,width-2*(insetX+outer)-4)
    if let cached=lastFit,cached.text==tail,cached.width==w,cached.size==size{return cached.height}
    let p=NSMutableParagraphStyle();p.lineSpacing=leading
    let store=NSTextStorage(string:tail,attributes:[.font:NSFont.systemFont(ofSize:size,weight:.medium),.paragraphStyle:p])
    let layout=NSLayoutManager(), container=NSTextContainer(containerSize:NSSize(width:w,height:.greatestFiniteMagnitude))
    container.lineFragmentPadding=0;store.addLayoutManager(layout);layout.addTextContainer(container)
    var previous:CGRect?, last:CGRect?
    layout.enumerateLineFragments(forGlyphRange:layout.glyphRange(for:container)){_,used,_,_,_ in previous=last;last=used}
    if layout.extraLineFragmentRect.height>0 {previous=last;last=layout.extraLineFragmentRect}
    let ink=last.map{$0.maxY-(previous?.minY ?? $0.minY)} ?? oneLine(size)
    let height=shell+gap+ceil(ink)+4;lastFit=(tail,w,size,height);return height
  }
  private static var lastFit:(text:String,width:CGFloat,size:CGFloat,height:CGFloat)?
  static func inkHeight(_ text: String, width: CGFloat, font: NSFont) -> CGFloat {
    let p = NSMutableParagraphStyle()
    p.lineSpacing = leading
    return ceil(
      (text as NSString).boundingRect(
        with: NSSize(width: max(1, width - 2 * (insetX + outer) - 4), height: 1200),
        options: [.usesLineFragmentOrigin, .usesFontLeading],
        attributes: [.font: font, .paragraphStyle: p]
      ).height)
  }
}
final class FloatPanel: NSPanel {
  var receivedInput: ((InputTarget.PanelInput,TimeInterval)->Void)?
  private func account(_ event:NSEvent) {
    guard event.window === self else {return}
    let kind:InputTarget.PanelInput
    switch event.type {
    case .leftMouseDown:kind = .left; case .rightMouseDown:kind = .right; case .otherMouseDown:kind = .other
    case .keyDown where isKeyWindow && acceptsEditor:kind = .key
    default:return
    }
    receivedInput?(kind,event.timestamp)
  }
  override func performKeyEquivalent(with e:NSEvent)->Bool {account(e);return super.performKeyEquivalent(with:e)}
  var moveByHand: ((NSPoint,NSPoint)->Void)?
  var endMove: (() -> Void)?
  private var grip: CGPoint?
  // Receive the dedicated grip before the glass hosting view; text and buttons use normal hit testing.
  override func sendEvent(_ e:NSEvent) {
    account(e)
    switch e.type {
    case .leftMouseDown:
      let p=e.locationInWindow
      if p.y >= frame.height-CapsuleMetrics.outer-CapsuleMetrics.dragHeight && p.y <= frame.height {
        grip=p; return
      }
    case .leftMouseDragged:
      if let g=grip {let p=NSEvent.mouseLocation;moveByHand?(.init(x:p.x-g.x,y:p.y-g.y),p); return}
    case .leftMouseUp:
      if grip != nil {grip=nil;endMove?();return}
    default: break
    }
    super.sendEvent(e)
  }
  var screenLimits:PanelBounds?
  override func constrainFrameRect(_ rect:NSRect,to screen:NSScreen?)->NSRect {
    // AppKit normally reclamps against visibleFrame, including the hidden menu bar.
    // Only our own fullscreen panel uses the per-display, camera-aware bounds.
    guard let limits=screenLimits, limits.full,screen?.frame.contains(limits.area) == true else {return super.constrainFrameRect(rect,to:screen)}
    return limits.fitted(rect.origin,size:rect.size)
  }
  var acceptsEditor = false
  override var canBecomeKey: Bool { acceptsEditor }
  override var canBecomeMain: Bool { false }
}
private final class PanelHost: NSHostingView<CapsuleView> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
final class CapsuleController {
  let panel: FloatPanel
  private let desk: Desk
  private var visibleToken = 0
  private var fadingOut = false
  private var hitBacking: Bool?
  private let space=PanelSpace()
  private var dragAnchor:(key:String,value:CapsuleAppearance.Anchor)?
  private var observers:[(NotificationCenter,NSObjectProtocol)] = []
  private func dragged(_ origin:NSPoint, pointer:NSPoint) {
    guard let s=NSScreen.screens.first(where:{$0.frame.contains(pointer)}) ?? panel.screen else {return}
    let limits=space.bounds(on:s,owner:desk.presentationOwner,nativeFullScreen:desk.fullScreenDisplay), rect=limits.fitted(origin,size:panel.frame.size)
    panel.screenLimits=limits
    dragAnchor=(PanelSpace.key(s,desk.options.appearance.position),limits.anchor(rect))
    desk.screen=s.frame;panel.setFrame(rect,display:true)
  }
  private func finishDrag() {
    guard let a=dragAnchor else {return};dragAnchor=nil
    desk.options.appearance.anchors[a.key]=a.value
  }
  deinit {presentationMonitor?.invalidate(); for (center,token) in observers {center.removeObserver(token)}}
  init(_ d: Desk) {
    desk = d
    panel = FloatPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    panel.title = "听写悬浮窗"; panel.becomesKeyOnlyIfNeeded = true
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = true
    panel.hidesOnDeactivate = false
    panel.canHide = false
    panel.isFloatingPanel=true; panel.animationBehavior = .none
    panel.level = .statusBar
    panel.collectionBehavior = [
      .moveToActiveSpace, .canJoinAllApplications, .fullScreenAuxiliary, .stationary, .ignoresCycle,
    ]
    panel.isMovableByWindowBackground = false
    panel.isReleasedWhenClosed = false
    let view = PanelHost(rootView: CapsuleView(desk: d))
    view.sizingOptions = []
    panel.contentView = view
    panel.receivedInput = { [weak d] in d?.notePanelInput($0,at:$1) }
    desk.focusPanelEditor = { [weak self] in
      DispatchQueue.main.async { [weak self] in
        guard let self,self.desk.panelEditing,self.panel.isVisible,self.panel.acceptsEditor,
              let root=self.panel.contentView else {return}
        func reader(_ v:NSView)->PassageEditor.Reader? {if let r=v as? PassageEditor.Reader{return r};for sub in v.subviews {if let r=reader(sub){return r}};return nil}
        root.layoutSubtreeIfNeeded()
        guard let r=reader(root),r.enter() else{return}
        r.text.focusForEditing()
        guard !r.text.hasMarkedText() else {return}
        let end=NSRange(location:r.text.string.utf16.count,length:0);r.text.setSelectedRange(end);r.text.scrollRangeToVisible(end)
      }
    }
    panel.endMove = { [weak self] in self?.finishDrag() }
    panel.setAccessibilityLabel("听写悬浮窗")
    panel.moveByHand = { [weak self] o,p in self?.dragged(o,pointer:p) }
    for (center,name) in [(NotificationCenter.default,NSApplication.didChangeScreenParametersNotification),
                          (NSWorkspace.shared.notificationCenter,NSWorkspace.activeSpaceDidChangeNotification),
                          (NSWorkspace.shared.notificationCenter,NSWorkspace.didActivateApplicationNotification)] {
      let token=center.addObserver(forName:name,object:nil,queue:.main) { [weak self] _ in
        guard let self else {return}; self.space.invalidate();self.restack?.cancel()
        guard self.desk.options.showCapsule, self.desk.phase != .idle || self.desk.previewing else {return};if name == NSWorkspace.activeSpaceDidChangeNotification {self.desk.refreshPanelSpaceHint()};self.sync(raise:true)
        // WindowServer finishes ordering a fullscreen Space after posting its notification.
        let item=DispatchWorkItem { [weak self] in self?.space.invalidate(); self?.sync(raise:true) }
        self.restack=item;DispatchQueue.main.asyncAfter(deadline:.now()+0.6,execute:item)
      }; observers.append((center,token))
    }
  }
  private var restack:DispatchWorkItem?
  private var firstOrder:UUID?
  private var presentationMonitor: Timer?
  private func startPresentationMonitor() {
    guard presentationMonitor == nil else { return }
    // A borderless full-screen surface can change level without a Space or activation
    // notification. Only monitor while the capsule is in use, using the shared window sample.
    let timer = Timer(timeInterval: 0.75, repeats: true) { [weak self] _ in
      guard let self, let screen = self.panel.screen ?? self.space.foregroundDisplay() else { return }
      let limits = self.space.bounds(on: screen, owner: self.desk.presentationOwner,
                                     nativeFullScreen: self.desk.fullScreenDisplay)
      let missing = self.space.isMissingFromScreen(self.panel)
      if missing || !self.panel.isOnActiveSpace || self.space.isCovered(self.panel,on:screen) || limits != self.panel.screenLimits {
        self.sync(raise: true, reattach: missing)
      }
    }
    timer.tolerance = 0.08
    presentationMonitor = timer
    RunLoop.main.add(timer, forMode: .common)
  }
  func sync(raise:Bool=false, reattach:Bool=false) {
    guard desk.options.showCapsule else {
      restack?.cancel()
      presentationMonitor?.invalidate(); presentationMonitor=nil
      firstOrder=nil; visibleToken+=1; fadingOut=false
      panel.acceptsEditor=false
      if panel.isVisible { panel.makeFirstResponder(nil); panel.orderOut(nil) }
      return
    }
    if panel.acceptsEditor && !desk.panelEditing && panel.isKeyWindow {
      // Ordering out releases the nonactivating panel’s keyboard claim without activating a different app.
      panel.makeFirstResponder(nil); panel.orderOut(nil)
    }
    panel.acceptsEditor=desk.panelEditing
    // Native glass is composited outside the backing store. A clear borderless window
    // can otherwise paint a complete capsule while WindowServer routes every click through it.
    let glass=desk.options.appearance.material == .glass
    if glass != hitBacking {
      panel.backgroundColor = glass ? NSColor.windowBackgroundColor.withAlphaComponent(0.035) : .clear
      panel.ignoresMouseEvents=false;hitBacking=glass
    }
    let motion = desk.options.appearance.animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    if (desk.phase == .idle && !desk.previewing) || (desk.phase == .result && desk.rehearing != nil && desk.capsuleReplay == nil) {
      firstOrder=nil
      presentationMonitor?.invalidate();presentationMonitor=nil
      if panel.isVisible && !fadingOut {
        fadingOut=true;visibleToken+=1;let token=visibleToken
        NSAnimationContext.runAnimationGroup { ctx in
          ctx.duration = motion ? 0.15 : 0
          panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
          if let self,self.visibleToken == token { self.panel.orderOut(nil);self.fadingOut=false }
        }
      }
      return
    }
    // A reopening during a fade must reverse the animation, even while the sampled
    // alpha is still 1. Otherwise the new suggestions can be visible but transparent.
    let reverseFade=fadingOut
    if reverseFade {visibleToken+=1;fadingOut=false}
    let fresh = firstOrder != desk.capsuleTextID
    if fresh {firstOrder=desk.capsuleTextID;space.invalidate()}
    let chosen = NSScreen.screens.first { $0.frame == desk.screen } ?? space.foregroundDisplay() ?? (panel.isVisible ? panel.screen : nil) ?? NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    guard let chosen else { return }
    let limits=space.bounds(on:chosen,owner:desk.presentationOwner,nativeFullScreen:desk.fullScreenDisplay),area=limits.area
    // Normal overlays stay above fullscreen content. A key editor must leave room for the system candidate window.
    let level=desk.panelEditing ? limits.editingLevel : limits.level
    let levelChanged=panel.level != level
    if levelChanged {panel.level=level}
    panel.screenLimits=limits
    let preview = desk.previewing && desk.phase == .idle
    let replay=desk.capsuleReplay
    let text = preview ? "明天下午开会，请带上合同。" : desk.phase == .result ? desk.reviewText : desk.stable + desk.tail
    let width = max(1,min(area.width - 16,desk.options.appearance.width))
    let display =
      desk.showEdits
      ? ReviewRuns.diff(desk.raw, desk.last).map(\.s).joined() : String(text.suffix(1200))
    // Long permission or device messages may wrap to two lines in a compact panel.
    let titleSpace = max(1, width - 2 * (CapsuleMetrics.insetX + CapsuleMetrics.outer) - 70)
    let noticeHeight = (desk.status as NSString).boundingRect(
      with: NSSize(width: titleSpace, height: 80),
      options: [.usesLineFragmentOrigin, .usesFontLeading],
      attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]
    ).height
    var height =
      text.isEmpty
      ? CapsuleMetrics.shell
        + (desk.phase == .notice ? max(0, min(34, ceil(noticeHeight)) - CapsuleMetrics.header) : 0)
      : CapsuleMetrics.transcriptHeight(display,width:width,size:desk.options.appearance.typeSize)
    if let replay, !desk.panelEditing {
      if replay.stage == .working {height+=CapsuleMetrics.gap+4}
      else if let note=CapsuleReplayView.detail(replay) {
        height+=CapsuleMetrics.gap+CapsuleMetrics.inkHeight(note,width:width,font:.systemFont(ofSize:12))+2
      }
    }
    if let mode=desk.suggestionView {
      height += CapsuleMetrics.gap + (mode == .prompt ? CapsuleMetrics.header : ReadingPicker.compactHeight(desk.readingChoices,in:text,maxRows:2,hasUndo:desk.canUndoReading))
    }
    let size = NSSize(width:width,height:min(height,max(1,area.height-16)))
    let placement=desk.options.appearance.position, key=PanelSpace.key(chosen,placement)
    let point=dragAnchor.flatMap { $0.key == key ? $0.value : nil } ?? desk.options.appearance.anchors[key]
    let rect=limits.frame(size,placement:placement,anchor:point)
    let was=panel.isVisible
    let changed = panel.frame != rect
    if changed {
      // Apply geometry synchronously; a queued resize animation must never undo a drag.
      panel.setFrame(rect, display:true)
    }
    // A background process may not run an AppKit fade on its first frame in another Space.
    if !was || reverseFade || fresh {panel.alphaValue=1}
    // Ordering a moveToActiveSpace panel back in attaches it to the current
    // desktop. The same operation on an all-Spaces panel can reuse the old assignment.
    let moveHere = !panel.isKeyWindow && (reattach || !panel.isOnActiveSpace)
    if was && moveHere {panel.orderOut(nil);panel.alphaValue=1}
    if !was || raise || fresh || levelChanged || moveHere {panel.orderFrontRegardless()}
    startPresentationMonitor()
    if reverseFade {
      NSAnimationContext.runAnimationGroup { ctx in
        ctx.duration = motion ? 0.15 : 0
        panel.animator().alphaValue = 1
      }
    }
  }
}
