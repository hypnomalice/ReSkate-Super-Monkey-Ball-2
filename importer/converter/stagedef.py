"""Strict reader for the user's original SMB2 stagedefs; offsets follow stage.h/stage_load.c."""
from pathlib import Path
import math,struct,sys,re
import numpy as np
from smb import gx

class Reader:
    def __init__(self,data):self.data=data
    def take(self,fmt,offset):
        assert 0<=offset and offset+struct.calcsize('>'+fmt)<=len(self.data),(fmt,hex(offset),len(self.data))
        return struct.unpack_from('>'+fmt,self.data,offset)
    def u(self,offset):return self.take('I',offset)[0]
    def f(self,offset):
        value=self.take('f',offset)[0];assert math.isfinite(value);return value
    def v(self,offset,n=3):
        value=self.take(str(n)+'f',offset);assert all(map(math.isfinite,value));return list(value)
    def rot(self,offset):return list(self.take('3h',offset))
    def text(self,offset):
        assert 0<offset<len(self.data)
        return self.data[offset:self.data.index(b'\0',offset)].decode('ascii')
    def counted(self,offset,stride,fn):
        count,at=self.take('II',offset);assert count<100000
        if not count:return []
        assert at and at+count*stride<=len(self.data),(count,hex(at),stride)
        return [fn(at+i*stride) for i in range(count)]
    def keys(self,offset):
        return self.counted(offset,20,lambda p:list(self.take('I4f',p)))
    def anim(self,offset):
        if not offset:return None
        return [self.keys(offset+i*8) for i in range(6)]
    def ref(self,offset):
        flags,n,lods=self.take('III',offset);assert 0<n<32
        return {'flags':flags,'lods':[{'name':self.text(self.u(lods+i*16+4)), 'min_size':self.f(lods+i*16+12)} for i in range(n)]}

def rotation(rot):
    x,y,z=[a*math.pi/32768 for a in rot]
    cx,sx,cy,sy,cz,sz=math.cos(x),math.sin(x),math.cos(y),math.sin(y),math.cos(z),math.sin(z)
    return np.array([[cy,0,sy],[0,1,0],[-sy,0,cy]])@np.array([[1,0,0],[0,cx,-sx],[0,sx,cx]])@np.array([[cz,-sz,0],[sz,cz,0],[0,0,1]])

