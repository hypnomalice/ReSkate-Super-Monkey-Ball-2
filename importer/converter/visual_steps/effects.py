e.OUT=mod/'fx';b=e.Builder(e.OUT/'scene',0);b.bones=['StageFX']
a=e.archive('init/common')
for name in ['CRASH_STAR']+[a.ids[i] for i in range(0x46,0x4b)]:
    for s in a.model(name).shapes:s.flags|=8
for i in range(64):b.add(a,a.ids[38],0,f'FXLevitate{i}',e.IDENTITY)
for kind,count,name in [('Banana',16,'OBJ_BANANA_01_LOD0'),('Bunch',8,'OBJ_BANANA_02_LOD0')]:
    for i in range(count):b.add(a,name,0,f'FXPickup{kind}{i}',e.IDENTITY)
for i in range(48):b.add(a,'CRASH_STAR',0,f'FXStar{i}',e.IDENTITY)
for i in range(160):b.add(a,a.ids[0x46+i%5],0,f'FXPaper{i}',e.IDENTITY)
solid=len(b.mats);b.mats.append(('FXStreak',['','',''],1,96,[[0,0,0,0]]*3))
glow=len(b.mats)
model=a.model('circle_white2');picture=a.texture(model.tex[0][1]).astype(float)
alpha=picture[:,:,:3].mean(2)*picture[:,:,3]/255
Image.fromarray(np.dstack([np.full_like(alpha,255)]*3+[alpha]).clip(0,255).astype('uint8')).save(b.pictures/'fx_flash.png')
b.mats.append(('FXFlash',['fx_flash.png','',''],.99999,96,[[0,0,0,0]]*3))
def quad(label,material,colour,centred):
    first=len(b.indices);base=len(b.vertices)
    for x,y,u,v in [(-.5,0,0,1),(.5,0,1,1),(.5,1,1,0),(-.5,1,0,0)]:
        b.vertices.append((x,y-.5 if centred else y,0,0,0,1,1,0,0,1,u,v,0,0,0,0,255,0,0,0,*colour,u,v,u,v))
    b.indices.extend(base+i for i in (0,1,2,0,2,3));b.parts.append((material,first,6,label+'/0',e.IDENTITY))
for i in range(220):quad(f'FXSpark{i}',solid,(255,221,112,255),False)
for i in range(12):quad(f'FXFlash{i}',glow,(255,255,255,255),True)
b.write()
names={}
for _,_,_,name,_ in b.parts:names.setdefault(name.rsplit('/',1)[0],[]).append(name)
radius=lambda name:struct.unpack_from('>f',a.data,a.names[name]+20)[0]
text='return {banana_radius='+str(radius('OBJ_BANANA_01_LOD0'))+',bunch_radius='+str(radius('OBJ_BANANA_02_LOD0'))+',paper_radius='+str(radius('NEW_SCENT_BAG_WHOLE')-radius(a.ids[0x46]))+',parts={\n'
text+='\n'.join('['+json.dumps(key)+']={'+','.join(json.dumps(n)for n in value)+'},' for key,value in names.items())+'}}\n'
(mod/'plugin/fx_parts.lua').write_text(text)
