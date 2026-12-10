-- camera.c modes14/15 and21/22: original result motion, separate from rolling.
local V=vector.create
local M={}
function M.begin(c,previous)
 c.result_velocity=if previous then c.eye-previous.eye else V(0,0,0)
 c.result_look=V(0,0,0)
end
-- Once the ball lifts off, pan from the same camera position and keep the
-- heading of the shot. A bounded pitch lets the ball leave the frame naturally.
function M.lift(c,position)
 if not c.lift_eye then
  c.lift_eye=c.eye
  local heading=c.look-c.eye
  local flat=V(heading.x,0,heading.z)
  local distance=vector.magnitude(flat)
  c.lift_direction=if distance>1e-5 then flat/distance else V(0,0,1)
  c.lift_distance=math.max(distance,1)
  c.lift_slope=math.clamp(heading.y/c.lift_distance,-.8,.85)
 end
 c.eye=c.lift_eye
 local delta=position-c.eye
 local horizontal=math.max(vector.dot(delta,c.lift_direction),2)
 local slope=math.clamp(delta.y/horizontal,-.8,.85)
 c.lift_slope+=(slope-c.lift_slope)*.28
 c.look=c.eye+(c.lift_direction+V(0,c.lift_slope,0))*c.lift_distance
end
function M.step(c,b,kind,elapsed)
 local v=c.result_velocity or V(0,0,0)
 if kind=='fallout' then
  v*=V(.97,.955,.97)
  c.eye+=v
  c.look=b.pos
 elseif kind=='goal' then
  if b.goal_gravity==1 then M.lift(c,b.pos);return end
  local to=V(b.pos.x-c.eye.x,0,b.pos.z-c.eye.z)
  local projection=vector.dot(to,v)
  to=if vector.magnitude(to)>1e-9 then vector.normalize(to) else V(0,0,0)
  local f=-.01*projection
  v=V(v.x+f*to.x,v.y*.97,v.z+f*to.z)
  if f<0 then v+=V(f*.5*to.z,0,f*.5*to.x) end
  c.eye+=v;c.look+=(b.pos-c.look)*.3
  local offset=V(c.eye.x-c.look.x,0,c.eye.z-c.look.z)
  local length=vector.magnitude(offset)
  if length>1e-9 then
   offset*=(length+.1*(math.max(length,4.4)-length))/length
   c.eye=V(c.look.x+offset.x,c.eye.y,c.look.z+offset.z)
   if not b.goal_gravity or b.goal_gravity==0 then c.eye+=V(0,.01*(c.look.y-c.eye.y),0) end
  end
 else
  v*=.92;c.eye+=v
  c.result_look=(b.pos-c.look-(c.result_look or V(0,0,0)))*.1;c.look+=c.result_look
 end
 c.result_velocity=v
end
return M
