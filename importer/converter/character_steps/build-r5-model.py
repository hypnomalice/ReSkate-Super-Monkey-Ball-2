"""Remove the seam and red tint; preserve original animated meshes and music."""
from pathlib import Path
import sys
import numpy as np
root=Path(__file__).parent
sys.path.insert(0,str(root/'MonkeyBall-SMB2/tools'))
from smb.ballmodel import read_rsvm, write_rsvm

folder=root/'MonkeyBall-SMB2-r5/viewmodel_smb2'
bones,mats,parts,verts,indices,clips=read_rsvm(root/'MonkeyBall-SMB2-r4/viewmodel_smb2/aiai_ball.rsvm')
print('Original materials:',[(i,m[0]) for i,m in enumerate(mats)])
clear=next(i for i,m in enumerate(mats) if m[0]=='clear near')
newparts=[];newindices=[];newverts=[];used={};matmap={};newmats=[]
for material,first,count in parts:
    if mats[material][0]=='Red seam': continue
    if mats[material][0]=='red near': material=clear
    if material not in matmap:
        matmap[material]=len(newmats)
        m=mats[material].copy()
        # Contact relief applies to the character and shell, never pickups/decal.
        if material==0 or m[0].startswith('clear '): m[7]|=8
        newmats.append(m)
    target=matmap[material];start=len(newindices)
    for old in indices[first:first+count]:
        if old not in used:
            used[old]=len(newverts)
            v=list(verts[old])
            # Match the reduced item hover while keeping its shadow on the floor.
            if mats[material][0]=='Item contact shadows': v[1]+=.04
            newverts.append(tuple(v))
        newindices.append(used[old])
    if newparts and newparts[-1][0]==target:
        m,f,n=newparts[-1];newparts[-1]=(m,f,n+count)
    else: newparts.append((target,start,count))
assert not any('red' in m[0].lower() or 'seam' in m[0].lower() for m in newmats)
assert len(newmats)<=8 and len(bones)==128 and len(clips)==52
assert all(newmats[m][7]&8==0 for m,_,_ in newparts if 'items' in newmats[m][0].lower())
write_rsvm(folder/'aiai_ball.rsvm',bones,newmats,newparts,newverts,newindices,clips)
for name in ['ball_red.png','ball_ring.png']:
    (folder/name).unlink(missing_ok=True)
for prefix in ['Banana1','Bunch1']:
    bone=next(i for i,b in enumerate(bones) if b[0]==prefix)
    p=np.array([v[:3] for v in newverts if v[12]==bone])
    print(prefix,'bounds',p.min(axis=0),p.max(axis=0))
print('Seam-free model:',len(newverts),'vertices',len(newindices)//3,'triangles',len(newmats),'materials',len(newparts),'parts')
