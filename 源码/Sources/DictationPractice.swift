import AppKit
import SwiftUI
import Observation

enum DictationGesture {
  static func isTap(_ duration:TimeInterval)->Bool { (0..<0.23).contains(duration) }
}

struct GesturePreferences:View {
  @ObservedObject var d:Desk
  private enum StopChoice:Int,CaseIterable {case direct,review,off}
  private func picker(_ title:String, hold:Bool)->some View {
    let choice=Binding<StopChoice>(get:{
      if !hold && !d.options.shortToggle {return .off}
      return d.options.needsReview(continuous:!hold) ? .review : .direct
    },set:{value in
      var options=d.options
      if hold { options.reviewFirst = value == .review }
      else {options.shortToggle = value != .off;if value != .off {options.reviewAfterTap = value == .review}}
      d.options=options
    })
    return HStack {Text(title);Spacer();Picker(title,selection:choice) {
      Text(d.options.autoInsert ? "直接输入" : "直接定稿").tag(StopChoice.direct)
      if d.options.showCapsule { Text("先审阅").tag(StopChoice.review) }
      if !hold {Text("关闭短按").tag(StopChoice.off)}
    }.labelsHidden().frame(width:118).keyCue() }.frame(minHeight:Layout.row)
  }
  var body:some View {
    picker("按住说话，松开时",hold:true); Divider()
    picker("短按听写，再按时",hold:false)
  }
}

// A rehearsal has no microphone, external recipient, library or learning store.
@Observable final class DictationPractice {
  enum Stage { case ready, held, continuous, review, inserted, discarded }
  static let sample="明天下午三点见。"
  private(set) var stage:Stage = .ready
  var draft=""
  var field=""
  @ObservationIgnored private var options=Options()
  @ObservationIgnored private var downAt:TimeInterval?
  @ObservationIgnored private var ticket=UUID()
  var gestureHint:String {
    if stage == .review {return "短按确认"}
    let continuous=stage == .continuous
    return (continuous ? "再按" : "松开") + (options.needsReview(continuous:continuous) ? "审阅" : "结束")
  }
  func reset() { ticket=UUID();downAt=nil;stage = .ready;draft="";field="" }
  func chord() { downAt=nil;if stage == .held {reset()} }
  func down(at time:TimeInterval, options next:Options) {
    guard downAt == nil else {return};ticket=UUID()
    if stage != .review && stage != .continuous {
      reset();options=next;draft=Self.sample;stage = .held
    }
    downAt=time
  }
  func up(at time:TimeInterval) {
    guard let start=downAt else {return};downAt=nil
    let elapsed=time-start
    switch stage {
    case .review:if (0...0.45).contains(elapsed) {confirm()}
    case .continuous: finish(continuous:true)
    case .held:
      if DictationGesture.isTap(elapsed) {if options.shortToggle {stage = .continuous} else {reset()}}
      else {finish(continuous:false)}
    default:break
    }
  }
  private func finish(continuous:Bool) { if options.needsReview(continuous:continuous) {stage = .review} else {confirm()} }
  func confirm() {guard !draft.trimmed.isEmpty else {return};field=draft.trimmed;stage = .inserted;downAt=nil}
  func discard() {reset();stage = .discarded}
  func demonstrate(hold:Bool,options:Options) {
    let time=ProcessInfo.processInfo.systemUptime;down(at:time,options:options)
    if hold {let token=ticket;DispatchQueue.main.asyncAfter(deadline:.now()+0.7) { [weak self] in
      if self?.ticket==token {self?.up(at:time+0.7)}
    }} else {up(at:time+0.1)}
  }
}

struct PracticeConversation:View {
  @ObservedObject var d:Desk
  let lesson:DictationPractice
  private var live:Bool {[.held,.continuous,.review].contains(lesson.stage)}
  var body:some View {
    VStack(alignment:.leading,spacing:8) {
      Label("按听写键练习：\(d.activeTrigger.rawValue)",systemImage:"keyboard").font(.callout)
      VStack(alignment:.leading,spacing:8) {
        Label("练习对话",systemImage:"bubble.left.and.bubble.right").font(.headline)
        VStack(alignment:.leading,spacing:4) {
          Text("我们几点见？").padding(.vertical,3).padding(.horizontal,9).background(.quaternary,in:RoundedRectangle(cornerRadius:10))
          ZStack { if live {CapsuleView(desk:d,sample:true,lesson:lesson)} }.frame(maxWidth:.infinity).frame(height:88)
        }
        HStack {Image(systemName:"text.cursor").accessibilityHidden(true);Text(lesson.field.isEmpty ? "练习输入框" : lesson.field).lineLimit(1);Spacer()}
          .foregroundStyle(lesson.field.isEmpty ? Color.secondary:.primary).padding(9).background(.background,in:RoundedRectangle(cornerRadius:9)).accessibilityLabel(lesson.field.isEmpty ? "空的练习输入框" : "练习输入框："+lesson.field)
      }.padding(10).background(.quaternary.opacity(0.55),in:RoundedRectangle(cornerRadius:14))
      HStack(spacing:8) {
        switch lesson.stage {
        case .ready,.discarded,.inserted:
          Button(lesson.stage == .ready ? "模拟按住" : "再练一次"){lesson.demonstrate(hold:true,options:d.options)}.deskAction()
          if d.options.shortToggle { Button("模拟短按"){lesson.demonstrate(hold:false,options:d.options)}.deskAction() }
        case .continuous:Button("结束听写"){lesson.demonstrate(hold:false,options:d.options)}.deskAction()
        case .review:Text("点文字可改，短按听写键确认。").font(.callout)
        case .held:Text("松开听写键结束。").font(.callout)
        }
        Spacer();Text(lesson.stage == .discarded ? "已放弃" : lesson.stage == .inserted ? "已输入练习框" : "示例文字 · 不录音").font(.callout).foregroundStyle(.secondary)
      }.frame(minHeight:30)
    }
  }
}
