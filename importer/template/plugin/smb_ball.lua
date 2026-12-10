-- SMB2 city adaptation. References: smb2-decomp/src/main_loop/{world,ball,stcoli}.c.
-- The ball, as Super Monkey Ball 2 moves it, using the decompilation's
-- world_sub_input_main (the stage tilt), handle_ball_linear_kinematics (gravity through the tilt) and
-- collide_ball_with_plane (pushing out of a surface, friction and the bounce), at the game's 60 steps a
-- second, in its units (a metre each: the ball is half a metre across its radius).
--
-- SMB tilts the stage under a still gravity; skate.'s city can't tilt, so gravity tilts instead: the
-- same thing, seen from the stage. SMB collides the ball with its stage's triangles; here the surfaces
-- come from rays into skate.'s world collision, each found surface treated as SMB treats a triangle's face
-- (a plane through the hit, its normal from two more rays beside it), or, at an edge or a corner, as it
-- treats an edge or a vertex (the normal from the hit to the ball's centre).
local V = vector.create
local UP = V(0, 1, 0)
local ZERO = V(0, 0, 0)
local M = {}

M.RADIUS = 0.5                -- ballPhysicsParams[0].ballRadius
M.GRAVITY = 0.009799991734325886 -- physical_ball_size[0], units per 60 Hz frame squared
M.RESTITUTION = 0.5           -- .restitution
M.FRICTION = 0.01             -- init_physball_from_ball (not Target)
M.MAX_TILT = math.rad(23)     -- world_sub_init: maxTilt for everything but Fight
M.TILT_EASE = 0.2             -- world_sub_input_main: the tilt moves a fifth of the way a frame
local EPS = 1.1920929e-07

local function len(v) return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z) end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function cross(a, b) return V(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) end
local function norm(v)
    local l = len(v)
    return if l > 1e-9 then v / l else ZERO
end
local function rotate(v, axis, angle)
    local c, s = math.cos(angle), math.sin(angle)
    return v * c + cross(axis, v) * s + axis * (dot(axis, v) * (1 - c))
end
M.len, M.dot, M.cross, M.norm = len, dot, cross, norm

function M.new(centre)
    return {
        pos = centre, prev = centre, vel = ZERO, mps = ZERO,
        tilt = ZERO,           -- the gravity's lean (world, horizontal): SMB's xrot/zrot, seen from the stage
        world_up = UP, rot_x = 0, rot_z = 0,
        collided = false,      -- BALL_FLAG_00: touched something last frame
        grounded = false, ground_y = centre.y - M.RADIUS, normal = UP,
        air = 0,               -- frames since it last touched ground
        hardest = 0,           -- hardestColiSpeed this frame (negative: into the surface)
        hit = nil, sound_hit = nil,
        contacts = {},
        axis = norm(V(0.3, 0.5, 0.8)), -- the coloured half's way (ball->unk30's z), turned as it rolls
        spin = 0, spin_axis = V(1, 0, 0),
    }
end

-- The stick into the tilt: SMB turns the stick's two axes into rotations about the camera's right
-- (forward/back, 23 degrees at full) and forward (left/right), composes them and eases toward it.
-- stick_x right, stick_y forward (away from the camera), each -1..1; forward and right the camera's, flat.
function M.input(b, stick_x, stick_y, forward, right, challenge)
    local s16 = math.pi / 32768
    local function trunc(v) return if v < 0 then math.ceil(v) else math.floor(v) end
    local ax = trunc(math.clamp(stick_x, -1, 1) * M.MAX_TILT / s16) * s16
    local ay = trunc(math.clamp(stick_y, -1, 1) * M.MAX_TILT / s16) * s16
    -- Rz(ax) then Rx(ay) applied to up: (-sin ax, cos ax cos ay, cos ax sin ay), in the camera's frame.
    local target = right * math.sin(ax) + UP * (math.cos(ax) * math.cos(ay)) + forward * (math.cos(ax) * math.sin(ay))
    -- SMB2 eases all three components and normalizes its stored up vector every frame.
    local up = b.world_up + (target - b.world_up) * M.TILT_EASE
    b.rot_x = trunc(math.atan2(up.z, up.y) / s16) * s16
    b.rot_z = -trunc(math.atan2(up.x, math.sqrt(up.z*up.z + up.y*up.y)) / s16) * s16
    b.world_up = norm(up)
    -- Linear kinematics uses inverse Rx/Rz, rather than the quaternion gravity used elsewhere.
    b.tilt = if challenge then V(b.world_up.x,0,b.world_up.z) else V(-math.sin(b.rot_z)*math.cos(b.rot_x),0,math.sin(b.rot_x))
