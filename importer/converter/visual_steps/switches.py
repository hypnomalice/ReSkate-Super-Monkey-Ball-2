def packword(s):
 b=s.encode();return bytes([len(b)])+b
def linear(c):
 s=c/255;return round(255*(s/12.92 if s<=.04045 else ((s+.055)/1.055)**2.4))
def gamma(c):
 return round(255*(12.92*c if c<.0031308 else 1.055*c**(1/2.4)-.055))
tex='switch_glow_r20.png'
im=Image.new('RGB',(256,1));im.putdata([(i,round(.8*i),round(.8*i)) for i in range(256)]);im.save(out/tex)
for definition in sorted((mod/'stages').glob('*/stage.json')):
 stage=json.loads(definition.read_text())
 buttons={o['part']:o for g in stage['groups'] for o in g['buttons']}
 if not buttons:continue
 file=mod/'stages/models'/(definition.parent.name+'.rsvm')
 blob=file.read_bytes();version,nb,nm,np,nv,ni,nc=struct.unpack_from('<7I',blob,4);assert version==4 and not nc
 pos=32
 def word():
  global pos
  n=blob[pos];v=blob[pos+1:pos+1+n].decode();pos+=n+1;return v
 for _ in range(nb):word();pos+=50
 bones=blob[32:pos];mats=[]
 for _ in range(nm):
  names=[word() for _ in range(4)];mats.append((names,blob[pos:pos+61]));pos+=61
 parts=[]
 for _ in range(np):
  mat,start,n=struct.unpack_from('<III',blob,pos);pos+=12
  name=word();parts.append([mat,start,n,name,blob[pos:pos+48]]);pos+=48
 vertices=bytearray(blob[pos:pos+nv*76]);indices=blob[pos+nv*76:];assert len(indices)==ni*4
 changed={};outside=set();copies={}
 bases={}
 for gi,g in enumerate(stage['groups']):
  for mi,ref in enumerate(g['models']):
   if ref['lods'] and ref['lods'][0]['name']=='BUTTON_BASE':
    bases[f'Group{gi}Model{mi}']={'source_archive':f'stage/st{definition.parent.name}','source_model':'BUTTON_BASE'}
 for part in parts:
  mat,start,n,name,_=part;label,_,shape=name.rpartition('/')
  ids=set(struct.unpack_from(f'<{n}I',indices,start*4))
  obj=buttons.get(label) or bases.get(label)
  if not obj:outside.update(ids);continue
  arc=native.archive(obj['source_archive'])
  if obj['source_model'] not in arc.names:continue
  col=bytes(map(linear,arc.model(obj['source_model']).shapes[int(shape)].material[:3]))
  if label in buttons:
   if mat not in copies:
    words,settings=mats[mat];assert not words[3],(file,name,words)
    words=words.copy();words[0]='ButtonGlow'+str(mat);words[3]=tex
    st=bytearray(settings);struct.pack_into('<4f',st,45,64,1,0,0)
    copies[mat]=len(mats);mats.append((words,st))
   part[0]=copies[mat]
  for i in ids:
   v=(col,label in buttons)
   assert i not in changed or changed[i]==v
   changed[i]=v
 assert not outside.intersection(changed)
 for i,(col,highlight) in changed.items():
  pos=i*76;vertices[pos+56:pos+59]=col
  if highlight:struct.pack_into('<2f',vertices,pos+68,.5/256,.5)
 assert len(mats)<249
 with (out/file.name).open('wb') as f:
  f.write(b'RSVM'+struct.pack('<7I',version,nb,len(mats),np,nv,ni,nc)+bones)
  for words,settings in mats: f.write(b''.join(map(packword,words))+settings)
  for mat,start,n,name,m in parts:f.write(struct.pack('<III',mat,start,n)+packword(name)+m)
  f.write(vertices);f.write(indices)
 print(file.name,len(buttons))
 native.archives.clear()

