local V=vector.create
local sinus=require('smb2_trig')
local M={identity={1,0,0,0,0,1,0,0,0,0,1,0}}
function M.vec(t) return V(t[1],t[2],t[3]) end
local function f32(x) return V(x,0,0).x end
-- GameCube mtxa_tf_point pairs X with Z and Y with the translation before summing.
local function row(m,i,p,w)
    return f32(m[i+2]*p.z+f32(m[i]*p.x))+f32(m[i+3]*w+f32(m[i+1]*p.y))
end
function M.point(m,p)
    return V(row(m,1,p,1),row(m,5,p,1),row(m,9,p,1))
end
function M.direction(m,p)
    return V(row(m,1,p,0),row(m,5,p,0),row(m,9,p,0))
end
local function column(m,i,p)
    return m[i+8]*p.z+f32(m[i+4]*p.y+f32(m[i]*p.x))
end
function M.inverse_direction(m,p)
    return V(column(m,1,p),column(m,2,p),column(m,3,p))
end
function M.inverse_point(m,p) return M.inverse_direction(m,p-V(m[4],m[8],m[12])) end
function M.inverse(m)
    local p=M.inverse_direction(m,-V(m[4],m[8],m[12]))
    return {m[1],m[5],m[9],p.x,m[2],m[6],m[10],p.y,m[3],m[7],m[11],p.z}
end
-- Render interpolation produces an affine matrix, rather than an exactly
-- orthonormal rotation. Its inverse must include the interpolated scale.
function M.affine_inverse(m)
    local a,b,c,d,e,f,g,h,i=m[1],m[2],m[3],m[5],m[6],m[7],m[9],m[10],m[11]
    local det=a*(e*i-f*h)-b*(d*i-f*g)+c*(d*h-e*g)
    assert(math.abs(det)>1e-10,'Singular stage presentation transform')
    local v={ (e*i-f*h)/det,(c*h-b*i)/det,(b*f-c*e)/det,0,
        (f*g-d*i)/det,(a*i-c*g)/det,(c*d-a*f)/det,0,
        (d*h-e*g)/det,(b*g-a*h)/det,(a*e-b*d)/det,0 }
    local p=M.direction(v,-V(m[4],m[8],m[12]));v[4],v[8],v[12]=p.x,p.y,p.z
    return v
end
function M.multiply(a,b)
    local out=table.create(12)
    for r=0,2 do
        local k=r*4
        for c=1,3 do out[k+c]=f32(a[k+3]*b[8+c]+f32(a[k+2]*b[4+c]+f32(a[k+1]*b[c]))) end
        out[k+4]=f32(a[k+4]+f32(a[k+3]*b[12]+f32(a[k+2]*b[8]+f32(a[k+1]*b[4]))))
    end
    return out
end
function M.translation(p) return {1,0,0,p.x,0,1,0,p.y,0,0,1,p.z} end
function M.rotation(axis,a)
    local index=math.round(a*32768/math.pi)
    local c,s=sinus(index+16384),sinus(index)
    if axis==1 then return {1,0,0,0,0,c,-s,0,0,s,c,0} end
    if axis==2 then return {c,0,s,0,0,1,0,0,-s,0,c,0} end
    return {c,-s,0,0,s,c,0,0,0,0,1,0}
end
-- mtxa_rotate_* rounds both axis products before the paired horizontal add.
local function postrotate(m,axis,angle)
    local index=math.round(angle*32768/math.pi)
    if index%65536==0 then return m end
    local c,s=sinus(index+16384),sinus(index)
    local a,b=1,2
    if axis==1 then a,b=2,3 elseif axis==2 then a,b=3,1 end
    local out=table.clone(m)
    for row=0,2 do
        local i,j=row*4+a,row*4+b
        out[i]=f32(f32(m[i]*c)+f32(m[j]*s))
        out[j]=f32(f32(m[j]*c)-f32(m[i]*s))
    end
    return out
end
function M.transform(pos,rot,scale,order)
    local m=M.translation(pos)
    for _,axis in order or {2,1,3} do m=postrotate(m,axis,rot[axis]*math.pi/32768) end
    scale=scale or {1,1,1}
    for r=0,2 do for c=1,3 do m[r*4+c]*=scale[c] end end
    return m
end
function M.key(keys,t,default)
    local count=#keys
    if count==0 then return default end
    if t<=keys[1][2] then return keys[1][3] end
    if t>=keys[count][2] then return keys[count][3] end
    local lo,hi=1,count
    while hi-lo>1 do local mid=(lo+hi)//2;if keys[mid][2]<=t then lo=mid else hi=mid end end
    local a,b=keys[lo],keys[hi];local span=b[2]-a[2]
    if span<=0 or a[1]==0 then return a[3] end
    local u=f32((f32(t)-a[2])/span)
    if a[1]==1 then return f32(a[3]*(1-u)+f32(b[3]*u)) end
    local u2=f32(u*u)
    local u3=f32(u2*u)
    return f32(f32((2*u3-3*u2+1)*a[3]+(-2*u3+3*u2)*b[3])+span*((u3-2*u2+u)*a[5]+(u3-u2)*b[4]))
end
function M.group(g,t,angle)
    local base=M.transform(M.vec(g.pos),g.rot,nil,{3,2,1})
    local out=M.identity
    if g.anim then
        local rot,pos=table.clone(g.rot),table.clone(g.pos)
        for i=1,3 do
            local angle=f32(f32(M.key(g.anim[i],f32(t),rot[i]*180/32768))*f32(32768/180))
            rot[i]=math.modf(angle)
            pos[i]=M.key(g.anim[i+3],t,pos[i])
        end
        out=M.transform(M.vec(pos),{rot[1]-g.rot[1],rot[2],rot[3]},nil,{3,2,1})
        out=postrotate(out,2,-g.rot[2]*math.pi/32768)
        out=postrotate(out,3,-g.rot[3]*math.pi/32768)
        local translation=M.point(out,-M.vec(g.pos))
        out[4],out[8],out[12]=translation.x,translation.y,translation.z
    end
    if angle and bit32.band(g.flags,2)~=0 then
        out=M.multiply(out,base)
        out=postrotate(out,3,math.modf(angle)*math.pi/32768)
        local inverse=M.transform(V(0,0,0),{-g.rot[1],-g.rot[2],-g.rot[3]},nil,{1,2,3})
        local translation=M.point(inverse,-M.vec(g.pos))
        inverse[4],inverse[8],inverse[12]=translation.x,translation.y,translation.z
        out=M.multiply(out,inverse)
    end
    return out
end
function M.loop(t,range,once)
    local first,last=range[1],range[2]
    if once or last<=first then return math.clamp(t,first,math.max(first,last)) end
    return t%(last-first)+first
end
function M.mix(a,b,t)
    local out=table.create(12)
    for i=1,12 do out[i]=a[i]+(b[i]-a[i])*t end
    return out
end
return M
