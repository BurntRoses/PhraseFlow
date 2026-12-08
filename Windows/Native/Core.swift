import Foundation
import ucrt

typealias Hearing = (raw:String,final:String,choices:[ReadingChoice],source:String)
func hasWords(_ text:String)->Bool {text.contains{$0.isLetter || $0.isNumber}}
private typealias Object = [String:Any]
private func json<T:Encodable>(_ value:T)throws->Any {try JSONSerialization.jsonObject(with:JSONEncoder().encode(value),options:.fragmentsAllowed)}
private func decode<T:Decodable>(_ obj:Any, _ type:T.Type)throws->T {try JSONDecoder().decode(type,from:JSONSerialization.data(withJSONObject:obj,options:.fragmentsAllowed))}
private func reply(_ obj:Any)->UnsafeMutablePointer<CChar>? {guard let data=try? JSONSerialization.data(withJSONObject:obj,options:.fragmentsAllowed),let str=String(data:data,encoding:.utf8) else {return _strdup("{\"error\":\"JSON encoding failed\"}")};return _strdup(str)}
private func failure(_ s:String)->VoiceFault {.message(s)}
private final class Kernel {
    var vocabulary=SessionVocabulary(), engine:Recognizer?, stream:SpeechStream?, engineKey="", window:WindowHearing?, first:Hearing?
    var terms=[Term](), learned=[Term](), previous=[String](), replayWords=[String](), familiar=[FrequentWords.Entry](), policy=WordPolicy(), proof=true, level=EditLevel.natural
    func configure(_ q:Object)throws {
        proof=q["proof"] as? Bool ?? true;level=EditLevel(rawValue:q["level"] as? String ?? "") ?? .natural
        terms=try decode(q["terms"] ?? [],[Term].self);learned=try decode(q["learned"] ?? [],[Term].self)
        previous=q["previous"] as? [String] ?? [];policy=WordPolicy();policy.blocked=q["blocked"] as? [String] ?? [];policy.hidden=Set((q["hidden"] as? [String] ?? []).map{$0.lowercased()})
        for name in q["disabled"] as? [String] ?? [] {if let subject=WordSubject(rawValue:name){policy.setSubject(subject,enabled:false)}}
        terms=terms.filter{policy.uses($0)};let shield=WordBias(policy.blocked); terms=terms.filter{!shield.discourages($0.spelling)}
        let freq=try frequencies(q);let personal=Set(terms.map{$0.spelling.lowercased()});learned=learned.filter{freq.allows($0.spelling) && !shield.discourages($0.spelling)}
        replayWords=freq.hints(previous:previous){w in !personal.contains(w.lowercased()) && !shield.discourages(w) && (WordCatalog.shared.byName[w.lowercased()].map{policy.uses($0)} ?? true)}
        familiar=freq.forRecognition.filter{e in !personal.contains(e.spelling.lowercased()) && !shield.discourages(e.spelling) && (WordCatalog.shared.byName[e.spelling.lowercased()].map{policy.uses($0)} ?? true)}
    }
    func frequencies(_ q:Object)throws->FrequentWords { if let f=q["frequency"],!(f is NSNull){return try decode(f,FrequentWords.self)};return FrequentWords() }
    func recognizer(_ path:String,_ id:String,_ deep:Bool)throws->Recognizer {
        let key=path+"|"+id+"|"+String(deep);if key==engineKey,let engine{return engine}
        let next=try Recognizer(URL(fileURLWithPath:path),profile:SpeechModel(rawValue:id) ?? .bundled,deepSearch:deep);engine=next;engineKey=key;return next
    }
    func call(_ q:Object)throws->Object {
        let action=q["op"] as? String ?? "", text=q["text"] as? String ?? "", before=q["before"] as? String ?? ""
        switch action {
        case "open":
            stream=nil;first=nil;window=nil;try configure(q);let deep=q["deep"] as? Bool ?? false
            let r=try recognizer(q["path"] as? String ?? "",q["model"] as? String ?? "extended",deep)
            stream=try vocabulary.open(r,level:level,terms:terms,policy:policy,learned:learned,previous:previous,proof:proof,replayHints:deep ? ConversationWindow.hints(previous:previous,terms:terms)+replayWords : nil,familiar:familiar);return [:]
        case "end":
            guard let s=stream else{throw failure("没有进行中的听写。")}; let h=s.end();stream=nil;first=h;return ["text":h.final,"raw":h.raw,"source":h.source,"choices":try json(h.choices)]
        case "witness":
            guard first != nil else{throw failure("缺少第一遍听写。")};_=try recognizer(q["path"] as? String ?? "",q["model"] as? String ?? "extended",true);window=WindowHearing();return [:]
        case "reconcile":
            guard var w=window,let r=engine,let hearing=first else{throw failure("复核未就绪。")};let witness=try w.finish(r);window=nil;first=nil
            let res=try adjudicate(original:text,reading:hearing,independently:witness,terms:terms,previous:previous,proof:proof,level:level,policy:policy,familiar:familiar,vocab:&vocabulary)
            return ["text":res.text,"raw":hearing.raw,"source":res.formattingSource ?? hearing.source,"choices":try json(res.choices)]
        case "release":stream=nil;window=nil;first=nil;engine=nil;engineKey="";return [:]
        case "cancel":stream=nil;window=nil;first=nil;return [:]
        case "render":
            try configure(q);let words=proof ? vocabulary.words(for:policy) : BuiltinVocabulary.plain
            // This command re-arranges a saved recognition source, not an arbitrary typed draft.
            // As in Desk.arrangeHistory, use personal terms and let attested verse span decoder breaks.
            let idx=Transcript.WordIndex(proof ? terms : [])
            return ["text":Transcript.render(text,level:level,index:idx,vocabulary:words,final:true,decoderLayout:true)]
        case "choose":
            let pool=try decode(q["choices"] ?? [],[ReadingChoice].self), picked=try decode(q["picked"] ?? [],[ReadingChoice].self)
            guard let e=ReadingEdits.apply(picked,in:text,pool:pool) else {throw failure("原文或候选位置已变化。")};return ["text":e.text,"choices":try json(e.remaining)]
        case "diff":return ["pieces":ReviewRuns.transcriptDiff(before,text).map{["text":$0.s,"kind":$0.type] as Object}]
        case "catalog":
            // Browsing is read-only: never reconfigure an active recognition session.
            var browse=WordPolicy();browse.hidden=Set((q["hidden"] as? [String] ?? []).map{$0.lowercased()})
            let group=(q["group"] as? String).flatMap(WordCollection.init(rawValue:))
            let overrides=Set((q["overrides"] as? [String] ?? []).map{$0.lowercased()})
            let found=WordCatalog.shared.find(text,in:group,topic:q["topic"] as? String,removed:q["removed"] as? Bool ?? false,policy:browse,overriding:overrides)
            let start=min(found.count,max(0,q["offset"] as? Int ?? 0)),limit=max(1,min(100,q["limit"] as? Int ?? 100))
            return ["count":found.count,"items":found.dropFirst(start).prefix(limit).map{["word":$0.name,"label":$0.searchLabel(text),"subject":$0.originalSubject.rawValue,"topic":$0.topic]}]
        case "import":let t=try decode(q["terms"] ?? [],[Term].self);let p=try LexiconImport.read(URL(fileURLWithPath:q["path"] as? String ?? ""),existing:t,plainOnly:q["plainOnly"] as? Bool ?? false);return ["terms":try json(p.terms),"skipped":p.skipped,"duplicates":p.duplicates]
        case "learn":
            try configure(q);guard let id=UUID(uuidString:q["id"] as? String ?? "") else {throw failure("缺少录音标识。")};var f=try frequencies(q)
            let v=vocabulary.words(for:policy), bias=WordBias(policy.blocked), pairs=PersonalCorrection.candidates(from:before,to:text,graph:v.graph)
            let ok=pairs.filter{ p in f.allows(p.spelling) && !bias.discourages(p.spelling) && PersonalCorrection.learnable(p) && !terms.contains{$0.spoken.caseInsensitiveCompare(p.spoken) == .orderedSame || $0.spelling.caseInsensitiveCompare(p.spoken) == .orderedSame} }
            // A disabled ranking source is not a deletion request. Reconcile votes against the persisted ledger.
            var ledger=try decode(q["learned"] ?? [],[Term].self)
            if q["learning"] as? Bool == true { ledger=PersonalCorrection.merging(ok,into:ledger,record:id,before:before,after:text) }
            if q["collect"] as? Bool == true {
                let fresh=WordCapture.candidates(in:text,vocabulary:.shared)
                var supported=Set(WordCapture.candidates(in:q["source"] as? String ?? before,vocabulary:.shared).map{$0.lowercased()})
                if before != text {supported.formUnion(Set(fresh.map{$0.lowercased()}).subtracting(WordCapture.candidates(in:before,vocabulary:.shared).map{$0.lowercased()}))}
                let manual=Set(terms.map{$0.spelling.lowercased()});func admits(_ w:String)->Bool{!manual.contains(w.lowercased()) && !bias.discourages(w) && (WordCatalog.shared.byName[w.lowercased()].map{policy.uses($0)} ?? true)}
                let words=f.retained(in:text,id:id)+fresh;let picks=ok.map{$0.spelling}+(q["confirmed"] as? [String] ?? [])
                f.observe(WordCapture.canLearn(text) ? words.filter(admits) : [],id:id,supported:supported,confirmed:picks.filter{ WordCapture.canLearn(text) && text.contains($0) && !WordCapture.isCommon($0.lowercased()) && admits($0) })
            };return ["learned":try json(ledger),"frequency":try json(f),"words":try json(f.ordered)]
        case "forget":var f=try frequencies(q);f.forget(text);return ["frequency":try json(f),"words":try json(f.ordered)]
        default:throw failure("未知的本地操作。")
        }
    }
}
@_cdecl("pf_core_create") public func createCore(_ directory:UnsafePointer<CChar>)->UnsafeMutableRawPointer {CorePaths.vocabulary=URL(fileURLWithPath:String(cString:directory),isDirectory:true);return Unmanaged.passRetained(Kernel()).toOpaque()}
@_cdecl("pf_core_call") public func coreCall(_ ptr:UnsafeMutableRawPointer,_ request:UnsafePointer<CChar>)->UnsafeMutablePointer<CChar>? {do{let q=try JSONSerialization.jsonObject(with:Data(String(cString:request).utf8)) as? Object ?? [:];return reply(try Unmanaged<Kernel>.fromOpaque(ptr).takeUnretainedValue().call(q))}catch{return reply(["error":error.localizedDescription])}}
@_cdecl("pf_core_feed") public func coreFeed(_ ptr:UnsafeMutableRawPointer,_ pcm:UnsafePointer<Float>,_ count:Int32,_ preview:Int32)->UnsafeMutablePointer<CChar>? {
    let k=Unmanaged<Kernel>.fromOpaque(ptr).takeUnretainedValue();guard count>0,count<=65536 else{return reply(["error":"无效的采样块。"])};let a=Array(UnsafeBufferPointer(start:pcm,count:Int(count)))
    do {if k.window != nil,let r=k.engine {try k.window!.feed(a,recognizer:r);return nil};guard let s=k.stream else{throw failure("听写已关闭。")};guard let (stable,tail)=s.feed(a,preview:preview != 0) else{return nil};var o:Object=["stable":stable,"tail":tail];if let m=s.liveEdit{o["from"]=m.heard;o["to"]=m.word};return reply(o)}catch{return reply(["error":error.localizedDescription])}}
@_cdecl("pf_core_free") public func freeCoreReply(_ p:UnsafeMutablePointer<CChar>?){free(p)}
@_cdecl("pf_core_destroy") public func destroyCore(_ p:UnsafeMutableRawPointer){Unmanaged<Kernel>.fromOpaque(p).release()}
