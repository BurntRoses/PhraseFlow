import Foundation

// A spelling pass, not a phonetic substitution: every output letter must already be present.
// Vocabulary supplies casing, not permission to merge arbitrary neighbouring English words.
struct SpokenInitials {
  private let forms:[String:String]
  private static let tokens = try! NSRegularExpression(pattern:#"[A-Za-z0-9_]+"#)
  init<S:Sequence>(_ words:S) where S.Element == String {
    var map=[String:String]()
    for s in words where (2...16).contains(s.utf8.count) && s.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) }) && s.utf8.filter({(65...90).contains($0)}).count>=2 {
      map[s.uppercased()]=s
    };forms=map
  }
  static func singletonEdge(_ left:String,_ right:String)->Bool {
    func letter(_ c:Character)->Bool {c.isASCII && c.isLetter}
    func identifier(_ c:Character)->Bool {letter(c) || c.isNumber || c=="_"}
    guard let a=left.last,let b=right.first,letter(a),letter(b) else{return false}
    return (left.dropLast().last.map{!identifier($0)} ?? true) && (right.dropFirst().first.map{!identifier($0)} ?? true)
  }
  func format(_ text:String, personal:SpokenInitials)->String {
    guard text.utf8.contains(where:{(65...90).contains($0) || (97...122).contains($0)}),text.contains(where:{$0.isWhitespace}) else {return text}
    let ns=text as NSString,ranges=Self.tokens.matches(in:text,range:NSRange(location:0,length:ns.length)).map(\.range)
    guard ranges.count>1 else {return text}
    let words=ranges.map{ns.substring(with:$0)}, one=words.map{$0.utf8.count==1 && $0.first!.isLetter}
    var joined=Array(repeating:false,count:words.count)
    for i in 1..<words.count {
      let start=NSMaxRange(ranges[i-1]),gap=ranges[i].location-start
      joined[i]=gap>0 && ns.substring(with:NSRange(location:start,length:gap)).unicodeScalars.allSatisfy{CharacterSet.whitespaces.contains($0)}
    }
    let out=NSMutableString();var cursor=0,i=0
    while i<words.count-1 {
      var raw=words[i],singles=one[i] ? 1:0,best:(Int,String)?
      for j in (i+1)..<min(i+16,words.count) {
        guard joined[j] else {break};raw+=words[j];if one[j] {singles+=1};guard raw.utf8.count<=16 else {break}
        let key=raw.uppercased()
        guard let form=personal.forms[key] ?? forms[key] else {continue}
        let mixed=form != form.uppercased()
        // A real prefix (Chat + G P T) or an uppercase fragment (GP + T) is valid.
        // Lowercase whole words and collisions such as `do I`/DOI are not spelling evidence.
        guard (singles>0 || (mixed && words[j].utf8.count>=2 && words[j]==words[j].uppercased())),
              (i...j).allSatisfy({ k in one[k] || words[k]==words[k].uppercased() || (k==i && mixed && form.lowercased().hasPrefix(words[i].lowercased()) && words[i].count>=3) }) else {continue}
        // Two already complete tokens are usually a phrase, not a brand name.
        if singles==0 && (!mixed || form.prefix(words[i].count).lowercased() != words[i].lowercased()) {continue}
        best=(j,form)
      }
      if best==nil, one[i],words[i]==words[i].uppercased() {
        // An unlisted sequence needs three explicitly uppercase initials. Do not swallow
        // an English article or pronoun next to a separately recognizable abbreviation.
        var j=i
        while j+1<words.count,joined[j+1],one[j+1],words[j+1]==words[j+1].uppercased(),j-i<15 {j+=1}
        if j>i+1 {
          for start in (i+1)..<j where (start+1...j).contains(where:{end in
            let k=words[start...end].joined();return personal.forms[k] != nil || forms[k] != nil
          }) {j=start-1;break}
        }
        if j-i>=2, !(["A","I"].contains(words[i]) && i>0 && joined[i] && !one[i-1]) {best=(j,words[i...j].joined())}
      }
      guard let (j,spelling)=best else {i+=1;continue}
      out.append(ns.substring(with:NSRange(location:cursor,length:ranges[i].location-cursor)));out.append(spelling)
      cursor=NSMaxRange(ranges[j]);i=j+1
    }
    guard cursor>0 else {return text};out.append(ns.substring(from:cursor));return out as String
  }
}