end

-- Retail stcoli rounds each single-precision product before the two sums.
local function f32(x) return V(x,0,0).x end
local function madd(v,n,k) return V(v.x+n.x*k,v.y+n.y*k,v.z+n.z*k) end
local function plane_dot(a,b)
    return f32(f32(a.z*b.z)+f32(f32(a.x*b.x)+f32(a.y*b.y)))
end
local function collide_plane(b, point, n)
    local plane_dist = plane_dot(b.pos-point,n)
    if plane_dist > M.RADIUS then return end
    b.pos += n*f32(M.RADIUS-plane_dist)
    local vel=b.vel
    local normal_speed=plane_dot(n,vel)
    if normal_speed < -EPS and M.RESTITUTION > EPS then
        if normal_speed < b.hardest then b.hardest=normal_speed end
        if not b.touched then
            local parallel=vel-n*normal_speed
            vel-=parallel*f32(M.FRICTION)
        end
        if normal_speed >= -5*M.GRAVITY then
            vel-=n*normal_speed
        else
            local adjusted=f32(normal_speed+5*M.GRAVITY)
            vel=madd(vel,n,5*M.GRAVITY)
            vel=madd(vel,n*adjusted,-(1+M.RESTITUTION))
        end
        b.vel=vel
    end
    b.touched = true
    if n.y > 0.45 then
        b.grounded = true
        b.normal = n
        b.ground_y = point.y
    end
end

-- Two directions square to d.
local function across(d)
    local a = if math.abs(d.y) < 0.9 then norm(cross(d, UP)) else norm(cross(d, V(1, 0, 0)))
    return a, cross(d, a)
end

-- The directions felt for surfaces each tick: straight down and up, eight ways round, four ways down
-- and out (so a wall at any angle is met by a ray within 22.5 degrees of square to it), and the way the
-- ball is going (so nothing is passed through at speed).
local AROUND = {}
for i = 0, 7 do
    local a = i * math.pi / 4
    table.insert(AROUND, V(math.sin(a), 0, math.cos(a)))
end
local DOWN_OUT = {norm(V(1, -1, 0)), norm(V(-1, -1, 0)), norm(V(0, -1, 1)), norm(V(0, -1, -1))}
-- And the ground round the ball, felt straight down from beside it (a ring, and a line ahead the way it
-- goes): kerbs, steps, ledges and rails too low or thin for the rays from the centre, whose edges SMB
-- collides as it collides a triangle's edges and corners. Each is a point (the normal from it to the ball's centre),
-- so the ball rides up a kerb's edge as the game's ball rides up an edge, rather than stopping at its face.
local FAN = 21 -- rays in the fan across the way, 6.5 degrees apart
local RING = {}
for i = 0, 7 do
    local a = (i + 0.5) * math.pi / 4
    table.insert(RING, V(math.sin(a), 0, math.cos(a)) * 0.36)
end

