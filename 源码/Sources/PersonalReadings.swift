import Foundation
import NaturalLanguage

// Chinese tokenizers often split a previously unseen name into a surname and two single
// characters. Only expand an actual edited span; never collect every surname-shaped n-gram.
enum NameBoundary {
  private static let surnames = Set("赵钱孙李周吴郑王冯陈褚卫蒋沈韩杨朱秦尤许何吕施张孔曹严华金魏陶姜戚谢邹喻柏窦章云苏潘葛奚范彭郎鲁韦昌马苗凤花方俞任袁柳鲍史唐费薛雷贺倪汤滕殷罗毕郝邬安常傅皮齐康伍余顾孟平黄穆萧尹姚邵汪毛禹狄米贝明臧计伏成戴宋茅庞熊纪舒屈项祝董梁杜阮蓝闵席季麻强贾路娄江童颜郭梅盛林刁钟徐邱骆高夏蔡田樊胡凌霍虞万柯卢莫邓房丁洪包左石崔龚程嵇邢滑裴陆荣翁荀甄封芮储靳段巫焦巴牧山谷车侯全班秋仲宫宁仇甘厉戎祖符刘景詹束龙叶幸司韶黎乔翟谭申庄温卓涂连曾沙关查游岳帅缪聂肖解区仝")
  private static let doubles = ["欧阳","司马","上官","诸葛","东方","夏侯","司徒","慕容","皇甫","尉迟","公孙","令狐","长孙","宇文","南宫"]
  private static let particles = Set("是的了在和与说想会要让把被来去给请我你他她它很到找对叫从向有这那都呢啊吗也就过将跟已按为而个把只又")
  static func plausible(_ s:String) -> Bool {
    let compound=doubles.contains(where:s.hasPrefix), n=s.count
    return (compound ? (3...4).contains(n) : n==3 && s.first.map(surnames.contains)==true) && s.allSatisfy(SoundShelf.han) && !s.dropFirst(compound ? 2:1).contains(where:particles.contains)
  }
  private static let titles = ["同学","老师","先生","女士","博士","主任","教授","医生","师傅","同事"]
  private static let peopleVerbs = ["联系","通知","转告","谢谢","认识","交给","麻烦","名字叫","名叫","我的朋友"]
  static func addressed(_ left:String,_ right:String) -> Bool {
    titles.contains(where:right.hasPrefix) || peopleVerbs.contains(where:left.hasSuffix)
  }
  static func shortName(_ s:String, heard:String) -> Bool {
    s.count == 2 && s.first == heard.first && s.first.map(surnames.contains) == true && !s.dropFirst().contains(where:particles.contains)
  }
  // When discussing spelling, protect the quoted output. An explicitly desired spelling
  // is different: both slots must be the very same decoder string in a tight contrast.
  private static let comparison = try! NSRegularExpression(pattern:#"^[\s，,]*(?:但(?:是)?|结果|却|反而|而不是|还是|总是)(?:(?:实际|最后|仍然|依然|还是|总是|却|会|要|被|都|给|又|把它)){0,4}(?:识别[成为]|写[成为]|听[成为]|转写[成为]|打成)(?:了)?[\s]*$"#)
  static func desiredSlot(_ left:String,_ right:String, heard:String) -> Bool {
    let wishes=["应该","应当","本应","本该","本来要","希望","想要"]
    let failures=["没能","没法","没有办法","没办法","无法"]
    let verbs=["写成","写为","识别成","识别为","听成","转写成","打成"]
    guard let verb=verbs.first(where:left.hasSuffix), let repeatAt=right.range(of:heard) else {return false}
    let lead=left.dropLast(verb.count)
    if let wish=wishes.first(where:lead.hasSuffix) {
      let before=lead.dropLast(wish.count)
      guard !["不","并非","不是","也没","未曾","没"].contains(where:before.hasSuffix) else {return false}
    } else if !verb.hasPrefix("识别") || !failures.contains(where:lead.hasSuffix) {return false}
    let gap=String(right[..<repeatAt.lowerBound]);return comparison.firstMatch(in:gap,range:NSRange(gap.startIndex...,in:gap)) != nil
  }
  static func frame(_ chars:[Character],_ span:Range<Int>)->Bool {
    let left=String(chars[max(0,span.lowerBound-6)..<span.lowerBound]),right=String(chars[span.upperBound..<min(chars.count,span.upperBound+5)])
    let l=left.last.map{!$0.isLetter || particles.contains($0)} ?? true
    let r=right.first.map{!$0.isLetter || particles.contains($0)} ?? true
    let address=titles.contains(where:right.hasPrefix)
    let predicate=["今天","明天","昨天","刚刚","已经","正在","负责","参加","表示","提到","发来","告诉","带来","回到"].contains(where:right.hasPrefix)
    return (l || peopleVerbs.contains(where:left.hasSuffix)) && (r || address || predicate)
  }
  static func enclosing(_ chars:[Character],edit:Range<Int>)->Range<Int>? {
    var found=[Range<Int>]()
    for n in [4,3] where n>=edit.count && chars.count>=n {
      let lo=max(0,edit.upperBound-n),hi=min(edit.lowerBound,chars.count-n);guard lo<=hi else {continue}
      for i in lo...hi {let r=i..<i+n; if plausible(String(chars[r])),frame(chars,r){found.append(r)}}
    };return found.count==1 ? found[0]:nil
  }
  static func spellingInstruction(_ l:String,_ r:String)->Bool {
    let quoted=l.trimmingCharacters(in:CharacterSet(charactersIn:" \t“‘「『")),left=String((quoted.hasSuffix("了") ? quoted.dropLast():quoted[...]).suffix(14)),right=String(r.prefix(8))
    return ["写为","听为","转写成","转写为","打成","写作","读作","原字","误写","写成","改成","听成","识别成","识别为","原文是","原话是","拼作","拼成","而不是","不要把","字面是","打出来的是"].contains(where:left.hasSuffix) || ["这个字","这几个字","不是","写成","误写","怎么写"].contains(where:right.hasPrefix)
  }
}

// A pronunciation index outside the acoustic model. Phonetic agreement retrieves a spelling;
// heat ranks suggestions but cannot by itself change an ordinary word into a personal one.
struct PersonalReadings {
  private struct Form {var word:String, tones:[String], rank:Int, trusted:Bool}
  private struct Node {var links=[String:Int](), forms=[Form]()}
  private var nodes=[Node()], tones=[Character:String]()
  private static let locale=Locale(identifier:"zh_CN")
  private static func plain(_ s:String)->String{s.folding(options:.diacriticInsensitive,locale:locale)}
  init(terms:[Term], familiar:[FrequentWords.Entry]) {
    var seen=Set<String>()
    func index(_ w:String,_ rank:Int,_ trusted:Bool) {
      guard (2...12).contains(w.count),w.allSatisfy(SoundShelf.han),seen.insert(w).inserted else{return}
      var j=0, p=[String]();for c in w {let t=tones[c] ?? SoundShelf.sound(c);tones[c]=t;p.append(t);let k=Self.plain(t)
        if let a=nodes[j].links[k] {j=a} else {let a=nodes.count;nodes[j].links[k]=a;nodes.append(Node());j=a}}
      nodes[j].forms.append(.init(word:w,tones:p,rank:rank,trusted:trusted))
    }
    for t in terms {index(t.spelling,t.imported==true ? 1800:2000,t.imported != true)}
    for (i,e) in familiar.enumerated() {index(e.spelling,1200-min(1199,i),(e.confirmations ?? 0)>=2)}
  }
  func review(_ base:ReplayEvidence.Result, index:Transcript.WordIndex, bias:WordBias)->ReplayEvidence.Result {
    guard nodes.count>1 else{return base}; let text=base.text,a=Array(text)
    let protected=Transcript.replayProtected(in:text,index:index); var memo=[Character:(String,String)](), cursor=0
    // Literal spellings, addresses and code remain opaque. Reserving explicit terms also keeps
    // an already-correct second person with the same pronunciation intact.
    var literals:[Range<Int>]?
    var new=[ReadingChoice](), edits=[ReadingChoice](), tokens:SourceLexemes?, i=0
    func phone(_ c:Character)->(String,String){if let v=memo[c]{return v};let s=tones[c] ?? SoundShelf.sound(c);let v=(Self.plain(s),s);memo[c]=v;return v}
    while i<a.count {
      while cursor<protected.count && protected[cursor].upperBound<=i {cursor+=1}
      guard SoundShelf.han(a[i]) else {i+=1;continue}
      var j=i, node=0, matches=[(Int,[Form])](), phones=[String]()
      while j<a.count,SoundShelf.han(a[j]),let n=nodes[node].links[phone(a[j]).0] {phones.append(phone(a[j]).1);j+=1;node=n;if !nodes[n].forms.isEmpty {matches.append((j,nodes[n].forms))}}
      var next=i+1
      for (end,forms) in matches.reversed() {
        let span=i..<end, heard=String(a[span]), exact=forms.contains{$0.word==heard}
        if cursor<protected.count,protected[cursor].overlaps(span) {
          guard exact, protected[cursor]==span, forms.count>1 else {continue}
          if literals==nil {literals=Transcript.replayProtected(in:text,terms:[])}
          if literals?.contains(where:{$0.overlaps(span)}) == true {continue}
        }
        let left=String(a[max(0,i-24)..<i]),right=String(a[end..<min(a.count,end+24)])
        let desired=NameBoundary.desiredSlot(left,right,heard:heard)
        guard (!NameBoundary.spellingInstruction(left,right) || desired), !ClassicalCorpus.verbatim(left) else{continue}
        let intentional=forms.filter{$0.rank>=1800 || $0.trusted}; let only=intentional.count==1 ? intentional[0].word:nil
        let options=forms.filter {f in f.word != heard && !bias.discouragesChange(f.word,left:a[..<i],right:a[end...]) && ReplayEvidence.safeSpellingChange(heard,f.word) && !index.graph.conflicts(heard,proposed:f.word,left:left,right:right)}.sorted{$0.rank == $1.rank ? $0.word<$1.word:$0.rank>$1.rank}
        guard !options.isEmpty else{continue};if tokens==nil{tokens=SourceLexemes(text,chars:a)}
        for f in options.prefix(4) {
          let same=zip(heard,f.word).filter{$0==$1}.count
          let short=f.rank==2000 && NameBoundary.shortName(f.word,heard:heard) && NameBoundary.addressed(left,right)
          let named=short || (NameBoundary.plausible(f.word) && (NameBoundary.frame(a,span) || (desired && f.rank==2000)))
          let risk=tokens!.risk(span,replacingWith:f.word)
          guard (risk != .fragment || named), same>0 || (named && forms.count==1) else{continue}
          guard let c=ReadingChoice(heard:heard,word:f.word).anchored(in:text,at:i) else {continue}
          let known=BuiltinVocabulary.shared.knowsSpelling(heard) || WordCapture.isCommon(heard)
          if only==f.word, f.trusted, !known, same>=(short ? 1 : max(2,span.count-1)), Array(phones.prefix(span.count))==f.tones,
             (named || (risk == .none && !BuiltinVocabulary.identity(left,right) && span.count>=4)) {edits.append(c)}
          else if new.count<16 {new.append(c)}
          next=end
        };if next==end {break}
      };i=next
    }
    var pool=new;for c in base.choices where !pool.contains(where:{$0.word==c.word && $0.range(in:text)==c.range(in:text)}) {pool.append(c)}
    // All automatic edits here preserve grapheme length. Re-anchor every unaffected choice,
    // including choices adjacent to an automatically corrected name, in the delivered text.
    var out=a;for c in edits {if let n=c.at {out.replaceSubrange(n..<n+c.heard.count,with:c.word)}}
    let final=edits.isEmpty ? text:String(out);let spans=edits.compactMap{c in c.at.map{$0..<$0+c.heard.count}}
    let choices=pool.compactMap{c -> ReadingChoice? in guard let r=c.range(in:text) else{return nil};let n=c.at ?? text.distance(from:text.startIndex,to:r.lowerBound);guard !spans.contains(where:{$0.overlaps(n..<n+c.heard.count)}) else{return nil};return c.anchored(in:final,at:n)}
    return .init(text:final,choices:Array(choices.prefix(16)))
  }
}
