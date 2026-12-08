"""Run the actual packaged WinUI app silently, optionally from a freshly extracted release ZIP.

The run has no global shortcut, tray, output or capture device; it uses the pinned example WAV.
Exports only PNGs and the assertion log. No product/user settings or history are copied.
"""
from __future__ import annotations
import argparse, ctypes, hashlib, os, shutil, subprocess, tempfile, uuid, zipfile
from pathlib import Path

WIN=Path(__file__).resolve().parents[1]; ART=WIN/'artifacts'
def verify(program:Path,wav:Path,evidence:Path):
    run=uuid.uuid4().hex; temp=Path(tempfile.gettempdir()); parent=temp/'PhraseFlow-QA'; state=parent/run
    if state.exists(): raise FileExistsError(state)
    env={k:v for k,v in os.environ.items() if not k.upper().startswith(('DOTNET_','SWIFT_'))}
    env.update(PATH=os.pathsep.join([str(Path(os.environ['SystemRoot'])/'System32'),os.environ['SystemRoot']]),PHRASEFLOW_QA_RUN=run,PHRASEFLOW_QA_WAV=str(wav.resolve(strict=True)))
    evidence.mkdir(parents=True,exist_ok=True)
    print(f'Binary: {program}\nIsolated QA: {state}',flush=True)
    # If Windows lets this launcher transfer its existing foreground permission, grant it only to the QA child.
    # Never synthesize an Alt key, attach input queues, or operate another foreground window.
    with subprocess.Popen([str(program.resolve(strict=True)),'--ui-smoke'],cwd=program.parent,env=env) as proc:
        print("QA child foreground permission:",bool(ctypes.windll.user32.AllowSetForegroundWindow(proc.pid)),flush=True)
        try:rc=proc.wait(timeout=520)
        except subprocess.TimeoutExpired:
            proc.kill();proc.wait();raise
    if not state.is_dir(): raise RuntimeError(f'No isolated run directory; exit {rc}')
    error=state/'ui-error';passed=state/'ui-pass'
    if error.exists() or not passed.exists() or rc:
        raise RuntimeError(error.read_text('utf-8-sig') if error.exists() else f'No successful receipt; exit {rc}')
    names=['welcome','studio','studio-light','studio-dark','studio-compact','glazes','models','review','review-compact','review-light','capsule','capsule-edit','history','history-edit','history-edit-light','history-edit-compact','wordbook','about-light']
    for name in names:shutil.copy2(state/(name+'.png'),evidence/(name+'.png'))
    shutil.copy2(passed,evidence/'ui-pass.txt');print(passed.read_text('utf-8-sig'),flush=True)
    # Only the fresh successful test's data is ephemeral. Leave failed runs intact for diagnostics.
    completed=state.resolve(strict=True)
    if completed.parent!=parent.resolve(strict=True) or completed.name!=run:raise ValueError('Unexpected QA path')
    shutil.rmtree(completed)

def main():
    ap=argparse.ArgumentParser();ap.add_argument('--zip',type=Path,help='Release ZIP with adjacent SHA256SUMS');ap.add_argument('--publish-dir',type=Path,default=ART/'portable');ap.add_argument('--wav',type=Path,default=ART/'examples/2.wav');ap.add_argument('--evidence',type=Path);a=ap.parse_args();out=a.evidence or ART/('qa-from-zip' if a.zip else 'qa-portable')
    if not a.zip:verify(a.publish_dir/'PhraseFlow.exe',a.wav,out);return
    z=a.zip.resolve(strict=True);sums={name:sha for sha,name in (line.split('  ',1) for line in z.with_name('SHA256SUMS').read_text('ascii').splitlines())}
    with z.open('rb') as f:
        if hashlib.file_digest(f,'sha256').hexdigest()!=sums.get(z.name):raise ValueError('Release hash mismatch')
    with tempfile.TemporaryDirectory(prefix='如流 便携验收-') as target:
        root=Path(target).resolve();
        with zipfile.ZipFile(z) as archive:
            if any(not (root/x.filename).resolve().is_relative_to(root) for x in archive.infolist()):raise ValueError('Invalid archive path')
            archive.extractall(root)
        verify(root/'PhraseFlow.exe',a.wav,out)
if __name__=='__main__':main()
