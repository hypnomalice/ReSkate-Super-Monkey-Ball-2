from pathlib import Path
import sys,os,json,struct,hashlib,subprocess
for n in ('OPENBLAS_NUM_THREADS','OMP_NUM_THREADS'):os.environ[n]='1'
HERE=Path(__file__).resolve().parent;sys.path.insert(0,str(HERE))
import lowimpact
from disc import Disc
import stage_model as e
import numpy as np
from PIL import Image
source,mod=map(Path,sys.argv[1:]);raw=mod/'disc';d=Disc(source)
for name in ('init/common.gma','init/common.tpl','bg/bg_wha2.gma','bg/bg_wha2.tpl'):
 f=raw/name;f.parent.mkdir(exist_ok=True,parents=True)
 if not f.exists():f.write_bytes(d.read(name))
e.DISC=raw
(mod/'plugin').mkdir(exist_ok=True)
env=dict(e=e,np=np,Image=Image,struct=struct,json=json,mod=mod)
exec((HERE/'visual_steps/effects.py').read_text(),env)
out=mod/'environment';models=out/'models';models.mkdir(exist_ok=True,parents=True)
s=(HERE/'visual_steps/water.py').read_text();s=s[:s.index("base=Path(")]
exec(s,dict(e=e,np=np,Image=Image,struct=struct,json=json,mod=mod,out=out,models=models))
spec=json.loads((HERE.parent/'reference-sha256.json').read_text());report={}
for dir in ('fx','environment'):
 for f in (mod/dir).rglob('*'):
  if f.is_file():
   name=f.relative_to(mod).as_posix()
   if name in spec:report[name]=hashlib.sha256(f.read_bytes()).hexdigest()==spec[name]
(mod/'effects-report.json').write_text(json.dumps(report,indent=2))
