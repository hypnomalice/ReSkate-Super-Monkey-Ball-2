from pathlib import Path
import sys,shutil,json
HERE=Path(__file__).resolve().parent;sys.path.insert(0,str(HERE))
import lowimpact
from PIL import Image
mod=Path(sys.argv[1]);out=mod/'art';out.mkdir(exist_ok=True)
# Preserve the legacy fallback sheet layouts using the locally generated disc images.
ball=Image.new('RGBA',(512,512))
for i in range(16):
 sheet=Image.open(mod/f'smb_assets/ball_{i//9}.png')
 j=i%9;cell=sheet.crop((j%3*170,j//3*170,j%3*170+170,j//3*170+170)).resize((128,128),Image.Resampling.LANCZOS)
 ball.paste(cell,(i%4*128,i//4*128))
ball.save(out/'ball.png')
Image.open(mod/'smb_assets/banana_0.png').crop((0,0,256,256)).save(out/'banana.png')
heads=Image.open(mod/'smb_assets/heads_aiai.png')
heads.crop((0,0,256,64)).save(out/'monkey.png')
legacy=mod/'viewmodel';legacy.mkdir(exist_ok=True)
shutil.copyfile(mod/'viewmodel_smb2/aiai_ball.rsvm',legacy/'monkey.rsvm')
for f in (mod/'viewmodel_smb2').glob('*.png'):
 if not f.name.startswith(('baby','meemee','gongon')):shutil.copyfile(f,legacy/f.name)
