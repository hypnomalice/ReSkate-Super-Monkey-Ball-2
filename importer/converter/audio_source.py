from pathlib import Path
import numpy as np,struct
from smb import musyx
def banks(snd):
 out=[]
 for name in ('allse','comn','comn2'):
  base=Path(snd)/name
  p=base.with_suffix('.proj').read_bytes();fx={};o=0
  while o+40<=len(p):
   end,gid,typ,*_=struct.unpack_from('>IHHIIIIII',p,o)
   if end in (0,0xffffffff) or end<=o:break
   if typ==1:
    at=struct.unpack_from('>I',p,o+28)[0];count=struct.unpack_from('>H',p,at)[0]
    for i in range(count):
     fid,macro,priority,voices,volume,pan,key,_=struct.unpack_from('>HH6B',p,at+4+i*10)
     fx[fid]=(macro,volume,key)
   o=end
  out.append((name,fx,musyx.macros(base.with_suffix('.pool').read_bytes()),musyx.sdir(base.with_suffix('.sdir').read_bytes()),base.with_suffix('.samp').read_bytes()))
 return out

def resample(pcm,rate):
 if rate==48000:return pcm
 out=np.empty(round(len(pcm)*48000/rate));taps=np.arange(-32,33);cut=min(1,48000/rate)
 for start in range(0,len(out),8192):
  positions=np.arange(start,min(start+8192,len(out)))*rate/48000
  ids=np.floor(positions).astype(int)[:,None]+taps;distance=positions[:,None]-ids
  kernel=np.sinc(distance*cut)*cut*np.where(abs(distance)<33,.5+.5*np.cos(np.pi*distance/33),0)
  kernel/=kernel.sum(1)[:,None]
  out[start:start+len(positions)]=(pcm[np.clip(ids,0,len(pcm)-1)]*kernel).sum(1)
 return out

def render(bank,fx):
 mid,velocity,note=bank[1][fx];commands=bank[2][mid]
 # The rolling-game one-shots use this sample/envelope template. Fail instead
 # of silently flattening unsupported synthesis or choosing an arbitrary sample.
 allowed={0,0x38,0xd,0x14,0x10,7,0x11,0x31,0xe,0x1c,0x33}
 assert all((a&0x7f) in allowed for a,_ in commands),(fx,commands)
 for a,b in commands:
  # Centre pan and neutral pitch wheel do not alter this mono export. The
  # wormhole vibrato is controlled by the modulation wheel (initially zero);
  # do not apply its full 127-note range with the controller at zero.
  if a&0x7f==0xe:assert a>>8&255==64
  if a&0x7f==0x1c:assert a>>24&3,'Uncontrolled vibrato needs rendering'
 starts=[(a,b) for a,b in commands if a&0x7f==0x10]
 assert len(starts)==1,(fx,'requires a multi-voice macro renderer')
 a,offset=starts[0];sid=a>>8&0xffff;s=bank[3][sid]
 pcm=musyx.decode(bank[4],s)[offset:]
 scale=velocity/127;fade=0
 for a,b in commands:
  op=a&0x7f
  if op==0x10:break
  if op in (0xd,0x14):
   add=(a>>16&255);add=add if add<128 else add-256
   scale=np.clip(int(velocity*(a>>8&255)/127)+add,0,127)/127
   fade=b>>16 if op==0x14 else 0
 rate=s['rate']*2**((note-s['note'])/12)
 pcm=resample(pcm,rate)*scale
 if fade:pcm*=np.minimum(1,np.arange(len(pcm))/(48000*fade/1000))
 assert len(pcm) and np.max(abs(pcm))>.001,(fx,'silent output')
 return pcm,dict(macro=mid,sample=sid,source_rate=s['rate'],source_note=s['note'],key=note,gain=scale,fade_ms=fade)

