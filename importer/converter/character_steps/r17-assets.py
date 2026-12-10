"""Private original SMB2 characters and pause artwork; never modifies the disc/base kit."""
from pathlib import Path
import sys,struct,re,json,copy,shutil
import numpy as np
from PIL import Image,ImageDraw
ROOT=Path(__file__).resolve().parent
sys.path.insert(0,str(ROOT/'MonkeyBall-SMB2/tools'))
import smb2_model as sm
from smb import gx
SRC=Path('G:/Temp/Codex-SMB2-r11/disc-usa')
if not SRC.exists():SRC=ROOT/'smb2-disc/files'
OUT=ROOT/'MonkeyBall-SMB2-r17'
BASE=Path('F:/Temp/Codex-SMB2-r15.1/MonkeyBall2-r15.1-private-test/MonkeyBall')
ID=(1,0,0,0,0,1,0,0,0,0,1,0)
VTX=struct.Struct('<3f3f4f2f4B4B4B4f')
def short(s):b=s.encode();return bytes([len(b)])+b
class Reader:
 def __init__(self,p):self.d=p.read_bytes();self.p=4
 def take(self,fmt):v=struct.unpack_from('<'+fmt,self.d,self.p);self.p+=struct.calcsize('<'+fmt);return v
 def text(self):n=self.take('B')[0];s=self.d[self.p:self.p+n].decode();self.p+=n;return s
def read_model(p):
 r=Reader(p);ver,nb,nm,npart,nv,ni,nc=r.take('7I');assert ver==4
 bones=[(r.text(),*r.take('h'),r.take('12f')) for _ in range(nb)]
 mats=[([r.text() for _ in range(4)],r.take('3fB12f')) for _ in range(nm)]
 parts=[(*r.take('3I'),r.text(),r.take('12f')) for _ in range(npart)]
 verts=[r.take('3f3f4f2f4B4B4B4f') for _ in range(nv)];indices=list(r.take(str(ni)+'I'));clips=[]
 for _ in range(nc):
  name=r.text();fps,n=r.take('fI');a=np.frombuffer(r.d,'<f4',n*nb*12,r.p).reshape(n,nb,12).copy();r.p+=a.nbytes;clips.append((name,fps,a))
 assert r.p==len(r.d)
 return bones,mats,parts,verts,indices,clips
def write_model(p,bones,mats,parts,verts,indices,clips):
 with p.open('wb') as f:
  f.write(b'RSVM'+struct.pack('<7I',4,len(bones),len(mats),len(parts),len(verts),len(indices),len(clips)))
  for name,parent,bind in bones:f.write(short(name)+struct.pack('<h12f',parent,*bind))
  for names,values in mats:f.write(b''.join(short(n) for n in names)+struct.pack('<3fB12f',*values))
  for material,first,count,name,m in parts:f.write(struct.pack('<3I',material,first,count)+short(name)+struct.pack('<12f',*m))
  for v in verts:f.write(VTX.pack(*v))
  f.write(np.array(indices,dtype='<u4').tobytes())
  for name,fps,data in clips:f.write(short(name)+struct.pack('<fI',fps,len(data))+data.astype('<f4').tobytes())
def lua(v):
 if isinstance(v,dict):return '{'+','.join('['+lua(k)+']='+lua(a) for k,a in v.items())+'}'
 if isinstance(v,(list,tuple)):return '{'+','.join(map(lua,v))+'}'
 if v is None:return 'nil'
 if isinstance(v,str):return json.dumps(v)
 if isinstance(v,bool):return str(v).lower()
 return repr(v)
def groups(char,bank):
 d=(SRC/f'ape/{char}_{bank}.mal').read_bytes();clips,names,gs=sm.unpack(d,'I',8)[0],sm.unpack(d,'I',28)[0],sm.unpack(d,'I',36)[0];out={}
 for i in range(d[6]):
  first,count,_=sm.unpack(d,'HHI',gs+i*8);row=[]
  for j in range(first,first+count):
   p=clips+j*36;at=names+sm.unpack(d,'I',p+28)[0];name=d[at:d.index(b'\0',at)].decode();threshold,rate=sm.unpack(d,'2f',p+16);row.append(dict(name=name,threshold=threshold,rate=rate))
  out[i]=row
 return out
ARRAYS=json.loads((Path(__file__).parent/'component-arrays.json').read_text())
def entries(name):
 vals=ARRAYS[name];out=[]
 for i in range(0,len(vals),10):
  a=vals[i:i+10];mapping=None
  if a[3].startswith('PC_A32'):
   words=ARRAYS[a[3][7:-1]];packed=b''.join(struct.pack('>I',int(x,0)) for x in words);mapping=list(packed[:packed.index(255)])
  out.append(dict(tag=int(a[0],0)>>24,bone=int(a[1],0)>>16,name=re.search(r'"([^"]+)"',a[2])[1],mapping=mapping,
    rot=[struct.unpack('>f',struct.pack('>I',int(x,0)))[0] for x in a[4:7]],pos=[struct.unpack('>f',struct.pack('>I',int(x,0)))[0] for x in a[7:10]]))
 return out
