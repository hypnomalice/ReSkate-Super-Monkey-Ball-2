"""Original single-voice MusyX volume envelopes, including last-life fall."""
import numpy as np
def render(original,bank,fx):
 commands=bank[2][bank[1][fx][0]]
 if not any((a&0x7f)==0x0f for a,b in commands):return original.render(bank,fx)
 allowed={0,0x38,0xd,0xf,0x14,0x10,7,0x11,0x31,0xe,0x1c,0x33}
 assert all((a&0x7f) in allowed for a,b in commands),(fx,commands)
 mid,velocity,note=bank[1][fx]
 starts=[(a,b) for a,b in commands if a&0x7f==0x10]
 assert len(starts)==1,(fx,'needs multi-voice macro rendering')
 a,offset=starts[0];sid=a>>8&65535;sample=bank[3][sid]
 pcm=original.resample(original.musyx.decode(bank[4],sample)[offset:],sample['rate']*2**((note-sample['note'])/12))
 time=0.;level=velocity/127;ramp=(0.,0.,level,level);events=[]
 def current(t):
  begin,end,a,b=ramp
  return b if end<=begin or t>=end else a+(b-a)*max(0,(t-begin)/(end-begin))
 for a,b in commands:
  op=a&0x7f
  if op in (0xd,0xf,0x14):
   mult=a>>8&255;add=a>>16&255;add=add if add<128 else add-256
   target=np.clip(int(velocity*mult/127)+add,0,127)/127
   initial=0. if op==0x14 else current(time)
   duration=0. if op==0xd else (b>>16)/1000
   ramp=(time,time+duration,initial,target);events.append(ramp)
  elif op==7:
   milliseconds=b>>16
   if milliseconds==65535:break
   time+=(milliseconds+4)//5*.005
 times=np.arange(len(pcm))/48000;envelope=np.full(len(pcm),velocity/127)
 for begin,end,a,b in events:
  selection=times>=begin
  envelope[selection]=b if end<=begin else a+(b-a)*np.clip((times[selection]-begin)/(end-begin),0,1)
 return pcm*envelope,dict(macro=mid,sample=sid,source_rate=sample['rate'],source_note=sample['note'],key=note,volume_envelopes=events)
