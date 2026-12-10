"""Private SMB2 AiAi converter. Reads the user's extracted GM2E8P files.

Format/pose references: smb2-decomp skeleton.c, ape.c, ape_data.inc and
smb2-pc avdisp_shim.c. Facial and finger event tracks are not yet reproduced;
their neutral poses are attached to the animated body skeleton.
"""
import math
import struct
import sys
from pathlib import Path
import numpy as np
from PIL import Image
from smb import gx

def unpack(d,fmt,p): return struct.unpack_from('>'+fmt,d,p)
def unit(v): return v/(np.linalg.norm(v) or 1)
def quat(q):
    x,y,z,w=q
    m=np.eye(4)
    m[:3,:3]=[[1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w)],
              [2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w)],
              [2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)]]
    return m
def rotate(axis,degrees):
    # The game truncates its degree-to-s16 rotation temporary.
    a=int(float(degrees)*182.04445)*math.pi/32768
    c,s=math.cos(a),math.sin(a)
    m=np.eye(4)
    i,j=((1,2),(2,0),(0,1))[axis]
    m[i,i]=m[j,j]=c; m[i,j]=-s; m[j,i]=s
    return m
def skeleton(d):
    p=4; bones=[]
    for _ in range(unpack(d,'H',0)[0]):
        parent,flags=unpack(d,'HH',p)
        q1,q2=unpack(d,'4f',p+4),unpack(d,'4f',p+20)
        pos=np.array(unpack(d,'3f',p+36))
        end=d.index(b'\0',p+48)
        bones.append(dict(parent=parent,flags=flags,a=quat(q1),b=quat(q2),pos=pos,name=d[p+48:end].decode()))
        p=(end+4)//4*4
    return bones
def motions(d):
    count,names=unpack(d,'II',0)
    labels=d[names:].split(b'\0'); out={}
    for i in range(count):
        p=unpack(d,'I',8+i*4)[0]
        length,n=unpack(d,'HH',p); p+=4; tracks=[]
        for _ in range(n):
            flags=unpack(d,'H',p)[0]; p+=4; channels=[]
            for c in range(9):
                keys=[]
                if flags&(1<<c):
                    k=unpack(d,'H',p)[0]; p+=4
                    for _ in range(k): keys.append(unpack(d,'HHfff',p)); p+=16
                channels.append(keys)
            tracks.append(channels)
        out[labels[i].decode()]=(length,tracks)
    return out
def sample(keys,t,default):
    if not keys:return default
    if t<=keys[0][1]:return keys[0][2]
    if t>=keys[-1][1]:return keys[-1][2]
    i=next(i for i in range(len(keys)-1) if t<keys[i+1][1])
    a,b=keys[i:i+2]; dur=b[1]-a[1]; f=(t-a[1])/dur
    if a[0]&3==1:return a[2]+f*(b[2]-a[2])
    if a[0]&3:return a[2]
    f2,f3=f*f,f*f*f
    return a[2]*(1+2*f3-3*f2)+b[2]*(-2*f3+3*f2)+0.033333335*dur*(a[4]*(f+f3-2*f2)+b[3]*(f3-f2))
