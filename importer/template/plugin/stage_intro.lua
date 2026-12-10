-- camera.c modes 10/11/38 and challenge.c's final 24-frame drop.
local mx=require('stage_math')
local smb=require('smb_ball')
local V=vector.create
local UP=V(0,1,0)
local S16=math.pi/32768
local M={DROP_FRAMES=24,DROP_HEIGHT=.5*24*24*smb.GRAVITY,READY=120}
local variants={-0xC000,0xC000,-0x6000,0x6000}
local overrides={[52]={V(0,0,-110),150},[279]={V(0,0,-50),100},[17]={V(0,0,0),200}}
function M.bounds(data,spheres)
    local low,high=V(0,0,0),V(0,0,0)
    local world={}
    for i,group in data.groups do
        local matrix=mx.group(group,0,0)
        for _,sphere in (spheres and spheres[i]) or {} do
            local centre=mx.point(matrix,mx.vec(sphere.centre));local r=sphere.radius
            low=V(math.min(low.x,centre.x-r),math.min(low.y,centre.y-r),math.min(low.z,centre.z-r))
            high=V(math.max(high.x,centre.x+r),math.max(high.y,centre.y+r),math.max(high.z,centre.z+r))
            table.insert(world,{centre=centre,radius=r})
        end
    end
    -- Old fixtures can omit presentation metadata; installed r14 stages supply
    -- the source GMA spheres used by stage.c, including their authored radii.
    if #world==0 then
        for _,group in data.groups do
            if group.bounds then
                low=V(math.min(low.x,group.bounds[1][1]),math.min(low.y,group.bounds[1][2]),math.min(low.z,group.bounds[1][3]))
                high=V(math.max(high.x,group.bounds[2][1]),math.max(high.y,group.bounds[2][2]),math.max(high.z,group.bounds[2][3]))
            end
        end
    end
    local centre=(low+high)*.5;local radius=0
    for _,sphere in world do
        local d=sphere.centre-centre
        radius=math.max(radius,sphere.radius+math.sqrt(d.x*d.x+d.z*d.z))
    end
    if #world==0 then radius=vector.magnitude(high-low)*.5 end
    return centre,radius*.75
end
function M.new(data,spheres,sid,retry,variant)
    local centre,radius=M.bounds(data,spheres)
    local override=overrides[sid]
    if override then centre,radius=override[1],override[2] else radius=math.max(31.25,radius) end
    local selected=(variant or sid)%4+1
    if sid==286 and selected==3 then selected=1 end
    local yaw=data.start.rot[2]*S16
    local target=mx.vec(data.start.pos)+UP*(if sid==346 then .8 else .98)
    return {centre=centre,radius=radius,target=target,yaw=yaw,offset=variants[selected]*S16,
        duration=if retry then 90 else 350,total=if retry then 120 else 360}
end
function M.camera(intro,elapsed)
    local t=math.clamp(1-elapsed/intro.duration,0,1)
    t=t*t*(3-2*t)
    local look=intro.target*(1-t)+intro.centre*t
    local yaw=intro.yaw+intro.offset*t
    local distance=3*(1-t)+intro.radius*.8*t
    local height=(1-t)+intro.radius*.4*t
    return {eye=look+V(math.sin(yaw)*distance,height,math.cos(yaw)*distance),look=look,
        tail=look+V(math.sin(yaw)*3,0,math.cos(yaw)*3),yaw=intro.yaw/ S16,pitch=0,turn=0,frames=0,standstill=0}
end
return M
