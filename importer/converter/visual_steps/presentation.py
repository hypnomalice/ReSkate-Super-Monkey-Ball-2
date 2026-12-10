result={};models=0;missing=[]
for path in sorted((mod/'stages').glob('*/stage.json')):
    data=json.loads(path.read_text(encoding='utf-8-sig'));sid=data['id']
    archive=native.archive(f'stage/st{sid:03}')
    groups=[]
    for group in data['groups']:
        spheres=[]
        for reference in group['models']:
            if not reference['lods']:continue
            name=reference['lods'][0]['name']
            if name not in archive.names:
                missing.append((sid,name));continue
            offset=archive.names[name]
            values=struct.unpack_from('>4f',archive.data,offset+8)
            assert all(math.isfinite(v) and abs(v)<=1e7 for v in values) and values[3]>=0
            spheres.append(dict(centre=values[:3],radius=values[3]));models+=1
        groups.append(spheres)
    result[str(sid)]=groups
    native.archives.clear()
assert len(result)==218,len(result)
(mod/'stages/presentation.json').write_text(json.dumps(result,separators=(',',':')),encoding='utf-8')
