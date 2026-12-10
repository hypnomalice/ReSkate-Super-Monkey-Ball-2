from pathlib import Path
import os,sys,json,struct,math,hashlib,runpy,shutil
HERE=Path(__file__).resolve().parent;sys.path.insert(0,str(HERE))
import lowimpact
import stage_model as native
mod=Path(sys.argv[1]);native.DISC=mod/'disc'
exec((HERE/'visual_steps/presentation.py').read_text())
own=json.loads((HERE/'visual_steps/shadow-quad.json').read_text())
g=runpy.run_path(str(mod/'character_work/r17-assets.py'),init_globals=dict(WORK=mod/'character_work',HERE=HERE))
path=mod/'presentation/models/scene.rsvm'
bones,mats,parts,vertices,indices,clips=g['read_model'](path)
if len(bones)==1:
 base=len(vertices);first=len(indices);m=len(mats)
 bones.append(tuple(own['bone']));mats.append(own['material'])
 vertices.extend(own['vertices']);indices.extend(base+i for i in own['indices'])
 for i in range(1,49):parts.append((m,first,6,'FruitShadow'+str(i),tuple(native.IDENTITY)))
 g['write_model'](path,bones,mats,parts,vertices,indices,clips)
for i in (20,31):
 from PIL import Image
 Image.fromarray(native.archive('init/common').texture(i)).save(mod/f'presentation/models/common_{i}.png')
print('Presentation generated')
