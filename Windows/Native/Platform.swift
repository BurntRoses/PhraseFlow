import Foundation
import ucrt

enum CorePaths { static var vocabulary: URL? }
enum SpeechModel: String { case extended, standard, long, precision, mandarinXL; static let bundled = Self.extended }
// ICU's real Chinese word boundaries. Ranges are UTF-16 offsets in the same string, not Swift Character counts.
final class WindowsWords {
    var string: String? { didSet { ranges = nil } }
    private var ranges: [Range<String.Index>]?
    private func tokens() -> [Range<String.Index>] {
        if let ranges { return ranges }; guard let s=string, !s.isEmpty else { return [] }
        let chars=Array(s.utf16); var pairs=[Int32](repeating:0,count:chars.count*2)
        let n=pf_word_ranges(chars,Int32(chars.count),&pairs)
        let result=(0..<Int(n)).compactMap { j -> Range<String.Index>? in
            let lo=Int(pairs[j*2]), hi=Int(pairs[j*2+1]);return Range(NSRange(location:lo,length:hi-lo),in:s)
        }; ranges=result;return result
    }
    func tokenRange(at atIndex:String.Index) -> Range<String.Index> {tokens().first{$0.contains(atIndex)} ?? atIndex..<atIndex}
    func enumerateTokens(in range:Range<String.Index>, using body:(Range<String.Index>,Int)->Bool){
        for r in tokens() where r.lowerBound >= range.lowerBound && r.upperBound <= range.upperBound { if !body(r,0){break} }
    }
    static func digest(_ value:String)->Data {let b=Array(value.utf8);var d=[UInt8](repeating:0,count:32);precondition(pf_digest(b,Int32(b.count),&d) != 0);return Data(d)}
}
extension WindowsWords {
    static func decodeGB18030(_ data:Data)->String? {
        guard !data.isEmpty else {return ""};let b=Array(data);var wide=[UInt16](repeating:0,count:b.count)
        let n=pf_gb18030(b,Int32(b.count),&wide,Int32(wide.count));return n>0 ? String(decoding:wide.prefix(Int(n)),as:UTF16.self) : nil
    }
}
