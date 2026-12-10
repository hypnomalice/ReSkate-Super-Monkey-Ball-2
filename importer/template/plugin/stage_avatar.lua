-- The custom rig's motion clock advances with game frames, including replay snapshots.
local appearance=require('monkey_appearance')
local smb=require('smb_ball')
local V=vector.create
local M={}
function M.new() return {clip=nil,time=0,idle=1,loops=0,hit_until=0,hit=nil} end
function M.step(a,s)
 local data=appearance.get(s.monkey);local clips,special=data.animations,data.special
 local b=s.b;local clip,rate,loop='APE_KAMAE',1,true
 if s.phase=='ready' or s.phase=='loading' then
  clip='APE_START';loop=false;rate=if s.drop_visible then 1 else 0
 elseif s.phase=='goal' or s.phase=='complete' then
  if s.finish then clip=if s.frame-s.phase_frame>=s.finish.length then s.finish.fly else s.finish.clip;loop=clip==s.finish.fly end
 elseif s.phase=='continue' then clip=special.wait
 elseif s.phase=='continue_response' then clip=if s.continue_choice then special.yes else special.no;loop=false
 elseif s.phase=='fallout' then clip='APE_FALL_DOWN'
 elseif s.phase=='timeover' then clip=s.lose_clip;loop=false
 elseif s.phase=='gameover' then clip=special.no;loop=false
 else
  if b.hit and s.frame>=a.hit_until then
   a.hit=if b.hit>.187 then 'APE_CLASH' elseif b.hit>.143 then 'APE_SHOCK' else 'APE_COLLI'
   a.hit_until=s.frame+clips.lengths[a.hit]
  end
  if a.hit and s.frame<a.hit_until then clip=a.hit;loop=false
  elseif b.air>0 and b.vel.y<-.16203703 then clip='APE_FALL_DOWN'
  else
   local facing=s.facing;local side=V(facing.z,0,-facing.x)
   local below=s.collider:ray(b.pos,b.pos-V(0,30,0))
   local edge=nil
   if below then for i,p in {facing*.3,-facing*.25,-facing*.1-side*.2,-facing*.1+side*.2} do
    local hit=s.collider:ray(b.pos+p,b.pos+p-V(0,30,0))
    if not hit or hit.y<below.y-1 then edge=i;break end
   end end
   if edge then
    -- Native table groups: front,back,right,left; probes are front/back/left/right.
    local group=({0,1,3,2})[edge]*3
    local speed=smb.len(b.vel)*216
    local index=if speed>16 then 3 elseif speed>4 then 2 else 1
    clip=clips[4][group+index].name
    a.edge_frames=(a.edge_frames or 0)+1
   elseif smb.len(b.vel)<.00027777778 and (b.spin or 0)<.00055555556 then
    a.edge_frames=0
    local row=clips[1][a.idle];clip=row.name
    if a.clip==clip and a.time*60>=clips.lengths[clip] then
     a.loops+=1
     local need=if a.idle==1 then 5 elseif a.idle==3 or a.idle==5 then 4 elseif a.idle==7 then math.huge else 1
     if a.loops>=need then a.idle=math.min(7,a.idle+1);a.loops=0;a.clip=nil;clip=clips[1][a.idle].name end
     a.time=0
    end
   else
    a.idle=1;a.loops=0;a.edge_frames=0
    local speed=smb.ape_speed(b);local row=clips[2][1]
    for i=#clips[2],2,-1 do if speed>clips[2][i].threshold then row=clips[2][i];break end end
    clip,rate=row.name,row.rate
   end
  end
 end
 if a.clip~=clip then a.clip=clip;a.time=0 end
 local previous=a.time
 local length=(clips.lengths[clip] or 60)/60
 a.time=if loop then a.time+rate/60 else math.min(length,a.time+rate/60)
 return {clip=clip,time=a.time,previous_time=previous,loop=loop,rate=rate}
end
return M
