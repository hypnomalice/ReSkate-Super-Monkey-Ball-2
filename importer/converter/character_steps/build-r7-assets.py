"""Close source animation cycles, remove inset shell/rim and decode SMB2 RUN01..03."""
from pathlib import Path
import sys,re,json
import numpy as np
root=Path(__file__).parent
sys.path.insert(0,str(root/'MonkeyBall-SMB2/tools'))
from smb import gx,musyx
from smb.ballmodel import read_rsvm,write_rsvm
folder=root/'MonkeyBall-SMB2-r7/viewmodel_smb2'
bones,mats,parts,verts,indices,clips=read_rsvm(root/'MonkeyBall-SMB2-r6/viewmodel_smb2/aiai_ball.rsvm')
models=gx.read_gma((root/'smb2-disc/files/init/common.gma').read_bytes())
ball=next(i for i,b in enumerate(bones) if b[0]=='Ball')
newverts=[];newindices=[];newparts=[];used={}
for m,f,n in parts:
    if m>=4:continue
    start=len(newindices)
    for old in indices[f:f+n]:
        if old not in used:used[old]=len(newverts);newverts.append(verts[old])
        newindices.append(used[old])
    newparts.append((m,start,n))
verts,indices,parts=newverts,newindices,newparts
mats=mats[:7]
mats[4][0]='SMB2 inner shell' # the far face of the exact outer surface, not an inset sphere
mats[4][6]=.02;mats[4][7]=26 # source outer backfaces only
def shape(s,material):
    first=len(indices)
    for _,vs,tris in s.groups:
        base=len(verts)
        for v in vs:
            p=np.array(v['pos'])*1.10+np.array([0,.12,0]);n=np.array(v['nrm']);n/=np.linalg.norm(n) or 1
            t=np.cross(n,[0,1,0]) if abs(n[1])<.9 else np.cross(n,[1,0,0]);t/=np.linalg.norm(t) or 1
            uv=v['uv'][0] if v['uv'] else (.5,.5)
            verts.append((*p,*n,*t,1,*uv,ball,0,0,0,255,0,0,0))
        for tri in tris:indices.extend(base+i for i in tri)
    if parts and parts[-1][0]==material:
        m,f,n=parts[-1];parts[-1]=(m,f,n+len(indices)-first)
    else:parts.append((material,first,len(indices)-first))
outer=models['BALL_OUTSIDE']
shape(outer.shapes[0],4);shape(outer.shapes[1],4)
shape(outer.shapes[0],5);shape(outer.shapes[1],6)
radius=np.linalg.norm(np.array([v[:3] for v in verts if v[12]==ball])-[0,.12,0],axis=1)
assert np.max(abs(radius-.55))<.0002, 'No inset shell or flat inner rim remains'
report=[];closed=[]
for name,fps,data in clips:
    looping=(name in {'APE_KAMAE','APE_BATA','APE_FALL_DOWN'} or name.startswith(('APE_MOVE_','APE_SUSPEND_','APE_KORAERU_')))
    if looping:
        seam=float(np.max(np.linalg.norm((data[-1]-data[0]).reshape(len(bones),3,4)[:,:,-1],axis=1)))
        data=np.concatenate([data,data[:1]],axis=0)
        assert np.array_equal(data[-1],data[0])
        report.append({'clip':name,'originalFrames':len(data)-1,'exportedFrames':len(data),'oldTranslationSnapMetres':seam})
    closed.append((name,fps,data))
write_rsvm(folder/'aiai_ball.rsvm',bones,mats,parts,verts,indices,closed)
(folder/'smb2_ball_rim.png').unlink(missing_ok=True)
print('Shell:',len(mats),'materials',len(parts),'parts',len(indices)//3,'triangles; one radius, no internal annulus')
print('Closed',len(report),'looping animations with an explicit return to frame zero')

snd=root/'smb2-disc/files/snd/mkb'
table=musyx.sfx_table((snd/'allse.proj').read_bytes());macros=musyx.macros((snd/'allse.pool').read_bytes())
sd=musyx.sdir((snd/'allse.sdir').read_bytes());sample_data=(snd/'allse.samp').read_bytes()
audio_report=[]
for index,fx in enumerate([0xf8,0x111,0x112],1):
    ids=[i for i in musyx.samples_of(macros[table[fx]],macros) if i in sd]
    assert len(ids)==1
    sid=ids[0];sample=sd[sid];pcm=musyx.decode(sample_data,sample).astype(float)
    # These source macros restart the whole sample; their sample-directory loop is zero.
    start,length=sample['loop']
    if length:pcm=pcm[start:start+length]
    rate=sample['rate'];target=48000
    result=np.empty(round(len(pcm)*target/rate));taps=np.arange(-32,33)
    for first in range(0,len(result),8192):
        pos=np.arange(first,min(first+8192,len(result)))*len(pcm)/len(result)
        ids=np.floor(pos).astype(int)[:,None]+taps;dist=pos[:,None]-ids
        kernel=np.sinc(dist)*np.where(abs(dist)<33,.5+.5*np.cos(np.pi*dist/33),0);kernel/=kernel.sum(1)[:,None]
        result[first:first+len(pos)]=(pcm[np.mod(ids,len(pcm))]*kernel).sum(1)
    peak=float(np.max(abs(result)))
    if peak>.98:result*=.98/peak
    path=root/f'MonkeyBall-SMB2-r7/smb_assets/rolling{index}.wav'
    path.write_bytes(musyx.wav_bytes(result,target))
    audio_report.append({'layer':index,'fx':hex(fx),'sample':sid,'sourceRate':rate,'frames':len(result),'seconds':len(result)/target,'peak':float(np.max(abs(result)))})
    print(path.name, len(result)/target,'seconds; source FX',hex(fx))
(root/'r7-asset-checks.json').write_text(json.dumps({'shellRadiusRange':radius[[np.argmin(radius),np.argmax(radius)]].tolist(),'loops':report,'rolling':audio_report},indent=2),encoding='utf-8')