def character(char,component,base):
 folder=OUT/'viewmodel_smb2';folder.mkdir(exist_ok=True)
 oldbones,oldmats,oldparts,oldverts,oldindices,oldclips=base
 native_mot=sm.motions((SRC/f'ape/{char}_main.mta').read_bytes());aliases={}
 animations=groups(char,'common')
 for bank in ('common','main'):
  original=groups('aiai',bank);selected=groups(char,bank)
  assert {i:len(v) for i,v in original.items()}=={i:len(v) for i,v in selected.items()}
  for i,row in original.items():
   for j,(a,b) in enumerate(zip(row,selected[i])):
    key=a['name']
    if key in aliases and aliases[key]!=b['name']:key+=f'_G{i}R{j}'
    aliases[key]=b['name']
    if bank=='common':animations[i][j]['name']=key
 assert all(name in aliases for name,_,_ in oldclips)
 mot={name:native_mot[native] for name,native in aliases.items()}
 if char=='aiai':
  bones,mats,parts,verts,indices,clips=copy.deepcopy(base)
 else:
  body=sm.skeleton((SRC/f'ape/{char}.skl').read_bytes());parts_def=entries(component)
  models=sm.models((SRC/f'ape/{char}_h.gma').read_bytes());tpl=gx.read_tpl((SRC/f'ape/{char}_h.tpl').read_bytes());names=[b['name'] for b in body]
  for part in parts_def:
   part['model']=next((m for n,m in models.items() if part['name'] in n),None)
   if part['model'] is None:continue # Original part lookup also permits missing optional hair.
   tag=part['tag'];part['offset']=len(names)
   if tag in (1,6,7):
    suffix={1:'_face',6:'_handl',7:'_handr'}[tag];part['skel']=sm.skeleton((SRC/f'ape/{char}{suffix}.skl').read_bytes())
    archive=sm.motions((SRC/f'ape/{char}{"_face" if tag==1 else "_hand"}.mta').read_bytes())
    neutral=next(iter(archive.values())) if tag==1 else archive.get('APE_TE_R')
    part['rest']=sm.pose(part['skel']);part['neutral']=sm.pose(part['skel'],neutral,1) if tag!=6 else part['rest']
    names.extend([str(tag)+'_'+b['name'] for b in part['skel']])
   elif tag!=0:names.append('part_'+str(len(names)))
   local=np.eye(4);local[:3,3]=part['pos'];x,y,z=part['rot'];part['local']=local@sm.rotate(2,z)@sm.rotate(1,y)@sm.rotate(0,x)
  axis=np.diag([1.,1.,-1.,1.])
  def full_pose(clip,t):
   bs=sm.pose(body,clip,t);matrices=list(bs)
   for p in parts_def:
    if p['model'] is None or p['tag']==0:continue
    root=(bs[p['bone']] if p['bone'] else np.eye(4))@p['local']
    if p['tag'] in (1,6,7):matrices.extend(root@m for m in (p['neutral'] if clip else p['rest']))
    else:matrices.append(root)
   return [axis@m for m in matrices]
  bind=full_pose(None,1)
  # GMA vertices use their authored inverse binds, which need not equal the
  # skeleton's unanimated pose (GonGon's chest differs substantially).
  rest_body=sm.pose(body)
  for p in parts_def:
   if p['model'] is None or p['mapping'] is None:continue
   root=axis@(rest_body[p['bone']] if p['bone'] else np.eye(4))@p['local']
   for slot,bone in enumerate(p['mapping']):
    target=bone if p['tag']==0 else p['offset']+bone
    bind[target]=root@p['model'].own_matrices[slot]
  inverse=[np.linalg.inv(m) for m in bind];geometry=[];materials=[];error=0.
  for p in parts_def:
   model=p['model']
   if model is None:continue
   part_error=0.
   for sh in model.shapes:
    key=('tex',model.tex[sh.tevs[0]][1]) if sh.tevs and sh.tevs[0]<len(model.tex) else ('colour',)+sh.material[:3]
    if key not in materials:materials.append(key)
    material=materials.index(key)
    for _,vertices,tris in sh.groups:
     for tri in tris:
      for vi in (tri[0],tri[2],tri[1]):
       v=vertices[vi];mapping=p['mapping'];skin=v.get('skin',[])
       if mapping is None and skin:
        point=sum(((model.own_matrices[slot]@np.r_[sp,1])[:3]*w for slot,w,sp,sn in skin),np.zeros(3));normal=sum((model.own_matrices[slot][:3,:3]@sn for slot,w,sp,sn in skin),np.zeros(3));skin=[(0,1,point,normal)]
       if not skin:skin=[(0,1,np.array(v['pos']),np.array(v['nrm']))]
       position=np.zeros(3);normal=np.zeros(3);influences=[];points=[]
       for slot,w,sp,sn in skin:
        bone=(mapping[slot] if p['tag']==0 else p['offset']+mapping[slot]) if mapping else p['offset']
        point=(bind[bone]@np.r_[sp,1])[:3];position+=point*w;normal+=bind[bone][:3,:3]@sn;influences.append((bone,w));points.append(point)
       if len(points)>1:
        value=max(np.linalg.norm(q-position) for q in points);error=max(error,value);part_error=max(part_error,value)
       assert len(influences)<=4
       geometry.append((position,sm.unit(normal),v['uv'][0] if v['uv'] else (.5,.5),influences,material))
   print(char,p['name'],'bind discrepancy',part_error,flush=True)
  assert error<.01,(char,'inconsistent source bind coordinates',error)
  assert len(materials)<=16
  atlas=Image.new('RGBA',(1024,1024));ranges=[]
  for i,key in enumerate(materials):
   pixels=tpl[key[1]] if key[0]=='tex' else np.array(Image.new('RGBA',(4,4),tuple(key[1:])+(255,)))
   uvs=np.array([g[2] for g in geometry if g[4]==i]);lo,hi=uvs.min(0),uvs.max(0);hi=np.maximum(hi,lo+.001);ranges.append((lo,hi));h,w=pixels.shape[:2]
   xx,yy=np.meshgrid(np.linspace(lo[0],hi[0],248),np.linspace(lo[1],hi[1],248));baked=pixels[(np.mod(yy,1)*h).astype(int).clip(0,h-1),(np.mod(xx,1)*w).astype(int).clip(0,w-1)]
   atlas.paste(Image.fromarray(np.pad(baked,((4,4),(4,4),(0,0)),mode='edge')),(i%4*256,i//4*256))
  atlas.save(folder/f'{char}_atlas.png')
  bones=[(n,-1,tuple(m[:3].flat)) for n,m in zip(names,bind)];mats=copy.deepcopy(oldmats);mats[0][0][1]=f'{char}_atlas.png';parts=[];verts=[];indices=[]
  for point,normal,uv,weights,mat in geometry:
   lo,hi=ranges[mat];uv=(np.array(uv)-lo)/(hi-lo);uv=(np.array([mat%4*256+4,mat//4*256+4])+uv*248)/1024
   tangent=sm.unit(np.cross(normal,[0,1,0] if abs(normal[1])<.9 else [1,0,0]));ws=[round(w*255) for _,w in weights];ws[0]+=255-sum(ws);js=[j for j,_ in weights]
   verts.append((*point,*normal,*tangent,1,*uv,*(js+[0]*(4-len(js))),*(ws+[0]*(4-len(ws))),255,255,255,255,0,0,0,0))
  indices=list(range(len(verts)));parts.append((0,0,len(indices),'',ID));offset=len(bones)-84;bones.extend(oldbones[84:])
  used={}
  for material,first,count,name,matrix in oldparts:
   if material==0:continue
   start=len(indices)
   for old in oldindices[first:first+count]:
    if old not in used:
     v=list(oldverts[old]);v[12:16]=[j+offset if w else 0 for j,w in zip(v[12:16],v[16:20])];used[old]=len(verts);verts.append(v)
    indices.append(used[old])
   parts.append((material,start,count,name,matrix))
  clips=[]
  for name,motion in mot.items():
   data=np.tile(np.array(ID,dtype='<f4'),(motion[0],len(bones),1))
   for frame in range(1,motion[0]+1):data[frame-1,:len(bind)]=np.array([(m@inverse[i])[:3].ravel() for i,m in enumerate(full_pose(motion,frame))])
   # RSVM duration is (frames-1)/fps. Preserve the full source duration and
   # close cyclic motion at the first pose, matching the established AiAi fix.
   loops={row['name'] for group in (1,2,4,5,6,9) for row in animations[group]}
   loops.update(key for key in mot if key.endswith('_FLY') or key=='APE_SUNERU')
   data=np.concatenate((data,data[:1] if name in loops else data[-1:]),axis=0)
   assert np.isfinite(data).all();clips.append((name,60,data))
  print(char,'bind discrepancy',error,'bones',len(bones),'triangles',len(indices)//3,flush=True)
 for names,_ in mats:
  for i in range(1,4):
   if names[i] and not (folder/names[i]).exists() and (BASE/'viewmodel_smb2'/names[i]).exists():shutil.copy2(BASE/'viewmodel_smb2'/names[i],folder/names[i])
  if names[0] in ('SMB2 coloured shell','SMB2 coloured inner shell','SMB2 equator rim'):names[1]='ball_colour_white.png'
 write_model(folder/f'{char}_ball.rsvm',bones,mats,parts,verts,indices,clips)
 animations['lengths']={n:clip[0] for n,clip in mot.items()};special=groups('aiai','main')[2]
 assert all(row['name'] in mot for i,group in animations.items() if isinstance(i,int) for row in group),(char,'missing clip')
 return dict(model=f'viewmodel_smb2/{char}_ball.rsvm',animations=animations,special=dict(zip(['wait','yes','no'],[r['name'] for r in special])),bones=len(bones),clips=len(clips),source_clips=aliases)
