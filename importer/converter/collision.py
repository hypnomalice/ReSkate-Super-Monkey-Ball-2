from stagedef import Reader,gx
import json,struct

def rebuild(disc,src,dest):
    for stage in sorted(src.glob('*/stage.json')):
        d=json.loads(stage.read_bytes())
        stage_id=int(stage.parent.name)
        raw=disc/'stage'/f'STAGE{stage_id:03}.lz'
        r=Reader(gx.lzs_decompress(raw.read_bytes()))
        count,base=r.take('II',8)
        assert count==len(d['groups'])
        buf=bytearray(stage.with_name('collision.bin').read_bytes())
        original=min((g['original_planes'] for g in d['groups'] if 'original_planes' in g),default=len(buf))
        del buf[original:]
        for i,g in enumerate(d['groups']):
            group=base+0x49c*i
            triangles=r.u(group+0x24)
            sphere=r.u(group+0xb4)
            if sphere: g['collision_sphere']=r.v(sphere,4)
            g['original_planes']=len(buf)
            for j in range(g['triangle_count']):
                buf.extend(struct.pack('<3hH8f',*r.take('3hH8f',triangles+64*j+24)))
        out=dest/stage.parent.name
        out.mkdir(exist_ok=True,parents=True)
        (out/'collision.bin').write_bytes(buf)
        (out/'stage.json').write_text(json.dumps(d,separators=(',',':')),encoding='utf8')
