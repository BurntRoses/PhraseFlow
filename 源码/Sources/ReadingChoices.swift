import Foundation

struct ReadingChoice: Hashable, Identifiable, Codable {
  let heard: String, word: String
  var left = "", right = ""
  // Grapheme offset in this exact revision. Older history entries have only the two anchors.
  var at: Int? = nil
  var id: Self { self }
  func range(in text: String) -> Range<String.Index>? {
    guard !heard.isEmpty, heard != word else { return nil }
    func matches(_ r: Range<String.Index>) -> Bool {
      (left.isEmpty || text[..<r.lowerBound].hasSuffix(left)) && (right.isEmpty || text[r.upperBound...].hasPrefix(right))
    }
    if let at {
      guard at >= 0, let i=text.index(text.startIndex,offsetBy:at,limitedBy:text.endIndex),
            let j=text.index(i,offsetBy:heard.count,limitedBy:text.endIndex), text[i..<j]==heard, matches(i..<j) else { return nil }
      return i..<j
    }
    var found: Range<String.Index>?, pos=text.startIndex
    while pos<text.endIndex, let r=text[pos...].range(of:heard) {
      if matches(r) { guard found == nil else {return nil}; found=r };pos=text.index(after:r.lowerBound)
    }
    return found
  }
  func applying(to text: String) -> String? { range(in:text).map { text.replacingCharacters(in:$0,with:word) } }
  func anchored(in text:String, at offset:Int) -> Self? {
    guard offset>=0, let i=text.index(text.startIndex,offsetBy:offset,limitedBy:text.endIndex),
          let j=text.index(i,offsetBy:heard.count,limitedBy:text.endIndex), text[i..<j]==heard else {return nil}
    return Self(heard:heard,word:word,left:String(text[..<i].suffix(5)),right:String(text[j...].prefix(5)),at:offset)
  }
  // Undo may restore older offsets and anchors. Match this occurrence, never every instance of a spelling.
  func previous(in pool:[Self],text:String,origins:[Self:Self]) -> Self? {
    if let prior=origins[self],pool.contains(prior) {return prior}
    guard let r=range(in:text) else{return nil}
    return pool.first{$0.word == word && $0.heard == heard && $0.range(in:text) == r}
  }

}

// Resolve all positions against one immutable original. A replacement can change the
// length and both neighbours of a second word; it cannot change which occurrence it meant.
struct ReadingEdits {
  let text:String, remaining:[ReadingChoice], origins:[ReadingChoice:ReadingChoice]
  static func apply(_ picked:[ReadingChoice], in source:String, pool:[ReadingChoice]) -> Self? {
    guard !picked.isEmpty, Set(picked).isSubset(of:Set(pool)) else {return nil}
    let selected=Set(picked), chars=Array(source)
    var spans=[(choice:ReadingChoice, span:Range<Int>)]()
    for c in pool {
      guard let r=c.range(in:source) else {if selected.contains(c) {return nil}; continue}
      let i=c.at ?? source.distance(from:source.startIndex,to:r.lowerBound)
      spans.append((c,i..<(i+c.heard.count)))
    }
    let edits=spans.filter{selected.contains($0.choice)}.sorted{$0.span.lowerBound<$1.span.lowerBound}
    guard edits.count==selected.count else {return nil}
    var end=0, output=""; output.reserveCapacity(source.utf8.count)
    for (c,r) in edits {
      guard r.lowerBound>=end else {return nil}; output += chars[end..<r.lowerBound]; output += c.word; end=r.upperBound
    }
    output += chars[end...]
    var remaining=[ReadingChoice](), origins=[ReadingChoice:ReadingChoice]()
    for (c,r) in spans where !edits.contains(where:{$0.span.overlaps(r)}) {
      let delta=edits.prefix{$0.span.upperBound<=r.lowerBound}.reduce(0){$0+$1.choice.word.count-$1.span.count}
      if let next=c.anchored(in:output,at:r.lowerBound+delta), origins[next] == nil {remaining.append(next);origins[next]=c}
    }
    return Self(text:output,remaining:remaining,origins:origins)
  }
}
