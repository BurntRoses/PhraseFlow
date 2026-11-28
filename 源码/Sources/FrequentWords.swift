import Foundation
import NaturalLanguage
import CryptoKit

// Record IDs make a review replace the evidence for that take, never increment it again.
// No sentence, time, app identity, microphone data or outside document is stored here.
struct FrequentWords: Codable, Equatable {
  struct Entry: Codable, Equatable, Identifiable {
    let id: UUID
    var spelling: String, count: Int, retired: Int
    var confirmations: Int? = nil, oldConfirmations: Int? = nil
  }
  private struct Take: Codable, Equatable { let id: UUID; var words: [String]; var confirmed: [String]? = nil }
  private var takes: [Take] = [], entries: [String: Entry] = [:], excluded = Set<String>()
  static let threshold = 3, window = 80, capacity = 600
  // Recency is measured in distinct takes, not in time while the app sits unused.
  // User confirmations receive more weight; rereading one take never creates extra votes.
  private func heat() -> [String:Int] {
    var score=entries.mapValues {min(8,$0.count)+min(8,$0.confirmations ?? 0)*3}
    for (age,t) in takes.reversed().enumerated() {let weight=age<6 ? 8:age<20 ? 4:age<45 ? 2:1
      for w in t.words {score[w,default:0]+=weight}; for w in t.confirmed ?? [] {score[w,default:0]+=weight*2}}
    return score
  }
  var ordered: [Entry] { let score=heat();return entries.values.sorted { a,b in
    let x=score[a.spelling.lowercased(),default:0],y=score[b.spelling.lowercased(),default:0]
    return x==y ? a.spelling.localizedStandardCompare(b.spelling) == .orderedAscending : x>y } }
  var forRecognition:[Entry] {
    var votes=[String:Int]();for t in takes {for k in t.confirmed ?? [] {votes[k,default:0]+=1}}
    return ordered.prefix(160).map{e in var next=e;next.confirmations=votes[e.spelling.lowercased()] ?? 0;return next}
  }
  var hasEvidence: Bool { !entries.isEmpty || takes.contains { !$0.words.isEmpty } }
  private static func exclusionKey(_ key: String) -> String { Data(SHA256.hash(data: Data(key.utf8))).base64EncodedString() }
  func allows(_ name:String)->Bool {excluded.isEmpty || !excluded.contains(Self.exclusionKey(name.lowercased()))}
  // Confirmed vocabulary is visible on the first deliberate edit; passive vocabulary
  // still needs three independently heard takes. Only words still in this revision survive.
  mutating func observe(_ names:[String], id:UUID, supported:Set<String>?=nil, confirmed:[String]=[]) {
    let old=takes.firstIndex{$0.id==id}, prior=old.map{takes[$0]}, carried=Set(prior?.words ?? [])
    var spell=[String:String](), list=[String](), picks=Set<String>()
    for n in confirmed where allows(n) {let k=n.lowercased(); picks.insert(k);if spell[k]==nil {spell[k]=n;list.append(k)}}
    for n in names where list.count<96 {let k=n.lowercased();guard spell[k]==nil,allows(n),supported?.contains(k) != false || carried.contains(k) else{continue};list.append(k);spell[k]=n}
    let active=Set(list);picks.formUnion(Set(prior?.confirmed ?? []).intersection(active))
    let take=Take(id:id,words:list,confirmed:picks.isEmpty ? nil:picks.sorted());if let old {guard takes[old] != take else{return};takes[old]=take} else {guard !list.isEmpty else{return};takes.append(take)}
    var changed=active.union(carried)
    if takes.count>Self.window {let stale=takes.removeFirst();changed.formUnion(stale.words)
      for k in stale.words where entries[k] != nil {entries[k]?.retired+=1};for k in stale.confirmed ?? [] {if var e=entries[k] {e.oldConfirmations=(e.oldConfirmations ?? 0)+1;entries[k]=e}}}
    var counts=[String:Int](), reviewed=[String:Int]()
    for t in takes {for k in t.words where changed.contains(k) {counts[k,default:0]+=1};for k in t.confirmed ?? [] where changed.contains(k) {reviewed[k,default:0]+=1}}
    for k in changed {let prior=entries[k], n=(counts[k] ?? 0)+(prior?.retired ?? 0), c=(reviewed[k] ?? 0)+(prior?.oldConfirmations ?? 0)
      if c==0 && n<Self.threshold {entries.removeValue(forKey:k);continue}
      var e=prior ?? Entry(id:UUID(),spelling:spell[k] ?? k,count:0,retired:0);e.count=n;e.confirmations=c>0 ? c:nil;entries[k]=e}
    if entries.count>Self.capacity {for e in ordered.dropFirst(Self.capacity) {entries.removeValue(forKey:e.spelling.lowercased())}}
  }
  mutating func revise(_ text:String,id:UUID,confirmed:[String]) {
    let result=text.lowercased(), old=takes.first{$0.id==id}?.words ?? []
    observe(old.filter{ result.contains($0) }.map{entries[$0]?.spelling ?? $0},id:id,supported:[],confirmed:confirmed.filter{result.contains($0.lowercased())})
  }
  func retained(in text:String,id:UUID)->[String] {let s=text.lowercased();return (takes.first{$0.id==id}?.words ?? []).filter{s.contains($0)}.map{entries[$0]?.spelling ?? $0}}
  func confirmed(in id:UUID)->[String] {let keys=takes.first{$0.id==id}?.confirmed ?? [];return keys.map{entries[$0]?.spelling ?? $0}}
  mutating func restore(_ prior:[String],text:String,id:UUID,withdraw:[String]) {
    let removed=Set(withdraw.map{$0.lowercased()}).subtracting(prior.map{$0.lowercased()})
    if let i=takes.firstIndex(where:{$0.id==id}) {takes[i].confirmed=nil}
    let s=text.lowercased(), words=(takes.first{$0.id==id}?.words ?? []).filter{s.contains($0) && !removed.contains($0)}
    // Force the revision to recount previously confirmed keys even when its text already matched.
    let names=words.map{entries[$0]?.spelling ?? $0};observe(names,id:id,confirmed:prior.filter{s.contains($0.lowercased())})
  }
  mutating func forget(_ name: String) {
    let key = name.lowercased(); excluded.insert(Self.exclusionKey(key)); entries.removeValue(forKey: key)
    for i in takes.indices { takes[i].words.removeAll { $0 == key }; takes[i].confirmed?.removeAll { $0 == key } }
  }
  mutating func clear() { takes.removeAll(); entries.removeAll() }
  func hints(previous: [String], allows: (String) -> Bool) -> [String] {
    let recent = WordContext.fresh(previous.first ?? "").lowercased()
    guard !recent.isEmpty else { return [] }
    // Frequency is not evidence for an unrelated take, even for a distinctive identifier.
    return Array(ordered.lazy.filter {
      let w = $0.spelling
      return w.count >= 3 && recent.contains(w.lowercased())
    }.map(\.spelling).filter(allows).prefix(4))
  }
}

