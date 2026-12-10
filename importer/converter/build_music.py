from pathlib import Path
import os,sys,json,hashlib,subprocess
for n in ('OPENBLAS_NUM_THREADS','OMP_NUM_THREADS'):os.environ[n]='1'
HERE=Path(__file__).resolve().parent;sys.path.insert(0,str(HERE))
import lowimpact
from disc import Disc
disc=Disc(sys.argv[1]);out=Path(sys.argv[2]);raw=out/'disc'
spec=json.loads((HERE.parent/'reference-sha256.json').read_text())
for name in spec:
 if not name.startswith('music/'):continue
 stem=Path(name).stem
 for ch in ('L','R'):
  n=f'snd/stream/{stem}_{ch}.dsp';f=raw/n;f.parent.mkdir(exist_ok=True,parents=True);f.write_bytes(disc.read(n))
 dest=out/name;dest.parent.mkdir(exist_ok=True)
 subprocess.run([str(HERE/'dsp_to_wave.exe'),str(raw/f'snd/stream/{stem}_L.dsp'),str(raw/f'snd/stream/{stem}_R.dsp'),str(dest)],check=True)
 assert hashlib.sha256(dest.read_bytes()).hexdigest()==spec[name]
print('All 15 music tracks match r21',flush=True)
