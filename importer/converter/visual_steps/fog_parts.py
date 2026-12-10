for p in sorted((mod/'stages').glob('*/stage.json')):
 s=json.loads(p.read_text());sid=s['id']
 archives=[e.archive(f'stage/st{sid:03}'),e.archive('init/common')]
 if theme_names[s['theme']]:archives.insert(1,e.archive('bg/'+theme_names[s['theme']]))
 exempt=[];checked=0
 def inspect(prefix,name):
  global checked
  a=next((a for a in archives if name in a.names),None)
  if a is None:return
  model=a.model(name)
  for i,shape in enumerate(model.shapes):
   part=prefix+'/'+str(i)
   if part not in s['part_names'].get(prefix,[]):continue
   checked+=1
   if shape.flags&4:exempt.append(part)
 for gi,g in enumerate(s['groups']):
  for mi,obj in enumerate(g['models']):
   if obj['lods']:inspect(f'Group{gi}Model{mi}',obj['lods'][0]['name'])
  for i,obj in enumerate(g['instances']):
   if obj['ref']['lods']:inspect(obj['part'],obj['ref']['lods'][0]['name'])
 for kind in ('backgrounds','foregrounds'):
  for obj in s[kind]:inspect(obj['part'],obj['name'])
 s['fog_exempt_parts']=exempt
 text=json.dumps(s,separators=(',',':'))
 p.write_text(text)
 report.append({'stage':sid,'checked_parts':checked,'fog_exempt':len(exempt)})
 e.archives.pop(f'stage/st{sid:03}',None)
