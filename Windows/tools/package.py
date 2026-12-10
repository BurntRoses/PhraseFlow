"""Assemble a verified x64 portable ZIP and (optional) unsigned, validated MSIX.

No certificate is installed, no app is registered, no URL is contacted. Publish
into a fresh directory before calling. Only artifacts/ is used for build output.
"""
from __future__ import annotations
import argparse, hashlib, json, os, re, shutil, subprocess, tempfile, zipfile
from pathlib import Path
from urllib.parse import urlsplit, urljoin
from xml.etree import ElementTree as ET

WIN = Path(__file__).resolve().parents[1]
ART = WIN / 'artifacts'
DIST = ART / 'dist'
BASENAME = 'PhraseFlow-Windows-x64'

def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()

def files(root):
    return sorted((p for p in root.rglob('*') if p.is_file()), key=lambda p:p.relative_to(root).as_posix())

def check_payload(root):
    for name in ('PhraseFlow.exe','brand.png','PhraseFlowCore.dll','sherpa-onnx-c-api.dll','onnxruntime.dll','swiftCore.dll','_FoundationICU.dll','Microsoft.UI.Xaml.dll','Microsoft.UI.pri','App.xbf','PhraseFlow.pri','coreclr.dll','hostfxr.dll','PresentationFramework.dll','Vocabulary/catalog.tsv','Licenses/X-ASR.txt','Licenses/Windows/NAudio-MIT.txt','Licenses/Windows/Swift-Foundation-NOTICE.txt','Licenses/Windows/Swift-Foundation-LICENSE.md'):
        if not (root/name).is_file():raise ValueError('Missing published file: '+name)
    if not json.loads((root/'PhraseFlow.runtimeconfig.json').read_text())['runtimeOptions'].get('includedFrameworks'):raise ValueError('Framework dependent build, not portable')
    catalog=json.loads((root/'models.json').read_text('utf-8'));m=next(m for m in catalog if m['id']=='extended')
    for k,v in m['files'].items():
        if digest(root/'Speech'/k)!=v['sha256']:raise ValueError('Bundled model mismatch: '+k)
    if any(p.suffix.lower() in {'.pdb','.lib','.exp','.wav','.partial'} or p.name in {'library.json','settings.json'} for p in files(root)):raise ValueError('Publish directory contains development or personal data')

def runtime_notices(root):
    assets=json.loads((WIN/'App/obj/project.assets.json').read_text('utf-8-sig'));stores=[Path(k) for k in assets['packageFolders']];packs={v['path'] for v in assets['libraries'].values() if v.get('type')=='package'}
    included=json.loads((root/'PhraseFlow.runtimeconfig.json').read_text())['runtimeOptions']['includedFrameworks']
    packs.update(f"{f['name'].lower()}.runtime.win-x64/{f['version']}" for f in included)
    for spec in sorted(packs):
        src=next((s/spec for s in stores if (s/spec).is_dir()),None)
        if src is None:raise FileNotFoundError(spec)
        for p in src.iterdir():
            if p.is_file() and re.match(r'^(?:license(?:\.(?:md|txt))?|notice\.txt|sdk_license\.txt|third[-_ ]?party[-_ ]?notices?\.txt)$',p.name,re.I):
                dest=root/'Licenses'/'NuGet'/spec.replace('/','-')/p.name;dest.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(p,dest)

def sdk_tool(name):
    sdk=Path(os.environ['ProgramFiles(x86)'])/'Windows Kits/10/bin';candidates=[p for p in sdk.glob('*/x64/'+name) if re.fullmatch(r'\d+(?:\.\d+){3}',p.parents[1].name)]
    if not candidates:raise FileNotFoundError('Install Windows 11 SDK: '+name)
    return max(candidates,key=lambda p:tuple(map(int,p.parents[1].name.split('.'))))

