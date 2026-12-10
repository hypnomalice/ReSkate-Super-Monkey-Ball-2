-- SMB2 stobj_goal.c: eight spring nodes, .225 rest length, .004 gravity,
-- .85 damping and a broken link at the ball. The ribbon is visible geometry.
local mx=require('stage_math')
local smb=require('smb_ball')
local V=vector.create
local UP=V(0,1,0)
local M={}
-- Bounding sphere from init/common.gma, NEW_SCENT_BAG_WHOLE (USA index 0x3e, PAL index 0x3f).
local bag_radius=.7500002384185791
local bag_origin=V(0,-.7499997615814209,0)
local function bag_centre(down)
    local pitch=math.atan2(-down.z,-down.y)
    local roll=math.atan2(down.x,math.sqrt(down.z*down.z+down.y*down.y))
    return V(0,2.8,0)+mx.direction(mx.multiply(mx.rotation(1,pitch),mx.rotation(3,roll)),bag_origin)
end
function M.new(obj)
    local state={nodes={},previous={},velocity={},normals={},broken=nil,open=0,open_velocity=0,bag_down=smb.norm(V(0,-1,.1)),bag_velocity=V(0,0,0)}
    for i=1,8 do
        state.nodes[i]=V(-.875+(i-1)*.25,obj.tape_height or .74,0)
        state.previous[i]=state.nodes[i];state.velocity[i]=V(0,0,0);state.normals[i]=V(0,0,1)
    end
    return state
end
function M.break_tape(state,p,velocity)
    if state.broken then return end
    local closest,best=1,math.huge
    for i=1,7 do local d=smb.len((state.nodes[i]+state.nodes[i+1])*.5-p);if d<best then best=d;closest=i end end
    state.broken=closest
    for _,i in {closest,closest+1} do state.velocity[i]+=velocity end
end
function M.step(state,obj,group,ball)
    state.previous=table.clone(state.nodes)
    local root=mx.transform(mx.vec(obj.pos),obj.rot,nil,{3,2,1})
    local world=mx.multiply(group.matrix,root)
    local down=state.bag_down
    local centre=bag_centre(down)
    local prior=mx.multiply(group.previous,root)
    local movement=mx.inverse_direction(world,mx.point(world,centre)-mx.point(prior,centre))
    local tilt=ball.tilt or vector.zero
    local gravity=mx.inverse_direction(world,V(tilt.x,-math.sqrt(math.max(0,1-tilt.x*tilt.x-tilt.z*tilt.z)),tilt.z)*.008)
    local velocity=(state.bag_velocity+gravity)*.98-movement*.02
    local offset=V(0,-.75,0)+down*bag_radius
    local radial=V(0,offset.y,offset.z)
    if vector.magnitude(radial)<bag_radius and vector.magnitude(radial)>0 then
        local away=smb.norm(radial)
        down=smb.norm(V(offset.x,.75,0)+away*bag_radius)
        local speed=vector.dot(velocity,away)
        if speed<0 then velocity-=away*(1.5*speed) end
    end
    velocity-=down*vector.dot(down,velocity)
    state.previous_bag_down=down
    state.bag_down=smb.norm(down+velocity)
    state.bag_velocity=velocity
    state.old_centre=mx.point(root,centre)
    state.centre=mx.point(root,bag_centre(state.bag_down))
    state.root=root
    local local_ball=mx.inverse_point(world,ball.pos)
    local reaction=V(0,0,0)
    for i=2,7 do
        local p=state.nodes[i];local velocity=state.velocity[i];local sum=V(0,0,0)
        for _,j in {i-1,i+1} do
            local link=math.min(i,j)
            if link==state.broken then continue end
            sum+=state.normals[j]
            local delta=state.nodes[j]-p;local length=smb.len(delta)
            if length>1e-8 then
                local direction=delta/length
                if length>.225 then velocity+=direction*(1.05*(length-.225))
                else p=state.nodes[j]-direction*.225;velocity-=direction*smb.dot(velocity,direction) end
            end
        end
        velocity+=mx.inverse_direction(world,V(0,-.004,0))
        local normal=state.normals[i]+(sum-state.normals[i])*.075
        state.normals[i]=smb.norm(normal)
        state.nodes[i]=p;state.velocity[i]=velocity
    end
    -- The native update has a force pass followed by an integration pass.
    -- Moving a node while its neighbours still calculate their spring forces
    -- adds energy to the chain and makes it explode even with the source damping.
    for i=2,7 do
        local p=state.nodes[i];local velocity=state.velocity[i]
        velocity*=.85;p+=velocity
        if p.y<.002 then p=V(p.x,.002,p.z);velocity=V(velocity.x,0,velocity.z) end
        if not state.broken then
            local delta=p-local_ball;local distance=smb.len(delta)
            if distance>1e-8 and distance<smb.RADIUS then
                local push=delta/distance*(smb.RADIUS-distance)
                p+=push;velocity+=push;reaction-=delta/distance*(.05*smb.len(push))
            end
        end
        state.nodes[i]=p;state.velocity[i]=velocity
    end
    if not state.broken then ball.vel+=mx.direction(world,reaction) end
    if state.broken then
        state.open_velocity=(state.open_velocity+.005)*.99
        state.open+=state.open_velocity
        if state.open>1 then state.open=1;state.open_velocity*=-.5 end
        if state.open<0 then state.open=0;state.open_velocity*=-.5 end
    end
