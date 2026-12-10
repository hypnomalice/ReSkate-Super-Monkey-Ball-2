-- SMB2 ball.c: g_ape_upright and fn_1_45A8C. Body motion is independent
-- of the animation and shell; the damped ball quaternion drives actual tumbling.
local V=vector.create
local UP=V(0,1,0)
local M={}
local function unit(v,fallback)
    local n=vector.magnitude(v)
    return if n>1e-9 then v/n else fallback
end
local function mul(a,b)
    return {a[4]*b[1]+a[1]*b[4]+a[2]*b[3]-a[3]*b[2],
        a[4]*b[2]-a[1]*b[3]+a[2]*b[4]+a[3]*b[1],
        a[4]*b[3]+a[1]*b[2]-a[2]*b[1]+a[3]*b[4],
        a[4]*b[4]-a[1]*b[1]-a[2]*b[2]-a[3]*b[3]}
end
local function normalize(q)
    local n=math.sqrt(q[1]^2+q[2]^2+q[3]^2+q[4]^2)
    return {q[1]/n,q[2]/n,q[3]/n,q[4]/n}
end
local function axis_angle(axis,angle)
    local s=math.sin(angle/2)
    return {axis.x*s,axis.y*s,axis.z*s,math.cos(angle/2)}
end
function M.rotate(q,v)
    local t=vector.cross(V(q[1],q[2],q[3]),v)*2
    return v+t*q[4]+vector.cross(V(q[1],q[2],q[3]),t)
end
function M.new(facing)
    return axis_angle(UP,math.atan2(facing.x,facing.z))
end
function M.step(b,facing)
    local q=b.ape or M.new(facing)
    local half=(b.spin or 0)*.5
    local axis=b.spin_axis or V(1,0,0)
    local delta=normalize({axis.x*math.sin(half)*.65,axis.y*math.sin(half)*.65,
        axis.z*math.sin(half)*.65,math.cos(half)/.65})
    q=normalize(mul(delta,q))
    b.tumbling=delta[4]<.9941
    if not b.tumbling then
        local up=M.rotate(q,UP)
        local cosine=math.clamp(vector.dot(up,UP),-1,1)
        local correction=math.acos(cosine)
        local direction=unit(vector.cross(up,UP),M.rotate(q,V(1,0,0)))
        -- The source snaps only very small upright errors; larger ones recover 5 degrees/frame.
        if 1-cosine>.01 then correction=math.min(correction,0x38E*math.pi/32768) end
        q=normalize(mul(axis_angle(direction,correction),q))
    end
    local velocity=V(b.vel.x,0,b.vel.z)
    if vector.magnitude(velocity)>=.00027777777 then
        local front=M.rotate(q,V(0,0,1))
        local target=unit(velocity,front)
        local cosine=math.clamp(vector.dot(front,target),-1,1)
        local direction=unit(vector.cross(front,target),M.rotate(q,UP))
        q=normalize(mul(axis_angle(direction,math.min(math.acos(cosine),0x2D8*math.pi/32768)),q))
    end
    b.ape=q
end
function M.transform(q,m)
    local trace=m[1]+m[6]+m[11]
    local x,y,z,w
    if trace>0 then local s=math.sqrt(trace+1)*2
        w=.25*s;x=(m[10]-m[7])/s;y=(m[3]-m[9])/s;z=(m[5]-m[2])/s
    elseif m[1]>m[6] and m[1]>m[11] then local s=math.sqrt(1+m[1]-m[6]-m[11])*2
        w=(m[10]-m[7])/s;x=.25*s;y=(m[2]+m[5])/s;z=(m[3]+m[9])/s
    elseif m[6]>m[11] then local s=math.sqrt(1+m[6]-m[1]-m[11])*2
        w=(m[3]-m[9])/s;x=(m[2]+m[5])/s;y=.25*s;z=(m[7]+m[10])/s
    else local s=math.sqrt(1+m[11]-m[1]-m[6])*2
        w=(m[5]-m[2])/s;x=(m[3]+m[9])/s;y=(m[7]+m[10])/s;z=.25*s
    end
    return normalize(mul({x,y,z,w},q))
end
function M.sample(a,b,t)
    if not a then return b end
    if not b then return a end
    local cosine=a[1]*b[1]+a[2]*b[2]+a[3]*b[3]+a[4]*b[4]
    local sign=if cosine<0 then -1 else 1
    cosine=math.abs(cosine)
    local s0,s1=1-t,t
    if cosine<.9995 then
        local theta=math.acos(math.clamp(cosine,-1,1));local s=math.sin(theta)
        s0,s1=math.sin((1-t)*theta)/s,math.sin(t*theta)/s
    end
    return normalize({a[1]*s0+b[1]*s1*sign,a[2]*s0+b[2]*s1*sign,
        a[3]*s0+b[3]*s1*sign,a[4]*s0+b[4]*s1*sign})
end
function M.pose(q,forward)
    if not q then return nil end
    local right=vector.cross(forward,UP)
    local function local_vector(v) return V(vector.dot(v,right),v.y,vector.dot(v,forward)) end
    local x=local_vector(-M.rotate(q,V(1,0,0)))
    local y=local_vector(M.rotate(q,UP))
    local z=local_vector(M.rotate(q,V(0,0,1)))
    local p=V(0,.12,0)-y*.12
    return {x.x,y.x,z.x,p.x,x.y,y.y,z.y,p.y,x.z,y.z,z.z,p.z}
end
return M
