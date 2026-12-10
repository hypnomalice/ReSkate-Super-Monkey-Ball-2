for p in (mod/'stages').glob('*/stage.json'):
 s=json.loads(p.read_text(encoding='utf-8-sig'))
 data=gx.lzs_decompress((disc/'stage'/f'STAGE{s["id"]:03}.lz').read_bytes())
 u=lambda at:unpack(data,'I',at)[0]
 fog=u(0xB0)
 if fog:
  s['fog']={'kind':data[u(0xBC)] if u(0xBC) else 4,'loop':list(unpack(data,'2f',0)),
   'channels':[[list(unpack(data,'I4f',u(fog+i*8+4)+j*20)) for j in range(u(fog+i*8))] for i in range(5)]}
 base=u(12)
 for i,g in enumerate(s['groups']):
  at=u(base+i*0x49c+0xd8)
  g['scroll']=list(unpack(data,'2f',at)) if at else [0,0]
 text=json.dumps(s,separators=(',',':'))
 p.write_text(text)
