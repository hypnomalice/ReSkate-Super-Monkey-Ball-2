-- SMB2 normal-stage gameplay camera (modes 75/76), camera.c at the pinned source revision.
-- Stage 346 and the minigame cameras are deliberately outside this city mode.
local V = vector.create
local UP = V(0,1,0)
local S16 = math.pi / 32768
local M = {LOOK_HEIGHT = 0.98, PITCH = -0xB00}
local function trunc(v) return if v < 0 then math.ceil(v) else math.floor(v) end
local function wrap(v) return (trunc(v) + 32768) % 65536 - 32768 end
local function atan(x,z) return wrap(math.round(math.atan2(x,z) / S16)) end
local function length(v) return math.sqrt(v.x*v.x + v.y*v.y + v.z*v.z) end
local function orbit(look,yaw,pitch,distance)
    local y,p = yaw*S16,pitch*S16
    return look + V(math.cos(p)*math.sin(y),-math.sin(p),math.cos(p)*math.cos(y))*distance
end
function M.new(position,heading)
    local look = position + UP*M.LOOK_HEIGHT
    local yaw = wrap(atan(heading.x,heading.z)-32768)
    return {look=look,tail=orbit(look,yaw,0,3),eye=look+V(math.sin(yaw*S16)*3,1,math.cos(yaw*S16)*3),
        yaw=yaw,pitch=0,turn=0,frames=0,standstill=0}
end
function M.frame(c,b,facing,standing,sid)
    local look_height=if sid==346 then .8 else M.LOOK_HEIGHT
    local pitch_bias=if sid==346 then 0 else 0x200
    local default_pitch=if sid==346 then -0x900 else M.PITCH
    c.frames += 1
    c.standstill = math.clamp(c.standstill + (if standing then 1 else -1),0,60)
    local rope = c.tail-c.look
    local size = length(rope)
    rope = if size > 1e-7 then rope/size else V(1,0,0)
    local held = c.look+rope*0.75
    c.look = b.pos+UP*look_height
    local d = c.look-held
    local pitch = if c.frames < 60 then 0 else atan(d.y,math.sqrt(d.x*d.x+d.z*d.z))
    local yaw = atan(d.x,d.z)-32768
    local turn = trunc(wrap(yaw-c.yaw)*0.6)
    yaw = c.yaw+math.clamp(turn,-0x1A0,0x1A0)
    if b.collided then
        local speed = length(b.vel)
        local flat_speed = math.sqrt(b.vel.x*b.vel.x+b.vel.z*b.vel.z)
        local blend = math.clamp((flat_speed-0.23148148148148145)/0.1388888888888889,0,1)
        local ape = atan(facing.x,facing.z)-32768
        local moving = atan(b.vel.x,b.vel.z)-32768
        local toward = wrap(ape+wrap(moving-ape)*blend)
        local deadband = trunc(4096*(1-c.standstill/60))
        turn = wrap(toward-yaw)
        turn = if turn > deadband then turn-deadband elseif turn < -deadband then turn+deadband else 0
        -- Preserve the source's middle-speed branch, even though it is discontinuous.
        local scale = if speed < 10/54 then 1 elseif speed < 15/54 then (speed-10/54)/(5/54) else 0
        turn = trunc(turn*scale)
        yaw += math.floor(turn/128) -- arithmetic right shift, including negative values
    end
    yaw = c.yaw+math.clamp(wrap(yaw-c.yaw),-0x300,0x300)
    pitch = math.clamp(pitch,pitch_bias-0x3000,pitch_bias+0x3000)
    c.pitch *= if c.pitch < 0 then 0.99 else 0.95
    c.pitch += 0.2*(pitch-c.pitch)
    -- unkC0 is float; the transform uses the signed-16 temporary.
    local p = trunc(c.pitch)
    c.tail = orbit(c.look,yaw,p,3)
    c.turn,c.yaw = wrap(yaw-c.yaw),wrap(yaw)
    c.eye = orbit(c.look,c.yaw,p+default_pitch,math.sqrt(10))
end
return M
