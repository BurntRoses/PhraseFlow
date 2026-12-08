"""Compile the shared C/Swift core with a Windows Swift toolchain and the VS x64 SDK."""
import json,os,pathlib,shutil,subprocess,sys,re
from pathlib import Path
W=Path(__file__).resolve().parents[1];ROOT=W.parent;ART=W/'artifacts';b=ART/'core-build';b.mkdir(parents=True,exist_ok=True);native=ART/'native';native.mkdir(exist_ok=True)
env=os.environ.copy();vswhere=Path(os.environ['ProgramFiles(x86)'])/'Microsoft Visual Studio/Installer/vswhere.exe'
vs=subprocess.check_output([vswhere,'-latest','-products','*','-requires','Microsoft.VisualStudio.Component.VC.Tools.x86.x64','-property','installationPath'],text=True).strip()
if not vs:sys.exit('Install Visual Studio C++ x64 Build Tools and Windows SDK.')
# Query the compiler environment only. Use argument vectors for every build and file operation.
setup=Path(vs)/'VC/Auxiliary/Build/vcvars64.bat'
for line in subprocess.check_output(f'cmd.exe /d /c call "{setup}" >nul && set',encoding='mbcs',errors='replace').splitlines():
    if '=' in line:
        k,v=line.split('=',1)
        if k:env[k.upper()]=v
roots=[Path(os.environ['LOCALAPPDATA'])/'Programs/Swift', Path('C:/Library/Developer'),Path('C:/Program Files/Swift')];swift=shutil.which('swiftc') or next((str(f) for r in roots for f in sorted(r.glob('Toolchains/*/usr/bin/swiftc.exe'),reverse=True)),None)
if not swift:sys.exit('Install the stable Swift Windows x64 toolchain (Swift.Toolchain).')
swift=Path(swift); roots=[r for r in roots if r.exists()];sdk=next((p for r in roots for p in sorted(r.glob('Platforms/*/Windows.platform/Developer/SDKs/Windows.sdk'),reverse=True)),None)
if sdk:env['SDKROOT']=str(sdk)
env['PATH']=str(swift.parent)+';'+env['PATH'];run=lambda args:subprocess.run(list(map(str,args)),env=env,cwd=b,check=True)
run([sys.executable,W/'tools/stage_core.py',ART/'shared']);bridge=ROOT/'源码/Bridge';inc=W/'Native';sources=[(ART/'shared/VoiceBridge.win.c','VoiceBridge.obj'),(inc/'WindowsSupport.c','WindowsSupport.obj')]
for src,obj in sources:run([shutil.which('cl',path=env['PATH']),'/nologo','/MD','/O2','/utf-8','/c','/I'+str(bridge),'/I'+str(inc),'/Fo'+str(b/obj),src]);
args=[swift,'-swift-version','5','-O','-whole-module-optimization','-parse-as-library','-emit-library','-module-name','PhraseFlowCore','-import-objc-header',inc/'WindowsSupport.h','-Xcc','-I'+str(bridge),*sorted((ART/'shared').glob('*.swift')),*sorted(inc.glob('*.swift')),*[b/x[1] for x in sources],ART/'lib/sherpa-onnx-c-api.lib','-Xlinker','icu.lib','-Xlinker','bcrypt.lib','-o',native/'PhraseFlowCore.dll'];run(args)
# Only deploy actual transitive runtime imports; never bundle every DLL in the compiler directory.
search=[q for r in roots for pat in ['Runtimes/*/usr/bin','Runtimes/*/usr/bin/*','Platforms/*/Windows.platform/Developer/SDKs/Windows.sdk/usr/bin*'] for q in sorted(r.glob(pat),reverse=True) if q.is_dir()]+[swift.parent]
lookup={}
for q in search:
    for f in q.glob('*.dll'):lookup.setdefault(f.name.lower(),f)
work=list(native.glob('*.dll'));seen=set();dump=shutil.which('dumpbin',path=env['PATH'])
while work:
    f=work.pop()
    if f.name.lower() in seen:continue
    seen.add(f.name.lower());deps=subprocess.check_output([dump,'/nologo','/dependents',str(f)],env=env,text=True,errors='replace');
    for name in re.findall(r'^\s+([^\s]+\.dll)\s*$',deps,re.M|re.I):
        source=lookup.get(name.lower());target=native/name
        if source and name.lower() not in seen:
            shutil.copy2(source,target);work.append(target)
print('Core runtime imports:',', '.join(sorted(seen)))
