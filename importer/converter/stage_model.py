"""Private, strict SMB2 stage export. Original GMA/TPL/STAGE/course data only."""
from pathlib import Path
import sys,struct,json,math,re,hashlib
import numpy as np
from PIL import Image
from stagedef import read,rotation
from smb import gx
import smb2_model
read_shape_base=gx.read_shape
def read_shape_with_specular(data,at,flags):
    shape,end=read_shape_base(data,at,flags);shape.specular=tuple(data[at+12:at+15]);return shape,end
gx.read_shape=read_shape_with_specular
DISC=None
OUT=None
IDENTITY=(1.,0,0,0,0,1.,0,0,0,0,1.,0)
VTX=struct.Struct('<3f3f4f2f4B4B4B4f')
def decode_rgba8(d,at,w,h):
    image=np.zeros((h,w,4),np.uint8)
    for by in range(0,h,4):
        for bx in range(0,w,4):
            for i in range(16):
                y,x=by+i//4,bx+i%4
                if y<h and x<w:image[y,x]=(d[at+i*2+1],d[at+32+i*2],d[at+33+i*2],d[at+i*2])
            at+=64
    return image
def decode_rgb565(d,at,w,h):
    image=np.zeros((h,w,4),np.uint8)
    for by in range(0,h,4):
        for bx in range(0,w,4):
            for i in range(16):
                value=struct.unpack_from('>H',d,at)[0];at+=2;y,x=by+i//4,bx+i%4
                if y<h and x<w:image[y,x]=(*gx._rgb565(value),255)
    return image
gx.DECODERS.update({4:decode_rgb565,6:decode_rgba8})
for intensity_format in (0,1):
    decoder=gx.DECODERS[intensity_format]
    def intensity_rgba(d,at,w,h,decode=decoder):
        image=decode(d,at,w,h);image[:,:,3]=image[:,:,0];return image
    gx.DECODERS[intensity_format]=intensity_rgba
def short(s):
    b=s.encode();assert len(b)<256;return bytes([len(b)])+b
def affine(pos=(0,0,0),rot=(0,0,0),scale=(1,1,1)):
    x,y,z=[a*math.pi/32768 for a in rot]
    cx,sx,cy,sy,cz,sz=math.cos(x),math.sin(x),math.cos(y),math.sin(y),math.cos(z),math.sin(z)
    matrix=np.array([[cz,-sz,0],[sz,cz,0],[0,0,1]])@np.array([[cy,0,sy],[0,1,0],[-sy,0,cy]])@np.array([[1,0,0],[0,cx,-sx],[0,sx,cx]])
    m=np.column_stack((matrix@np.diag(scale),pos));return tuple(m.flat)
def write_model(path,bones,mats,parts,vertices,indices):
    assert len(bones)<=128 and len(mats)<=248 and len(parts)<=4096
    with path.open('wb') as f:
        f.write(b'RSVM'+struct.pack('<7I',4,len(bones),len(mats),len(parts),len(vertices),len(indices),0))
        for name in bones:f.write(short(name)+struct.pack('<h12f',-1,*IDENTITY))
        for name,pictures,alpha,flags,layers in mats:
            f.write(short(name)+b''.join(short(p) for p in pictures)+struct.pack('<3fB',.75,.12,alpha,flags)+struct.pack('<12f',*sum(layers,[])))
        for material,first,count,name,matrix in parts:f.write(struct.pack('<3I',material,first,count)+short(name)+struct.pack('<12f',*matrix))
        for vertex in vertices:f.write(VTX.pack(*vertex))
        f.write(np.asarray(indices,dtype='<u4').tobytes())
    assert path.stat().st_size<64*1024*1024

