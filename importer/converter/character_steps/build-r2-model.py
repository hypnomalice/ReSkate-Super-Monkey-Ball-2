"""Private composite: original SMB2 AiAi, shell and 3D item meshes, plus a soft ground decal."""
from pathlib import Path
import sys, numpy as np
from PIL import Image
sys.path.insert(0,str(Path(__file__).parent/'MonkeyBall-SMB2/tools'))
from smb import gx
from smb.ballmodel import read_rsvm,write_rsvm
root=Path(__file__).parent
folder=root/'MonkeyBall-SMB2-r2/viewmodel_smb2'
src=root/'smb2-disc/files'
models=gx.read_gma((src/'init/common.gma').read_bytes())
textures=gx.read_tpl((src/'init/common.tpl').read_bytes())
bones,mats,parts,verts,indices,clips=read_rsvm(folder/'aiai.rsvm')
identity=np.array([1,0,0,0,0,1,0,0,0,0,1,0],np.float32)
original=len(bones)
def bone(name):
 bones.append((name,-1,tuple(identity)));return len(bones)-1
ball=bone('Ball');shadow=bone('Shadow')
singles=[bone('Banana'+str(i)) for i in range(1,31)]
bunches=[bone('Bunch'+str(i)) for i in range(1,13)]
assert len(bones)==128
clips=[(name,fps,np.concatenate([data,np.tile(identity,(len(data),len(bones)-original,1))],axis=1)) for name,fps,data in clips]
def material(name,picture,opacity=1,faces=0,rough=.6,spec=.2):
 mats.append([name,picture,'','',rough,spec,opacity,faces]);return len(mats)-1
def vertex(p,n,uv,j):
 n=np.asarray(n,float);n/=np.linalg.norm(n) or 1
 t=np.cross(n,[0,1,0]) if abs(n[1])<.9 else np.cross(n,[1,0,0]);t/=np.linalg.norm(t) or 1
 return (*p,*n,*t,1,*uv,j,0,0,0,255,0,0,0)
atlas=Image.new('RGBA',(512,512),(255,255,255,0));tiles={}
for key in ['OBJ_BANANA_01_LOD0','OBJ_BANANA_02_LOD0']:
 model=models[key]
 for shape in model.shapes:
  ti=model.tex[shape.tevs[0]][1] if shape.tevs else None
  entry=(ti,shape.material)
  if entry in tiles:continue
  im=Image.fromarray(textures[ti]).convert('RGBA') if ti is not None else Image.new('RGBA',(4,4),shape.material)
  # Source lighting colour is applied by the renderer; preserve the source texels here.
  im=im.resize((120,120),Image.Resampling.LANCZOS)
  index=len(tiles);x,y=index%4*128,index//4*128
  atlas.paste(im,(x+4,y+4));atlas.paste(im.resize((128,128)),(x,y));atlas.paste(im,(x+4,y+4))
  tiles[entry]=(x+4,y+4)
atlas.save(folder/'items_atlas.png')
itemmat=material('SMB2 items','items_atlas.png')
for key,slots,height in [('OBJ_BANANA_01_LOD0',singles,.48),('OBJ_BANANA_02_LOD0',bunches,.68)]:
 model=models[key];centre=np.array(model.center)
 ps=np.array([v['pos'] for s in model.shapes for _,vs,_ in s.groups for v in vs]);scale=height/np.ptp(ps[:,1])
 for j in slots:
  first=len(indices)
  for shape in model.shapes:
   ti=model.tex[shape.tevs[0]][1] if shape.tevs else None
   x,y=tiles[(ti,shape.material)]
   for _,vs,tris in shape.groups:
    base=len(verts)
    for v in vs:
     p=(np.array(v['pos'])-centre)*scale
     uv=np.array(v['uv'][0] if v['uv'] else (.5,.5));uv=(np.array([x,y])+np.mod(uv,1)*120)/512
     verts.append(vertex(p,v['nrm'],uv,j))
    for tri in tris:indices.extend(base+i for i in tri)
  parts.append((itemmat,first,len(indices)-first))
# A single alpha gradient, rather than stacked opaque-looking discs.
y,x=np.mgrid[-1:1:128j,-1:1:128j];r=np.sqrt(x*x+y*y)
im=np.zeros((128,128,4),np.uint8);im[:,:,3]=(np.clip(1-r*r,0,1)**2*255).astype(np.uint8)
Image.fromarray(im).save(folder/'shadow_soft.png')
shadowmat=material('Soft contact shadow','shadow_soft.png',.48,4,1,0)
base=len(verts);first=len(indices)
for p,uv in [((-1,0,-1),(0,0)),((1,0,-1),(1,0)),((1,0,1),(1,1)),((-1,0,1),(0,1))]:verts.append(vertex(p,[0,1,0],uv,shadow))
indices.extend(base+i for i in [0,1,2,0,2,3]);parts.append((shadowmat,first,6))
# The two source hemispheres are real meshes. Far faces precede the near faces;
# AiAi and every item have already written their depth before these translucent parts.
ball_materials={}
for colour,rgba in [('clear',(188,214,255,255)),('red',(255,120,120,255))]:
 Image.new('RGBA',(4,4),rgba).save(folder/f'ball_{colour}.png')
 for side,faces in [('far',2),('near',1)]:
  ball_materials[(colour,side)]=material(f'{colour} {side}',f'ball_{colour}.png',.12 if side=='far' else .20,faces,.12,1)
# The source edge uses a GX blend operation on a square, not cutout alpha. A narrow
# torus reproduces that seam as geometry without the square or its multiply pass.
Image.new('RGBA',(4,4),(235,28,35,255)).save(folder/'ball_ring.png')
ringmat=material('Red seam','ball_ring.png',.999,0,.24,.8)
for side in ['far','near']:
 for name,colour in [('BALL_CLEAR','clear'),('BALL_COLOR','red')]:
  shape=models[name].shapes[0];first=len(indices)
  for _,vs,tris in shape.groups:
   base=len(verts)
   for v in vs:verts.append(vertex(np.array(v['pos'])*1.10+np.array([0,.12,0]),v['nrm'],(.5,.5),ball))
   for tri in tris:indices.extend(base+i for i in tri)
  parts.append((ball_materials[(colour,side)],first,len(indices)-first))
# Seam last, around the equator of the two hemispheres.
first=len(indices);base=len(verts)
for i in range(65):
 a=i*np.pi*2/64
 for j in range(9):
  t=j*np.pi*2/8;n=np.array([np.cos(a)*np.cos(t),np.sin(a)*np.cos(t),np.sin(t)])
  p=np.array([.55*np.cos(a),.12+.55*np.sin(a),0])+n*.008
  verts.append(vertex(p,n,(.5,.5),ball))
for i in range(64):
 for j in range(8):
  a=base+i*9+j;b=a+9
  indices.extend([a,b,a+1,a+1,b,b+1])
parts.append((ringmat,first,len(indices)-first))
assert len(mats)==8 and len(parts)<=64
write_rsvm(folder/'aiai_ball.rsvm',bones,mats,parts,verts,indices,clips)
print(f'{len(bones)} bones, {len(mats)} materials, {len(parts)} parts, {len(indices)//3} triangles; shell diameter 1.10 m; item heights .48/.68 m')
