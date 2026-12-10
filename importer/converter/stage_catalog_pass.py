audit=[]
for sid in ids:
    if len(sys.argv)>1 and sid not in [int(v) for v in sys.argv[1:]]:continue
    folder=OUT/f'{sid:03}';path=folder/'stage.json'
    if not path.is_file():print('NOT YET',sid);continue
    stage=json.loads(path.read_text());objects={}
    aa=[archive(f'stage/st{sid:03}')]
    if theme_names[themes[sid]]:aa.append(archive('bg/'+theme_names[themes[sid]]))
    aa.append(archive('init/common'))
    def bounds(suffix,fallback):
        for a in aa:
            name=next((n for n in a.names if n.endswith(suffix)),None)
            if name:break
        else:a=archive('init/common');name=a.ids[fallback]
        centre=struct.unpack_from('>3f',a.data,a.names[name]+8);radius=struct.unpack_from('>f',a.data,a.names[name]+20)[0]
        return {'centre':centre,'radius':radius}
    for gi,g in enumerate(stage['groups']):
        for kind in ['instances','bananas','goals','bumpers','jamabars','buttons']:
            for obj in g[kind]:objects[obj['part']]=obj
        for obj in g['bumpers']:obj['model_bounds']=bounds('BUMPER_L1',0x64)
        for obj in g['jamabars']:obj['model_bounds']=bounds('JAMABAR',0x66)
        for obj in g['buttons']:obj['model_bounds']=bounds(['BUTTON_P','BUTTON_S','BUTTON_R','BUTTON_FF','BUTTON_FR'][obj['type']],0x5c)
        for obj in g['bananas']:
            common=archive('init/common');name='OBJ_BANANA_02_LOD0' if obj['type']%2 else 'OBJ_BANANA_01_LOD0'
            radius=struct.unpack_from('>f',common.data,common.names[name]+20)[0]
            obj['draw_scale']=(.75 if obj['type']%2 else .5)/radius*1.5
        for i,obj in enumerate(g['wormholes']):
            for suffix in ['WORMHOLE','WORM_SURFACE']:objects[f'Worm{gi}_{i}{suffix}']=obj
    for kind in ['backgrounds','foregrounds']:
        for obj in stage[kind]:objects[obj['part']]=obj
    model_path=OUT/'models'/f'{sid:03}.rsvm'
    data=bytearray(model_path.read_bytes());version,nb,nm,np_,nv,ni,nc=struct.unpack_from('<7I',data,4);p=32
    def string():
        global p
        n=data[p];p+=1;s=data[p:p+n].decode();p+=n;return s
    for _ in range(nb):string();p+=50
    for _ in range(nm):
        for _ in range(4):string()
        p+=13+(48 if version>=4 else 0)
    parts={}
    for _ in range(np_):
        p+=12;name=string();prefix=name.rsplit('/',1)[0];obj=objects.get(prefix)
        if obj:
            scale=[obj['draw_scale']]*3 if 'draw_scale' in obj else obj.get('scale',(1,1,1))
            struct.pack_into('<12f',data,p,*affine(obj['pos'],obj.get('rot',(0,0,0)),scale))
        p+=48;parts.setdefault(prefix,[]).append(name)
    model_path.write_bytes(data)
    stage['part_names']=parts
    path.write_text(json.dumps(stage,separators=(',',':')),encoding='utf-8')
    archives.pop(f'stage/st{sid:03}',None)
    audit.append({'id':sid,'name':names[sid],'bones':nb,'materials':nm,'parts':np_,'vertices':nv,'triangles':ni//3,
                  'groups':len(stage['groups']),'collision_triangles':sum(g['triangle_count'] for g in stage['groups']),
                  'null_model_references':stage.get('null_model_references',[]),'collision_bytes':(folder/'collision.bin').stat().st_size})
