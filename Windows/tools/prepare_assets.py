"""Build-time only. Acquire pinned upstream artifacts; no network in the speech engine."""
import argparse, hashlib,json,os, pathlib, shutil,tarfile, tempfile,urllib.request, time
from http.client import HTTPException
from urllib.parse import urlsplit
W=pathlib.Path(__file__).resolve().parents[1]; OUT=W/'artifacts'; MODELS=json.loads((W/'assets/models.json').read_text('utf8')); ENGINE='sherpa-onnx-v2.0.3-win-x64-shared-MD-Release-no-tts-lib'; ENGINE_SHA='ebf6e870716c0a733b73048acff8efdd7d45febad8c7f06723e028194f09f045'
def digest(p):
    with p.open('rb') as f: return hashlib.file_digest(f,'sha256').hexdigest()
# Official GitHub release asset for v2.0.3 (Windows x64 shared MD, no TTS).
ENGINE_ASSET = (779646817, 7618597)

def download_release(url, asset_id, size, output, chunk=8*1024*1024):
    api=f'https://api.github.com/repos/k2-fsa/sherpa-onnx/releases/assets/{asset_id}'; direct=None
    if size<=0 or chunk<=0:raise ValueError('Invalid release size')
    with output.open('wb') as dst:
        start=0
        while start<size:
            end=min(size-1,start+chunk-1)
            for attempt in range(3):
                try:
                    req=urllib.request.Request(direct or (url if attempt==1 else api),headers={'User-Agent':'PhraseFlow-build','Accept':'application/octet-stream','Range':f'bytes={start}-{end}'})
                    with urllib.request.urlopen(req,timeout=90) as res:
                        if res.status==206 and res.headers.get('Content-Range')==f'bytes {start}-{end}/{size}':expected=end-start+1
                        elif res.status==200 and start==0:expected=size
                        else:raise ValueError('Wrong Content-Range for pinned release asset')
                        if res.headers.get_content_type()=='application/json' or (res.headers.get('Content-Length') is not None and int(res.headers['Content-Length'])!=expected):raise ValueError('Wrong release content or size')
                        moved=0
                        while moved<expected:
                            data=res.read(min(131072,expected-moved))
                            if not data:raise EOFError('Incomplete release asset')
                            dst.write(data);moved+=len(data)
                        if res.read(1):raise ValueError('Excess release content')
                        final=urlsplit(res.geturl())
                        if final.scheme=='https' and (final.hostname or '').endswith('.githubusercontent.com'):direct=res.geturl()
                    start+=moved;break
                except (OSError,HTTPException,EOFError,ValueError):
                    direct=None;dst.seek(start);dst.truncate()
                    if attempt==2:raise
                    time.sleep(.4*(attempt+1))

def fetch(cache,name,url,expected,asset):
    path=cache/name
    if path.is_file() and digest(path)==expected:return path
    cache.mkdir(exist_ok=True,parents=True)
    with tempfile.NamedTemporaryFile(dir=cache,delete=False) as f:temp=pathlib.Path(f.name)
    try:
        asset_id,size=asset
        download_release(url,asset_id,size,temp)
        if digest(temp)!=expected:raise ValueError('Archive SHA-256 mismatch: '+name)
        os.replace(temp,path);return path
    finally:temp.unlink(missing_ok=True)
def extract(archive, entries):
    seen=set()
    with tarfile.open(archive,'r|bz2') as tf:
        for member in tf:
            if member.name not in entries:continue
            if not member.isfile() or member.name in seen:raise ValueError('Unexpected archive member')
            seen.add(member.name);dest,sha=entries[member.name];dest.parent.mkdir(parents=True,exist_ok=True)
            with tf.extractfile(member) as src,tempfile.NamedTemporaryFile(dir=dest.parent,delete=False) as out:
                tmp=pathlib.Path(out.name);shutil.copyfileobj(src,out)
            try:
                if sha and digest(tmp)!=sha:raise ValueError('File SHA-256 mismatch: '+dest.name)
                os.replace(tmp,dest)
            finally:tmp.unlink(missing_ok=True)
    if seen!=entries.keys(): raise ValueError('Required files missing: '+str(entries.keys()-seen))
if __name__=='__main__':
    ap=argparse.ArgumentParser();ap.add_argument('--cache',type=pathlib.Path,default=OUT/'cache');ap.add_argument('--examples',action='store_true');args=ap.parse_args();m=MODELS[0];name=m['archive'];base='https://github.com/k2-fsa/sherpa-onnx/releases/download/'
    a=fetch(args.cache,'balanced.tar.bz2',base+'asr-models/'+name+'.tar.bz2',m['sha256'],(m['assetId'],m['size']));entries={name+'/'+v['member']:(OUT/'Speech'/k,v['sha256']) for k,v in m['files'].items()}
    if args.examples: entries.update({name+'/test_wavs/'+str(i)+'.wav':(OUT/'examples'/(str(i)+'.wav'),None) for i in range(4)})
    extract(a,entries);a=fetch(args.cache,ENGINE+'.tar.bz2',base+'v2.0.3/'+ENGINE+'.tar.bz2',ENGINE_SHA,ENGINE_ASSET);extract(a,{ENGINE+'/lib/'+k:(OUT/('lib' if k.endswith('.lib') else 'native')/k,None) for k in ['onnxruntime.dll','onnxruntime_providers_shared.dll','sherpa-onnx-c-api.dll','sherpa-onnx-c-api.lib']})