end
function M.collide_bag(state,body)
    if not state or not state.centre or state.broken then return end
    local first=body.prev-state.old_centre
    local last=body.pos-state.centre
    local travel=last-first
    local squared=vector.dot(travel,travel)
    if squared==0 then return end
    local nearest=first+travel*math.clamp(-vector.dot(first,travel)/squared,0,1)
    local radius=bag_radius+smb.RADIUS
    if vector.dot(nearest,nearest)>radius*radius then return end
    local normal=smb.norm(last)
    local incoming=body.vel
    local impulse=-1.5*vector.dot(normal,incoming)
    if impulse>0 then body.vel+=normal*impulse end
    body.pos=state.centre+normal*radius
    local axis=mx.direction(state.root,state.bag_down)
    local tangent=smb.norm(normal-axis*vector.dot(normal,axis))
    local move=state.centre-state.old_centre
    local relative=V(move.z,move.y,move.z)+mx.direction(state.root,state.bag_velocity)-incoming
    local exchange=2*vector.dot(tangent,relative)
    if exchange>0 then state.bag_velocity-=mx.inverse_direction(state.root,tangent)*exchange end
end
function M.show(state,obj,timer,blend,move,hide)
    local root=mx.transform(mx.vec(obj.pos),obj.rot,nil,{3,2,1})
    for i=1,7 do
        local prefix=obj.tape_part..'_'..(i-1)
        if state.broken==i then hide(prefix);continue end
        local a=state.previous[i]+(state.nodes[i]-state.previous[i])*blend
        local b=state.previous[i+1]+(state.nodes[i+1]-state.previous[i+1])*blend
        local x=(b-a)/.25;local direction=smb.norm(x)
        local n=smb.norm(state.normals[i]+state.normals[i+1]);local y=smb.norm(smb.cross(n,direction))
        if smb.len(y)<.01 then y=UP end
        local z=smb.cross(direction,y)
        move(prefix,mx.multiply(root,{x.x,y.x,z.x,a.x,x.y,y.y,z.y,a.y,x.z,y.z,z.z,a.z}))
    end
    local down=state.bag_down or -UP
    local prev=state.previous_bag_down or down
    down=prev+(down-prev)*blend
    local swing=mx.multiply(mx.rotation(1,math.atan2(-down.z,-down.y)),mx.rotation(3,math.asin(math.clamp(down.x,-1,1))))
    local bag=mx.multiply(root,mx.multiply(mx.translation(V(0,3.55,0)),mx.multiply(swing,mx.translation(V(0,-.5*state.open,0)))))
    local angle=9102*math.pi/32768*state.open
    move(obj.part..'BagA',mx.multiply(bag,mx.rotation(3,-angle)))
    move(obj.part..'BagB',mx.multiply(bag,mx.rotation(3,angle)))
    local value=math.max(0,math.floor(timer*100/60))
    for digit=0,4 do
        local selected=value%10;value=math.floor(value/10)
        for d=0,9 do
            local prefix=obj.part..'LCD'..digit..'_'..d
            if d~=selected then hide(prefix)
            else
                local x=if digit==0 then 0 elseif digit==1 then -.45 else -(digit-2)*.6666
                move(prefix,mx.multiply(root,mx.translation(V(x,0,.012))))
            end
        end
    end
end
-- ape_motion.c's time-rated pairs: celebrate, then matching FLY loop.
function M.finish(timer,limit,monkey)
    local rating=if timer>.8*limit then 0 elseif timer>.6*limit then 1 elseif timer>.4*limit then 2 elseif timer>.2*limit then 3 else 4
    local clips=require('monkey_appearance').get(monkey).animations;local first=clips[7][rating*2+1].name
    return {clip=first,fly=clips[7][rating*2+2].name,length=clips.lengths[first],rating=rating}
end
return M
