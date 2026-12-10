from pathlib import Path
import os,sys,json,copy,hashlib
for n in ('OPENBLAS_NUM_THREADS','OMP_NUM_THREADS'):os.environ[n]='1'
HERE=Path(__file__).resolve().parent;sys.path.insert(0,str(HERE))
import lowimpact
import numpy as np
from PIL import Image
from smb import gx,assets
from legacy_sprites import goal_pictures
from disc import Disc
source,mod=map(Path,sys.argv[1:]);raw=mod/'disc';out=mod/'smb_assets'
d=(raw/'init/common.gma').read_bytes();models=gx.read_gma(d);tpl=gx.read_tpl((raw/'init/common.tpl').read_bytes())
shell=copy.deepcopy(models['BALL_COLOR']);shell.shapes[0].material=(255,0,0,255)
edge=copy.deepcopy(models['BALL_EDGE']);edge.shapes[0].material=(255,0,0,255)
models.update(CLEAR_HEMI_OUTSIDE=models['BALL_CLEAR'],CLEAR_HEMI_INSIDE=models['BALL_INSIDE'],GRE_HEMI_OUTSIDE=shell,SPHERE_EDGE_05_GRE=edge)
assets.ball_pictures(models,str(out))
shine=[None]*27;shine[26]=tpl[models['BALL_SPECULAR'].tex[0][1]];assets.shine_picture(shine,str(out))
assets.banana_pictures(d,models,tpl,str(out));assets.effect_pictures(d,models,tpl,str(out));goal_pictures(d,models,tpl,out)
print('Legacy disc sprites converted',flush=True)