def pose(bones,motion=None,t=1):
    matrices=[]; scales=[]; local_positions=[]
    for i,b in enumerate(bones):
        parent=b['parent']; m=np.eye(4) if parent==65535 else matrices[parent].copy()
        ch=motion[1][i] if motion and i<len(motion[1]) else [[] for _ in range(9)]
        pos=b['pos'].copy()
        if b['flags']&1:pos=(m@np.r_[pos,1])[:3]
        pos=np.array([sample(ch[6+j],t,pos[j]) for j in range(3)])
        if not b['flags']&1:pos=(m@np.r_[pos,1])[:3]
        m[:3,3]=pos
        m=m@b['a']
        if any(ch[3:6]):
            rot=[sample(ch[3+j],t,0) for j in range(3)]
            m=m@rotate(2,rot[2])@rotate(1,rot[1])@rotate(0,rot[0])
        else:m=m@b['b']
        scale=np.array([sample(ch[j],t,1) for j in range(3)],dtype=float)
        if parent!=65535:scale*=scales[parent]
        matrices.append(m); scales.append(scale)
        local_positions.append(pos.copy() if parent==65535 else matrices[parent][:3,:3].T@(pos-matrices[parent][:3,3]))
        if b['flags']&1:
            # skeleton.c fn_1_10D7F8: solve the two-segment limb toward its animated end.
            chain=[]; p=parent
            while not bones[p]['flags']&2:
                if len(chain)==2 or bones[p]['parent']==65535:break
                chain.append(p); p=bones[p]['parent']
            if not chain or (len(chain)==1 and np.linalg.norm(bones[chain[0]]['pos'])>1.1920929e-7):chain.append(p)
            base=matrices[p].copy(); direction=m[:3,3]-base[:3,3]
            dist=np.linalg.norm(direction); direction=unit(direction)
            side=unit(np.cross(base[:3,2],direction)); axis=np.cross(direction,side)
            base[:3,:3]=np.array([direction,side,axis]).T
            if len(chain)>1:
                length=np.linalg.norm(bones[chain[0]]['pos']); endlen=np.linalg.norm(b['pos'])
                along=(length*length-endlen*endlen+dist*dist)/(2*dist) if dist>1e-10 else length
                y=math.sqrt(max(0,length*length-along*along)) if length>along else 0
                along=min(along,length)
                if not bones[chain[0]]['flags']&8:y=-y
                delta=base[:3,:3]@np.array([along,y,0]); joint=matrices[chain[1]][:3,3]+delta
                first=unit(delta); side=unit(np.cross(axis,first)); third=np.cross(first,side)
                base[:3,:3]=np.array([first,side,third]).T; matrices[chain[1]]=base.copy()
                second=unit(m[:3,3]-joint); side=unit(np.cross(third,second)); third=np.cross(second,side)
                base[:3,:3]=np.array([second,side,third]).T; base[:3,3]=joint; matrices[chain[0]]=base.copy()
            else:matrices[chain[0]]=base.copy()
            base[:3,3]+=base[:3,0]*np.linalg.norm(b['pos'])
            if b['flags']&4:base[:3,:3]=np.eye(3)
            matrices[i]=base
    # skeleton.c g_smth_with_quat_slerp's unblended final pass reconstructs limb
    # positions along their solved X axis, then applies accumulated scale.
    result=[]
    for i,b in enumerate(bones):
        m=matrices[i].copy(); parent=b['parent']
        if i:
            p=np.array([np.linalg.norm(b['pos']),0,0]) if b['flags']&0x11 else local_positions[i]
            parent_matrix=np.eye(4) if parent==65535 else result[parent]
            m[:3,3]=(parent_matrix@np.r_[p,1])[:3]
        m[:3,:3]*=scales[i]
        result.append(m)
    return result

