"""Exercise the shipping DLL in a clean loader path, using release WAVs (no microphone or network)."""
import array, ctypes as c, json, os, pathlib, sys, wave
W=pathlib.Path(__file__).resolve().parents[1]; A=W/'artifacts'
# os.add_dll_directory is required on Windows for dependencies not in System32.
dlls=os.add_dll_directory(str(A/'native')); d=c.CDLL(str(A/'native/PhraseFlowCore.dll'))
ptr=c.c_void_p; d.pf_core_create.argtypes=[c.c_char_p];d.pf_core_create.restype=ptr
d.pf_core_free.argtypes=[ptr];d.pf_core_free.restype=None;d.pf_core_destroy.argtypes=[ptr];d.pf_core_destroy.restype=None
d.pf_core_call.argtypes=[ptr,c.c_char_p];d.pf_core_call.restype=ptr
d.pf_core_feed.argtypes=[ptr,c.POINTER(c.c_float),c.c_int,c.c_int];d.pf_core_feed.restype=ptr
k=d.pf_core_create(str(W.parent/'源码/Resources/Vocabulary').encode())
def read(p):
    if not p:return None
    try:
        r=json.loads(c.string_at(p))
        if 'error' in r:raise ValueError(r['error'])
        return r
    finally:d.pf_core_free(p)
def call(op,**extra):return read(d.pf_core_call(k,json.dumps(dict(op=op,**extra),ensure_ascii=False).encode()))
def feed(a,live):
    n=0
    for start in range(0,len(a),640):
        b=a[start:start+640];p=(c.c_float*len(b)).from_buffer(b);r=read(d.pf_core_feed(k,p,len(b),live));n+=bool(r and (r['stable'] or r['tail']))
    return n
if __name__=='__main__':
    try:
        opt=dict(path=str(A/'Speech'),model='extended');report=[]
        for name in ('0','1','2','3','silence'):
            if name=='silence':a=array.array('f',[0])*48000
            else:
                with wave.open(str(A/'examples'/(name+'.wav'))) as f:
                    assert (f.getframerate(),f.getsampwidth(),f.getnchannels())==(16000,2,1);x=array.array('h',f.readframes(f.getnframes()));a=array.array('f',(v/32768 for v in x))
            call('open',**opt);n=feed(a,1);h=call('end');call('witness',**opt);feed(a,0)
            if name=='silence':
                assert n==0 and h['text']==h['raw']=='',h
                try:call('reconcile',text='')
                except ValueError as exc:assert str(exc)=='没有听清可核对的语音。',exc
                else:raise AssertionError('Silent evidence must abstain')
                r={'text':''}
            else:r=call('reconcile',text=h['text']);assert h['text'].strip() and r['text'].strip()
            if name!='silence':assert n>0,name
            print(name,h['text'],'=>',r['text'],flush=True);report.append(dict(wav=name,frames=len(a),partialResults=n,first=h['text'],review=r['text']))
        (A/'speech-smoke.json').write_text(json.dumps(report,indent=2,ensure_ascii=False),'utf-8')
    finally:d.pf_core_destroy(k)