def msix(root,work,publisher,version):
    manifest=(WIN/'Packaging/AppxManifest.xml').read_bytes();tree=ET.fromstring(manifest);ns={'p':'http://schemas.microsoft.com/appx/manifest/foundation/windows10'};ident=tree.find('p:Identity',ns);ident.set('Publisher',publisher);ident.set('Version',version)
    for k,v in ET.iterparse(WIN/'Packaging/AppxManifest.xml',events=['start-ns']):ET.register_namespace(*v)
    f=work/'AppxManifest.xml';ET.ElementTree(tree).write(f,encoding='utf-8',xml_declaration=True)
    entries=[(p,str(p.relative_to(root))) for p in files(root)]+[(p,str(p.relative_to(WIN/'Packaging'))) for p in files(WIN/'Packaging/Assets')]+[(f,'AppxManifest.xml')];mapping=work/'pack.map';mapping.write_text('[Files]\n'+''.join(f'"{src}" "{dest}"\n' for src,dest in entries),encoding='utf-8-sig');pkg=work/(BASENAME+'-unsigned.msix');
    with (ART/'release-makeappx.log').open('wb') as log:
        subprocess.run([sdk_tool('makeappx.exe'),'pack','/f',mapping,'/p',pkg,'/h','SHA256','/o'],stdout=log,stderr=subprocess.STDOUT,check=True)
    with zipfile.ZipFile(pkg) as z:
        names=z.namelist()
        if 'AppxSignature.p7x' in names or 'AppxBlockMap.xml' not in names or ET.fromstring(z.read('AppxManifest.xml')).find('p:Identity',ns).attrib!=ident.attrib:raise ValueError('Unsigned package manifest mismatch')
    return pkg

def appinstaller(base,publisher,version):
    url=urlsplit(base);assert url.scheme=='https' and url.netloc and not url.username and not url.password and not url.query and not url.fragment,'Use your actual HTTPS release directory';base=base.rstrip('/')+'/'
    r=ET.Element('AppInstaller',{'xmlns':'http://schemas.microsoft.com/appx/appinstaller/2018','Version':version,'Uri':urljoin(base,'PhraseFlow.appinstaller')});ET.SubElement(r,'MainPackage',{'Name':'PhraseFlow.Windows','Publisher':publisher,'Version':version,'ProcessorArchitecture':'x64','Uri':urljoin(base,BASENAME+'.msix')});ET.SubElement(ET.SubElement(r,'UpdateSettings'),'OnLaunch',{'HoursBetweenUpdateChecks':'24','ShowPrompt':'true','UpdateBlocksActivation':'false'});ET.ElementTree(r).write(DIST/'PhraseFlow.appinstaller',encoding='utf-8',xml_declaration=True)

def main():
    a=argparse.ArgumentParser();a.add_argument('--publish-dir',type=Path,default=ART/'portable');a.add_argument('--msix',action='store_true');a.add_argument('--publisher',default='CN=PhraseFlow');a.add_argument('--version',default='1.2.3.0');a.add_argument('--feed-base',help='Only for the maintainer, with a confirmed HTTPS distribution location');args=a.parse_args();root=args.publish_dir.resolve(strict=True)
    if not root.is_relative_to(ART.resolve()) or root==ART.resolve() or root.is_relative_to(DIST.resolve()):raise ValueError('Use a dedicated publish directory under Windows/artifacts.')
    if not re.fullmatch(r'\d+(\.\d+){3}',args.version) or any(int(n)>65535 for n in args.version.split('.')):raise ValueError('Invalid package version')
    check_payload(root);runtime_notices(root);DIST.mkdir(exist_ok=True);built=[]
    with tempfile.TemporaryDirectory(dir=ART,prefix='packing-') as name:
        work=Path(name);archive=work/(BASENAME+'-portable.zip');members=files(root)
        with zipfile.ZipFile(archive,'w',zipfile.ZIP_DEFLATED,compresslevel=5) as z:
            for p in members:z.write(p,str(p.relative_to(root)))
        with zipfile.ZipFile(archive) as z:
            if len(z.infolist())!=len(members) or z.testzip() is not None:raise ValueError('ZIP integrity failure')
        built.append(archive)
        if args.msix:built.append(msix(root,work,args.publisher,args.version))
        sums=''.join(f'{digest(p)}  {p.name}\n' for p in built)
        for p in built:os.replace(p,DIST/p.name)
        (DIST/'SHA256SUMS').write_text(sums,'ascii');print(sums,end='')
    if args.feed_base:appinstaller(args.feed_base,args.publisher,args.version)
if __name__=='__main__':main()