enum WordCapture {
  static func isCommon(_ word: String) -> Bool { stop.contains(word) }
  private static let stop = Set("这个 那个 这些 那些 一个 一种 有些 一点 一下 一些 一次 一样 一直 一起 一边 一会 一会儿 我们 你们 他们 她们 大家 自己 人家 有人 谁的 什么 为什么 怎么 怎么样 哪个 哪里 这样 那样 现在 刚才 刚刚 之前 之后 然后 接着 最后 首先 其次 第一 第二 今天 明天 昨天 最近 时候 时间 事情 东西 内容 问题 方法 工作 情况 方面 意思 原因 关系 感觉 结果 需要 可以 可能 应该 已经 就是 因为 所以 如果 但是 不过 其实 还有 没有 不是 不要 不能 不用 实在 特别 比较 非常 好像 还是 正在 确实 应当 主要 基本 一般 你好 谢谢 好的 好了 知道 觉得 认为 表示 开始 结束 看看 大概 基本上 实际上 也就是说 来说 对于 来看 确认 用词 名称 名字 项目 代号 版本 小组 系统 应用 测试 产品 我想 我说 好吧 对吧 是的 是吧 的话 来着 地方 公司 人员 方式 办法 部分 过程 时候 用户 个人 边上 对方 中间 重点 信息 记录 讨论 进行 使用 喜欢 经常 介绍 相关 词库 文本 文字 分享 一个是 另一个 另外 之前的 之后的 这次 那次 希望 同意 沟通 重新 更多 时候的 的时候 今天的 他们的 自己的 and the that this with from into have about would should could your our they them then also really hello thanks thank please there here today tomorrow something anything just some want like okay because actually don't again team project update use using next before after need said called".components(separatedBy: " "))
  private static let secret = try! NSRegularExpression(pattern: #"(?i)(密码|验证码|口令|密钥|私钥|身份证|银行卡|手机号|电话号码|住址|邮箱|电子邮件|账号|账户名|password|passcode|api[ _-]?key|access[ _-]?token|secret|https?://|www\.|[\w.+-]+@[\w.-]+|(?:[0-9][ -]?){6,}|[A-Za-z0-9_-]{28,}|(?:^|\s|[:：])[/~][\w./-]+)"#)
  private static let names = try! NSRegularExpression(pattern: #"[「『“《]([\p{Han}A-Za-z][\p{Han}A-Za-z0-9 ·-]{1,19})[」』”》]|(?:项目代号|项目名|产品名|小组名|名字|代号)(?:叫作|叫做|叫|是|为|：|:)([\p{Han}A-Za-z][\p{Han}A-Za-z0-9·-]{1,11})(?=$|[，。！？；、,!?;\s])"#)
  private static let latin = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_./@-])[A-Za-z][A-Za-z0-9-]{2,23}(?![A-Za-z0-9_./@-])"#)
  static func canLearn(_ text:String)->Bool {secret.firstMatch(in:text,range:NSRange(text.startIndex...,in:text))==nil}
  static func selectedWord(_ s:String)->Bool {
    guard (2...30).contains(s.count),s.contains(where:\.isLetter),!isCommon(s.lowercased()),canLearn(s) else{return false}
    if s.allSatisfy(\.isASCII) {return s.split(separator:" ").count<=3 && s.allSatisfy{$0.isLetter || $0.isNumber || " +#._-".contains($0)}}
    guard s.allSatisfy(SoundShelf.han) else{return false};if NameBoundary.plausible(s) || BuiltinVocabulary.shared.knowsSpelling(s){return true}
    let t=NLTokenizer(unit:.word);t.setLanguage(.simplifiedChinese);t.string=s;return s.count<=10 && t.tokenRange(at:s.startIndex)==s.startIndex..<s.endIndex
  }
  static func candidates(in text: String, vocabulary: BuiltinVocabulary) -> [String] {
    // Avoid tokenizing identifiers from sensitive clauses, including after punctuation inside an email or URL.
    guard secret.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil else { return [] }
    let text = text.utf8.count <= 32000 ? text : String(text.prefix(4800)) + "。" + String(text.suffix(4800))
    let tokenizer = NLTokenizer(unit: .word); tokenizer.setLanguage(.simplifiedChinese)
    let tagger = NLTagger(tagSchemes: [.lexicalClass])
    var result: [String] = [], seen = Set<String>()
    func add(_ w: String) {
      let key = w.lowercased()
      guard result.count < 96, (2...32).contains(w.count), !stop.contains(key), w.contains(where: \.isLetter),
        !w.allSatisfy(\.isNumber), seen.insert(key).inserted else { return }
      result.append(w)
    }
    for slice in text.components(separatedBy: CharacterSet(charactersIn: "。！？；!?;\n")) where !slice.isEmpty && result.count < 96 {
      let range = NSRange(slice.startIndex..., in: slice)
      let ns = slice as NSString
      var named: [String] = []
      for m in names.matches(in: slice, range: range) {
        let r = m.range(at: 1).location == NSNotFound ? m.range(at: 2) : m.range(at: 1)
        let w = ns.substring(with: r).trimmed
        if !w.contains(where: { "的了着吗呢啊我你".contains($0) }) { add(w); named.append(w) }
      }
      let exact = vocabulary.exactWords(in: slice)
      for w in exact { add(w.name) }
      for m in latin.matches(in: slice, range: range) {
        let w = ns.substring(with: m.range)
        if w.dropFirst().contains(where: \.isUppercase) || w.first?.isUppercase == true || w.contains(where: \.isNumber) || (w.count >= 4 && slice.contains(where: SoundShelf.han)) { add(w) }
      }
      tokenizer.string = slice; tagger.string = slice
      tagger.setLanguage(.simplifiedChinese, range: slice.startIndex..<slice.endIndex)
      tokenizer.enumerateTokens(in: slice.startIndex..<slice.endIndex) { r, _ in
        let w = String(slice[r]); guard (2...10).contains(w.count), w.allSatisfy(SoundShelf.han),
          !named.contains(where: { $0 != w && $0.contains(w) }), !exact.contains(where: { $0.name != w && $0.name.contains(w) }), !stop.contains(w) else { return true }
        let tag = tagger.tag(at: r.lowerBound, unit: .word, scheme: .lexicalClass).0
        if tag == .noun || (w.count >= 3 && (tag == nil || tag == .otherWord)) { add(w) }
        return result.count < 96
      }
    }
    return result
  }
}
