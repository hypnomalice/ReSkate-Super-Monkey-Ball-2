local mx=require('stage_math')
local V=vector.create
local M={}
local function roots(a,b,c)
 if math.abs(a)<1e-12 then return if math.abs(b)>1e-12 then {-c/b} else {} end
 local d=b*b-4*a*c
 if d<0 then return {} end
 local s=math.sqrt(d);return {(-b-s)/(2*a),(-b+s)/(2*a)}
end
function M.cast(g,a,z,accept)
 local d=z-a
 local function hit(t,n,m)
  if t>=0 and t<=1 and vector.magnitude(n)>1e-9 then
   accept(t,if m then mx.direction(m,vector.normalize(n)) else vector.normalize(n))
  end
 end
 for _,s in g.spheres do
  local c=mx.vec(s.pos);local p=a-c
  for _,t in roots(vector.dot(d,d),2*vector.dot(p,d),vector.dot(p,p)-s.radius^2) do hit(t,a+d*t-c) end
 end
 for _,c in g.cylinders do
  local m=mx.transform(mx.vec(c.pos),c.rot,nil,{3,2,1})
  local p=mx.inverse_point(m,a);local v=mx.inverse_direction(m,d);local h=c.height*.5
  for _,t in roots(v.x*v.x+v.z*v.z,2*(p.x*v.x+p.z*v.z),p.x*p.x+p.z*p.z-c.radius^2) do
   local q=p+v*t;if math.abs(q.y)<=h then hit(t,V(q.x,0,q.z),m) end
  end
  if math.abs(v.y)>1e-12 then for _,side in {-1,1} do
   local t=(side*h-p.y)/v.y;local q=p+v*t
   if q.x*q.x+q.z*q.z<=c.radius^2 then hit(t,V(0,side,0),m) end
  end end
 end
 for _,c in g.cones do
  local r,h=c.scale[1],c.scale[2]
  if r<=0 or h<=0 then continue end
  local m=mx.transform(mx.vec(c.pos),c.rot,nil,{3,2,1})
  local p=mx.inverse_point(m,a);local v=mx.inverse_direction(m,d);local k=(r/h)^2
  for _,t in roots(v.x*v.x+v.z*v.z-k*v.y*v.y,2*(p.x*v.x+p.z*v.z+k*(h-p.y)*v.y),p.x*p.x+p.z*p.z-k*(h-p.y)^2) do
   local q=p+v*t;if q.y>=0 and q.y<=h then hit(t,V(q.x,k*(h-q.y),q.z),m) end
  end
  if math.abs(v.y)>1e-12 then local t=-p.y/v.y;local q=p+v*t
   if q.x*q.x+q.z*q.z<=r*r then hit(t,V(0,-1,0),m) end
  end
 end
end
return M