class Archive:
    def __init__(self,stem):
        self.stem=stem;self.data=(DISC/(stem+'.gma')).read_bytes();self.cache={};self.textures=None
        d=self.data;n,self.base=struct.unpack_from('>II',d);na=8+n*8;self.names={};self.ids={}
        for i in range(n):
            mo,no=struct.unpack_from('>II',d,8+i*8)
            if mo==0xffffffff:continue
            name=d[na+no:d.index(b'\0',na+no)].decode();self.names[name]=self.base+mo;self.ids[i]=name
    def model(self,name):
        if name not in self.cache:
            at=self.names[name];flags=struct.unpack_from('>I',self.data,at+4)[0]
            if flags&24:
                # The same indexed-vertex decoder used by the original AiAi importer.
                if '__indexed' not in self.cache:self.cache['__indexed']=smb2_model.models(self.data)
                model=self.cache['__indexed'][name]
            else:
                model=gx.read_model(self.data,at)
                tev=struct.unpack_from('>H',self.data,at+24)[0]
                model.own_matrices=[]
                for k in range(self.data[at+30]):
                    m=np.eye(4);m[:3]=np.array(struct.unpack_from('>12f',self.data,at+64+tev*32+k*48)).reshape(3,4)
                    model.own_matrices.append(m)
            count=struct.unpack_from('>H',self.data,at+24)[0]
            model.layer_data=[]
            for i in range(count):
                p=at+64+i*32;flags,texture=struct.unpack_from('>IH',self.data,p)
                blend=struct.unpack_from('>I',self.data,p+16)[0]
                intensity=(self.data[p+12]/255 if flags&0x100000 else .5) if flags&1 else 1
                model.layer_data.append((flags,texture,blend,intensity))
            self.cache[name]=model
        return self.cache[name]
    def texture(self,index):
        if self.textures is None:self.textures=gx.read_tpl((DISC/(self.stem+'.tpl')).read_bytes())
        assert self.textures[index] is not None,(self.stem,index,'undecoded texture')
        return self.textures[index]

archives={}
def archive(stem):
    if stem not in archives:archives[stem]=Archive(stem)
    return archives[stem]

