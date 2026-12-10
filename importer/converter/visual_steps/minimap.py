a=native.archive('init/m_main')
model=a.model('MMAPRING')
triangles=assets.model_triangles(model)
out=mod/'smb_assets';out.mkdir(exist_ok=True)
extent=max(float(np.linalg.norm(p[:,:2],axis=1).max()) for p,*_ in triangles)
assert extent>0
light=np.array([-.35,.6,.72],np.float32);light/=np.linalg.norm(light)
frames=[]
for i in range(64):
    angle=2*np.pi*i/64;c,s=np.cos(angle),np.sin(angle)
    rotate=np.array([[c,-s,0],[s,c,0],[0,0,1]])
    frames.append(assets.raster([(p@rotate.T,n@rotate.T,uv,ti,col) for p,n,uv,ti,col in triangles],
        lambda ti:a.texture(ti) if ti is not None else None,256,extent,light).astype(np.uint8))
for i in range(16):
    sheet=np.zeros((512,512,4),np.uint8)
    for j,img in enumerate(frames[i*4:i*4+4]):sheet[j//2*256:(j//2+1)*256,j%2*256:(j%2+1)*256]=img
    Image.fromarray(sheet).save(out/f'minimap_ring_{i}.png',optimize=True)
