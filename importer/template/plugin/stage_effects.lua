-- Original collision/movement particles and paper fragments, rendered in the
-- same depth-tested 3D scene as the level and transparent ball.
local particles=require('effects')
local smb=require('smb_ball')
local mx=require('stage_math')
local layout=require('fx_parts')
local V=vector.create
local UP=V(0,1,0)
local M={}
function M.new() return {particles=particles.new(),paper={},pickups={},sparkles={},frame=0} end
local function jitter()return V(math.random()-.5,math.random()-.5,math.random()-.5)end
local function view_basis(camera)
    local forward=smb.norm(camera.look-camera.eye)
    local right=smb.norm(vector.cross(forward,UP));local up=vector.cross(right,forward)
    return right,up,forward
end
function M.collect(fx,obj,position,ball,bunch)
    if #fx.pickups>=24 then table.remove(fx.pickups,1) end
    local scale=(obj.draw_scale or 1)*1.5
    table.insert(fx.pickups,{pos=position,prev=position,off=position-ball.pos,bunch=bunch,
        scale=scale,target_scale=scale*.5,turn=0,spin=0,hold=30,flight=15+math.random(0,7)})
end
function M.sparkle(fx,ball,ascending)
    if not ascending and fx.frame%2==0 then return end
    if #fx.sparkles>=64 then table.remove(fx.sparkles,1) end
    local p=ball.pos+jitter()*.75
    table.insert(fx.sparkles,{pos=p,prev=p,vel=.0040833335,life=60+math.random(0,14),
        cycle=10+math.random(0,3),scale=.1875})
end
function M.finish(fx,position,velocity)
    fx.paper={}
    for i=1,160 do
        local direction=smb.norm(jitter())
        local p=position+direction*(layout.paper_radius*.5*(1+math.random()))
        table.insert(fx.paper,{pos=p,prev=p,vel=velocity,life=210+math.floor(60*math.random()),scale=.5+.5*math.random(),
            rot={math.random()*65536,math.random()*65536,math.random()*65536},spin={0,0,0}})
    end