def models(d):
    n,base=unpack(d,'II',0); names=8+n*8; result={}
    for i in range(n):
        mo,no=unpack(d,'II',8+i*8)
        if mo==0xffffffff:continue
        name=d[names+no:d.index(b'\0',names+no)].decode(); at=base+mo
        flags=unpack(d,'I',at+4)[0]
        if not flags&24:result[name]=gx.read_model(d,at); continue
        m=gx.Model(); m.flags=flags
        tev,opaque,trans=unpack(d,'HHH',at+24)
        m.tex=[unpack(d,'IH',at+64+k*32) for k in range(tev)]
        m.own_matrices=[]
        for k in range(d[at+30]):
            matrix=np.eye(4);matrix[:3]=np.array(unpack(d,'12f',at+64+tev*32+k*48)).reshape(3,4)
            m.own_matrices.append(matrix)
        ph=at+unpack(d,'I',at+32)[0]
        count,skin,vertices,stream=unpack(d,'4I',ph)
        src=ph+skin; vertex_records=[]
        assert not flags&1,'Compressed skinned model requires a separate path'
        for j in range(count):
            v=ph+vertices+j*64
            rec=dict(pos=unpack(d,'3f',v),nrm=unpack(d,'3f',v+12),uv=[unpack(d,'2f',v+24)],mtx=0,skin=[])
            for _ in range(d[v+52]):
                rec['skin'].append((unpack(d,'H',src+24)[0],unpack(d,'f',src+28)[0],np.array(unpack(d,'3f',src)),np.array(unpack(d,'3f',src+12))))
                src+=32
            vertex_records.append(rec)
        p=ph+stream; m.shapes=[]
        for j in range(opaque+trans):
            atsh=ph+32+j*96; s=gx.Shape()
            s.flags=unpack(d,'I',atsh)[0]; s.material=tuple(d[atsh+4:atsh+8]); s.alpha=d[atsh+17]
            s.tevs=[v for v in unpack(d,'3H',atsh+22) if v!=65535][:max(1,d[atsh+18])]
            s.double_sided=bool(s.flags&2); s.unlit=bool(s.flags&1); s.translucent=j>=opaque
            tris=[]
            for k,size in enumerate(unpack(d,'II',atsh+40)):
                if not d[atsh+19]&(1<<k):continue
                end=p+size*4
                while p<end:
                    c=unpack(d,'I',p)[0]; p+=4
                    assert 0<c<65536
                    indices=[unpack(d,'I',p+4*a)[0]//64 for a in range(c)]; p+=4*c
                    for a in range(c-2):tris.append((indices[a],indices[a+1],indices[a+2]) if a%2==0 else (indices[a+1],indices[a],indices[a+2]))
                assert p==end
            s.groups=[([],vertex_records,tris)];m.shapes.append(s)
        result[name]=m
    return result

def build(src,out):
    src,out=Path(src),Path(out);out.mkdir(parents=True,exist_ok=True)
    read=lambda name:(src/name).read_bytes()
    body=skeleton(read('ape/aiai.skl')); face=skeleton(read('ape/aiai_face.skl'))
    left=skeleton(read('ape/aiai_handl.skl'));right=skeleton(read('ape/aiai_handr.skl'))
    mot=motions(read('ape/aiai_main.mta')); fm=motions(read('ape/aiai_face.mta')); hm=motions(read('ape/aiai_hand.mta'))
    mot={name:mot[name] for name in ('APE_KAMAE','APE_MOVE_B','APE_WIN_02_MB2')}
    face_rest=pose(face)
    hand_rest=pose(right)
    # Left-hand skeleton is already mirrored on disc; use its own neutral basis.
    left_rest=pose(left)
    face_neutral=pose(face,next(iter(fm.values())),1)
    right_neutral=pose(right,hm['APE_TE_R'],1)
    gma=models(read('ape/aiai_h.gma'));tpl=gx.read_tpl(read('ape/aiai_h.tpl'))
    body_map=[1,5,6,9,10,13,15,16,18,19,20,21,23,24]
    face_map=list(range(16))+[17,18,19,21,22,23]
    parts=[('AIAI_BODY_SKL',0,body_map,'body'),('AIAI_FACE_SKL',3,face_map,'face'),
           ('AIAI_HANDL_SKL',8,list(range(16)),'left'),('AIAI_HANDR_SKL',12,list(range(16)),'right'),
           ('AIAI_HAIR_SKL',3,None,'rigid'),('AIAI_EYE',3,None,'rigid'),
           ('AIAI_EARL',3,None,'earl'),('AIAI_EARR',3,None,'earr')]
    names=[b['name'] for b in body]+['face_'+b['name'] for b in face]+['left_'+b['name'] for b in left]+['right_'+b['name'] for b in right]+['head','earl','earr']
    offsets={'body':0,'face':25,'left':49,'right':65,'rigid':81,'earl':82,'earr':83}
    # SMB2's neutral monkey faces -Z; ReSkate's model front is +Z.
    view=np.diag([1.,1.,-1.,1.])
    def full_pose(clip,t):
        bs=pose(body,clip,t)
        fs=face_neutral if clip else face_rest
        hs=right_neutral if clip else hand_rest
        mats=bs+[bs[3]@v for v in fs]+[bs[8]@v for v in left_rest]+[bs[12]@v for v in hs]+[bs[3].copy() for _ in range(3)]
        for i,sign in [(82,1),(83,-1)]:
            translate=np.eye(4);translate[:3,3]=[-.03,.12*sign,.1];mats[i]=mats[i]@translate
        return [view@m for m in mats]
    bind=full_pose(None,1); inv=[np.linalg.inv(m) for m in bind]
    materials=[];geometry=[];error=0
    for name,attach,mapping,kind in parts:
        model=gma[name]
        shapes=model.shapes
        part_error=0
        for sh in shapes:
            key=('tex',model.tex[sh.tevs[0]][1]) if sh.tevs and sh.tevs[0]<len(model.tex) else ('color',)+sh.material[:3]
            if key not in materials:materials.append(key)
            mat=materials.index(key)
            for _,vertices,tris in sh.groups:
                for tri in tris:
                    for vi in (tri[0],tri[2],tri[1]):
                        v=vertices[vi]; influences=[];pos=np.zeros(3);normal=np.zeros(3);positions=[]
                        if not mapping and v.get('skin'):
                            # draw_poly(model,NULL) uses this model's embedded matrices (hair).
                            p,n=np.zeros(3),np.zeros(3)
                            for slot,w,sp,sn in v['skin']:
                                local=model.own_matrices[slot]
                                p+=(local@np.r_[sp,1])[:3]*w;n+=local[:3,:3]@sn
                            v=dict(v,pos=p,nrm=unit(n),skin=[])
                        for slot,w,p,n in v.get('skin',[]) or [(0,1,np.array(v['pos']),np.array(v['nrm']))]:
                            bone=offsets[kind]+mapping[slot] if mapping else offsets[kind]
                            q=(bind[bone]@np.r_[p,1])[:3]
                            influences.append((bone,w));pos+=q*w;normal+=bind[bone][:3,:3]@n;positions.append(q)
                        if len(positions)>1:
                            delta=max(np.linalg.norm(q-pos) for q in positions)
                            error=max(error,delta);part_error=max(part_error,delta)
                        assert len(influences)<=4
                        geometry.append((pos,unit(normal),v['uv'][0] if v['uv'] else (.5,.5),influences,mat))
        print(name,'bind discrepancy',part_error,flush=True)
    print('bind consistency max metres:',error)
    assert np.isfinite(np.array([g[0] for g in geometry])).all()
    assert error<.05,'Skin bind positions disagree; do not ship this conversion'
    # One 512-pixel atlas preserves the runtime material limits.
    assert len(materials)<=16
    atlas=Image.new('RGBA',(512,512));cells=[]
    uv_ranges=[]
    for i,key in enumerate(materials):
        image=Image.fromarray(tpl[key[1]].astype(np.uint8)) if key[0]=='tex' else Image.new('RGBA',(4,4),tuple(key[1:])+ (255,))
        uvs=np.array([g[2] for g in geometry if g[4]==i])
        lo,hi=uvs.min(axis=0),uvs.max(axis=0)
        hi=np.maximum(hi,lo+.001)
        uv_ranges.append((lo,hi))
        # Bake texture repeat within the material's own cell. Eye UVs cross zero;
        # wrapping the whole atlas would sample a neighbouring material.
        pixels=np.array(image);h,w=pixels.shape[:2]
        xx,yy=np.meshgrid(np.linspace(lo[0],hi[0],240),np.linspace(lo[1],hi[1],240))
        baked=pixels[(np.mod(yy,1)*h).astype(int).clip(0,h-1),(np.mod(xx,1)*w).astype(int).clip(0,w-1)]
        image=Image.fromarray(baked).resize((120,120),Image.Resampling.LANCZOS)
        a=np.pad(np.asarray(image),((4,4),(4,4),(0,0)),mode='edge')
        atlas.paste(Image.fromarray(a),(i%4*128,i//4*128))
    atlas.save(out/'aiai_atlas.png')
    short=lambda s:bytes([len(s.encode())])+s.encode()
    triangles=len(geometry)//3
    with (out/'aiai.rsvm').open('wb') as f:
        f.write(b'RSVM'+struct.pack('<7I',1,len(names),1,1,len(geometry),len(geometry),len(mot)))
        for i,name in enumerate(names):f.write(short(name)+struct.pack('<h12f',-1,*bind[i][:3].ravel()))
        f.write(short('aiai')+short('aiai_atlas.png')+short('')+short('')+struct.pack('<2f',.6,.2))
        f.write(struct.pack('<3I',0,0,len(geometry)))
        for p,n,uv,influences,mat in geometry:
            lo,hi=uv_ranges[mat];uv=(np.array(uv)-lo)/(hi-lo)
            u=(mat%4*128+4+uv[0]*120)/512;v=(mat//4*128+4+uv[1]*120)/512
            tangent=unit(np.cross(n,[0,1,0] if abs(n[1])<.9 else [1,0,0]))
            weights=[int(round(w*255)) for _,w in influences];weights[0]+=255-sum(weights)
            bones=[b for b,_ in influences]
            f.write(struct.pack('<3f3f4f2f',*p,*n,*tangent,1,u,v)+bytes(bones+[0]*(4-len(bones))+weights+[0]*(4-len(weights))))
        f.write(struct.pack('<'+str(len(geometry))+'I',*range(len(geometry))))
        for name,clip in mot.items():
            length=clip[0]; f.write(short(name)+struct.pack('<fI',60,length))
            for t in range(1,length+1):
                frames=full_pose(clip,t)
                skin=np.array([(m@inv[i])[:3] for i,m in enumerate(frames)],dtype='<f4')
                assert np.isfinite(skin).all()
                f.write(skin.tobytes())
            print(name,length)
    print('SMB2 AiAi:',len(names),'bones',triangles,'triangles',len(mot),'clips')
    return geometry,bind
