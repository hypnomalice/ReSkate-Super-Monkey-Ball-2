-- What Super Monkey Ball throws about as the ball hits things and rolls fast, ported from its
-- decompilation (ball.c func_8003C550 and func_8003D3C4, effect.c): sparks (ET_COLI_PARTICLE), crash
-- stars (ET_COLISTAR_PARTICLE) and the flash where it hit (ET_COLIFLASH), and a banana's trip into the
-- counter as it's collected (ET_HOLDING_BANANA, then ET_GET_BANANA). Each moves a game frame at a time,
-- in the game's units, falling the way the tilted stage's gravity does, and bouncing off the ground they
-- were thrown onto. Drawn with the overlay: lines for sparks, the game's own pictures for the rest.
local V = vector.create
local M = {}

local function len(v) return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z) end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function rnd() return math.random() end
local function jitter(scale) return V(rnd() * scale - scale / 2, rnd() * scale - scale / 2, rnd() * scale - scale / 2) end

local MOST_SPARKS, MOST_STARS = 220, 48

function M.new()
    return {sparks = {}, stars = {}, flashes = {}, held = {}, flying = {}}
end

-- A ground for what is thrown (raycast_stage_down's hit, as the game finds it every few frames): the
-- surface the ball stands on, when it does.
local function floor_of(ball, R)
    if ball.grounded and ball.normal then return {point = ball.pos - ball.normal * R, normal = ball.normal} end
    return nil
end

-- Kept on (or off) its ground: pushed out to `lift` above it, its speed into it turned round at 0.9
-- and its speed along it rubbed toward the ground's (still) by 0.03 a frame.
local function on_floor(p, lift)
    local f = p.floor
    if not f then return end
    local h = dot(p.pos - f.point, f.normal)
    if h > 0.5 then return end
    if h < lift then
        p.pos += f.normal * (lift - h)
        local into = dot(p.vel, f.normal)
        if into < 0 then
            p.vel += f.normal * -into
            p.vel -= p.vel * 0.03
            p.vel += f.normal * (-into * 0.9)
        end
    end
end

local function spark(fx, pos, vel, floor)
    if #fx.sparks >= MOST_SPARKS then table.remove(fx.sparks, 1) end
    table.insert(fx.sparks, {pos = pos, prev = pos, vel = vel, life = math.floor(15 + 45 * rnd()), c = {0.9, 0.8, 0.4}, floor = floor})
end

-- One game frame of the ball's: sparks off the ground when it rolls fast against it (func_8003D3C4), and
-- a hard knock's flash, stars and sparks (func_8003C550).
function M.ball_frame(fx, ball, R)
    local n = ball.touch_normal
    if not (ball.collided and n) then return end
    local contact = ball.pos - n * R
    local floor = floor_of(ball, R)
    local f26 = len(ball.vel) * 5
    if f26 > 1.5 then
        for _ = 1, math.floor(f26) do
            local f25 = rnd() * f26 * 0.1
            spark(fx, contact, (n + jitter(1.5)) * f25 + ball.vel * 0.85, floor)
        end
    end
    local h = ball.impact
    if not h then return end
    -- the ball's way along the surface, half of it, thrown with them
    local along = ball.vel * 0.5
    along -= n * dot(n, along)
    local count = math.min(32, math.floor(h / 0.0165))
    local f25 = h / 0.33 + 1
    local s = math.sqrt(10 * h)
    table.insert(fx.flashes, {pos = contact + n * 0.02, normal = n, scale = 0.25 * s, target = s, bright = 1, life = 12})
    for _ = 1, count // 2 do
        if #fx.stars >= MOST_STARS then table.remove(fx.stars, 1) end
        local vel = along + jitter(0.05) * f25 + n * (f25 * (rnd() * 0.055 + 0.015))
        table.insert(fx.stars, {pos = contact, vel = vel, life = math.floor(15 + 45 * rnd()), scale = 0, target = 1,
            turn = math.random(0, 0x7FFF), spin = math.random(0, 0xFFF) + 0x1000, tilt = math.random(0, 3), floor = floor})
    end
    for _ = 1, count - count // 2 do
        spark(fx, contact, along * 0.5 + jitter(0.05) * f25 + n * (f25 * (rnd() * 0.05 + 0.06)), floor)
    end
end

-- A banana collected: held over the ball for half a second, spinning up and shrinking to half, then
-- flown to the counter.
function M.collect(fx, banana, ball_pos, bunch, hud_only)
    if hud_only then
        -- World items are meshes. Once collected, use a small UI icon rather
        -- than a camera-facing picture hanging over the ball for half a second.
        table.insert(fx.flying,{from=banana,frames=20,done=0,turn=0,spin=0x800,scale=.35,bunch=bunch,hud=true})
        return
    end
    table.insert(fx.held, {off = banana - ball_pos, frames = 30, spin = 0, turn = 0, scale = 1, bunch = bunch})
end

-- One game frame of everything thrown. down: the way gravity pulls (the tilted stage's), unit length.
function M.frame(fx, down, ball_pos)
    for i = #fx.sparks, 1, -1 do
        local p = fx.sparks[i]
        p.prev = p.pos
        p.vel += down * 0.008
        p.vel *= 0.992
        p.pos += p.vel
        on_floor(p, 0.025)
        p.life -= 1
        -- The overlay uses ordinary alpha blending. Dimming an opaque streak's
        -- RGB turned it into a black line; keep its warm colour and fade alpha.
        if p.life <= 0 then table.remove(fx.sparks, i) end
    end
    for i = #fx.stars, 1, -1 do
        local p = fx.stars[i]
        p.vel += down * 0.004
        p.vel *= 0.985
        p.pos += p.vel
        p.spin -= p.spin // 32
        p.turn = (p.turn + p.spin) % 65536
        p.life -= 1
        if p.life < 24 then p.scale *= p.life / (1 + p.life) else p.scale += 0.3312 * (p.target - p.scale) end
        on_floor(p, 0.12 * p.scale)
        if p.life <= 0 then table.remove(fx.stars, i) end
    end
    for i = #fx.flashes, 1, -1 do
        local p = fx.flashes[i]
        p.scale += 0.1 * (p.target - p.scale)
        if p.life < 7.5 then p.bright *= (p.life - 1) / p.life end
        p.life -= 1
        if p.life <= 0 then table.remove(fx.flashes, i) end
    end
    for i = #fx.held, 1, -1 do
        local p = fx.held[i]
        p.frames -= 1
        if p.frames <= 0 then
            table.remove(fx.held, i)
            table.insert(fx.flying, {from = ball_pos + p.off, frames = math.floor(60 * (0.25 + 0.125 * rnd())), done = 0,
                turn = p.turn, spin = p.spin, bunch = p.bunch, scale = p.scale})
        else
            local height = 0.75 + 0.5 * ((30 - p.frames) / 30)
            p.off = V(p.off.x * 0.8, p.off.y + 0.2 * (height - p.off.y), p.off.z * 0.8)
            p.spin += (0x1000 - p.spin) / 8
            p.turn = (p.turn + p.spin) % 65536
            p.scale += 0.2 * (0.5 - p.scale)
        end
    end
    for i = #fx.flying, 1, -1 do
        local p = fx.flying[i]
        p.done += 1
        p.spin -= p.spin / 128
        p.turn = (p.turn + p.spin) % 65536
        if p.done >= p.frames then table.remove(fx.flying, i) end
    end
end

-- ---- drawing ------------------------------------------------------------------------------------------
local function rgba(r, g, b, a)
    local function c(x) return math.clamp(math.floor(x + 0.5), 0, 255) end
    return c(r) * 0x1000000 + c(g) * 0x10000 + c(b) * 0x100 + c(a)
end
local function cell_uv(index, cell, per_row)
    local c, r = index % per_row, index // per_row
    return {c * cell / 512, r * cell / 512, (c + 1) * cell / 512, (r + 1) * cell / 512}
end

-- eye: the camera; A: smb_assets (nil: sparks only); banana(d, p, at): draws a collected banana, at a
-- place in the world while it's held over the ball, or (at nil) on its way to the counter.
function M.draw(fx, d, eye, A, ball_pos, banana, radius)
    local function in_front(point)
        if not radius then return true end
        local ray=point-eye
        local length2=dot(ray,ray)
        if length2<1e-8 then return true end
        local t=dot(ball_pos-eye,ray)/length2
        if t<=0 or t>=1 then return true end
        local offset=eye+ray*t-ball_pos
        return dot(offset,offset)>radius*radius
    end
    for _, p in fx.sparks do
        if not in_front(p.pos) then continue end
        -- a streak from where it is back past where it was (effect_coli_particle_draw), wider near
        local tail = p.prev + (p.prev - p.pos) * 0.5
        local dist = len(p.pos - eye)
        local width = (if dist > 3 then 1.5 else 4.5 - dist) * 1.6
        local r, g, b = 255 * p.c[1], 255 * p.c[2], 255 * p.c[3]
        local mid = (p.pos + tail) * 0.5
        local fade=math.clamp(p.life/24,0,1)
        d:world_line(p.pos, mid, {colour = rgba(r, g, b, 255*fade), thickness = width})
        d:world_line(mid, tail, {colour = rgba(r, g * 0.8, b * 0.4, 150*fade), thickness = width * 0.8})
    end
    if not A then return end
    if A.star then
        local S = A.star
        for _, p in fx.stars do
            if p.scale > 0.02 then
                local frame = p.tilt * S.spins + (p.turn * S.spins // 65536) % S.spins
                d:world_image("smb_assets/stars.png", p.pos, S.size * p.scale, {uv = cell_uv(frame, S.cell, S.per_row)})
            end
        end
    end
    for _, p in fx.flashes do
        -- the flash lies on the surface it hit; seen across it, it is narrower and fainter
        local toward = eye - p.pos
        local l = len(toward)
        local facing = if l > 1e-3 then math.abs(dot(toward / l, p.normal)) else 1
        if l < 24 then
            local a = p.bright * (if l > 16 then (24 - l) / 8 else 1) * (0.35 + 0.65 * facing)
            d:world_image("smb_assets/flash.png", p.pos, 2 * p.scale * (0.45 + 0.55 * facing), {colour = rgba(255, 255, 255, 230 * a)})
        end
    end
    for _, p in fx.held do banana(d, p, ball_pos + p.off) end
    for _, p in fx.flying do banana(d, p, nil) end
end

return M
