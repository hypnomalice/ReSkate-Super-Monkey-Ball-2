from pathlib import Path
import os,sys,shutil,json,hashlib
for n in ('OPENBLAS_NUM_THREADS','OMP_NUM_THREADS'):os.environ[n]='1'
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE))
import lowimpact
from disc import Disc
import smb2_model_full
source,output=map(Path,sys.argv[1:])
disc=Disc(source);work=output/'character_work';work.mkdir(exist_ok=True,parents=True)
raw=work/'smb2-disc/files'
for name in disc.files:
 if name.startswith('ape/') or name in ('init/common.gma','init/common.tpl'):
  dst=raw/name;dst.parent.mkdir(exist_ok=True,parents=True);dst.write_bytes(disc.read(name))
for name in ['build-r2-model.py','build-r4-model.py','build-r5-model.py','build-r7-assets.py','build-r9-model.py','build-r13-look.py','r17-assets.py']:
 s=(HERE/'character_steps'/name).read_text()
 s=s.replace("root=Path(__file__).parent","root=WORK").replace("ROOT=Path(__file__).resolve().parent","ROOT=WORK")
 s=s.replace("Path('F:/Temp/Codex-SMB2-r12/MonkeyBall2-r12-private-test/MonkeyBall')","WORK/'MonkeyBall-SMB2-r12'")
 if name=='build-r7-assets.py':s=s[:s.index('snd=')]
 if name=='r17-assets.py':
  s=s.replace("Path('G:/Temp/Codex-SMB2-r11/disc-usa')","WORK/'smb2-disc/files'").replace("Path('F:/Temp/Codex-SMB2-r15.1/MonkeyBall2-r15.1-private-test/MonkeyBall')","WORK/'MonkeyBall-SMB2-r13'")
  s=s.replace("(Path(__file__).parent/'component-arrays.json')","(HERE/'character_steps/component-arrays.json')")
 (work/name).write_text(s)
def run(name,args=[]):
 env=dict(WORK=work,HERE=HERE,__file__=str(work/name),__name__='conversion_step')
 previous=sys.argv;sys.argv=[name]+args
 try:exec(compile((work/name).read_text(),str(work/name),'exec'),env)
 finally:sys.argv=previous
 return env
for n in ['r4','r5','r6','r7','r9','r12','r13','r17']:
 (work/f'MonkeyBall-SMB2-{n}/viewmodel_smb2').mkdir(exist_ok=True,parents=True)
smb2_model_full.build(raw,work/'MonkeyBall-SMB2-r4/viewmodel_smb2')
run('build-r4-model.py')
run('build-r5-model.py')
shutil.copytree(work/'MonkeyBall-SMB2-r5/viewmodel_smb2',work/'MonkeyBall-SMB2-r6/viewmodel_smb2',dirs_exist_ok=True)
run('build-r7-assets.py')
run('build-r9-model.py')
shutil.copytree(work/'MonkeyBall-SMB2-r9/viewmodel_smb2',work/'MonkeyBall-SMB2-r12/viewmodel_smb2',dirs_exist_ok=True)
run('build-r13-look.py',[str(work/'MonkeyBall-SMB2-r13')])
g=run('r17-assets.py')
Image=g['Image'];Image.new('RGBA',(4,4),'white').save(work/'MonkeyBall-SMB2-r17/viewmodel_smb2/ball_colour_white.png')
base=g['read_model'](work/'MonkeyBall-SMB2-r13/viewmodel_smb2/aiai_ball.rsvm')
for char,component in [('aiai','g_aiai_lod0_skel_def2_list'),('meemee','lbl_1_data_66178'),('baby','lbl_1_data_667D0'),('gongon','lbl_1_data_66CD8')]:
 g['character'](char,component,base)
 if char!='aiai':
  path=work/f'MonkeyBall-SMB2-r17/viewmodel_smb2/{char}_ball.rsvm'
  bones,mats,parts,verts,indices,clips=g['read_model'](path)
  for name,fps,data in clips:
   if name=='APE_MOVE_JUMP':data[-1]=data[0]
  g['write_model'](path,bones,mats,parts,verts,indices,clips)
for picture in (work/'MonkeyBall-SMB2-r4/viewmodel_smb2').glob('*.png'):
 if not (work/'MonkeyBall-SMB2-r17/viewmodel_smb2'/picture.name).exists():shutil.copyfile(picture,work/'MonkeyBall-SMB2-r17/viewmodel_smb2'/picture.name)
for picture in (work/'MonkeyBall-SMB2-r9/viewmodel_smb2').glob('*.png'):
 if not (work/'MonkeyBall-SMB2-r17/viewmodel_smb2'/picture.name).exists():shutil.copyfile(picture,work/'MonkeyBall-SMB2-r17/viewmodel_smb2'/picture.name)
shutil.copytree(work/'MonkeyBall-SMB2-r17/viewmodel_smb2',output/'viewmodel_smb2',dirs_exist_ok=True)
spec=json.loads((HERE.parent/'reference-sha256.json').read_text());report={}
for f in (output/'viewmodel_smb2').iterdir():
 name='viewmodel_smb2/'+f.name
 if name in spec:report[name]=hashlib.sha256(f.read_bytes()).hexdigest()==spec[name]
(output/'character-report.json').write_text(json.dumps(report,indent=2))
