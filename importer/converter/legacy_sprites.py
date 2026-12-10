"""Build private SMB2 city-mode sprites, HUD and sounds from the user's disc.
Reuses the generic GMA/TPL rasterizer and MusyX decoder; asset IDs are SMB2's.
"""
import json,sys,struct,re,copy
from pathlib import Path
import numpy as np
from PIL import Image
from smb import gx,assets
from smb2_model import motions,unpack

def animation_tables(src,plugin):
    d=(src/'ape/aiai_common.mal').read_bytes()
    clips=unpack(d,'I',8)[0];groups=unpack(d,'I',36)[0];names=unpack(d,'I',28)[0]
    out=['-- Generated from the user\'s SMB2 aiai_common.mal.','return {']
    for i in range(d[6]):
        first,count,_=unpack(d,'HHI',groups+i*8); rows=[]
        for j in range(first,first+count):
            at=clips+j*36; off=unpack(d,'I',at+28)[0]
            name=d[names+off:d.index(b'\0',names+off)].decode()
            threshold,rate=unpack(d,'2f',at+16)
            rows.append('{name='+json.dumps(name)+', threshold='+str(threshold)+', rate='+str(rate)+'}')
        out.append('['+str(i)+']={'+','.join(rows)+'},')
    lengths=motions((src/'ape/aiai_main.mta').read_bytes())
    out.append('lengths={'+','.join(name+'='+str(clip[0]) for name,clip in lengths.items())+'},')
    out.append('}')
    (plugin/'plugin/smb2_animations.lua').write_text('\n'.join(out))

def goal_pictures(d,models,tpl,out):
    model=copy.copy(models['GOAL']);model.shapes=[s for s in model.shapes if not s.translucent]
    base=assets.model_triangles(model)
    centre=np.array([0,2.8,0],np.float32)
    base=[(p-centre,n,uv,ti,c) for p,n,uv,ti,c in base]
    reach=max(float(np.linalg.norm(p,axis=1).max()) for p,*_ in base)*1.02
    frames=[];light=np.array([-.35,.6,.72],np.float32);light/=np.linalg.norm(light)
    for i in range(16):
        a=2*np.pi*i/16;c,s=np.cos(a),np.sin(a);r=np.array([[c,0,s],[0,1,0],[-s,0,c]])
        frames.append(assets.raster([(p@r.T,n@r.T,uv,ti,col) for p,n,uv,ti,col in base],lambda ti:tpl[ti] if ti is not None else None,256,reach,light))
    for i in range(4):
        sheet=np.zeros((512,512,4),np.uint8)
        for j,img in enumerate(frames[4*i:4*i+4]):sheet[j//2*256:(j//2+1)*256,j%2*256:(j%2+1)*256]=img
        Image.fromarray(sheet).save(out/f'goal_{i}.png')
    return f'goal = {{spins=16,cell=256,per_row=2,per_sheet=4,size={reach*2},height=2.8,opening=1.0}},'

