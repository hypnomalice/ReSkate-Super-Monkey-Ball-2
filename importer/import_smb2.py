from pathlib import Path
import os,sys
for name in ('OPENBLAS_NUM_THREADS','OMP_NUM_THREADS','MKL_NUM_THREADS','RAYON_NUM_THREADS'):os.environ[name]='1'
import argparse,json,hashlib,zipfile,subprocess,tempfile,shutil,time,ctypes
CHILD_OPTIONS={'creationflags':subprocess.IDLE_PRIORITY_CLASS} if os.name=='nt' else {}
ROOT=Path(__file__).resolve().parent
TOOLS=ROOT/'converter'
def background():
 if os.name=='nt':
  k=ctypes.WinDLL('kernel32',use_last_error=True);k.GetCurrentProcess.restype=ctypes.c_void_p;k.SetPriorityClass.argtypes=(ctypes.c_void_p,ctypes.c_uint32)
  if not k.SetPriorityClass(k.GetCurrentProcess(),0x00100000):raise OSError('Could not set background process priority')
def build(image,output):
 if output.exists():raise ValueError('Choose a fresh output name. Already exists: '+str(output))
 background()
 with tempfile.TemporaryDirectory(dir=output.parent) as temp:
  work=Path(temp);mod=work/'MonkeyBall'
  with image.open('rb') as f:magic=f.read(4)
  if magic in (b'RVZ\x01',b'CISO'):
   subprocess.run([str(TOOLS/'nodtool.exe'),'convert',str(image),str(work/'source.iso')],check=True,**CHILD_OPTIONS)
   image=work/'source.iso'
  sys.path.insert(0,str(TOOLS))
  from disc import Disc
  disc=Disc(image)
  if disc.game_id!='GM2E8P':raise ValueError('This release supports the USA GM2E8P disc.')
  shutil.copytree(ROOT/'template',mod)
  # Stage schema and meshes are regenerated, using the original r21 conversion passes.
  for script in ['build_stages.py','stage_finish.py','build_characters.py','build_audio.py','build_music.py','build_effects.py','build_presentation.py','build_hud.py','build_sprites.py','build_fallbacks.py']:
   print('Converting '+script.removesuffix('.py').removeprefix('build_')+'...',flush=True)
   args=[str(mod)] if script in ('stage_finish.py','build_presentation.py','build_fallbacks.py') else [str(image),str(mod)]
   subprocess.run([sys.executable,'-B',str(TOOLS/script),*args],check=True,**CHILD_OPTIONS)
  (mod/'smb2-installed.json').write_text(json.dumps({'disc':disc.game_id,'plugin':'0.28.0','base':'r21-0.27.0'}))
  result=work/'MonkeyBall.zip'
  folders={'plugin','stages','viewmodel_smb2','smb_assets','music','fx','environment','presentation','cabinet','Win32','art','viewmodel'}
  with zipfile.ZipFile(result,'w',zipfile.ZIP_DEFLATED,compresslevel=1) as z:
   for f in sorted(mod.rglob('*')):
    if not f.is_file():continue
    rel=f.relative_to(mod)
    if len(rel.parts)>1 and rel.parts[0] not in folders:continue
    if len(rel.parts)==1 and rel.name not in {'manifest.json','reskate-plugin.json','README.md','CHANGELOG.md','icon.png','smb2-installed.json','initfs_win32','layout.toc','.reskate-studio-patch'}:continue
    z.write(f,rel);time.sleep(.002)
  with zipfile.ZipFile(result) as z:
   if z.testzip():raise ValueError('Output ZIP verification failed')
  result.rename(output)
 print('Created '+str(output),flush=True)
if __name__=='__main__':
 parser=argparse.ArgumentParser(description='Import the full SMB2 r21 mod from a USA ISO, RVZ or CISO.')
 parser.add_argument('image',type=Path);parser.add_argument('output',type=Path);args=parser.parse_args()
 try:build(args.image.resolve(),args.output.resolve())
 except (ValueError,OSError,subprocess.CalledProcessError) as error:parser.exit(1,str(error)+'\n')
