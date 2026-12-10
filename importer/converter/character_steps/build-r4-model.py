from pathlib import Path
root=Path(__file__).parent
code=(root/'build-r2-model.py').read_text().replace("folder=root/'MonkeyBall-SMB2-r2/viewmodel_smb2'","folder=root/'MonkeyBall-SMB2-r4/viewmodel_smb2'")
code=code.replace("original=len(bones)",'''# Keep AiAi's running feet inside the shell instead of intersecting it.
scale=.90;centre=np.array([0,.12,0],np.float32)
verts=[(*((np.array(v[:3])-centre)*scale+centre),*v[3:]) for v in verts]
scaled_bones=[]
for name,parent,bind in bones:
 matrix=np.array(bind).reshape(3,4);matrix[:,3]=centre+scale*(matrix[:,3]-centre)
 scaled_bones.append((name,parent,tuple(matrix.flatten())))
bones=scaled_bones
new_clips=[]
for name,fps,data in clips:
 matrices=data.reshape(len(data),len(bones),3,4)
 matrices[:,:,:,3]=scale*matrices[:,:,:,3]+(1-scale)*(centre-np.einsum('fbij,j->fbi',matrices[:,:,:,:3],centre))
 new_clips.append((name,fps,matrices.reshape(len(data),len(bones),12)))
clips=new_clips
original=len(bones)''')
code=code.replace("np.mod(uv,1)*120","np.clip(uv,0,1)*120")
code=code.replace("for key,slots,height in [('OBJ_BANANA_01_LOD0'","itemfirst=len(indices)\nfor key,slots,height in [('OBJ_BANANA_01_LOD0'")
code=code.replace("  parts.append((itemmat,first,len(indices)-first))","parts.append((itemmat,itemfirst,len(indices)-itemfirst))")
needle="# The two source hemispheres are real meshes."
insert='''# Projected contact discs share the upright items' bones; their radial shape is
# unchanged by the items' Y spin. Batch them into one draw.
itemshadow=material('Item contact shadows','shadow_soft.png',.26,4,1,0)
first=len(indices)
for slots,height,radius in [(singles,.30,.16),(bunches,.40,.23)]:
 for j in slots:
  base=len(verts)
  for p,uv in [((-radius,-height+.012,-radius),(0,0)),((radius,-height+.012,-radius),(1,0)),((radius,-height+.012,radius),(1,1)),((-radius,-height+.012,radius),(0,1))]:verts.append(vertex(p,[0,1,0],uv,j))
  indices.extend(base+i for i in [0,1,2,0,2,3])
parts.append((itemshadow,first,len(indices)-first))
'''
code=code.replace(needle,insert+needle)
code=code.replace("  ball_materials[(colour,side)]=material", "  if colour=='red' and side=='far':\n   ball_materials[(colour,side)]=ball_materials[('clear','far')];continue\n  ball_materials[(colour,side)]=material")
code=code.replace(".12 if side=='far' else .20", ".035 if side=='far' else (.10 if colour=='clear' else .075)")
code=code.replace("'ball_ring.png',.999,0", "'ball_ring.png',1,0")
code=code.replace(".55*np.cos(a),.12+.55*np.sin(a)",".548*np.cos(a),.12+.548*np.sin(a)").replace("n*.008","n*.004")
code=code.replace("assert len(mats)==8", "parts.insert(2,parts.pop()) # Opaque seam writes depth before the transparent shell.\nassert len(mats)==8")
exec(compile(code,__file__,'exec'))