-- skate.'s world has no triangles a plugin can read, so each tick the ball feels round itself with rays
-- (ReSkate allows a plugin 64 a tick, so the rays are spent once a tick, not once a game frame), and
-- keeps what it finds as SMB keeps a stage's triangles near the ball: a face (a plane through a point,
-- its normal from two more rays beside the first) or, where those don't agree, an edge or a corner (a
-- point: SMB's edge and vertex collisions). The game frames of the tick then collide with those.
-- cast(from, to) -> hit or nil; budget: the most rays to spend; reach: how far the ball can go this tick.
function M.feel(b, cast, budget, reach, trace)
    local spent = 0
    local available = true
    local function ray(from, to)
        if spent >= budget then return nil end
        spent += 1
        return cast(from, to)
    end
    local found = {}
    local centre = b.pos
    local function feel(d, far)
        local hit, n
        if trace then
            if spent >= budget then return end
            spent += 1
            local result = trace(centre, centre + d * far)
            if not result or result.status == "unavailable" then available = false; return end
            if result.status ~= "hit" then return end
            hit = result.position
            if result.normal_available then n = norm(result.normal) else available = false; return end
            if dot(n, d) > 0 then n = -n end
        else
            hit = ray(centre, centre + d * far)
        end
        if not hit then return end
        if not n and spent + 2 <= budget then
            local a, c = across(d)
            local o1, o2 = centre + a * 0.12, centre + c * 0.12
            local h1 = ray(o1, o1 + d * (far + 0.4))
            local h2 = ray(o2, o2 + d * (far + 0.4))
            if h1 and h2 then
                n = norm(cross(h1 - hit, h2 - hit))
                if dot(n, d) > 0 then n = -n end
                -- Rays that found different surfaces (an edge between them) give a normal that doesn't
                -- face back along the ray: an edge, then.
                if dot(n, -d) < 0.35 then n = nil end
            end
        end
        -- A face found by a ray that isn't square to it: is the face under the ball (where the ball's
        -- centre would meet it, straight in), or only somewhere off to the side (a kerb's front seen
        -- from above it)? SMB only collides a face where the ball is over it; elsewhere its edge.
        if n and dot(-d, n) < 0.97 and spent < budget then
            local square = ray(centre, centre - n * (far + 0.2))
            if square and math.abs(dot(square - hit, n)) < 0.03 then
                hit = square
            else
                n = nil
            end
        end
        if n then
            -- the same face found by another ray already: once is enough (friction is once a face)
            for _, c in found do
                if c.normal and dot(c.normal, n) > 0.995 and math.abs(dot(hit - c.point, c.normal)) < 0.02 then return end
            end
            table.insert(found, {point = hit, normal = n})
        else
            table.insert(found, {point = hit})
        end
    end
    local function feel_edge(d, far)
        local hit = ray(centre, centre + d * far)
        if hit then table.insert(found, {point = hit}) end
    end
    local r = M.RADIUS + 0.03 + reach
    feel(V(0, -1, 0), r + 0.1)
    b.below = found[1] -- the ground just under it, when the ray down found it (its shadow's)
    if len(b.vel) > 0.02 then feel(norm(b.vel), M.RADIUS + 0.05 + reach * 1.5) end
    for _, d in AROUND do feel(d, r) end
    for _, d in DOWN_OUT do feel(d, r * 1.1) end
    -- the ground beside and ahead, down from the centre's height
    -- (from the ball's top, so a rail or a ledge at any height within the ball is found: its top)
    local low = 2 * M.RADIUS + 0.35 + reach
    local function feel_down(off)
        local from = centre + off + UP * (M.RADIUS * 0.95)
        local hit = ray(from, from - UP * low)
        if hit and hit.y > centre.y - M.RADIUS - 0.02 and hit.y < centre.y + M.RADIUS * 0.9 then table.insert(found, {point = hit}) end
    end
    local flat = V(b.vel.x, 0, b.vel.z)
    if len(flat) > 0.01 then
        local ahead = norm(flat)
        for _, k in {0.22, 0.4, 0.58} do feel_down(ahead * (k + reach)) end
    end
    for _, off in RING do feel_down(off) end
    -- Rails, bars and posts across the way: thin things the rays above pass between. A fan of rays in
    -- the upright plane the ball moves in, from below it to above, a third of the fan a tick (they
    -- don't move), what they find kept for a few ticks.
    b.tick = (b.tick or 0) + 1
    local kept = {}
    for _, c in b.kept or {} do
        if b.tick - c.tick < 9 and len(c.point - centre) < M.RADIUS + 1.5 then table.insert(kept, c) end
    end
    if len(flat) > 0.01 then
        local ahead = norm(flat)
        for k = b.tick % 3, FAN - 1, 3 do
            local e = math.rad(-70 + 130 * k / (FAN - 1))
            local d = ahead * math.cos(e) + UP * math.sin(e)
            local hit = ray(centre, centre + d * (M.RADIUS + 0.05 + reach))
            if hit then table.insert(kept, {point = hit, tick = b.tick}) end
        end
    end
    b.kept = kept
    for _, c in kept do table.insert(found, {point = c.point}) end
    feel(V(0, 1, 0), r)
    b.contacts = found
    b.reach = reach
    return spent, available
end

-- One game frame (1/60 s), against what feel() found; forward = the camera's, flat.
function M.frame(b, forward, solver)
    b.prev = b.pos
    b.hardest = 0
    -- handle_ball_linear_kinematics: gravity through the tilt
    local t2 = dot(b.tilt, b.tilt)
    local accel = b.tilt * M.GRAVITY - UP * (M.GRAVITY * math.sqrt(math.max(0, 1 - t2)))
    if b.goal_gravity~=nil then accel=UP*(M.GRAVITY*b.goal_gravity) end
    if b.collided then
        -- rolling back toward the camera, gravity's pull is eased (up to 65% off)
        local h = V(b.vel.x, 0, b.vel.z)
        if dot(h, h) > EPS then
            local f1 = dot(norm(h), forward)
            if f1 < 0 then accel = accel * (1 - 0.65 * -f1) end
        end
    end
    b.vel = b.vel + accel
    b.pos = b.pos + b.vel

    -- collide_ball_with_stage: every face, edge and corner near enough
    b.touched, b.grounded = false, false
    b.hard_normal = nil
    local hardest_seen = 0
    if solver then solver(b) else
    for _, c in b.contacts or {} do
        local n = c.normal
        if n then
            -- a face: only near where it was found (it stops somewhere)
            local off = (b.pos - c.point) - n * dot(b.pos - c.point, n)
            if len(off) > 0.75 + (b.reach or 0) then n = nil end
        else
            local d = b.pos - c.point
            if len(d) < M.RADIUS and len(d) > 1e-4 then n = d / len(d) end
        end
        if n then
            collide_plane(b, c.point, n)
            if b.hardest < hardest_seen then hardest_seen = b.hardest; b.hard_normal = n end
        end
    end
    end
    b.collided = b.touched
    b.air = if b.grounded then 0 else b.air + 1
    -- BALL_FLAG_05: a hard knock (update_ball_ape_transform), and how hard, for the shake and the ape
    b.hit = if b.hardest < -0.11 * 0.9 then -b.hardest else nil
    -- and BALL_FLAG_27..31: a knock to be heard (from 0.055 a frame into the surface)
    b.sound_hit = if b.collided and b.hardest < -0.055 then -b.hardest else nil
    -- BALL_FLAG_02: a knock that throws out stars and sparks (func_8003C550), from 0.11 a frame
    b.impact = if b.collided and b.hardest < -0.11 then -b.hardest else nil
    -- the surface it pressed on hardest (ball->unk114, turned out of the surface), or the ground
    b.touch_normal = b.hard_normal or (if b.grounded then b.normal else nil)

    -- handle_ball_rotational_kinematics: rolling turns the ball about the surface's normal crossed with
    -- the way it went, a radian a radius; in the air it keeps turning as it last did.
    local moved = b.pos - b.prev - (b.surface_motion or ZERO)
    local touch_n = b.hard_normal or (if b.grounded then b.normal else nil)
    if b.collided and touch_n then
        local axis = cross(touch_n, moved)
        local l = len(axis)
        if l > 1e-7 then
            b.spin_axis, b.spin = axis / l, (l / M.RADIUS) * (2 / math.pi)
        else
            b.spin = 0
        end
    end
    if b.spin and b.spin > 0 then
        b.axis = norm(rotate(b.axis, b.spin_axis, b.spin))
    end
    b.mps = b.vel * 60 -- the velocity in metres a second, for the rest of the plugin
end
M.collide_plane=collide_plane

-- The ape's speed for his animations (func_80036CAC: the rolling contact's speed, times 1.5), in the
-- tables' km/h (units a frame times 216).
function M.ape_speed(b)
    local h = V(b.vel.x, 0, b.vel.z)
    if len(h) < 0.00027777777 then return 0 end
    return len(b.vel) * 216
end

-- func_80036EB8: teetering on an edge. Rays down at four points round the ball, in the ape's frame
-- (ahead 0.3, behind 0.25, and to each side 0.2, a little ahead): one with nothing below, or a drop of
-- more than a metre, and he braces that way. Returns 0 ahead, 1 behind, 2 left, 3 right, or nil.
function M.teeter(b, cast, facing)
    local ahead = norm(V(facing.x, 0, facing.z))
    if len(ahead) < 0.5 then return nil end
    local side = V(ahead.z, 0, -ahead.x)
    local below = cast(b.pos, b.pos - UP * 30)
    if not below then return nil end
    local points = {ahead * 0.3, ahead * -0.25, ahead * 0.1 - side * 0.2, ahead * 0.1 + side * 0.2}
    for i, p in points do
        local from = b.pos + p
        local hit = cast(from, from - UP * 30)
        if not hit or hit.y < below.y - 1.0 then return i - 1 end
    end
    return nil
end

return M
