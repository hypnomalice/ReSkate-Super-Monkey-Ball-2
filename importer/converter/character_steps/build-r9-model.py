"""SMB2 shell: original inner/outer hemispheres, one original annular rim, source matcap."""
from pathlib import Path
import sys
import numpy as np
from PIL import Image
root=Path(__file__).parent
sys.path.insert(0,str(root/'MonkeyBall-SMB2/tools'))
from smb import gx
from smb.ballmodel import read_rsvm,write_rsvm
folder=root/'MonkeyBall-SMB2-r9/viewmodel_smb2'
bones,mats,parts,verts,indices,clips=read_rsvm(root/'MonkeyBall-SMB2-r5/viewmodel_smb2/aiai_ball.rsvm')
models=gx.read_gma((root/'smb2-disc/files/init/common.gma').read_bytes())
textures=gx.read_tpl((root/'smb2-disc/files/init/common.tpl').read_bytes())
ball=next(i for i,b in enumerate(bones) if b[0]=='Ball')
# Retain the monkey, pickups and their contact geometry, prune the old inner-only bubble.
newverts=[];newindices=[];newparts=[];used={}
for m,first,count in parts:
    if m>=4:continue
    start=len(newindices)
    for old in indices[first:first+count]:
        if old not in used:used[old]=len(newverts);newverts.append(verts[old])
        newindices.append(used[old])
    newparts.append((m,start,count))
verts,indices,parts,mats=newverts,newindices,newparts,mats[:4]
Image.fromarray(textures[models['BALL_SPECULAR'].tex[0][1]]).save(folder/'smb2_ball_reflection.png')
def material(name,picture,colour,opacity,faces,environment=False):
    Image.new('RGBA',(4,4),(*colour,255)).save(folder/picture)
    mats.append([name,picture,'','smb2_ball_reflection.png' if environment else '',.24,.65,opacity,faces])
    return len(mats)-1
inner=material('SMB2 inner shell','smb2_ball_inner.png',(162,194,255),.08,25,True)
inner_colour=material('SMB2 coloured inner shell','smb2_ball_inner_colour.png',(0,204,0),.08,25,True)
clear=material('SMB2 clear shell','smb2_ball_clear.png',(162,194,255),.48,25,True)
red=material('SMB2 coloured shell','smb2_ball_colour.png',(0,204,0),.48,25,True)
rim=material('SMB2 equator rim','smb2_ball_rim.png',(0,204,0),.22,8)
def vertex(v):
    p=np.array(v['pos'])*1.10+np.array([0,.12,0])
    n=np.array(v['nrm']);n/=np.linalg.norm(n) or 1
    t=np.cross(n,[0,1,0]) if abs(n[1])<.9 else np.cross(n,[1,0,0]);t/=np.linalg.norm(t) or 1
    uv=v['uv'][0] if v['uv'] else (.5,.5)
    return (*p,*n,*t,1,*uv,ball,0,0,0,255,0,0,0)
def shape(s,material):
    first=len(indices)
    for _,vs,tris in s.groups:
        base=len(verts);verts.extend(vertex(v) for v in vs)
        for a,b,c in tris:
            p0,p1,p2=[np.array(vs[i]['pos']) for i in (a,b,c)]
            normal=sum((np.array(vs[i]['nrm']) for i in (a,b,c)),np.zeros(3))
            if np.dot(np.cross(p1-p0,p2-p0),normal)<-1e-10:b,c=c,b
            indices.extend([base+a,base+b,base+c])
    if parts and parts[-1][0]==material:
        m,f,n=parts[-1];parts[-1]=(m,f,n+len(indices)-first)
    else:parts.append((material,first,len(indices)-first))
# Inward normals show the far inside, outward normals the near outside. Never
# duplicate a single inner mesh with opposing culls, or overlap the two rim rings.
shape(models['BALL_INSIDE'].shapes[0],inner)
shape(models['BALL_INSIDE'].shapes[1],inner_colour)
shape(models['BALL_COLOR'].shapes[1],rim)
shape(models['BALL_OUTSIDE'].shapes[0],clear)
shape(models['BALL_OUTSIDE'].shapes[1],red)
assert len(mats)==9 and len(bones)==128 and len(clips)==52
p=np.array([v[:3] for v in verts if v[12]==ball])-np.array([0,.12,0])
radius=np.linalg.norm(p,axis=1)
assert radius.max()<.5502 and radius.max()>.5498
rim_vertices=[v for m,f,n in parts if m==rim for i in indices[f:f+n] for v in [verts[i]]]
assert rim_vertices and all(abs(v[2])<1e-6 for v in rim_vertices), 'The rim is the source annulus, not a torus or square'
assert max(np.linalg.norm(np.array(v[:3])-[0,.12,0]) for v in rim_vertices)<=.5502
_,_,_,_,_,clips=read_rsvm(root/'MonkeyBall-SMB2-r7/viewmodel_smb2/aiai_ball.rsvm')
write_rsvm(folder/'aiai_ball.rsvm',bones,mats,parts,verts,indices,clips)
(folder/'ball_clear.png').unlink(missing_ok=True)
print(f'Original SMB2 shell: {len(mats)} materials, {len(parts)} parts, {len(indices)//3} triangles, radius {radius.max():.5f}; one source rim, both real shell layers, source reflection texture')