class Builder:
    def __init__(self,folder,group_count):
        self.folder=folder;folder.mkdir(parents=True,exist_ok=True)
        self.pictures=OUT/'models';self.pictures.mkdir(parents=True,exist_ok=True)
        self.bones=[f'StageGroup{i}' for i in range(group_count)]+['StageBackground']
        self.mats=[];self.matcache={};self.vertices=[];self.indices=[];self.parts=[];self.geometry={};self.textures=set()
    def material(self,a,m,s,opacity):
        at=a.names[m.name] if hasattr(m,'name') else None
        # Archive.model records the source layer words, including SMB2 blend modes.
        selected=[] if s.flags&128 else [m.layer_data[i] for i in s.tevs]
        specular=getattr(s,'specular',(255,255,255));specular=specular if any(specular) else (255,255,255)
        # Material colour and vertex colour are carried per vertex; repeated UVs remain repeated.
        key=(a.stem,tuple(selected),specular,s.unlit,s.double_sided,round(opacity*s.alpha/255,6))
        if key not in self.matcache:
            pictures=[];layers=[]
            for flags,texture,blend,intensity in selected:
                picture=f'{Path(a.stem).name}_{texture}.png'
                if picture not in self.textures:Image.fromarray(a.texture(texture)).save(self.pictures/picture);self.textures.add(picture)
                coords=1 if flags&1 else (2 if flags&(0x8000|0x100000) else 0)
                normalized=coords|(flags&0x3c)|(64 if flags&0x20000 else 0)|(128|((flags>>18&3)<<8) if flags&8192 else 0)
                rgb=(specular[0]<<16)|(specular[1]<<8)|specular[2]
                layers.append([normalized,blend&255,intensity if coords else 0,rgb]);pictures.append(picture)
            while len(pictures)<3:pictures.append('');layers.append([0,0,0,0])
            alpha=key[-1]
            # Keep alpha-blended shapes in the transparent pass even when their constant alpha is 255.
            if s.translucent and alpha==1:alpha=.99999
            flags=(0 if s.double_sided else 1)|(32 if s.unlit else 0)|64
            self.matcache[key]=len(self.mats);self.mats.append((f'StageMaterial{len(self.mats)}',pictures,alpha,flags,layers))
        return self.matcache[key]
    def add(self,a,name,bone,label,matrix=IDENTITY,opacity=1):
        m=a.model(name)
        for si,s in enumerate(m.shapes):
            material=self.material(a,m,s,opacity);key=(a.stem,name,si,bone,material)
            if key not in self.geometry:
                first=len(self.indices)
                for slots,vs,tris in s.groups:
                    base=len(self.vertices)
                    repaired={}
                    for vi,v in enumerate(vs):
                        normal=np.asarray(v['nrm'],float)
                        if not np.isfinite(normal).all() or np.linalg.norm(normal)<1e-10:
                            repaired[vi]=np.zeros(3)
                    if repaired:
                        # A handful of authored stage vertices contain NaN normals.
                        # Reconstruct those normals from their actual adjacent faces;
                        # positions, UVs and topology remain the source data.
                        for tri in tris:
                            p0,p1,p2=[np.asarray(vs[i]['pos'],float) for i in tri]
                            face=-np.cross(p1-p0,p2-p0)
                            for i in tri:
                                if i in repaired:repaired[i]+=face
                    for vi,v in enumerate(vs):
                        p=np.asarray(v['pos'],float);n=np.asarray(v['nrm'],float)
                        if vi in repaired:n=repaired[vi]
                        if v.get('skin'):
                            p=sum((pos*w for slot,w,pos,normal in v['skin']),np.zeros(3))
                            n=sum((normal*w for slot,w,pos,normal in v['skin']),np.zeros(3))
                        elif v['mtx']:
                            k=slots[v['mtx']-1] if v['mtx']<=len(slots) else v['mtx']-1
                            assert k<len(m.own_matrices),(a.stem,name,k)
                            own=m.own_matrices[k];p=(own@np.r_[p,1])[:3];n=own[:3,:3]@n
                        if not np.isfinite(n).all() or np.linalg.norm(n)<1e-10:n=np.array([0.,1.,0.])
                        n/=np.linalg.norm(n)
                        t=np.cross(n,[0,1,0] if abs(n[1])<.9 else [1,0,0]);t/=np.linalg.norm(t) or 1
                        uv=v['uv'][0] if v['uv'] else (.5,.5)
                        constant=s.material if s.flags&(8|128) else (255,255,255,255)
                        colour=np.rint(np.asarray(v.get('clr',(255,255,255,255)))*np.asarray(constant)/255).astype(int)
                        # Shape alpha is already a material factor, not a second colour factor.
                        colour[3]=v.get('clr',(255,255,255,255))[3]
                        extras=[v['uv'][k] if len(v['uv'])>k else uv for k in (1,2)]
                        self.vertices.append((*p,*n,*t,1,*uv,bone,0,0,0,255,0,0,0,*colour,*extras[0],*extras[1]))
                    for tri in tris:
                        # Source normals establish the face direction consistently, including strips.
                        a0,b,c=tri;p0,p1,p2=[np.asarray(vs[i]['pos']) for i in tri]
                        normal=sum((np.asarray(repaired.get(i,vs[i]['nrm'])) for i in tri),np.zeros(3))
                        if np.dot(np.cross(p1-p0,p2-p0),normal)>1e-10:b,c=c,b
                        self.indices.extend((base+a0,base+b,base+c))
                self.geometry[key]=(first,len(self.indices)-first)
            first,count=self.geometry[key]
            if count:self.parts.append((material,first,count,f'{label}/{si}',matrix))
    def write(self):write_model(self.pictures/(self.folder.name+'.rsvm'),self.bones,self.mats,self.parts,self.vertices,self.indices)
    def tape(self,bone,label,matrix):
        # The USA game deforms its ribbon from common_p, not the PAL-only
        # GOAL_TAPE_E preview model. Its actual picture is common.lz entry 1.
        ribbon=gx.read_tpl(gx.lzs_decompress((DISC/'init/common.lz').read_bytes()))[1]
        Image.fromarray(ribbon).save(self.pictures/'native_goal_tape.png')
        key=('native_goal_tape',)
        if key not in self.matcache:
            self.matcache[key]=len(self.mats)
            self.mats.append(('NativeGoalTape',['native_goal_tape.png','',''],.99999,64,[[0,0,0,0],[0,0,0,0],[0,0,0,0]]))
        material=self.matcache[key]
        for segment in range(7):
            first=len(self.indices);base=len(self.vertices)
            # The original ribbon has eight nodes, spans 1.75 m and is .25 m tall.
            # Each strip has its own transform so the source spring nodes can deform it.
            for x,y,u,v in [(0,-.125,segment/7,1),(0,.125,segment/7,0),(.25,-.125,(segment+1)/7,1),(.25,.125,(segment+1)/7,0)]:
                self.vertices.append((x,y,0,0,0,1,1,0,0,1,u,v,bone,0,0,0,255,0,0,0,255,255,255,255,u,v,u,v))
            self.indices.extend(base+i for i in (0,2,1,1,2,3))
            self.parts.append((material,first,6,f'{label}_{segment}/0',matrix))

