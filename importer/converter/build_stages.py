from pathlib import Path
import sys, json, os, time, struct, hashlib
for n in ('OPENBLAS_NUM_THREADS','OMP_NUM_THREADS'):os.environ[n]='1'
sys.path.insert(0,str(Path(__file__).resolve().parent))
import lowimpact
import stage_model as e
from disc import Disc
import collision
source=Path(sys.argv[1]);output=Path(sys.argv[2])
disc=Disc(source)
output.mkdir(exist_ok=True,parents=True)
raw=output/'disc';raw.mkdir(exist_ok=True)
config=json.loads((Path(__file__).parent/'stage_config.json').read_text())
themes={int(k):v for k,v in config['themes'].items()}
names=config['names'];ids=sorted(themes)
needed={'init/common.gma','init/common.tpl','init/common.lz','init/common_p.lz'}
for sid in ids:
 needed.update([f'stage/STAGE{sid:03}.lz',f'stage/st{sid:03}.gma',f'stage/st{sid:03}.tpl'])
 theme=names[themes[sid]]
 if theme:needed.update(['bg/'+theme+'.gma','bg/'+theme+'.tpl'])
for name in sorted(needed):
 target=raw/name;target.parent.mkdir(exist_ok=True,parents=True)
 if not target.exists():target.write_bytes(disc.read(name))
e.DISC=raw;e.OUT=output/'stages'
for i,sid in enumerate(ids):
 if not (e.OUT/f'{sid:03}/stage.json').exists():
  e.export(sid,themes,names)
 e.archives.pop(f'stage/st{sid:03}',None)
 print(i+1,len(ids),sid,flush=True)
env=dict(vars(e));env.update(ids=ids,names={i:str(i) for i in ids},themes=themes,theme_names=names,sys=type('Args',(),{'argv':['catalog']})(),audit=[])
exec((Path(__file__).parent/'stage_catalog_pass.py').read_text(),env)
collision.rebuild(raw,e.OUT,e.OUT)
spec=json.loads((Path(__file__).parents[1]/'reference-sha256.json').read_text())
matches=[];different=[];missing=[]
for name,sha in spec.items():
 if not name.startswith('stages/') or name in ('stages/catalog.json','stages/presentation.json'):continue
 f=output/name
 if not f.exists():missing.append(name)
 elif hashlib.sha256(f.read_bytes()).hexdigest()==sha:matches.append(name)
 else:different.append(name)
report=dict(matches=matches,different=different,missing=missing)
(output/'stage-report.json').write_text(json.dumps(report,indent=2))
print('Stage comparison',len(matches),len(different),len(missing),flush=True)
