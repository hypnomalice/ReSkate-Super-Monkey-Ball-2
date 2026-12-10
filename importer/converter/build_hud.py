from pathlib import Path
import sys,os,json,hashlib,struct,shutil,re
for n in ('OPENBLAS_NUM_THREADS','OMP_NUM_THREADS'):os.environ[n]='1'
HERE=Path(__file__).resolve().parent;sys.path.insert(0,str(HERE))
import lowimpact
from disc import Disc
from smb import assets,gx
import numpy as np
from PIL import Image
import stage_model as native
import pause_convert
source,mod=map(Path,sys.argv[1:]);disc=Disc(source);raw=mod/'disc'
for n in ('bmp/bmp_com.tpl','bmp/bmp_nml.tpl','font/fnt_asc_24x24.bin','init/m_main.gma','init/m_main.tpl','stage/stage.gma','stage/stage.tpl'):
 if n not in disc.files:continue
 f=raw/n;f.parent.mkdir(exist_ok=True,parents=True);f.write_bytes(disc.read(n))
out=mod/'smb_assets';out.mkdir(exist_ok=True);native.DISC=raw
exec((HERE/'visual_steps/hud_settings.py').read_text())
layout=assets.hud_pictures(str(raw),str(out))
sheet=Image.open(out/'hud.png').convert('RGBA');sprites=gx.read_tpl((raw/'bmp/bmp_nml.tpl').read_bytes())
for name,index,x in [('floor_plate',5,0),('moon',19,82),('cloud',20,124),('star',21,166),('crown',23,208)]:
 sheet.paste(Image.fromarray(sprites[index]),(x,350))
sheet.save(out/'hud.png')
pause_convert.SRC=raw;pause_convert.OUT=mod;pause_convert.pause_assets()
exec((HERE/'visual_steps/minimap.py').read_text())
spec=json.loads((HERE.parent/'reference-sha256.json').read_text());report={}
for f in out.glob('*.png'):
 n=f.relative_to(mod).as_posix()
 if n in spec:report[n]=hashlib.sha256(f.read_bytes()).hexdigest()==spec[n]
(mod/'hud-report.json').write_text(json.dumps(report,indent=2))

template=HERE.parent/'template/plugin/smb2_assets.lua'
text=template.read_text()
start=text.index('hud = {')
end=start+re.search(r'^goal\s*=',text[start:],re.M).start()
# Keep the five floor badge entries added by r19.
layout=layout.replace('pictures = {','pictures = {floor_plate={0,350,80,32},moon={82,350,40,32},cloud={124,350,40,32},star={166,350,40,32},crown={208,350,40,32},')
text=text[:start]+layout+'\n'+text[end:]
(mod/'plugin/smb2_assets.lua').write_text(text)
