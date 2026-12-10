-- Source camera.c: goal-relative replay shot and ringout modes 5/7/8.
local smb=require('smb_ball')
local result_camera=require('stage_result_camera')
local replay=require('stage_replay')
local V=vector.create
local M={}
function M.new(history,playback,goal,seed,goal_matrix)
    local function random()
        seed=(1664525*seed+1013904223)%4294967296
        return seed/4294967296
    end
    local first=replay.at(history,playback.first)
    local last=replay.at(history,playback.last)
    local target=first.b.pos
    local camera={look=target,velocity=V(0,0,0),kind=playback.kind,shot=playback.shot,goal=goal}
    if playback.kind=='goal' then
        camera.offset=V((2+random())*(if random()<.5 then -1 else 1),1+5*random(),4*(random()-.5))
        camera.distance=camera.offset.y+.5*(.5+random())
        if goal_matrix then camera.local_offset=camera.offset;camera.offset=require("stage_math").direction(goal_matrix,camera.local_offset) end
        local anchor=goal or last.b.pos
        camera.eye=anchor+camera.offset+smb.norm(anchor+camera.offset-target)*camera.distance
    else
        local fraction=if playback.shot==1 then .75+.25*random() else .25*random()
        local frame=math.clamp(playback.last-math.floor(fraction*(playback.last-playback.first)),playback.first,playback.last)
        local anchor=replay.at(history,frame).b.pos
        local yaw=random()*math.pi;local radius=if playback.shot==1 then 3 else 1
        local offset=V((math.cos(yaw)+math.sin(yaw))*radius,radius,(math.cos(yaw)-math.sin(yaw))*radius)
        camera.eye=anchor+offset
        local sight=target-camera.eye
        local horizontal=vector.magnitude(V(sight.x,0,sight.z))
        if sight.y>math.max(1,horizontal) then
            camera.eye=first.cam.eye
        end
        local delta=camera.eye-target;local size=vector.magnitude(delta)
        if size>1e-7 and delta.y/size>.9659258263 then
            local flat=smb.norm(V(delta.x,0,delta.z))*.2588190451*delta.y
            camera.eye=V(target.x+flat.x,camera.eye.y,target.z+flat.z)
        end
        local future=replay.at(history,math.min(playback.last,playback.first+60))
        camera.velocity=(future.b.pos-target)/math.max(1,future.frame-first.frame)
    end
    return camera
end
function M.step(camera,ball,goal,goal_matrix)
    if camera.local_offset and goal_matrix then camera.offset=require("stage_math").direction(goal_matrix,camera.local_offset) end
    if camera.kind=='goal' then
        if ball.goal_gravity==1 then result_camera.lift(camera,ball.pos);return end
        local anchor=(goal or camera.goal or ball.pos)+camera.offset
        camera.eye=anchor+smb.norm(anchor-ball.pos)*camera.distance
        camera.look=ball.pos
    else
        camera.velocity*=V(.97,.955,.97)
        camera.eye+=camera.velocity
        camera.look+=(ball.pos-camera.look)*.15
    end
end
return M
