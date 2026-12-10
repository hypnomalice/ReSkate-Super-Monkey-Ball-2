e.OUT=out
a=e.archive('bg/bg_wha2')
class WaterBuilder(e.Builder):
 def material(self,*args):return 0
b=WaterBuilder(out/'whale_water',0);b.bones=['WhaleWater']
b.mats=[('Whale water capture',['','whale_pattern.png','whale_specular.png'],.99999,0,[[0,0,0,0]]*3)]
model=a.model('WHA_WAVE_A_skin')
max_error=0
for shape in model.shapes:
 for slots,vs,tris in shape.groups:
  for v in vs:
   if not v.get('skin'):continue
   point=sum(((model.own_matrices[slot]@np.r_[sp,1])[:3]*w for slot,w,sp,sn in v['skin']),np.zeros(3))
   normal=sum((model.own_matrices[slot][:3,:3]@sn for slot,w,sp,sn in v['skin']),np.zeros(3))
   max_error=max(max_error,float(np.linalg.norm(point-v['pos'])))
   v['pos']=point;v['nrm']=normal;v['skin']=[];v['mtx']=0
assert max_error<.02,('Water bind reconstruction mismatch',max_error)
b.add(a,'WHA_WAVE_A_skin',0,'WhaleWaterSurface')
verts=np.array([v[:3] for v in b.vertices]);uv=np.array([v[10:12] for v in b.vertices])
for i,v in enumerate(b.vertices):b.vertices[i]=(*v[:20],255,255,255,255,*v[24:])
e.write_model(models/'whale_water.rsvm',b.bones,b.mats,b.parts,b.vertices,b.indices)
Image.fromarray(a.texture(63)).save(models/'whale_pattern.png');Image.fromarray(a.texture(52)).save(models/'whale_specular.png')
base=Path('F:/Temp/Codex-SMB2-r15.1/MonkeyBall2-r15.1-private-test/MonkeyBall')
ids=[]
for folder in sorted((base/'stages').iterdir()):
 if not folder.is_dir() or not (folder/'stage.json').is_file():continue
 data=json.loads((folder/'stage.json').read_text())
 if data['theme']==32:ids.append(data['id'])
centre=(verts.min(0)+verts.max(0))*.5
meta={'source':'bg/bg_wha2.gma: WHA_WAVE_A_skin','pattern':63,'specular':52,'bounds':[verts.min(0).tolist(),verts.max(0).tolist()],'centre':centre.tolist(),'uv_bounds':[uv.min(0).tolist(),uv.max(0).tolist()],'vertices':len(b.vertices),'triangles':len(b.indices)//3,'stages':ids}
(out/'whale_water.json').write_text(json.dumps(meta,indent=2));print(json.dumps(meta))
(root/'work/MonkeyBall-SMB2-r16.2/plugin/water_assets.lua').write_text('return {stages={'+','.join('['+str(n)+']=true' for n in ids)+'},centre={'+','.join(map(str,centre.tolist()))+'}}\n')
