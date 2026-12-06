import AVFoundation
import SwiftUI

// A recording is one acoustic timeline, including when a word straddles two saved files.
// Never seed the decoder with the disputed transcript: it is only used for comparison.
struct ReplayRequest {
  let url: URL, expectedSections: Int?
  var model: SpeechModel, directory: URL
  let level: EditLevel
  let terms: [Term], learned: [Term], previous: [String], hints: [String], policy: WordPolicy, proof: Bool

  var alternateDirectory: URL? = nil
  var familiar:[FrequentWords.Entry]=[]

  static func model(for chosen: SpeechModel, installed: Set<SpeechModel>) -> SpeechModel {
    if chosen == .mandarinXL, installed.contains(chosen) { return chosen }
    return [.precision, .long, .extended, .standard].first(where: installed.contains) ?? .bundled
  }

  private func tracks() throws -> [URL] {
    let fm = FileManager.default
    guard fm.fileExists(atPath: url.path) else { throw VoiceFault.message("找不到这段录音，原稿未变。") }
    guard url.pathExtension == "clips" else { return [url] }
    let files = SectionRecorder.tracks(url)
    guard !files.isEmpty, expectedSections.map({ $0 == files.count }) ?? true,
      files.enumerated().allSatisfy({ Int($0.element.deletingPathExtension().lastPathComponent) == $0.offset + 1 })
    else { throw VoiceFault.message("录音分节不完整，无法核对整段原稿。") }
    return files
  }

  func run(original: String = "", report: (Int) -> Void) throws -> ReplayEvidence.Result {
    try Task.checkCancellation()
    let files = try tracks()
    let lengths = try files.map { url -> Int64 in
      let f=try AVAudioFile(forReading:url)
      guard f.processingFormat.sampleRate==16000, f.processingFormat.channelCount==1, f.length>0 else { throw VoiceFault.message("无法读取这段录音。") }; return f.length
    }
    let total=Double(lengths.reduce(0,+)); var lastProgress = -1
    func read(_ begin:Int, _ end:Int, _ consume:([Float]) throws->Void) throws {
      var done:Int64=0
      for (i,url) in files.enumerated() {
        let f=try AVAudioFile(forReading:url,commonFormat:.pcmFormatFloat32,interleaved:false)
        guard f.length==lengths[i],let buf=AVAudioPCMBuffer(pcmFormat:f.processingFormat,frameCapacity:4096) else { throw VoiceFault.message("录音分节已变化。") }
        while f.framePosition<lengths[i] {
          try Task.checkCancellation(); try f.read(into:buf,frameCount:4096)
          guard buf.frameLength>0,let p=buf.floatChannelData?[0] else { throw VoiceFault.message("录音提前中断。") }
          try consume(Array(UnsafeBufferPointer(start:p,count:Int(buf.frameLength)))); done+=Int64(buf.frameLength)
          let pct=begin+Int(Double(done)/total*Double(end-begin)); if pct != lastProgress { lastProgress=pct; report(pct) }
        }
      }
    }
    try model.package?.validate(directory); try Task.checkCancellation()
    var decoder=try Recognizer(directory,profile:model,deepSearch:true)
    var vocab=SessionVocabulary()
    func whole(_ r:Recognizer) throws -> (raw:String,final:String,choices:[ReadingChoice],source:String) {
      let stream=try vocab.open(r,level:level,terms:terms,policy:policy,learned:learned,previous:previous,proof:proof,replayHints:hints,familiar:familiar)
      try read(0,48){ _=stream.feed($0,preview:false) }; try Task.checkCancellation(); return stream.end()
    }
    let reading=try whole(decoder); try Task.checkCancellation()
    if let alternateDirectory, model != .bundled { decoder=try Recognizer(alternateDirectory,profile:.bundled,deepSearch:true) }
    var windows=WindowHearing(); try read(49,95){ try windows.feed($0,recognizer:decoder) }
    let independently=try windows.finish(decoder); try Task.checkCancellation(); report(98)
    func prefer(_ base:ReplayEvidence.Result)->ReplayEvidence.Result {
      guard proof else{return base};let shield=WordBias(policy.blocked)
      return PersonalReadings(terms:terms.filter{!shield.discourages($0.spelling)},familiar:familiar).review(base,index:Transcript.WordIndex(terms),bias:shield)
    }
    let full=reading.final.trimmed
    let active = proof ? vocab.words(for:policy) : BuiltinVocabulary.plain
    if !Desk.hasWords(full) {
      // Soft speech sometimes survives only in the gain-adjusted windows. One reading can
      // supply alternatives or an unsaved preview, but must not outvote an existing draft.
      guard Desk.hasWords(independently) else {throw VoiceFault.message("没有听清可核对的语音。")}
      let only=Transcript.render(independently,level:level,index:Transcript.WordIndex(terms),vocabulary:active,final:true,decoderLayout:true)
      var result = prefer(ReplayEvidence.singleHearing(original:original,heard:only,terms:terms,blocked:policy.blocked))
      result.formattingSource = independently
      return result
    }
    let witness=Transcript.replayWitness(independently,index:Transcript.WordIndex(terms),vocabulary:active)
    var result=ReplayEvidence.reconcile(original:original,full:full,raw:reading.raw,witness:witness,
      offered:reading.choices,terms:terms,blocked:policy.blocked,vocabulary:active)
    if proof, !original.isEmpty, let sounds=BuiltinVocabulary.shared.classics {
      let index=Transcript.WordIndex(terms,graph:active.graph,previousLine:previous.first ?? "")
      result=ReplayVocabulary.review(result.text,vocabulary:active,index:index,offered:result.choices,
        witnessed:ReplayEvidence.witness(for:result.text,heard:witness,sounds:sounds))
    }
    try Task.checkCancellation(); result = prefer(result); result.formattingSource = reading.source; return result
  }
}