def export(sid,themes,theme_names):
    stage=read(DISC/f'stage/STAGE{sid:03}.lz');stage.pop('data')
    stage['theme']=themes[sid];folder=OUT/f'{sid:03}';b=Builder(folder,len(stage['groups']))
    aa=[archive(f'stage/st{sid:03}'),archive('init/common')]
    if theme_names[stage['theme']]:aa.insert(1,archive('bg/'+theme_names[stage['theme']]))
    stage['null_model_references']=[]
    # stage_load.c binds an exact-name miss to NULL. Keep an explicit audit of
    # these authored helper/animation nodes; they have collision but no draw mesh.
    authored_nulls={'DAMMY_COLI': [6], 'COLI_WAT_WALL': [17, 231, 236, 239], 'WA2_FISH': [17, 231, 232, 233, 234, 235, 236, 237, 238, 239], 'PAR_HOUSE': [28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 206, 207, 208, 209, 210, 226, 227, 228, 229], 'COLI_PAR_WALL': [29], 'MOT_DUMMYCOLI_POT': [38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 241, 244, 245, 246, 248, 249, 250, 266, 268, 269], 'STAGE_SDWa': [42, 275, 280], 'MOT_CLASS1_BLOCKER': [46, 279], 'COLI_BUB_WASH': [48, 281, 282, 283, 284, 285, 286, 287, 288, 289], 'GEAR_CL_POWERUNIT00_3': [49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 271, 272, 273, 274, 275, 276, 277, 278, 279], 'ME_obj23': [52, 294], 'ME2_SDWa1': [52], 'null252': [54, 296], 'WHA_HANSHA_LIGHT_A': [59, 60, 301, 302, 309], 'MOT_DUMMY_COLI_BEAM': [215], 'MOT_DAMMY_COLI': [224], 'COLI_PARK_WALL': [226], 'path1': [241, 242, 247, 250, 266], 'path2': [241, 242, 247, 248, 250, 266], 'path3': [241, 242, 247, 248, 250, 266], 'path4': [241, 242, 247, 248, 250, 266], 'null256': [242], 'MOT_DUMMYCOLI': [242, 243, 247, 247, 267], 'POD_MAKI_A_03': [243, 246, 250], 'POD_POD_FISH_A_02': [243, 246, 250], 'cube9': [279], 'MOT_CLASS1_SDWa': [279], 'null254': [307], 'MOT_GGOOAALL': [340], 'NOCOLI': [349]}
    def resolve(name):
        for a in aa:
            if name in a.names:return a
        if sid in authored_nulls.get(name,[]):
            stage['null_model_references'].append(name);return None
        raise KeyError((sid,name,'missing original model'))
    def special(suffix,fallback,goal=False):
        # stobj.c resolves buttons/obstacles by their COMPLETE name suffix.
        # Only stage_load.c's goals use longest-prefix matching after +4.
        if not goal:
            for a in aa:
                for name in a.names:
                    if name.endswith(suffix):return a,name
            if suffix.startswith('BUTTON_'):raise KeyError((sid,suffix,'original button model missing'))
            a=archive('init/common');return a,a.ids[fallback]
        # stage_load.c compares the longest prefix AFTER the archive's four
        # character world prefix. In particular, blue goals are named GOAL_B.
        best=None;length=len(suffix)-1
        for a in aa:
            for name in a.names:
                candidate=name[4:];match=0
                for x,y in zip(suffix,candidate):
                    if x!=y:break
                    match+=1
                if match>length:best=(a,name);length=match
        if best:return best
        a=archive('init/common');return a,a.ids[fallback]
    def object_model(obj,group,kind,i,name,matrix=None):
        label=f'{kind}{group}_{i}';a=resolve(name)
        if a:b.add(a,name,group,label,matrix or affine(obj['pos'],obj.get('rot',(0,0,0)),obj.get('scale',(1,1,1))))
        obj['part']=label
    blob=bytearray()
    for gi,g in enumerate(stage['groups']):
        for i,ref in enumerate(g['models']):
            name=ref['lods'][0]['name'];a=resolve(name)
            if a:b.add(a,name,gi,f'Group{gi}Model{i}')
        for i,instance in enumerate(g['instances']):
            name=instance['ref']['lods'][0]['name'];object_model(instance,gi,'Instance',i,name)
        for i,obj in enumerate(g['bananas']):object_model(obj,gi,'Banana',i,'OBJ_BANANA_02_LOD0' if obj['type'] else 'OBJ_BANANA_01_LOD0')
        for i,obj in enumerate(g['goals']):
            suffix=['GOAL','GOAL_G','GOAL_R'][{66:0,71:1,82:2}.get(obj['type'],obj['type']%3)]
            a,name=special(suffix,0x29,goal=True);label=f'Goal{gi}_{i}'
            b.add(a,name,gi,label,affine(obj['pos'],obj['rot']));obj['part']=label
            common=archive('init/common');tape=f'{label}Tape';obj['tape_part']=tape
            native=gx.lzs_decompress((DISC/'init/common_p.lz').read_bytes())
            obj['tape_height']=struct.unpack_from('>f',native,struct.unpack_from('>I',native,16)[0]+12)[0]
            b.tape(gi,tape,affine(obj['pos'],obj['rot']))
            for suffix in ('A','B'):
                b.add(common,'NEW_SCENT_BAG_'+suffix,gi,label+'Bag'+suffix,affine(obj['pos'],obj['rot']))
            for digit in range(5):
                for value in range(10):
                    b.add(common,('S' if digit<2 else 'L')+f'_LCD_{value}',gi,f'{label}LCD{digit}_{value}',affine(obj['pos'],obj['rot']))
        for kind,suffix,fallback in [('bumpers','BUMPER_L1',0x64),('jamabars','JAMABAR',0x66)]:
            a,name=special(suffix,fallback)
            for i,obj in enumerate(g[kind]):
                label=f'{kind}{gi}_{i}';b.add(a,name,gi,label,affine(obj['pos'],obj['rot'],obj['scale']));obj['part']=label
        for i,obj in enumerate(g['buttons']):
            suffix=['BUTTON_P','BUTTON_S','BUTTON_R','BUTTON_FF','BUTTON_FR'][obj['type']]
            a,name=special(suffix,0x5C);label=f'Button{gi}_{i}'
            b.add(a,name,gi,label,affine(obj['pos'],obj['rot']));obj['part']=label
            obj['source_model']=name;obj['source_archive']=a.stem
        for i,obj in enumerate(g['wormholes']):
            for name in ['WORMHOLE','WORM_SURFACE']:
                a=resolve(name)
                if a:b.add(a,name,gi,f'Worm{gi}_{i}{name}',affine(obj['pos'],obj['rot']))
        # Collision stays binary and grid-indexed; no decimal JSON expansion or per-frame rebuild.
        g['triangle_offset']=len(blob);triangles=g.pop('triangles');g['triangle_count']=len(triangles)
        points=[]
        for t in triangles:
            p=[f for v in t['vertices'] for f in v];points+=t['vertices']
            blob.extend(struct.pack('<12fI',*p,*t['normal'],t['flags']))
        if points:g['bounds']=[np.min(points,axis=0).tolist(),np.max(points,axis=0).tolist()]
        else:g['bounds']=None
        grid=g['grid'];cells=grid.pop('cells');grid['offset']=len(blob)
        count=len(cells);offset=len(blob)+count*4
        for cell in cells:blob.extend(struct.pack('<I',offset));offset+=(len(cell)+1)*2
        for cell in cells:blob.extend(struct.pack('<'+'H'*(len(cell)+1),*cell,65535))
    for kind in ['backgrounds','foregrounds']:
        for i,obj in enumerate(stage[kind]):
            label=f'{kind}{i}';a=resolve(obj['name'])
            if a:b.add(a,obj['name'],len(stage['groups']),label,affine(obj['pos'],obj['rot'],obj['scale']),obj['opacity'])
            obj['part']=label
    stage['part_names']={}
    for _,_,_,name,_ in b.parts:stage['part_names'].setdefault(name.split('/')[0],[]).append(name)
    b.write();(folder/'collision.bin').write_bytes(blob)
    assert len(blob)<=16*1024*1024
    (folder/'stage.json').write_text(json.dumps(stage,separators=(',',':')),encoding='utf-8')
    return {'id':sid,'groups':len(stage['groups']),'materials':len(b.mats),'parts':len(b.parts),'vertices':len(b.vertices),'triangles':len(b.indices)//3,'collision_bytes':len(blob),'model_bytes':(b.pictures/(folder.name+'.rsvm')).stat().st_size}
