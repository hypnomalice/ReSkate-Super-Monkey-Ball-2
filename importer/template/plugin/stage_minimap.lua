-- minimap.c: a second live view of the stage, with the original three zooms.
local mx=require('stage_math')
local bounds=require('stage_intro').bounds
local V=vector.create
local S16=math.pi/32768
local M={}
function M.new(data,spheres)
    local centre,radius=bounds(data,spheres)
    return {bounds=centre,radius=math.max(.1,radius),centre=V(0,0,0),scale=.265,size=0,mode=0,zoom=0,spin=0,velocity=0}
end
function M.step(map,ball,phase,ready,zoom)
    if phase=='play' and zoom and not map.held and map.mode~=0 then map.zoom=(map.zoom+1)%3 end
    map.held=zoom
    map.bubble=if map.zoom==1 then math.min(1,(map.bubble or 0)+1/15) else math.max(0,(map.bubble or 0)-1/30)
    if phase=='ready' and ready<=120 and map.mode==0 then map.mode=3;map.velocity=math.random(512,1535) end
    if phase~='ready' and phase~='play' and map.mode~=0 then map.mode=1 end
    if map.mode==0 then return end
    if map.mode==3 then
        map.size+=8;map.velocity+=33
        if map.size>320 then map.size=320;map.mode=2 end
    elseif map.mode==1 then
        map.size=math.max(0,map.size-6);map.velocity-=71
        if map.size==0 then map.mode=0 end
    else map.velocity-=math.floor(map.velocity/16) end
    map.spin=(map.spin+map.velocity)%65536
    local r=map.radius
    local scale=if map.zoom==0 then (if r>48 then .05520833284 else 2.65/r)
        elseif map.zoom==1 then 1.325/r else (if r>24 then .2208333313 else 5.3/r)
    local centre=if map.zoom==1 then V(map.bounds.x,ball.pos.y,map.bounds.z) else ball.pos
    map.scale+=(scale-map.scale)*.1;map.centre+=(centre-map.centre)*.1
end
function M.view(map,ball,camera,size,hud_scale)
    if not map or map.size<1 or size.x<=0 or size.y<=0 then return nil end
    local k=size.y/480*math.clamp(hud_scale or 1,.7,1.1)
    local cx,cy=size.x,size.y-32*k
    local radius=map.size*.5*k
    local radii=V(radius/size.x,radius/size.y,0)
    -- show.inset requires each normalized radius to be at least .001.
    -- On ultrawide screens the final shrink frame can fall below that limit
    -- while size is still positive. Finish hiding before submitting that view.
    if radii.x<.001 or radii.y<.001 then return nil end
    -- The original uses a full-screen off-centre projection. Its stage centre
    -- sits 56 reference pixels left/up of the partially off-screen gold ring.
    local shift=V(2*(cx-56*k)/size.x-1,1-2*(cy-56*k)/size.y,0)
    local yaw=math.atan2(camera.eye.x-camera.look.x,camera.eye.z-camera.look.z)
    local rotation=mx.multiply(mx.rotation(1,(map.size*0x3000/320+0x1000)*S16),mx.rotation(2,-yaw))
    rotation=mx.multiply(rotation,mx.multiply(mx.rotation(1,ball.rot_x*.6),mx.rotation(3,ball.rot_z*.6)))
    local forward=mx.inverse_direction(rotation,V(0,0,-1))
    local up=mx.inverse_direction(rotation,V(0,1,0))
    local eye=map.centre-forward*(10/map.scale)
    local view={position=eye,forward=forward,up=up,fov=60,
        centre=V(cx/size.x,cy/size.y,0),radius=radii,projection_offset=shift,
        background_alpha=.28,hidden_bones={'StageBackground','StageFX','StagePresentation','FruitShadows'},
        hidden_materials={'aiai','SMB2 inner shell','SMB2 clear shell','SMB2 coloured shell','SMB2 coloured inner shell','SMB2 equator rim','Soft contact shadow'}}
    local right=vector.normalize(vector.cross(forward,up));up=vector.cross(right,forward)
    local p=ball.pos-eye;local z=vector.dot(p,forward);local focal=size.y*.5/math.tan(math.pi/6)
    local icon=if z>.01 then V((shift.x+1)*size.x*.5+vector.dot(p,right)*focal/z,
        (1-shift.y)*size.y*.5-vector.dot(p,up)*focal/z,0) else nil
    return view,{centre=V(cx,cy,0),radius=radius,k=k,icon=icon,bubble=map.bubble or 0,opacity=math.clamp((map.size-160)/160,0,1),spin=map.spin}
end
function M.draw(d,assets,layout,monkey)
    if not layout then return end
    local r=layout.radius
    -- The rotating rim is rendered from the original MMAPRING geometry/TPL.
    local frame=math.floor(layout.spin/65536*64+.5)%64
    local sheet=frame//4;local cell=frame%4;local u,v=cell%2*.5,cell//2*.5
    d:image('smb_assets/minimap_ring_'..sheet..'.png',layout.centre-V(r,r,0),layout.centre+V(r,r,0),
        {uv={u,v,u+.5,v+.5},colour=0xFFFFFFFF})
    local p=assets.hud.pictures.head_aiai
    local icon=layout.icon
    if icon and p and layout.opacity>0 and vector.magnitude(icon-layout.centre)<r-12*layout.k
        and icon.x>0 and icon.x<d:size().x and icon.y>0 and icon.y<d:size().y then
        local b=layout.bubble or 0
        if b>0 then
            local k=layout.k
            local projected=icon-(layout.centre-V(56*k,56*k,0))
            local x,y=projected.x/(320*k),-projected.y/(240*k)
            local dx,dy=-y-.5*x,x-.5*y
            local length=math.sqrt(dx*dx+dy*dy)
            if length<1e-6 then dx,dy,length=0,1,1 end
            local offset=V(320*k*dx/length,-240*k*dy/length,0)*b
            local c=icon+offset*.1125;local half=V(32*k,32*k,0)*b
            d:image('smb_assets/minimap_bubble.png',c-half,c+half,{rotation=(90+math.deg(math.atan2(dy,dx*4/3)))%360,colour=0xFFFFFF00+math.floor(191*layout.opacity)})
            icon+=offset*.1375
        end
        local w,h=15*layout.k,12*layout.k
        d:image('smb_assets/heads_'..require('monkey_appearance').id(monkey)..'.png',icon-V(w,h,0),icon+V(w,h,0),
            {uv={.5/384,.5/64,63.5/384,63.5/64},colour=0xFFFFFF00+math.floor(255*layout.opacity)})
    end
end
return M