// Completion is delivered on the main thread and bound to one text revision and record.
final class Rehearing: ObservableObject, Identifiable {
  enum Stage: Equatable { case working, done(String), unavailable(String) }
  let id=UUID(), recordID:UUID, original:String, origin:Page, forDraft:Bool
  var inCapsule:Bool
  let requestedLevel: EditLevel?
  @Published private(set) var stage=Stage.working
  @Published private(set) var percent:Int?
  @Published var preview: String?
  @Published var previewChoices=[ReadingChoice]()
  @Published private(set) var previousPreviews=[(text:String,choices:[ReadingChoice],origins:[ReadingChoice:ReadingChoice])]()
  func removePreviewChoice(_ choice:ReadingChoice) {
    guard previewChoices.contains(choice) else{return};previewChoices.removeAll{$0==choice}
    var previous=choice
    for i in previousPreviews.indices.reversed() {
      let saved=previousPreviews[i]
      guard let prior=previous.previous(in:saved.choices,text:saved.text,origins:saved.origins) else{break}
      previousPreviews[i].choices.removeAll{$0==prior};previous=prior
    }
  }
  func pickPreview(_ choices:[ReadingChoice]) {
    guard let before=preview,let edit=ReadingEdits.apply(choices,in:before,pool:previewChoices) else {return}
    previousPreviews.append((before,previewChoices,edit.origins));preview=edit.text;previewChoices=edit.remaining
  }
  func undoPreview() {if let prior=previousPreviews.popLast() {preview=prior.text;previewChoices=prior.choices}}
  private var job:Task<Void,Never>?, ticket:UUID?
  init(id:UUID,original:String,origin:Page,draft:Bool,inCapsule:Bool=false, requestedLevel:EditLevel?=nil) {
    self.requestedLevel=requestedLevel
    recordID=id; self.original=original; self.origin=origin; forDraft=draft; self.inCapsule=inCapsule
  }
  func start(_ request:ReplayRequest, complete:@escaping(ReplayEvidence.Result)->Void) {
    cancel(); let token=UUID(), base=requestedLevel == nil ? original : ""; ticket=token
    job=Task.detached(priority:.userInitiated){ [weak self] in
      do {
        let result=try request.run(original:base){ n in DispatchQueue.main.async { [weak self] in if self?.ticket==token { self?.percent=n } } }
        try Task.checkCancellation(); DispatchQueue.main.async { [weak self] in guard self?.ticket==token else { return }; complete(result) }
      } catch is CancellationError {} catch {
        let why=(error as? VoiceFault)?.localizedDescription ?? "无法读取这段录音。"
        DispatchQueue.main.async { [weak self] in if self?.ticket==token { self?.fail(why) } }
      }
    }
  }
  func done(_ text:String) { cancel(); stage = .done(text) }
  func fail(_ text:String) { cancel(); stage = .unavailable(text) }
  func cancel() { ticket=nil; job?.cancel(); job=nil }
  deinit { job?.cancel() }
}

struct RehearingInline: View {
  @ObservedObject var d:Desk
  @ObservedObject var review:Rehearing
  var body:some View {
    VStack(alignment:.leading,spacing:7) {
      HStack(spacing:8) {
        Image(systemName:"waveform.badge.magnifyingglass").foregroundStyle(Color.inkMint).accessibilityHidden(true)
        switch review.stage {
        case .working:
          Text((review.percent ?? 0)<49 ? "正在重听整段…" : "正在逐句核对…")
          Spacer(); if let n=review.percent { Text("\(n)%").monospacedDigit().foregroundStyle(.secondary) }
          Button("取消") { d.rehearing=nil }.deskAction().accessibilityLabel("取消增强识别")
        case .done(let message), .unavailable(let message):
          Text(message).fixedSize(horizontal:false,vertical:true); Spacer(minLength:2)
          IconAction(symbol:"xmark",title:"收起复听结果",size:24){d.rehearing=nil}
        }
      }.font(.callout)
      if review.stage == .working { ProgressView(value:Double(review.percent ?? 0),total:100).controlSize(.small) }
      if let preview=review.preview {
        Text(preview).textSelection(.enabled)
        ReadingPicker(text:preview,choices:review.previewChoices,choose:review.pickPreview,undo:review.previousPreviews.isEmpty ? nil : review.undoPreview,remove:review.removePreviewChoice)
        Button("复制文字") { _=InputTarget.copy(preview) }.deskAction()
      }
    }.padding(.horizontal,10).padding(.vertical,6).background(Color.inkMint.opacity(0.065),in:RoundedRectangle(cornerRadius:10))
  }
}
