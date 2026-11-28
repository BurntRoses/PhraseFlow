import Foundation

// Index pronunciations once, not hotwords in the decoder. Ordinary first-pass audio stays
// unprompted. A matching sound retrieves candidates; only the local sentence can select one.
enum ReplayVocabulary {
  private struct Entry {
    let word:BuiltinVocabulary.Word, area:String?, cues:Set<String>
  }
  private struct PhoneIndex {
    let sounds:ClassicalCorpus
    var rows=[[Int]:[Entry]](), widths=[Int](), areas=[String:String](), headWidths=[Character:Set<Int>]()
    init?(_ v:BuiltinVocabulary) {
      guard let s=v.classics else {return nil};sounds=s;var widths=Set<Int>(),topics=[String:Set<String>]()
      for terms in v.graph.topics.values { for term in terms {topics[term,default:[]].formUnion(terms)} }
      for w in v.words where (2...9).contains(w.name.count) && !w.cues.isEmpty && w.name.allSatisfy(SoundShelf.han) {
        let key=w.name.map(s.syllable);guard !key.contains(0) else {continue}
        let area=(w.tags.first ?? w.section).map{w.group.rawValue+":"+$0}
        rows[key,default:[]].append(Entry(word:w,area:area,cues:Set(w.cues).union(topics[w.name] ?? []).subtracting([w.name])));widths.insert(key.count)
        if let area, let head=w.name.first {areas[w.name]=area;headWidths[head,default:[]].insert(key.count)}
      };self.widths=widths.sorted(by:>)
    }
  }
  private static let index=PhoneIndex(BuiltinVocabulary.shared)
  static func warm() { _ = index }
  private struct Vote {let word:String, score:Int, strong:Bool}
  private static func distinct(_ cues:Set<String>) -> Set<String> {
    // “光谱” and “光谱仪” at the same place are not two independent observations.
    Set(cues.filter{a in !cues.contains{b in a != b && b.contains(a)}})
  }
  private static let sentenceWalls=WordContext.stops.subtracting(CharacterSet(charactersIn:"，,"))
  private static func adjoining(_ left:String,_ right:String)->String {
    let l=WordContext.fresh(left).components(separatedBy:sentenceWalls).last ?? ""
    let end=WordContext.shifts.compactMap{right.range(of:$0)?.lowerBound}.min() ?? right.endIndex
    let r=right[..<end].components(separatedBy:sentenceWalls).first ?? ""
    let a=l.components(separatedBy:CharacterSet(charactersIn:"，,")).dropLast().last ?? ""
    let b=r.components(separatedBy:CharacterSet(charactersIn:"，,")).dropFirst().first ?? ""
    return String(a.suffix(24))+" "+String(b.prefix(24))
  }
  static func review(_ text:String, vocabulary v:BuiltinVocabulary, index personal:Transcript.WordIndex,
                     offered:[ReadingChoice]=[], witnessed:((Range<Int>,String)->Bool)?=nil) -> ReplayEvidence.Result {
    guard !v.words.isEmpty, text.count>=2, let index else {return .init(text:text,choices:offered)}
    let chars=Array(text), phones=chars.map(index.sounds.syllable), locked=Transcript.replayProtected(in:text,index:personal)
    var mentions=[Int:(word:String, area:String, end:Int)]()
    for i in chars.indices {
      guard let widths=index.headWidths[chars[i]] else {continue}
      for n in widths where i+n<=chars.count && n>(mentions[i].map{$0.end-i} ?? 0) {
        let name=String(chars[i..<i+n]);if let area=index.areas[name],v.enabled.contains(name) {mentions[i]=(name,area,i+n)}
      }
    }
    var output=chars, pending=[(ReadingChoice,Int)](), changed=[Range<Int>](), tokens:SourceLexemes?, i=0, lock=0
    while i<chars.count {
      while lock<locked.count && locked[lock].upperBound<=i {lock+=1}
      var winner:(n:Int,vote:Vote)?
      for n in index.widths where phones[i] != 0 && i+n<=chars.count {
        let end=i+n,span=i..<end
        guard lock==locked.count || locked[lock].lowerBound>=end,let entries=index.rows[Array(phones[span])] else {continue}
        let old=String(chars[span]);if entries.allSatisfy({$0.word.name==old}) {continue}
        let left=String(chars[max(0,i-72)..<i]), right=String(chars[end..<min(end+56,chars.count)])
        guard !BuiltinVocabulary.identity(left,right),!ClassicalCorpus.verbatim(left) else {continue}
        let (l,r)=WordContext.clipped(left,right), near=l+" "+r, neighbour=adjoining(left,right)
        var nearby=[String:Set<String>]()
        for j in (i-l.count)..<(end+r.count) where j<i || j>=end {
          guard let m=mentions[j],m.end<=(j<i ? i:end+r.count) else {continue};nearby[m.area,default:[]].insert(m.word)
        }
        var ranked=[Vote]()
        for entry in entries {
          let w=entry.word
          guard w.name != old, v.enabled.contains(w.name), !v.bias.discouragesChange(w.name,left:chars[..<i],right:chars[end...]),
                !v.graph.conflicts(old,proposed:w.name,left:left,right:right),!v.preservesSpelling(old,insteadOf:w.name),
                ReplayEvidence.safeSpellingChange(old,w.name) else {continue}
          let clues=Set(entry.cues.filter{$0.count>=2 && near.contains($0)}), repeated=near.contains(w.name)
          let adjacent=clues.contains{l.hasSuffix($0) || r.hasPrefix($0)}
          let peers=entry.area.flatMap{nearby[$0]} ?? [], anchors=distinct(clues.union(peers).subtracting([w.name,old]))
          let shared=zip(old,w.name).filter{$0==$1}.count
          guard repeated || !anchors.isEmpty else {continue}
          let extra=distinct(anchors.union(entry.cues.filter{$0.count>=2 && neighbour.contains($0)})).count
          guard repeated || shared>0 || extra>=2 else {continue}
          let explicit=w.variants.contains(old), recalled=personal.previousLine.contains(w.name)
          let score=min(4,anchors.count)*3+min(2,max(0,extra-anchors.count))+(repeated ? 8:0)+(adjacent ? 2:0)+(explicit ? 2:0)+(recalled ? 1:0)+shared
          if tokens==nil {tokens=SourceLexemes(text,chars:chars)}
          let risk=tokens!.risk(span,replacingWith:w.name)
          guard risk != .fragment else {continue}
          // For two established everyday words, compare evidence for the source as well.
          // A single topic clue, a prior turn, a named entity or a technical alias cannot
          // tip such a decision. Multiple current clues must agree with the exact tones.
          let sameTones = extra>=3 && zip(old,w.name).allSatisfy{$0==$1 || SoundShelf.sound($0)==SoundShelf.sound($1)}
          let context = (anchors.count>=2 && (shared>=n-2 && shared>0 || explicit)) || (repeated && !anchors.isEmpty) || sameTones
          func ordinary(_ x:BuiltinVocabulary.Word)->Bool {x.aliases.isEmpty && [.nature,.dailyLife,.sport,.phrases].contains(x.group)}
          let decisiveContrast = sameTones && n==2 && ordinary(w) && v.enabled.contains(old) &&
            entries.contains{rival in rival.word.name==old && ordinary(rival.word) && rival.area != entry.area &&
              !rival.cues.contains{near.contains($0) || neighbour.contains($0)} && (rival.area.flatMap{nearby[$0]} ?? []).isEmpty}
          let strong = context && (!v.knowsSpelling(old) || decisiveContrast) && (risk == .none || explicit || repeated || sameTones || n>=3 && shared>=n-1 && anchors.count>=2)
          ranked.append(Vote(word:w.name,score:score,strong:strong))
        }
        ranked.sort{$0.score==$1.score ? $0.word<$1.word : $0.score>$1.score}
        if let best=ranked.first, best.score-(ranked.dropFirst().first?.score ?? 0)>=2 {
          winner=(n,Vote(word:best.word,score:best.score,strong:best.strong && best.score-(ranked.dropFirst().first?.score ?? 0)>=3));break
        }
      }
      guard let (n,vote)=winner else {i+=1;continue}
      let span=i..<i+n
      if vote.strong, witnessed?(span,vote.word) != false {output.replaceSubrange(span,with:vote.word);changed.append(span)}
      else if pending.count<16 {pending.append((ReadingChoice(heard:String(chars[span]),word:vote.word),i))}
      i+=n
    }
    let result=changed.isEmpty ? text:String(output)
    var choices=[ReadingChoice]()
    func offer(_ c:ReadingChoice,_ i:Int) {
      guard choices.count<16, !changed.contains(where:{$0.overlaps(i..<i+c.heard.count)}),
            let anchored=c.anchored(in:result,at:i),!choices.contains(anchored) else {return};choices.append(anchored)
    }
    for c in offered {if let r=c.range(in:text) {offer(c,c.at ?? text.distance(from:text.startIndex,to:r.lowerBound))}}
    for (c,i) in pending {offer(c,i)}
    return .init(text:result,choices:choices)
  }
}