def read(path):
    r=Reader(gx.lzs_decompress(Path(path).read_bytes()))
    loop=r.v(0,2);n,base=r.take('II',8);assert 0<n<=256
    sp=r.u(16);fy=r.u(20)
    stage={'id':int(Path(path).stem[-3:]),'loop':loop,'start':{'pos':r.v(sp),'rot':r.rot(sp+12)},'fallout_y':r.f(fy),'theme':r.data[0xA4],'groups':[]}
    def goal(p):return {'pos':r.v(p),'rot':r.rot(p+12),'type':r.data[p+18],'flags':r.data[p+19]}
    def banana(p):return {'pos':r.v(p),'type':r.u(p+12)}
    def prop(p):return {'pos':r.v(p),'rot':r.rot(p+12),'scale':r.v(p+20)}
    def volume(p):return {'pos':r.v(p),'scale':r.v(p+12),'rot':r.rot(p+24)}
    def button(p):return {'pos':r.v(p),'rot':r.rot(p+12),'type':r.take('h',p+18)[0],'group':r.take('h',p+20)[0]}
    def worm(p):return {'source_offset':p,'pos':r.v(p+4),'rot':r.rot(p+16),'destination_offset':r.u(p+24)}
    def instance(p):return {'ref':r.ref(r.u(p)),'pos':r.v(p+4),'rot':r.rot(p+16),'scale':r.v(p+24)}
    def sphere(p):return {'pos':r.v(p),'radius':r.f(p+12),'flags':r.take('H',p+16)[0]}
    def cylinder(p):return {'pos':r.v(p),'radius':r.f(p+12),'height':r.f(p+16),'rot':r.rot(p+20),'flags':r.take('H',p+26)[0]}
    def cone(p):return {'pos':r.v(p),'rot':r.rot(p+12),'flags':r.take('H',p+18)[0],'scale':r.v(p+20)}
    for i in range(n):
        p=base+i*0x49C
        g={'pos':r.v(p),'rot':r.rot(p+12),'flags':r.take('H',p+18)[0],'anim':r.anim(r.u(p+20)),'conveyor':r.v(p+24),
           'goals':r.counted(p+0x44,20,goal),'bumpers':r.counted(p+0x4C,32,prop),'jamabars':r.counted(p+0x54,32,prop),'bananas':r.counted(p+0x5C,16,banana),
           'cones':r.counted(p+0x64,32,cone),'spheres':r.counted(p+0x6C,20,sphere),'cylinders':r.counted(p+0x74,28,cylinder),'fallout':r.counted(p+0x7C,32,volume),
           'instances':r.counted(p+0x8C,36,instance),'models':r.counted(p+0x94,4,lambda q:r.ref(r.u(q))),
           'buttons':r.counted(p+0xA8,24,button),'anim_group':r.take('h',p+0xA4)[0],
           'collision_mask':r.data[p+0xA6],'draw_mask':r.data[p+0xA7],
           'seesaw':r.v(p+0xB8),'wormholes':r.counted(p+0xC4,28,worm),'playback':r.u(p+0xCC),'loop':r.v(p+0xD0,2)}
        if g['loop']==[0,0]:g['loop']=loop
        dims=r.take('II',p+0x3C);grid=r.u(p+0x28);tri_at=r.u(p+0x24);cells=[];maximum=-1
        assert dims[0]*dims[1]<1000000
        for j in range(dims[0]*dims[1]):
            at=r.u(grid+j*4) if grid else 0;cell=[]
            if at:
                while True:
                    index=r.take('h',at)[0];at+=2
                    if index<0:break
                    cell.append(index);maximum=max(maximum,index)
                    assert len(cell)<32768
            cells.append(cell)
        triangles=[]
        for j in range(maximum+1):
            at=tri_at+j*64
            origin=np.array(r.v(at));normal=r.v(at+12);rot=r.rot(at+24);v2=r.v(at+32,2);v3=r.v(at+40,2)
            matrix=rotation(rot)
            vertices=[origin.tolist(),(origin+matrix@np.array([*v2,0])).tolist(),(origin+matrix@np.array([*v3,0])).tolist()]
            triangles.append({'vertices':vertices,'normal':normal,'flags':r.take('H',at+30)[0],'rot':rot,'v2':v2,'v3':v3,'edge2':r.v(at+48,2),'edge3':r.v(at+56,2)})
        g['grid']={'origin':r.v(p+0x2C,2),'step':r.v(p+0x34,2),'dims':list(dims),'cells':cells};g['triangles']=triangles
        stage['groups'].append(g)
    def bg(p):
        ap=r.u(p+48);ep=r.u(p+52)
        anim={'loop':r.v(ap,2),'channels':[r.keys(ap+8+i*8) for i in range(11)]} if ap else None
        effect={'windows':r.counted(ep,20,lambda q:{'pos':r.v(q),'rot':r.rot(q+12),'id':r.data[q+18]}),
                'fires':r.counted(ep+8,16,lambda q:{'pos':r.v(q),'frame':r.data[q+12]}),
                'scroll':r.v(r.u(ep+16),2) if r.u(ep+16) else None} if ep else None
        return {'flags':r.u(p),'name':r.text(r.u(p+4)),'pos':r.v(p+12),'rot':r.rot(p+24),'scale':r.v(p+32),'opacity':1-r.f(p+44),'anim_flags':r.take('H',p+30)[0],'anim':anim,'effect':effect}
    stage['backgrounds']=r.counted(0x58,56,bg);stage['foregrounds']=r.counted(0x60,56,bg)
    stage['data']=r.data
    return stage
