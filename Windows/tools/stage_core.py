"""Select platform-neutral declarations from the pinned macOS sources; never edit them in place."""
from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parents[2]; SOURCE=ROOT/'源码'/'Sources'; OUT=Path(sys.argv[1]); OUT.mkdir(parents=True, exist_ok=True)
def source(n): return (SOURCE/(n+'.swift')).read_text('utf-8')
def write(n,s): (OUT/n).write_text(s,encoding='utf-8',newline='\n')
def replace(s,a,b):
    if s.count(a)!=1: raise ValueError('shared source changed: '+a)
    return s.replace(a,b)
def section(n,begin,end):
    s=source(n); assert s.count(begin)==1 and s.count(end)==1; return s[s.index(begin):s.index(end)]
for n in 'Text SpeechLayout Vocabulary WordProof WordContext PersonalReadings WordCollection WordPolicy SpokenInitials ClassicalCorpus Lexicon FrequentWords AcousticReview ReplayEvidence ReplayVocabulary ReadingChoices'.split():
    s=source(n).replace('import NaturalLanguage\n','').replace('import CryptoKit\n','')
    if n in ('WordContext','Lexicon','FrequentWords'):
        import re
        s=re.sub(r'NLTokenizer\(unit:\s*\.word\)', 'WindowsWords()',s); s=re.sub(r'\s*\w+\.setLanguage\(\.simplifiedChinese\)(?:;|(?=\s*\n))','',s)
    if n=='Lexicon':
        s=replace(s,'import CoreFoundation\n','');s=replace(s,'      let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(0x0632))\n','');s=replace(s,'String(data: data, encoding: gb)','WindowsWords.decodeGB18030(data)')
    if n=='SpokenInitials': s=replace(s,'NSMutableString()','NSMutableString(capacity:ns.length)')
    if n=='Vocabulary':
        s=replace(s,'Bundle.main.resourceURL?.appendingPathComponent("Vocabulary")','CorePaths.vocabulary')
        # CRLF is a single Swift Character, so split(separator: "\\n") silently reads a Git-for-Windows checkout as one row.
        s=replace(s,r's.split(separator: "\n")',r's.split(whereSeparator: \.isNewline)')
    if n=='FrequentWords':
        s=replace(s,'Data(SHA256.hash(data: Data(key.utf8)))','WindowsWords.digest(key)');s=replace(s,'    let tagger = NLTagger(tagSchemes: [.lexicalClass])\n','');s=replace(s,'; tagger.string = slice','');s=replace(s,'      tagger.setLanguage(.simplifiedChinese, range: slice.startIndex..<slice.endIndex)\n','');s=replace(s,'        let tag = tagger.tag(at: r.lowerBound, unit: .word, scheme: .lexicalClass).0\n','');s=replace(s,'tag == .noun || (w.count >= 3 && (tag == nil || tag == .otherWord))','w.count >= 3')
    write(n+'.swift',s)
write('SharedBlocks.swift','import Foundation\n'+section('Capsule','struct ReviewRuns {','  static func styled(_ pieces:').split('  static func excerpt(')[0]+'}\n'+section('Library','struct Record:','final class Library {')+replace(section('Recognition','enum VoiceFault:','final class WaveWriter {'),r'vocab.split(separator: "\n")',r'vocab.split(whereSeparator: \.isNewline)')+section('Recognition','struct SessionVocabulary {','final class SessionAudio {'))
# Keep the actual ABI and decoder definitions, not a new managed version of the sherpa struct.
c=(ROOT/'源码/Bridge/VoiceBridge.c').read_text('utf-8'); c=replace(c,'#include <unistd.h>','#include "WindowsSupport.h"\n#define strdup _strdup'); c=replace(c,'access(dst, R_OK)','!pf_readable(dst)')
c=replace(c,'  char enc[PATH_MAX], dec[PATH_MAX], join[PATH_MAX], tok[PATH_MAX];',"""  size_t cap=strlen(dir)+24;
  char *storage=malloc(4*cap); if(!storage)return NULL;
  char *enc=storage, *dec=enc+cap, *join=dec+cap, *tok=join+cap;""")
c=c.replace('sizeof(dst)','cap');c=c.replace('    return NULL;\n  PART(enc','      { free(storage); return NULL; }\n  PART(enc');c=c.replace('  return (void *)SherpaOnnxCreateOnlineRecognizer(&c);','  void *result=(void *)SherpaOnnxCreateOnlineRecognizer(&c); free(storage); return result;')
write('VoiceBridge.win.c',c)

replay=section('Rehearing','    func prefer(_ base:', '\n  }\n}\n\n// Completion').replace('Desk.hasWords','hasWords')
write('SharedReplay.swift','import Foundation\nfunc adjudicate(original:String, reading: Hearing, independently:String, terms:[Term], previous:[String], proof:Bool, level:EditLevel, policy:WordPolicy, familiar:[FrequentWords.Entry], vocab:inout SessionVocabulary) throws -> ReplayEvidence.Result {\n'+replay+'\n}\n')