end
function M.step(fx,ball,collider,active,camera)
    fx.frame+=1
    for i=#fx.sparkles,1,-1 do
        local p=fx.sparkles[i];p.prev=p.pos;p.vel-=.0008166667;p.pos+=UP*p.vel;p.life-=1
        local hit=collider:ray(p.pos+UP*.2,p.pos-UP*1)
        if hit and p.pos.y<hit.y+p.scale*.5 then
            p.pos=V(p.pos.x,hit.y+p.scale*.5,p.pos.z);p.scale-=.05
        end
        if p.life<=0 or p.scale<=0 then table.remove(fx.sparkles,i) end
    end
    for i=#fx.pickups,1,-1 do
        local p=fx.pickups[i];p.prev=p.pos
        if p.hold>0 then
            p.hold-=1
            local target=.75+.5*(30-p.hold)/30
            p.off=V(p.off.x*.8,p.off.y+.2*(target-p.off.y),p.off.z*.8)
            p.pos=ball.pos+p.off;p.spin+=math.floor((4096-p.spin)/8);p.turn+=p.spin
            p.scale+=.2*(p.target_scale-p.scale)
            if p.hold==0 and camera then
                local right,up,forward=view_basis(camera);local d=p.pos-camera.eye
                p.view=V(vector.dot(d,right),vector.dot(d,up),-vector.dot(d,forward))
                p.previous_view=p.view
            end
        elseif p.flight>0 and p.view then
            local viewport=fx.viewport or {width=640,height=480,k=1}
            local focal=viewport.height*.5/math.tan(math.pi/6)
            local target=V((viewport.width-102*viewport.k-viewport.width*.5)*2/focal,
                (viewport.height*.5-25*viewport.k)*2/focal,-2)
            p.previous_view=p.view;p.view+=(target-p.view)/p.flight
            local radius=if p.bunch then layout.bunch_radius else layout.banana_radius
            p.scale+=((.05333333333*2*math.tan(math.pi/6))/radius-p.scale)/p.flight
            p.spin-=math.floor(p.spin/128);p.turn+=p.spin;p.flight-=1
        else table.remove(fx.pickups,i) end
    end
    for _,p in fx.particles.stars do p.prev=p.pos end
    for _,p in fx.particles.flashes do p.prev=p.pos end
    if active then particles.ball_frame(fx.particles,ball,smb.RADIUS) end
    -- The physical world stays fixed; it is the camera that presents stage tilt.
    particles.frame(fx.particles,-UP,ball.pos)
    while #fx.particles.flashes>12 do table.remove(fx.particles.flashes,1) end
    -- Bounded collision queries keep a busy finish from monopolising the
    -- plugin tick on stages with many moving groups. Streaks keep their spawn
    -- contact plane; four stars and eight paper pieces refresh each frame.
    local stars=fx.particles.stars
    for _=1,math.min(4,#stars) do
        fx.ray_cursor=(fx.ray_cursor or 0)%#stars+1
        local p=stars[fx.ray_cursor]
        local point,normal=collider:ray(p.pos+UP*.2,p.pos-UP*.6)
        p.floor=if point then {point=point,normal=normal} else nil
    end
    for i=#fx.paper,1,-1 do
        local p=fx.paper[i];p.prev=p.pos
        local rotation=mx.transform(V(0,0,0),p.rot)
        local normal=mx.direction(rotation,UP)
        p.vel-=UP*.004;p.vel-=normal*(.7*vector.dot(normal,p.vel));p.vel*=.95;p.pos+=p.vel
        local factor=2560/p.scale
        local v=p.vel
        for axis,add in {v.x+v.y,v.y+v.z,v.z+v.x} do
            p.spin[axis]=(p.spin[axis]+factor*add)*31/32;p.rot[axis]=(p.rot[axis]+p.spin[axis])%65536
        end
        if (i+fx.frame*8)%#fx.paper<8 then
            local point,up=collider:ray(p.pos+UP*.1,p.pos-UP)
            p.floor=if point then {point=point,normal=up} else nil
        end
        if p.floor then
            local h=vector.dot(p.pos-p.floor.point,p.floor.normal)
            if h<.005 then p.pos+=p.floor.normal*(.005-h);p.vel*=.1 end
        end
        p.life-=1;if p.life<=0 then table.remove(fx.paper,i) end
    end
end
function M.show(fx,blend,eye,parts,hidden,effects,view)
    local used={}
    local function place(prefix,m,opacity)
        for _,name in layout.parts[prefix] or {} do
            parts[name]=m;effects[name]=V(math.clamp(opacity or 1,0,1),0,0);used[name]=true
        end
    end
    local function position(p)return (p.prev or p.pos)+(p.pos-(p.prev or p.pos))*blend end
    local camera=view or {look=eye+V(0,0,1),eye=eye}
    local right,up,forward=view_basis(camera)
    for i,p in fx.sparkles do
        local at=position(p);local cycle=(p.life%p.cycle)/p.cycle
        local depth=math.max(.01,vector.dot(at-eye,forward))
        local scale=p.scale*(.25+.75*cycle)*math.sqrt(depth)
        local x,y,z=right*scale,up*scale,-forward*scale
        place('FXLevitate'..(i-1),{x.x,y.x,z.x,at.x,x.y,y.y,z.y,at.y,x.z,y.z,z.z,at.z},cycle)
    end
    local banana,bunch=0,0
    for _,p in fx.pickups do
        local key
        if p.bunch then key='FXPickupBunch'..bunch;bunch+=1;if bunch>8 then continue end
        else key='FXPickupBanana'..banana;banana+=1;if banana>16 then continue end end
        local at=position(p)
        if p.hold==0 and p.view then
            local v=(p.previous_view or p.view)+(p.view-(p.previous_view or p.view))*blend
            at=eye+right*v.x+up*v.y-forward*v.z
        end
        place(key,mx.transform(at,{0,p.turn,0},{p.scale,p.scale,p.scale}),1)
    end
    for i,p in fx.particles.stars do
        if i>48 then break end
        place('FXStar'..(i-1),mx.transform(position(p),{p.tilt*65536/20,p.turn+p.spin*blend,0},{.015*p.scale,.015*p.scale,.015*p.scale}),1)
    end
    for i,p in fx.particles.sparks do
        if i>220 then break end
        local head=position(p);local y=(p.prev or p.pos)-p.pos
        if smb.len(y)<.001 then y=-p.vel*.7 end
        if smb.len(y)<.001 then continue end
        local x=smb.norm(vector.cross(y,eye-head))*.018
        if smb.len(x)<.0001 then x=V(.018,0,0) end
        local z=smb.norm(vector.cross(x,y))
        place('FXSpark'..(i-1),{x.x,y.x,z.x,head.x,x.y,y.y,z.y,head.y,x.z,y.z,z.z,head.z},math.min(1,p.life/24))
    end
    for i,p in fx.particles.flashes do
        if i>12 then break end
        local n=p.normal;local x=smb.norm(vector.cross(n,if math.abs(n.y)<.9 then UP else V(1,0,0)))
        local y=vector.cross(n,x);local at=p.pos+n*.005;local scale=p.scale*2
        place('FXFlash'..(i-1),{x.x*scale,y.x*scale,n.x,at.x,x.y*scale,y.y*scale,n.y,at.y,x.z*scale,y.z*scale,n.z,at.z},p.bright)
    end
    for i,p in fx.paper do
        place('FXPaper'..(i-1),mx.transform(position(p),p.rot,{p.scale,p.scale,p.scale}),math.min(1,p.life/12))
    end
    for _,names in layout.parts do for _,name in names do if not used[name] then table.insert(hidden,name) end end end
end
return M
