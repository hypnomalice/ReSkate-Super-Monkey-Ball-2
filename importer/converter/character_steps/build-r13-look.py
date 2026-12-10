from pathlib import Path
import struct,sys,re,json,math
root=Path(__file__).parent;sys.path.insert(0,str(root/'MonkeyBall-SMB2/tools'))
from smb.ballmodel import read_rsvm,VERTEX
out=Path(sys.argv[1]);old=Path('F:/Temp/Codex-SMB2-r12/MonkeyBall2-r12-private-test/MonkeyBall')
bones,mats,parts,verts,indices,clips=read_rsvm(old/'viewmodel_smb2/aiai_ball.rsvm')
assert mats[0][0]=='aiai',mats[0]
mats[0][-1]|=128
short=lambda s:bytes([len(s.encode())])+s.encode()
identity=(1,0,0,0,0,1,0,0,0,0,1,0)
with (out/'viewmodel_smb2/aiai_ball.rsvm').open('wb') as f:
 f.write(b'RSVM'+struct.pack('<7I',4,len(bones),len(mats),len(parts),len(verts),len(indices),len(clips)))
 for name,parent,bind in bones:f.write(short(name)+struct.pack('<h12f',parent,*bind))
 for name,albedo,normal,surface,rough,spec,opacity,flags in mats:
  f.write(short(name)+short(albedo)+short(normal)+short(surface)+struct.pack('<3fB12f',rough,spec,opacity,flags,*([0.]*12)))
 for part in parts:f.write(struct.pack('<3I',*part)+short('')+struct.pack('<12f',*identity))
 for v in verts:f.write(VERTEX.pack(*v)+bytes([255]*4)+struct.pack('<4f',0,0,0,0))
 f.write(struct.pack('<'+str(len(indices))+'I',*indices))
 for name,fps,data in clips:f.write(short(name)+struct.pack('<fI',fps,len(data))+data.astype('<f4').tobytes())
