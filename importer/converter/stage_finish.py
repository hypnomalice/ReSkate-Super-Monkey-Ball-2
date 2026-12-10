from pathlib import Path
import sys,json,struct,hashlib
from PIL import Image
HERE=Path(__file__).resolve().parent;sys.path.insert(0,str(HERE))
import lowimpact
import stage_model as e
from smb import gx
from smb2_model import unpack
mod=Path(sys.argv[1]);disc=mod/'disc';e.DISC=disc
config=json.loads((HERE/'stage_config.json').read_text());theme_names=config['names'];report=[]
exec((HERE/'visual_steps/fog.py').read_text())
exec((HERE/'visual_steps/fog_parts.py').read_text())
# Preserve the r21 metadata field order after applying the later collision pass.
for definition in (mod/'stages').glob('*/stage.json'):
 data=json.loads(definition.read_text())
 for group in data['groups']:
  collision_fields={key:group.pop(key) for key in ('collision_sphere','original_planes') if key in group}
  group.update(collision_fields)
 definition.write_text(json.dumps(data,separators=(',',':')),encoding='utf-8')

native=e
out=mod/'stages/models'
exec((HERE/'visual_steps/switches.py').read_text())
out=mod/'presentation/models';out.mkdir(exist_ok=True,parents=True)
b=e.Builder.__new__(e.Builder);b.folder=out/'scene';b.pictures=out;b.bones=['StagePresentation']
b.mats=[];b.matcache={};b.vertices=[];b.indices=[];b.parts=[];b.geometry={};b.textures=set()
b.add(e.archive('init/common'),'START_SIGN',0,'StartMarker');b.write()
for i in (6,10,17,21,23,27,38,39,40,41,52):
 Image.fromarray(e.archive('init/common').texture(i)).save(mod/f'stages/models/common_{i}.png')
Image.new('RGBA',(4,4),'white').save(mod/'stages/models/white.png')
spec=json.loads((HERE.parent/'reference-sha256.json').read_text())
different=[];missing=[]
for n,sha in spec.items():
 if not n.startswith('stages/') and not n.startswith('presentation/'):continue
 f=mod/n
 if not f.exists():missing.append(n)
 elif hashlib.sha256(f.read_bytes()).hexdigest()!=sha:different.append(n)
(mod/'stage-final-report.json').write_text(json.dumps(dict(different=different,missing=missing),indent=2))
