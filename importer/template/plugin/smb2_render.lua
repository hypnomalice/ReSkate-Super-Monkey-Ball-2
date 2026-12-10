-- Interpolate presentation only. Physics, collision, camera logic and timers stay at 60 Hz.
local M = {}
local ape_motion=require("ape_motion")
function M.capture(ball, camera, facing)
    return {ball = table.clone(ball), camera = table.clone(camera), facing = facing}
end
function M.sample(previous, ball, camera, facing, alpha)
    local b,c = table.clone(ball),table.clone(camera)
    if not previous then return b,c,facing end
    alpha = math.clamp(alpha,0,1)
    local function mix(a,z) return a+(z-a)*alpha end
    b.pos = mix(previous.ball.pos,ball.pos)
    b.tilt = mix(previous.ball.tilt,ball.tilt)
    b.rot_x,b.rot_z = mix(previous.ball.rot_x,ball.rot_x),mix(previous.ball.rot_z,ball.rot_z)
    b.axis = mix(previous.ball.axis,ball.axis)
    b.ape=ape_motion.sample(previous.ball.ape,ball.ape,alpha)
    c.eye,c.look = mix(previous.camera.eye,camera.eye),mix(previous.camera.look,camera.look)
    return b,c,mix(previous.facing,facing)
end
return M
