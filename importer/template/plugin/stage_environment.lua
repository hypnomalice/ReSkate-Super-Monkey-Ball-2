local mx=require('stage_math')
local V=vector.create
local M={}
function M.fog(data,frame)
 local fog=data.fog
 if not fog then return V(0,0,0),V(0,0,0) end
 local first,last=fog.loop[1]*60,fog.loop[2]*60;local span=last-first
 local t=frame
 if span>0 then local q=(t-first)/span;q=if q<0 then math.ceil(q) else math.floor(q);t=(t-span*q+first)/60 end
 local values={0,0,1,1,1}
 for i=1,5 do values[i]=mx.key(fog.channels[i],t,values[i]) end
 if values[2]<=values[1] then return V(0,0,0),V(0,0,0) end
 return V(math.clamp(values[1],0,1e7),math.clamp(values[2],0,1e7),fog.kind),
  V(math.clamp(values[3],0,1),math.clamp(values[4],0,1),math.clamp(values[5],0,1))
end
return M
