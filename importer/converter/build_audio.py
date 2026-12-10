from pathlib import Path
import sys,os,json,hashlib
for n in ('OPENBLAS_NUM_THREADS','OMP_NUM_THREADS'):os.environ[n]='1'
sys.path.insert(0,str(Path(__file__).resolve().parent))
import lowimpact
from disc import Disc
import audio_source as a
from musyx_envelopes import render
import numpy as np
disc=Disc(Path(sys.argv[1]));out=Path(sys.argv[2]);raw=out/'disc'
for bank in ('allse','comn','comn2'):
 for ext in ('proj','pool','sdir','samp'):
  name=f'snd/mkb/{bank}.{ext}';target=raw/name;target.parent.mkdir(exist_ok=True,parents=True);target.write_bytes(disc.read(name))
banks=a.banks(raw/'snd/mkb')
spec=json.loads((Path(__file__).parents[1]/'reference-sha256.json').read_text())
recipes=json.loads((Path(__file__).parent/'audio_recipes.json').read_text());different=[]
for path,fx in recipes.items():
 bank,=[b for b in banks if fx in b[1]]
 if path=='smb_assets/drop.wav':
  mid=bank[1][fx][0];sid=a.musyx.samples_of(bank[2][mid],bank[2])[0];sample=bank[3][sid]
  pcm=a.musyx.decode(bank[4],sample)
  pcm*=min(1,.89/(float(np.abs(pcm).max()) or 1))
  data=a.musyx.wav_bytes(pcm,sample['rate'])
 else:
  pcm,_=render(a,bank,fx);data=a.musyx.wav_bytes(pcm,48000)
 f=out/path;f.parent.mkdir(exist_ok=True,parents=True);f.write_bytes(data)
 if hashlib.sha256(data).hexdigest()!=spec[path]:different.append(path)
 print(path,flush=True)
(out/'audio-report.json').write_text(json.dumps(dict(different=different,count=len(recipes)),indent=2))

COUNT_FX=[0, 1, 2, 3, 4, 5, 6, 7, 8, 9]
bs=banks
out=out/"smb_assets"
clips=[];lengths=[]
for n in range(10):
 fx=COUNT_FX[n];bank=next(b for b in bs if fx in b[1]);pcm,_=a.render(bank,fx)
 assert len(pcm)<=48000,'Countdown needs a longer slot'
 lengths.append(len(pcm)/48000);clips.append(np.pad(pcm,(0,48000-len(pcm))))
(out/'count.wav').write_bytes(a.musyx.wav_bytes(np.concatenate(clips),48000))

bank=banks[0]
for index,fx in enumerate((0xf8,0x111,0x112),1):
    mid,velocity,note=bank[1][fx];cmds=bank[2][mid];sid=a.musyx.samples_of(cmds,bank[2])[0]
    s=bank[3][sid];pcm=a.musyx.decode(bank[4],s).astype(float)
    scale=1
    for w0,w1 in cmds:
        if w0&0x7f==0x10:break
        if w0&0x7f==0xd:scale=(velocity*(w0>>8&255)//127)/127
    pcm=a.resample(pcm,s['rate']*2**((note-s['note'])/12))
    old=float(pcm[-1]-pcm[0]);rms=float(np.mean(pcm*pcm)**.5)
    # RUN01 has a discontinuity more than twice its normal frame-to-frame
    # variation. Correct only the last 8 ms; retain the source period/rate.
    corrected=abs(old)>float(np.mean(abs(np.diff(pcm))))*1.5
    if corrected:
        n=min(384,len(pcm)//8);t=np.linspace(0,1,n);pcm[-n:]-=old*(t*t*(3-2*t))
    pcm*=scale
    data=a.musyx.wav_bytes(pcm,48000);(out/f'rolling{index}.wav').write_bytes(data)
