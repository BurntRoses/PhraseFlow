import Foundation

// All edits are anchored to the visible transcript, never to a matching word elsewhere.
enum ReplayEvidence {
  struct Result { var text:String; var choices:[ReadingChoice]; var formattingSource:String? = nil }
  private struct Line {
    let chars:[Character], keys:[Character], positions:[Int]
    init(_ text:String) { let c=Array(text); chars=c; positions=c.indices.filter{c[$0].isLetter || c[$0].isNumber}; keys=positions.map{c[$0].lowercased().first ?? c[$0]} }
    func surface(_ r:Range<Int>) -> Range<Int> {
      if r.isEmpty {let p=r.lowerBound>0 ? positions[r.lowerBound-1]+1 : positions.first ?? 0;return p..<p}
      return positions[r.lowerBound]..<(positions[r.upperBound-1]+1)
    }
  }
  private struct Edit:Hashable { let span:Range<Int>, word:String }
  private struct Alignment {
    var off:[Int?], changes=[Edit]()
    func covers(_ r:Range<Int>) -> Bool {off[r.lowerBound...r.upperBound].allSatisfy{$0 != nil}}
  }
  private static func align(_ a:Line,_ b:Line) -> Alignment {
    var r=Alignment(off:Array(repeating:nil,count:a.keys.count+1))
    func put(_ i:Int,_ n:Int,_ j:Int,_ m:Int) {
      let range=i..<n, new=j..<m
      r.changes.append(Edit(span:range,word:new.isEmpty ? "" : String(b.chars[b.surface(new)])))
    }
    func compare(_ ar:Range<Int>,_ br:Range<Int>) {
      var i=ar.lowerBound,j=br.lowerBound,n=ar.upperBound,m=br.upperBound
      while i<n && j<m && a.keys[i]==b.keys[j] {r.off[i]=j;i+=1;j+=1}
      while n>i && m>j && a.keys[n-1]==b.keys[m-1] {r.off[n]=m;n-=1;m-=1}
      r.off[i]=j;r.off[n]=m
      guard max(n-i,m-j)<=1200, i<n || j<m else {return}
      var rm=Set<Int>(),add=Set<Int>()
      for e in b.keys[j..<m].difference(from:a.keys[i..<n]) {switch e {case .remove(let k,_,_):rm.insert(i+k);case .insert(let k,_,_):add.insert(j+k)}}
      while i<n || j<m {
        let s=i,t=j;while i<n && rm.contains(i){i+=1};while j<m && add.contains(j){j+=1}
        if i != s || j != t {
          r.off[s]=t;r.off[i]=j
          if i-s==j-t, i>s {
            // Preserve existing punctuation between two substitutions; decoder punctuation is not a word.
            var u=s,v=t
            for k in s..<i {let l=t+k-s;r.off[k]=l
              if k>s && (a.positions[k]>a.positions[k-1]+1 || b.positions[l]>b.positions[l-1]+1) {put(u,k,v,l);u=k;v=l}
            };put(u,i,v,j)
          } else {put(s,i,t,j)}
        }
        if i<n && j<m {r.off[i]=j;i+=1;j+=1;r.off[i]=j} else if i==s && j==t {break}
      }
    }
    if max(a.keys.count,b.keys.count)<=1200 {compare(0..<a.keys.count,0..<b.keys.count)} else {
      let width=12;var anchors=[String:Int](),x=0,y=0,i=0
      if b.keys.count>=width {for j in 0...b.keys.count-width {let k=String(b.keys[j..<j+width]);anchors[k]=anchors[k]==nil ? j : -1}}
      while i+width<=a.keys.count {if let j=anchors[String(a.keys[i..<i+width])], j>=y {
        compare(x..<i,y..<j);for k in 0...width {r.off[i+k]=j+k};x=i+width;y=j+width;i=x
      }else{i+=1}};compare(x..<a.keys.count,y..<b.keys.count)
    };return r
  }
  private static let meaning=Set("不没未勿无非莫别否零〇一二两三四五六七八九十百千万亿半")
  private static let sensitive=meaning.union("点负克吨升米秒元伏瓦赫兹毫微纳厘千兆吉摄氏度寸斤磅美元角分")
  static func safeSpellingChange(_ a:String,_ b:String)->Bool {
    guard !a.isEmpty,a.count==b.count else {return false}
    return zip(a,b).allSatisfy{x,y in SoundShelf.han(x) && SoundShelf.han(y) && (x==y || !sensitive.contains(x) && !sensitive.contains(y))}
  }
  private static func touches(_ x:Range<Int>,_ y:Range<Int>) -> Bool {
    x.overlaps(y) || x==y || (x.isEmpty && y.lowerBound<x.lowerBound && x.lowerBound<y.upperBound) || (y.isEmpty && x.lowerBound<y.lowerBound && y.lowerBound<x.upperBound)
  }
  private static func comparable(_ a:String,_ b:String) -> Bool {
    let aa=Array(a),bb=Array(b);return !aa.isEmpty && aa.count==bb.count && zip(aa,bb).allSatisfy{x,y in x==y || (SoundShelf.han(x) && SoundShelf.han(y) && SoundShelf.sound(x).compare(SoundShelf.sound(y),options:.diacriticInsensitive) == .orderedSame)}
  }
  // Two frame alignments may agree at several separate words even when they differ
  // elsewhere. Require two aligned neighbours and the exact proposed spelling in both
  // hearings. Never turn a dictionary hit or a suggested personal preference into a vote.
  static func confirmedChoices(_ base:Result, votes:[String], index:Transcript.WordIndex, bias:WordBias) -> Result {
    guard votes.count==2,!base.choices.isEmpty else {return base}
    let line=Line(base.text), reads=votes.map(Line.init)
    guard !line.keys.isEmpty,reads.allSatisfy({!$0.keys.isEmpty}) else {return base}
    let maps=reads.map{align(line,$0)}, keys=Dictionary(uniqueKeysWithValues:line.positions.enumerated().map{($0.element,$0.offset)})
    let locked=Transcript.replayProtected(in:base.text,index:index)
    var confirmed=[(ReadingChoice,Range<Int>)]()
    for c in base.choices {
      guard safeSpellingChange(c.heard,c.word),let range=c.range(in:base.text) else {continue}
      let s=c.at ?? base.text.distance(from:base.text.startIndex,to:range.lowerBound), r=s..<s+c.heard.count
      guard let lo=keys[s],let hi=keys[r.upperBound-1].map({$0+1}), !locked.contains(where:{$0.overlaps(r)}),
            !bias.discouragesChange(c.word,left:line.chars[..<s],right:line.chars[r.upperBound...]),
            !BuiltinVocabulary.identity(String(line.chars[..<s].suffix(42)),String(line.chars[r.upperBound...].prefix(24))),
            !ClassicalCorpus.verbatim(String(line.chars[..<s].suffix(42))) else {continue}
      // Keep the former full-phrase, two-hearing confirmation for non-homophones;
      // relaxing agreement outside a span is reserved for sound-alike spellings.
      let whole=Array(line.keys[..<lo])+Array(c.word)+Array(line.keys[hi...])
      guard comparable(c.heard,c.word) || reads.allSatisfy({$0.keys==whole}) else {continue}
      let agrees=reads.indices.allSatisfy { k in
        let other=reads[k],map=maps[k];guard let i=map.off[lo],let j=map.off[hi],j-i==hi-lo,
          other.keys[i..<j].elementsEqual(c.word) else {return false}
        func neighbour(_ a:Int,_ b:Int)->Bool {
          if !line.keys.indices.contains(a) {return !other.keys.indices.contains(b)}
          return other.keys.indices.contains(b) && (line.keys[a]==other.keys[b] || comparable(String(line.keys[a]),String(other.keys[b])))
        };return neighbour(lo-1,i-1) && neighbour(hi,j)
      }
      if agrees {confirmed.append((c,r))}
    }
    // Nested candidates that both describe the same audio are not two edits.
    var occupied=[Range<Int>](), picked=[ReadingChoice]()
    for (c,r) in confirmed.sorted(by:{$0.1.count>$1.1.count}) where !occupied.contains(where:{$0.overlaps(r)}) {occupied.append(r);picked.append(c)}
    guard let e=ReadingEdits.apply(picked,in:base.text,pool:base.choices) else {return base};return .init(text:e.text,choices:e.remaining)
  }
  static func singleHearing(original:String,heard:String,terms:[Term],blocked:[String])->Result {
    if original.isEmpty { return Result(text:heard,choices:[]) }
    return reconcile(original:original,full:original,raw:"",witness:heard,offered:[],terms:terms,blocked:blocked)
  }
  // A contextual correction to a saved draft still needs the same syllables at the
  // same place in the unprompted audio. Do not overwrite a user's unrelated edits.
  static func witness(for text:String,heard:String,sounds:ClassicalCorpus) -> (Range<Int>,String)->Bool {
    let base=Line(text),other=Line(heard),map=align(base,other)
    let keys=Dictionary(uniqueKeysWithValues:base.positions.enumerated().map{($0.element,$0.offset)})
    return {r,word in
      guard let lo=keys[r.lowerBound],let hi=keys[r.upperBound-1].map({$0+1}),let i=map.off[lo],let j=map.off[hi],
            j-i==word.count, hi-lo==word.count else {return false}
      for (a,b) in zip(word,other.keys[i..<j]) where a != b {let s=sounds.syllable(a);if s==0 || s != sounds.syllable(b) {return false}}
      // An entire aligned run or at least one aligned neighbour, not a coincidental word.
      return (lo==0 && i==0 || lo>0 && i>0 && base.keys[lo-1]==other.keys[i-1]) &&
        (hi==base.keys.count && j==other.keys.count || hi<base.keys.count && j<other.keys.count && base.keys[hi]==other.keys[j])
    }
  }
  static func reconcile(original:String,full:String,raw:String,witness:String,offered:[ReadingChoice],terms:[Term],blocked:[String],vocabulary:BuiltinVocabulary?=nil) -> Result {
    guard !original.isEmpty else {return .init(text:full,choices:offered)}
    let base=Line(original), one=Line(raw), two=Line(witness), primary=align(base,Line(full)), secondary=align(base,two), acoustic=align(base,one)
    guard !base.keys.isEmpty else {return .init(text:original,choices:[])}
    let first=primary.changes,second=secondary.changes,firstSet=Set(first),b=Dictionary(second.map{($0.span,$0.word)},uniquingKeysWith:{x,_ in x}),a=Dictionary(acoustic.changes.map{($0.span,$0.word)},uniquingKeysWith:{x,_ in x})
    let shield=WordBias(blocked), locked=Transcript.replayProtected(in:original,terms:terms)
    var frozen=[Range<Int>](), applied=[(Range<Int>,String)](), proposals=[(Range<Int>,String)](),seen=Set<Edit>()
    // A different edition cannot overrule two acoustic reads of a clearly different syllable.
    func heardAt(_ k:Int,_ l:Line,_ al:Alignment) -> Character? {
      guard let i=al.off[k],let j=al.off[k+1],j==i+1,l.keys.indices.contains(i) else{return nil};return l.keys[i]
    }
    if let vocab=vocabulary,let corpus=vocab.classics {
      let observed=corpus.recitedPairs(in:base.keys,enabled:vocab.enabled,bias:shield)
      if !observed.isEmpty {
        func matches(_ line:Line) -> [UInt64:[ClassicalCorpus.RecitedPair]] {Dictionary(grouping:corpus.recitedPairs(in:line.keys,enabled:vocab.enabled,bias:shield),by:{$0.key})}
        let p=matches(one), q=matches(two)
        func backed(_ h:ClassicalCorpus.RecitedPair,_ al:Alignment,_ dict:[UInt64:[ClassicalCorpus.RecitedPair]]) -> Bool {
          guard al.covers(h.start..<h.end),let x=al.off[h.start],let z=al.off[h.end] else {return false};return dict[h.key]?.contains{abs($0.start-x)<=1 && abs($0.end-z)<=1}==true
        }
        var votes=[Int:Set<Character>](), punctuation=[Int:Set<String>]()
        for h in observed where backed(h,acoustic,p) || backed(h,secondary,q) {
          let s=base.surface(h.start..<h.end),left=String(base.chars[..<s.lowerBound].suffix(42)),right=String(base.chars[s.upperBound...].prefix(18))
          guard !ClassicalCorpus.verbatim(left),!BuiltinVocabulary.identity(left,right),!locked.contains(where:{touches(s,$0)}) else {continue}
          let chars=Array(h.first+h.second)
          guard !chars.enumerated().contains(where:{let old=base.keys[h.start+$0.offset];return old != $0.element && (meaning.contains(old) || meaning.contains($0.element))}) else {continue}
          let contradicted=chars.enumerated().contains{j,c in let k=h.start+j,old=base.keys[k]
            guard old != c,!corpus.replayClose(old,c),let x=heardAt(k,one,acoustic),let y=heardAt(k,two,secondary) else{return false}
            return corpus.replayClose(x,old) && corpus.replayClose(y,old) && !corpus.replayClose(x,c) && !corpus.replayClose(y,c)
          }
          if contradicted {for k in h.start..<h.end {votes[k,default:[]].insert(base.keys[k])};continue}
          for (k,c) in chars.enumerated(){votes[h.start+k,default:[]].insert(c)}
          let changed = !base.keys[h.start..<h.end].elementsEqual(chars)
          if changed {for k in (h.start+1)..<h.end {punctuation[k,default:[]].insert(k==h.start+h.first.count ? h.separator : "")}}
        }
        for (k,v) in votes.sorted(by:{$0.key<$1.key}) where v.count==1 {
          let s=base.surface(k..<k+1);frozen.append(s);if let c=v.first,c != base.chars[s.lowerBound] {applied.append((s,String(c)))}
        }
        for (k,v) in punctuation where v.count==1 && votes[k]?.count==1 && votes[k-1]?.count==1 {
          let gap=(base.positions[k-1]+1)..<base.positions[k], old=String(base.chars[gap]), new=v.first!
          if old != new && old.allSatisfy({" ，,。；;、".contains($0)}) {applied.append((gap,new))}
        }
      }
    }
    var protectedSource=[Range<Int>]()
    for r in (locked+frozen).sorted(by:{$0.lowerBound<$1.lowerBound}) {if let last=protectedSource.last,last.upperBound>=r.lowerBound {protectedSource[protectedSource.count-1]=last.lowerBound..<max(last.upperBound,r.upperBound)}else{protectedSource.append(r)}}
    func isGuarded(_ span:Range<Int>)->Bool {var lo=0,hi=protectedSource.count;while lo<hi {let mid=(lo+hi)/2;if protectedSource[mid].upperBound<=span.lowerBound {lo=mid+1}else{hi=mid}};return lo<protectedSource.count && touches(protectedSource[lo],span)}
    func nearby(_ e:Edit,_ l:[Edit])->Bool {l.contains{$0.span != e.span && touches($0.span,e.span)}}
    for e in first+second where seen.insert(e).inserted {
      let r=base.surface(e.span),old=String(base.chars[r]),word=e.word
      guard max(e.span.count,word.count)<=16,old != word,!old.contains("\n"),!word.contains("\n"),!shield.discouragesChange(word,left:base.chars[..<r.lowerBound],right:base.chars[r.upperBound...]), !isGuarded(r) else {continue}
      let left=String(base.chars[..<r.lowerBound].suffix(42)),right=String(base.chars[r.upperBound...].prefix(24))
      guard !ClassicalCorpus.verbatim(left),!BuiltinVocabulary.identity(left,right) else {continue}
      // Applying the same lexicon to two readings is not a second vote. For ordinary
      // words the independent, unhinted audio must actually have produced the new spelling.
      let paired=firstSet.contains(e) && b[e.span]==word && acoustic.covers(e.span) && !one.keys.isEmpty &&
        (a[e.span]==word || (!nearby(e,acoustic.changes) && comparable(a[e.span] ?? old,word)))
      let contextCount=min(4,e.span.lowerBound)+min(4,base.keys.count-e.span.upperBound)
      let safe = !word.isEmpty && max(e.span.count,word.count)<=8 && old.allSatisfy(SoundShelf.han) && word.allSatisfy(SoundShelf.han) && sensitive.isDisjoint(with:old+word) && (contextCount>=2 || (!old.isEmpty && comparable(old,word))) && (!old.isEmpty || word.count<=2)
      if safe && paired {applied.append((r,word))}
      else if proposals.count<40 {proposals.append((r,word))}
    }
    applied.sort{$0.0.lowerBound != $1.0.lowerBound ? $0.0.lowerBound<$1.0.lowerBound : $0.0.upperBound<$1.0.upperBound}
    var output=[Character](),end=0,done=[(Range<Int>,String)]()
    for (r,word) in applied where r.lowerBound>=end {output+=base.chars[end..<r.lowerBound];output+=word;end=r.upperBound;done.append((r,word))};output+=base.chars[end...];let text=String(output)
    var choices=[ReadingChoice]()
    func offer(_ c:ReadingChoice) {
      guard choices.count<16,!shield.discourages(c.word),let at=c.range(in:text) else {return}
      let i=text.distance(from:text.startIndex,to:at.lowerBound), range=i..<(i+c.heard.count)
      if protectedOutput.contains(where:{touches(range,$0)}) || shield.discouragesChange(c.word,left:output[..<range.lowerBound],right:output[range.upperBound...]) {return}
      if let located=c.anchored(in:text,at:i), !choices.contains(located) {choices.append(located)}
    }
    // Translate source protection into output coordinates before filtering both old and new candidates.
    var protectedOutput=[Range<Int>]()
    var delta=0,k=0
    for area in protectedSource {
      while k<done.count && done[k].0.upperBound<=area.lowerBound {delta+=done[k].1.count-done[k].0.count;k+=1}
      let lo=area.lowerBound+delta
      while k<done.count && done[k].0.lowerBound<area.upperBound {delta+=done[k].1.count-done[k].0.count;k+=1}
      protectedOutput.append(lo..<(area.upperBound+delta))
    }
    for c in offered {
      if c.range(in:text) != nil {offer(c);continue}
      // A word suggested by a fresh hearing may itself have been misheard differently in
      // the old transcript. Map both ends back to the same utterance, not a global search.
      for sample in [full,raw] {
        guard let whereHeard=c.range(in:sample) else{continue};let line=Line(sample), span=sample[..<whereHeard.lowerBound].filter{$0.isLetter || $0.isNumber}.count
        let n=sample[whereHeard].filter{$0.isLetter || $0.isNumber}.count, map=align(line,Line(text))
        guard n>0,let lo=map.off[span],let hi=map.off[span+n],hi>lo,abs(hi-lo-n)<=2 else{continue}
        let location=Line(text).surface(lo..<hi), heard=String(output[location]);guard heard.allSatisfy(SoundShelf.han), c.word.allSatisfy(SoundShelf.han) else{continue}
        let edited=ReadingChoice(heard:heard,word:c.word,at:location.lowerBound);offer(edited);break
      }
    }
    for (r,word) in proposals where choices.count<16 {
      if done.contains(where:{touches($0.0,r)}) {continue};let offset=done.filter{$0.0.upperBound<=r.lowerBound}.reduce(0){$0+$1.1.count-$1.0.count}
      var lo=r.lowerBound+offset,hi=r.upperBound+offset,replacement=word
      guard lo>=0,hi<=output.count,hi>=lo else{continue}
      if lo==hi || replacement.isEmpty {if lo>0 {lo-=1;replacement=String(output[lo])+replacement} else if hi<output.count {replacement.append(output[hi]);hi+=1}else{continue}}
      offer(.init(heard:String(output[lo..<hi]),word:replacement,at:lo))
    }
    return .init(text:text,choices:choices)
  }
}
// The two margins give the decoder the word before and after each boundary. Only centre
// tokens enter the transcript. Disk chapters do not reset the window or split a syllable.
struct WindowHearing {
  private var pcm=[Float](), left=0, pieces=[String]()
  private static let margin=12800, cap=16*16000
  mutating func feed(_ samples:[Float], recognizer:Recognizer) throws {
    pcm += samples
    while pcm.count-left>=Self.cap+Self.margin {
      var cut=left+Self.cap, best=Float.infinity
      for i in stride(from:left+9*16000,through:left+Self.cap,by:640) {
        let f=pcm[i-480..<i+480], energy=f.reduce(Float(0)){$0+$1*$1}
        if energy<=best { best=energy; cut=i }
      }
      pieces.append(try recognizer.witness(pcm[..<(cut+Self.margin)],keep:left..<cut,first:left==0,last:false))
      pcm.removeFirst(cut-Self.margin); left=Self.margin
    }
  }
  mutating func finish(_ recognizer:Recognizer) throws -> String {
    if pcm.count>left { pieces.append(try recognizer.witness(pcm[...],keep:left..<pcm.count,first:left==0,last:true)) }
    return pieces.reduce(""){ Transcript.join($0,$1) }
  }
}
