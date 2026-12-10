-- Monkey Ball: roll round skate.'s city as a monkey in a clear ball.
--
-- The ball moves as Super Monkey Ball moves it (smb_ball.lua: the game's own tilt, gravity, bounce,
-- friction and spin, ported from its decompilation), against skate.'s world found by rays. The camera is
-- the game's own (camera_func_level_main: three behind and one above, dragged round behind the way you
-- roll, 60 degrees high), and the stage tilts on screen six tenths of the way, as the game shows it.
-- The skater, hidden with its board, is kept behind the camera so the world keeps loading round the ball.
-- AiAi, the transparent ball and items share a world-placed 3D model from your disc.
-- HUD, sounds and stage music also come from your SMB2 files. Legacy picture fallbacks
-- remain for older runtimes; this private build uses the supplied custom renderer.
local smb = require("smb_ball")
local smb2_camera = require("smb2_camera")
local smb2_input = require("smb2_input")
local smb2_render = require("smb2_render")
local ape_motion = require("ape_motion")
local effects = require("effects")
local hud = require("hud")
local appearance=require("monkey_appearance")
local voices=require("monkey_voices")
local V = vector.create
local UP = V(0, 1, 0)
local ZERO = V(0, 0, 0)
local MODEL = "viewmodel/monkey.rsvm"
local len, norm, cross, dot = smb.len, smb.norm, smb.cross, smb.dot
local R = smb.RADIUS
local TAU = 2 * math.pi
local S16 = math.pi / 32768 -- the game's angles: 65536 to a turn

local function flat(v) return V(v.x, 0, v.z) end
local function rotate(v, axis, angle)
    local c, s = math.cos(angle), math.sin(angle)
    return v * c + cross(axis, v) * s + axis * (dot(axis, v) * (1 - c))
end
local function clampv(v, most) return V(math.clamp(v.x, -most, most), math.clamp(v.y, -most, most), math.clamp(v.z, -most, most)) end
local function wrap16(a) return ((a + 32768) % 65536) - 32768 end
local function atan16(x, z) return math.atan2(x, z) / S16 end -- mathutil_atan2(x, z), in the game's units

-- What smb_assets/ holds (tools/smb/assets.py writes this beside it); nil when it hasn't been made.
local A = nil
do
    local ok, found = pcall(require, "smb2_assets")
    if ok and type(found) == "table" then A = found end
end

-- ---- the player's choices -------------------------------------------------------------------------
local defaults = {bananas = true, sounds = true, volume = 0.8, announcer = 1, effects = 1, hud_scale = 1, music = true, music_volume = .45, rolling_volume = .7,stage_lives=3,stage_continues=5,rumble=true,monkey="aiai",ball_r=0,ball_g=.8,ball_b=0}
local options = {}
do
    local kept = reskate.storage.get("options_v6")
    for key, value in defaults do
        options[key] = if type(kept) == "table" and type(kept[key]) == type(value) then kept[key] else value
    end
end
options.monkey=appearance.id(options.monkey)
local function keep() reskate.storage.set("options_v6", options) end

local stage_player
local cabinet
local S = {} -- the run's state (reset_state, below)
local music_player=require("music").new(reskate,require("smb2_music"),function() return options end)
local rolling_player=require("rolling").new(reskate,function() return options end)
local function refresh_rolling()
    rolling_player:update(S.playing and S.phase=="play" and not S.fall and not S.waiting
        and reskate.time.now()>=(S.frozen_until or 0),S.b)
end

-- ---- sounds -----------------------------------------------------------------------------------------
local sound_at = {} -- name -> when it last started (a sound doesn't start over itself)
-- Direct playback preserves the original cues without the city's voice reverb or distance mix.
local NARRATOR = {bonus_finish=true,ready=true,go=true,fallout=true,timeover=true,hurry=true,goal=true,gameover=true,perfect=true,fall_nar=true,continue=true}
local active_sounds = {}
local last_audio_error=nil
local audio_error_at={}
local function audio_failure(file,why)
    last_audio_error=file..': '..tostring(why)
    local now=reskate.time.now()
    if not audio_error_at[file] or now-audio_error_at[file]>10000 then
        reskate.log('SMB2 sound could not play: '..last_audio_error,'warn');audio_error_at[file]=now
    end
end
local function gain(base, category)
    return if options.sounds then math.clamp(base * options.volume * options[category],0,1) else 0
end
local function refresh_volume()
    refresh_rolling()
    if not reskate.audio then return end
    for id,voice in active_sounds do
        local ok,found=pcall(reskate.audio.set,id,{volume=gain(voice.base,voice.category)})
        if not ok or not found then active_sounds[id]=nil end
    end
end
local function cue(file,base,category,part)
    local opts=part or {}
    opts.clear=true;opts.volume=gain(base,category)
    local ok,id,why=pcall(reskate.audio.play,file,opts)
    if ok and type(id)=='number' then active_sounds[id]={base=base,category=category};return true end
    audio_failure(file,if ok then why or 'no voice was returned' else id)
    return false
end
local last_sound_cleanup=0
local function play(name, volume, gap_ms)
    if not (options.sounds and A and A.sounds and reskate.audio) then return end
    if not A.sounds[name] then audio_failure(name,'cue is missing from the imported sound list');return end
    local now=reskate.time.now()
    if now-last_sound_cleanup>2000 then refresh_volume();last_sound_cleanup=now end
    if sound_at[name] and now-sound_at[name]<(gap_ms or 80) then return end
    sound_at[name]=now
    local monkey=if stage_player and stage_player.active then stage_player.monkey else S.monkey
    local file=voices[appearance.id(monkey)][name] or ("smb_assets/"..name..".wav")
    cue(file,volume or 1,if NARRATOR[name] then "announcer" else "effects")
end
local function count_aloud(n,scale)
    if not (options.sounds and A and A.count and reskate.audio) then return end
    cue("smb_assets/count.wav",scale or 1,"announcer",{from=n*A.count.slot,length=A.count.lengths[n+1]})
end
local function play_one(names, volume)
    play(names[math.random(1, #names)], volume, 0)
end

-- ---- the 3D monkey ----------------------------------------------------------------------------------
-- AiAi when his model is in viewmodel_aiai/ (yours to add, for yourself), else the plugin's own monkey.
-- Best is AiAi in the game's own ball (aiai_ball.rsvm: a see-through 3D ball round him, which needs a
-- ReSkate whose viewmodels can be see-through); a ReSkate that can't read it gets AiAi alone, the ball
-- drawn over him as a picture.
local CHOICES = {appearance.get(options.monkey).model}
local loaded_monkey=options.monkey
local model_ok, model_why = false, "this ReSkate has no reskate.viewmodel"
local choice = 0
local function load_next()
    if not reskate.viewmodel then return end
    while choice < #CHOICES do
        choice += 1
        local path = CHOICES[choice]
        local called, ok, why = pcall(reskate.viewmodel.load, path)
        model_ok, model_why = called and ok ~= false, if called then why else ok
        if model_ok then
            MODEL = path
            return
        end
    end
end
load_next()
local game_clips = nil -- AiAi's own animations, by the game's names, when his model has them
local ball_3d = false  -- the model has the game's ball round him, on its own bone
local function model_ready()
    if not model_ok then return false, nil end
    local ok, info = pcall(reskate.viewmodel.info)
    if ok and info and info.status == "failed" and choice < #CHOICES then
        -- (an older ReSkate refuses the see-through ball's file: the next one, then)
        reskate.log("Monkey Ball 2: " .. MODEL .. " didn't load (" .. tostring(info.why) .. "), trying the next")
        load_next()
        return false, nil
    end
    local ready = ok and info and info.status == "ready"
    if ready and game_clips == nil then
        game_clips = {}
        for _, c in info.clips or {} do game_clips[c.name] = true end
        if not game_clips.APE_KAMAE then game_clips = false end
        ball_3d = false
        for _, b in info.bones or {} do if b == "Ball" then ball_3d = true end end
    end
    return ready, info
end

-- ---- state ----------------------------------------------------------------------------------------
local function reset_state()
    S = {
        playing = false, last = nil, acc = 0, frames = 0,monkey=options.monkey,
        b = nil,                   -- the ball (smb_ball.lua)
        cam = nil,                 -- the game's camera: look, tail, yaw, pitch (camera_func_level_main)
        facing = V(0, 0, 1),       -- the way the monkey faces
        eye = nil, axes = nil, seen = true, fov = 60,
        started = 0, frozen_until = 0, said_go = false,
        fall = nil, safe = nil, safe_at = 0,
        clip = nil, clip_speed = 0, shake = 0, edge = nil, teeter_frames = 0,
        bananas = {}, got = 0, run = nil, result = nil, why = nil,
        rays = 0, look_at = 1, hidden_at = 0,
        fx = effects.new(),             -- sparks, crash stars, flashes, bananas on their way to the counter
        -- the game: SCORE, lives, the bananas toward the next 1UP, the big words on screen
        score = 0, lives = 3, hundred = 0, banners = {},
        game = nil,                     -- floors: {floor, start, heading, goal, total, got, planning}
        timer = nil, limit = 3600,      -- the floor's clock in game frames (60 seconds), nil when free
        phase = "play",                 -- "play", "goal", "out", "over"
    }
end
reset_state()

local function toast(text) reskate.ui.toast("Monkey Ball 2: " .. text) end
-- ReSkate allows 64 rays a tick: the ball's own come first, the rest is kept under that.
local RAY_LIMIT = 64
local function cast(from, to)
    if S.rays >= RAY_LIMIT then return nil end
    S.rays += 1
    return reskate.world.raycast(from, to)
end

-- Measured contact geometry from the custom runtime. No native body or solver is owned.
local function trace(from,to)
    if S.rays>=RAY_LIMIT then return {status="unavailable"} end
    S.rays+=1
    return reskate.world.trace(from,to)
end

-- The big words (hud.lua draws them): a kind, when it began, how many game frames it lasts.
local function banner(kind, frames, extra)
    local b = extra or {}
    b.kind, b.at, b.n = kind, reskate.time.now() + (b.delay_ms or 0), frames
    table.insert(S.banners, b)
end

-- ---- bananas ---------------------------------------------------------------------------------------
-- Sizes and spins as the game's (s_bananaInfos: a banana 0.5 across its radius, a bunch 0.75; they spin
-- 1024 and 768 of the game's angle a frame), standing where a banana would on the ground ahead.
-- Bananas as the game's stages lay them: in lines of a few, a unit apart, along the ground, with now and
-- then a bunch on its own. A line is planned ahead of the ball and set down a few a tick (a ray each).
local function plan_bananas(from, dir)
    S.banana_plan = S.banana_plan or {}
    local side = V(dir.z, 0, -dir.x)
    local at = from + dir * (8 + math.random() * 40) + side * ((math.random() * 2 - 1) * 14)
    if math.random() < 0.15 then
        table.insert(S.banana_plan, {at = at, bunch = true})
        return
    end
    local a = math.random() * TAU
    local way = V(math.sin(a), 0, math.cos(a))
    local count = math.random(3, 6)
    for i = 0, count - 1 do table.insert(S.banana_plan, {at = at + way * ((i - (count - 1) / 2) * 1.1), bunch = false}) end
end
local function place_planned()
    for _ = 1, 3 do
        if S.rays>=RAY_LIMIT then return end
        local p = S.banana_plan and table.remove(S.banana_plan, 1)
        if not p then return end
        -- Follow the nearby walking surface, rather than catching roofs, lamps or trees.
        local ground = trace(p.at + UP * 1.25, p.at - UP * 3)
        if ground.status=="hit" and ground.normal and ground.normal.y>=.75 then
            local hit=ground.position
            table.insert(S.bananas, {position = hit + UP * (if p.bunch then 0.36 else 0.26), bunch = p.bunch,
                radius = if p.bunch then 0.38 else 0.25, phase = math.random() * TAU, hidden = true, floor = p.floor})
            if p.floor and S.game then S.game.total += 1 end
        end
    end
end
local function tend_bananas(centre, dir)
    if not options.bananas then return end
    for i = #S.bananas, 1, -1 do
        local b = S.bananas[i]
        local d = len(b.position - centre)
        if d < R + b.radius then
            -- item_coin_collect: one, or ten for a bunch, and its sound
            -- item_coin_collect: one, or ten for a bunch (100 or 1000 points), toward the next 1UP
            S.face_until=reskate.time.now()+800
            S.got += if b.bunch then 10 else 1
            S.score += if b.bunch then 1000 else 100
            S.hundred += if b.bunch then 10 else 1
            if S.hundred >= 100 then
                S.hundred -= 100
                S.lives += 1
                banner("1up", 150)
            end
            play(if b.bunch then "bunch" else "banana", 0.8, 0)
            effects.collect(S.fx, b.position, centre, b.bunch, ball_3d)
            table.remove(S.bananas, i)
            if b.floor and S.game then
                S.game.got += 1
                if S.game.got >= S.game.total and S.game.total > 0 and not S.game.perfect then
                    S.game.perfect = true
                    banner("perfect", 150)
                    play("perfect", 1, 0)
                end
            end
        elseif d > 120 and not b.floor then
            table.remove(S.bananas, i)
        end
    end
    -- rolling free, bananas keep turning up ahead; on a floor, there are the floor's
    if not S.game and #S.bananas + #(S.banana_plan or {}) < 30 then plan_bananas(centre, dir) end
    place_planned()
    -- Behind something from the camera? A few a tick, in turn.
    if S.eye and #S.bananas > 0 then
        -- Each near one looked at in turn, several a tick (one ray each); one not yet looked at
        -- isn't shown, so none shows through a wall before it has been.
        local looked = 0
        for _ = 1, #S.bananas do
            if looked >= 10 or S.rays >= RAY_LIMIT then break end
            S.look_at = (S.look_at % #S.bananas) + 1
            local b = S.bananas[S.look_at]
            local d = len(b.position - S.eye)
            if d < 45 then
                looked += 1
                local query = trace(S.eye, b.position)
                b.hidden = query.status=="unavailable" or (query.status=="hit" and len(query.position-b.position)>b.radius*.5)
                b.seen_at = reskate.time.now()
            else
                b.hidden = true
            end
        end
    end
end

-- ---- the skater, kept out of sight -----------------------------------------------------------------
local function hide_rider(on)
    pcall(reskate.skater.hide, on)
    if on then
        local bones = {}
        for bone = 2, 15 do
            pcall(reskate.board.hide, bone)
            table.insert(bones, bone)
        end
        pcall(reskate.board.park, bones) -- wheels and trucks too
    else
        pcall(reskate.board.park, {})
        pcall(reskate.board.clear)
    end
end
-- Where the skater's feet are: its board, as drawn; else its body, a metre up.
local function skater_feet()
    local motion = reskate.board.motion()
    if motion and motion.place and motion.place.position then return motion.place.position end
    local s = reskate.skater.get()
    return s and (s.position - UP * 0.95)
end

-- ---- the game's camera ------------------------------------------------------------------------------
-- camera_func_level_main, one game frame: the camera looks at half a unit above the ball; a point three
-- behind it is dragged after the ball like a cart on a rope, and the camera turns (at most 512 a frame)
-- to look along the rope, and toward the way AiAi faces when he is a long way off it. Its pitch follows
-- the rope's (after the first second, at most 6144 either way), eased a fifth a frame, and it sits
-- sqrt(10) back along that, raised 3328 more: three behind and one above.
local camera_new = smb2_camera.new
-- Through the goal: the camera goes round the monkey as he celebrates (the game's goal camera).
local function camera_orbit(c, b)
    c.look = b.pos + UP * smb2_camera.LOOK_HEIGHT
    c.orbit = (c.orbit or c.yaw) + 96
    local sy, cy = math.sin(c.orbit * S16), math.cos(c.orbit * S16)
    local rx = -4200 * S16
    c.eye = c.look + V(math.cos(rx) * sy, -math.sin(rx), math.cos(rx) * cy) * 3.6
    c.tail = c.look + V(sy, 0, cy) * 3
    c.yaw, c.pitch, c.turn = c.orbit, 0, 0
end
local function camera_frame(c,b,facing)
    smb2_camera.frame(c,b,facing,len(b.vel)<0.00027777777)
end
-- ---- floors: a goal to reach ---------------------------------------------------------------------------
-- Super Monkey Ball's floors, in the city: from where you are, a goal (the game's own gate) somewhere
-- ahead, further each floor, bananas laid along the way, and 60 seconds on the clock. Through the goal:
-- GOAL!!, the score for the time left (u_give_points: a point for every hundredth of a second, doubled
-- with more than half the time left), and on to the next floor from there. Fall out or run out of time
-- and it costs a life, and the floor starts again; no lives left and it's GAME OVER.
local FLOOR_FRAMES = 3600 -- 60 seconds, as the game's floors
local AIMS = {0, 25, -25, 50, -50, 80, -80, 115}

-- The bananas along the way to the goal: a line every few metres, sideways or along, now and then a bunch.
local function lay_bananas(g)
    S.banana_plan = {}
    local route = g.goal.pos - g.start
    local length = len(flat(route))
    local along = norm(flat(route))
    local across = V(along.z, 0, -along.x)
    local k = 6
    while k < length - 4 do
        local base = g.start + along * k + across * (math.sin(k * 0.21) * 2.5)
        if math.random() < 0.12 then
            table.insert(S.banana_plan, {at = base, bunch = true, floor = true})
        else
            local way = if math.random() < 0.5 then along else across
            local count = math.random(3, 5)
            for i = 0, count - 1 do
                table.insert(S.banana_plan, {at = base + way * ((i - (count - 1) / 2) * 1.1), bunch = false, floor = true})
            end
        end
        k += 7 + math.random() * 5
    end
end

-- One try a tick at where the goal could go: on open ground (nothing over it), about as high as the start.
local function plan_goal_step()
    local g = S.game
    local p = g.planning
    if not p or S.rays > RAY_LIMIT - 4 then return end
    p.try += 1
    local distance = math.min(140, 30 + 10 * (g.floor - 1)) * (if p.try > #AIMS then 0.6 else 1)
    local a = math.rad(AIMS[(p.try - 1) % #AIMS + 1])
    local h = g.heading
    local dir = V(h.x * math.cos(a) - h.z * math.sin(a), 0, h.x * math.sin(a) + h.z * math.cos(a))
    local at = g.start + dir * distance
    local ground = cast(at + UP * 40, at - UP * 60)
    local ok = ground ~= nil and math.abs(ground.y - g.start.y) < distance * 0.5
    if ok then ok = cast(ground + UP * 0.3, ground + UP * 6) == nil end
    if ok or p.try >= 2 * #AIMS then
        if not ground then ground = g.start + dir * 12 end
        local facing = norm(flat(ground - g.start))
        if len(facing) < 0.5 then facing = dir end
        g.goal = {pos = ground, facing = facing, side = V(facing.z, 0, -facing.x), hidden = false}
        g.planning = nil
        lay_bananas(g)
    end
end
-- A floor begins (or begins again): the ball at its start, the clock full, FLOOR n, READY, GO.
local function begin_floor(again)
    local g = S.game
    local now = reskate.time.now()
    S.b = smb.new(g.start)
    S.previous = nil
    S.cam = camera_new(S.b.pos, g.heading)
    S.facing = g.heading
    S.safe = g.start
    S.fx = effects.new()
    S.fall = nil
    S.phase = "play"
    S.timer, S.limit = FLOOR_FRAMES, FLOOR_FRAMES
    S.hurried = false
    S.said_go = false
    g.got, g.perfect = 0, false
    if not again then
        g.goal, g.total = nil, 0
        g.planning = {try = 0}
        S.bananas = {}
        S.banana_plan = {}
    else
        -- the same goal; the floor's bananas laid again
        g.total = 0
        S.bananas = {}
        lay_bananas(g)
    end
    S.banners = {}
    banner("floor", 170, {floor = g.floor})
    S.ready_at = now + 2900
    S.frozen_until = now + 2900 + 1850
end

local function next_floor()
    local g = S.game
    g.floor += 1
    g.start = S.b.pos
    local h = flat(S.b.vel)
    g.heading = if len(h) > 0.01 then norm(h) else S.facing
    begin_floor(false)
end

-- Through the goal (the gate's plane, between its posts, from either side)?
local function through_goal(b)
    local g = S.game and S.game.goal
    if not g then return false end
    local before = dot(b.prev - g.pos, g.facing)
    local after = dot(b.pos - g.pos, g.facing)
    if (before < 0) == (after < 0) then return false end
    local off = b.pos - g.pos
    return math.abs(dot(off, g.side)) < 1.0 + R * 0.5 and off.y > -1 and off.y < 4
end

-- GOAL!!: the score for the time left (u_give_points: the hundredths of a second left, doubled with
-- more than half the time left), counted up on screen, then the next floor.
local function reach_goal(now)
    local g = S.game
    S.phase = "goal"
    S.goal_until = now + 6500
    S.cam.orbit = nil
    banner("goal", 360)
    play("goal", 1, 0)
    play(if math.random() < 0.5 then "goal_voice1" else "goal_voice2", 1, 0)
    local left = S.timer or 0
    local clear = math.floor(left * 100 / 60)
    local bonus = left > (S.limit or FLOOR_FRAMES) / 2
    local points = clear * (if bonus then 2 else 1)
    S.score += points
    local yellow = {255, 230, 30}
    banner("text", 240, {text = string.format("TIME BONUS  %d", clear), y = 360, colour = yellow, delay_ms = 1500})
    if bonus then banner("text", 220, {text = "TIME BONUS X2", y = 392, colour = {255, 140, 0}, delay_ms = 1850}) end
    banner("text", 200, {text = string.format("SCORE  %d", S.score), y = 424, delay_ms = 2200})
    g.cleared = (g.cleared or 0) + 1
    if g.floor > (reskate.storage.get("best_floor") or 0) then reskate.storage.set("best_floor", g.floor) end
end
-- A life lost (FALL OUT or TIME OVER on a floor): the floor again, or, with none left, GAME OVER.
local function lose_life(now)
    local g = S.game
    S.lives -= 1
    if S.lives <= 0 then
        S.lives = 0
        S.phase = "over"
        S.over_until = now + 5000
        banner("gameover", 280)
        play("gameover", 1, 0)
        toast(string.format("GAME OVER: %d points, to floor %d", S.score, g.floor))
        return
    end
    begin_floor(true)
end

-- ---- start and stop ---------------------------------------------------------------------------------
local function stop(why)
    rolling_player:stop()
    music_player:stop()
    if not S.playing then return end
    if reskate.skater.fly then pcall(reskate.skater.fly, nil) end
    hide_rider(false)
    if S.frozen_skater then pcall(reskate.skater.freeze, false) end
    pcall(reskate.input.capture, false)
    pcall(reskate.camera.release)
    if reskate.viewmodel then pcall(reskate.viewmodel.hide) end
    pcall(reskate.hud.hide, false)
    pcall(reskate.hud.corner, false)
    reset_state()
    if why then toast(why) end
end
local function start(kind)
    if stage_player and (stage_player.active or stage_player.pending_start) then stage_player:stop() end
    if S.playing then return end
    if not reskate.world.trace then return toast("this SMB2 test needs its supplied ReSkate runtime (measured surface normals)") end
    if not reskate.skater.fly and not reskate.skater.teleport then
        return toast("this ReSkate can neither fly nor teleport the skater, so the world wouldn't load round the ball")
    end
    local s = reskate.skater.get()
    local feet = skater_feet()
    if not (s and feet) then return toast("there's no skater yet") end
    reset_state()
    if loaded_monkey~=S.monkey then
        CHOICES={appearance.get(S.monkey).model};loaded_monkey=S.monkey
        game_clips=nil;ball_3d=false;choice=0;load_next()
    end
    -- The ball on the floor under the skater.
    local floor = cast(feet + UP * 1.5, feet - UP * 5)
    S.b = smb.new((floor or feet) + UP * R)
    S.playing = true
    S.started = reskate.time.now()
    S.frozen_until = S.started + 1800 -- READY ... GO!
    local h = s.heading or 0
    S.facing = V(math.sin(h), 0, math.cos(h))
    S.cam = camera_new(S.b.pos, S.facing)
    S.safe = S.b.pos
    hide_rider(true)
    -- Frozen (noclip): the skater, kept out of sight, never bails. A bailing skater is a different
    -- thing to draw, which skater.hide doesn't hide, so it showed now and then.
        local called,held=pcall(reskate.skater.freeze,true)
    S.frozen_skater=called and held~=false
    S.hidden_at = S.started
    S.mode = if reskate.skater.fly then "fly" else "teleport"
    if S.mode == "fly" then
        local ok, why = reskate.skater.fly(ZERO)
        if ok == false then
            stop()
            return toast("can't fly the skater: " .. tostring(why))
        end
    end
    pcall(reskate.hud.hide, true) -- skate.'s own HUD out of the way while it's Monkey Ball's
    pcall(reskate.hud.corner, true)
    if kind == "floors" then
        S.game = {floor = 1, start = S.b.pos, heading = S.facing, total = 0, got = 0}
        begin_floor(false)
    else
        banner("ready", 110)
        S.ready_said = true
        play("ready", 1, 0)
    end
end
local function toggle() if S.playing then stop() else start() end end

-- ---- each tick --------------------------------------------------------------------------------------
-- GameCube gate and response processing from the SMB2 PC port.
local function lean()
    local x,y=0,0
    local pad=reskate.input.gamepad()
    if pad then x,y=smb2_input.host(pad.left_x,pad.left_y) end
    local keys=reskate.input.flight()
    if keys then x+=keys.right or 0; y+=keys.forward or 0 end
    return math.clamp(x,-1,1),math.clamp(y,-1,1)
end
-- The view: the game's camera, kept in front of walls, the world tilted on screen 0.6 of the way.
local function camera(dt)
    local c = S.cam
    local b = S.render_b or S.b
    c = S.render_cam or c
    local eye, look = c.eye, c.look
    -- The game draws the stage turned about the ball by 0.6 of its tilt; here the world can't turn, so
    -- the camera turns the other way about the ball: the same picture.
    -- Inverse of the original stage transform Rx(xrot*0.6) Rz(zrot*0.6).
    local function untilt(v)
        v=rotate(v,V(1,0,0),-b.rot_x*0.6)
        return rotate(v,V(0,0,1),-b.rot_z*0.6)
    end
    eye=b.pos+untilt(eye-b.pos)
    look=b.pos+untilt(look-b.pos)
    local up=untilt(UP)
    -- Not through a wall: in front of whatever is between the ball and where the camera would be.
    local away = norm(eye - look)
    local hit = cast(look, eye)
    -- When a wall or foliage squeezes the normal camera too close, look for an
    -- elevated clear position before pushing the eye inside the ball.
    if hit and len(hit-look)<1.8 then
        for _,height in {1.2,2.2} do
            local candidate=look+away*2.2+UP*height
            local obstacle=cast(look,candidate)
            if not obstacle then eye=candidate;hit=nil;break end
        end
    end
    -- (never closer than 0.6 to what it looks at, even with a wall right behind: a camera on its
    -- target looks nowhere)
    if hit then eye = look + away * math.max(0.6, len(hit - look) - 0.25) end
    local forward = norm(look - eye)
    if len(forward) < 0.5 then forward = if S.axes then S.axes.forward else V(0, 0, 1) end
    local right = norm(cross(forward, up))
    if len(right) < 0.5 then right = if S.axes then S.axes.right else V(1, 0, 0) end
    up = cross(right, forward)
    local ok, why = reskate.camera.set(eye, forward, up, 60) -- MTXPerspective(60 degrees high)
    S.why = if ok == false then why else nil
    S.eye, S.axes = eye, {right = right, up = up, forward = forward}
    -- The view's real height in degrees, as the game draws it (the monkey is drawn to match).
    local got = reskate.camera.get()
    if got and got.fov and got.fov > 1 then S.fov = got.fov end
    -- Is the ball in sight? (The monkey and glass are drawn over the world, so they hide behind
    -- nothing by themselves.)
    -- Native depth may contain a hidden rider or a different render pass. Five
    -- collision queries verify the centre and the four edges of the visible sphere.
    -- All clear: the character can safely ignore those phantom depth occluders.
    local visible,checked=0,0
    local front=norm(eye-b.pos)
    for _,edge in {ZERO,right*.42,-right*.42,up*.42,-up*.42} do
        if S.rays>=RAY_LIMIT then break end
        local point=b.pos+front*(if len(edge)<.01 then .5 else .30)+edge
        local query=trace(eye,point)
        if query.status~="unavailable" then
            checked+=1
            if query.status=="clear" or len(query.position-point)<.04 then visible+=1 end
        end
    end
    S.scene_clear=checked==5 and visible==5
    if checked==5 then
        S.blocked_since=if visible==0 then (S.blocked_since or reskate.time.now()) else nil
        S.seen=not S.blocked_since or reskate.time.now()-S.blocked_since<50
    end
end

-- The skater: kept out of sight behind the camera, near enough that the city loads round the ball.
local function keep_skater(now)
    if now - S.hidden_at > 250 then
        S.hidden_at = now
        hide_rider(true)
    end
    local b = S.b
    local feet = skater_feet()
    if S.mode == "fly" then
        if feet then
            local gap = (b.pos - UP * R) - feet
            local velocity = (if S.waiting then ZERO else b.mps) + gap * 6
            local ok, why = reskate.skater.fly(clampv(velocity, 110))
            if ok == false then stop("the skater can't be flown: " .. tostring(why)) end
        end
        return
    end
    if not S.eye or now - (S.moved_at or 0) < 520 then return end
    local back = flat(S.eye - b.pos)
    back = if len(back) > 0.1 then norm(back) else -flat(S.axes.forward)
    local want = S.eye + back * 2.5
    local in_view = feet and dot(feet - S.eye, S.axes.forward) > -0.5 and len(feet - S.eye) < 60
    if feet and not in_view and len(feet - want) < 6 then return end
    local ground = cast(want + UP * 2, want - UP * 12)
    local to = if ground then ground + UP * 0.05 else b.pos - UP * (R - 0.05)
    S.moved_at = now
    local ok, why = reskate.skater.teleport(to, math.atan2(-back.x, -back.z))
    if ok == false and why and not string.find(why, "twice", 1, true) then S.why = "teleport: " .. tostring(why) end
end

local OCHISOU = {"ochisou1", "ochisou2", "ochisou3", "ochisou5", "ochisou7", "ochisou8", "ochisou9"}

local function tick()
    local now = reskate.time.now()
    local dt = if S.last then math.clamp((now - S.last) / 1000, 0, 0.1) else 0
    S.last = now
    S.rays = 0
    if dt <= 0 then return end
    local b = S.b

    local g = S.game
    -- a floor's goal still being found: the clock waits (FLOOR n shows meanwhile)
    if g and g.planning then
        plan_goal_step()
        if g.planning and S.ready_at and now > S.ready_at - 200 then
            S.ready_at += now - S.last_tick_at
            S.frozen_until += now - S.last_tick_at
        end
    end
    S.last_tick_at = now
    if S.ready_at and now >= S.ready_at then
        S.ready_at = nil
        banner("ready", 110)
        play("ready", 1, 0)
    end
    local x, y = lean()
    local frozen = now < S.frozen_until or S.fall ~= nil or S.phase ~= "play"
    if frozen then x, y = 0, 0 end
    if not S.said_go and now >= S.frozen_until and not S.fall and S.phase == "play" then
        S.said_go = true
        banner("go", 60)
        play("go", 1, 0)
        play("start", 0.8, 0)
    end

    -- after a FALL OUT or TIME OVER: on a floor it costs a life (the floor again, or GAME OVER);
    -- rolling free, back where it was last safe
    if (S.fall and now >= S.fall) or (S.phase == "out" and now >= (S.out_until or 0)) then
        S.fall = nil
        if g then
            lose_life(now)
        else
            S.phase = "play"
            S.b = smb.new(S.safe)
            S.previous = nil
            S.cam = camera_new(S.b.pos, S.facing)
            S.frozen_until = now + 1000
        end
        b = S.b
    end
    if S.phase == "over" and now >= (S.over_until or 0) then
        -- GAME OVER: back to rolling free, a fresh game's lives and score
        S.game, g = nil, nil
        S.phase, S.timer = "play", nil
        S.score, S.lives, S.hundred = 0, 3, 0
        S.bananas, S.banana_plan, S.banners = {}, {}, {}
        S.b = smb.new(S.safe)
        b = S.b
        S.previous = nil
        S.cam = camera_new(b.pos, S.facing)
        S.frozen_until = now + 1900
        S.said_go = false
        banner("ready", 110)
    end
    -- The game's 60 frames a second: the world felt for once, then each frame against it.
    S.acc += dt
    local steps = math.min(6, math.floor(S.acc * 60 + 1e-8))
    S.acc -= steps / 60
    S.acc = math.max(0, S.acc)
    if steps > 0 then
        local contact_budget=math.floor(math.max(0,48-S.rays)/steps)
        if contact_budget<6 then S.acc=0; return end
        local cam_forward = flat(S.cam.look - S.cam.eye)
        cam_forward = if len(cam_forward) > 1e-3 then norm(cam_forward) else V(0, 0, 1)
        local cam_right = V(-cam_forward.z, 0, cam_forward.x)
        for _ = 1, steps do
            local _,available=smb.feel(b,cast,contact_budget,len(b.vel)+smb.GRAVITY,trace)
            if not available then
                S.acc=0
                S.previous=nil
                S.render_b,S.render_cam,S.render_facing=b,S.cam,S.facing
                S.waiting=true
                camera(dt)
                S.why="Waiting for collision queries"
                keep_skater(now)
                return
            end
            S.waiting=false
            S.previous=smb2_render.capture(b,S.cam,S.facing)
            S.frames += 1
            if now < S.frozen_until and not S.fall then
                b.vel, b.tilt, b.world_up, b.rot_x, b.rot_z = ZERO, ZERO, UP, 0, 0 -- READY... held still
                smb.frame(b, cam_forward)
                ape_motion.step(b,S.facing)
                b.vel = ZERO
            else
                -- world_sub_input_main: the stick's two axes, about the camera's own
                cam_forward=norm(flat(S.cam.look-S.cam.eye))
                cam_right=V(-cam_forward.z,0,cam_forward.x)
                smb.input(b, x, y, cam_forward, cam_right)
                smb.frame(b, cam_forward)
                ape_motion.step(b,S.facing)
                if S.phase == "goal" then b.vel *= 0.95 end -- through the goal: the ball slows to a stop
                if S.phase == "play" and not S.fall and g and through_goal(b) then reach_goal(now) end
                -- the floor's clock (the game's frames), HURRY UP! at 10 seconds, TIME OVER at none
                if S.phase == "play" and not S.fall and S.timer then
                    S.timer -= 1
                    -- submode_game_play_main_func: a tick each second; the last ten counted aloud, a
                    -- tick at each and two more between in the last five; HURRY UP! at ten
                    local t = S.timer
                    if t % 60 == 59 then
                        if t <= 600 then
                            play("tick", 1, 0)
                            count_aloud(t // 60)
                        else
                            play("tick", 0.5, 0)
                        end
                        if t // 60 == 10 then
                            play("hurry", 1, 0)
                            banner("hurry", 30)
                        end
                    end
                    if (t <= 300 and t % 60 == 43) or (t <= 600 and t % 60 == 51) then play("tick", 1, 0) end
                    if S.timer <= 0 then
                        S.timer = 0
                        S.phase = "out"
                        S.out_until = now + 2600
                        banner("timeover", 150)
                        play("timeover", 1, 0)
                    end
                end
                if b.hit then
                    S.knock = {at = now, kmh = len(b.vel) * 216, impact = b.hit}
                    -- AiAi's knock (func_8003CDC0: by how fast)
                    local kmh = len(b.vel) * 216
                    play(if kmh >= 35 then "coli7" elseif kmh >= 20 then "coli3" else "coli5", 0.9, 300)
                end
                if b.sound_hit and not S.fall then
                    -- the ball's knock (BALL_FLAG_27..31): harder, harder sounding
                    local h = b.sound_hit
                    local name = if S.frames < 240 then "land" elseif h > 0.187 then "hit4" elseif h > 0.143 then "hit3"
                        elseif h > 0.099 then "hit2" else "hit1"
                    play(name, 0.7, 90)
                end
            end
            -- what the ball throws about, and everything thrown, falling the way the tilted stage does
            if not frozen then effects.ball_frame(S.fx, b, R) end
            local t2 = dot(b.tilt, b.tilt)
            effects.frame(S.fx, norm(b.tilt - UP * math.sqrt(math.max(0, 1 - t2))), b.pos)
            if S.phase == "goal" then
                camera_orbit(S.cam, b)
            elseif S.fall == nil then
                camera_frame(S.cam, b, S.facing)
            else
                S.cam.look = b.pos + UP * smb2_camera.LOOK_HEIGHT -- falling out: the camera stays and watches him go
            end
            local moving=flat(b.mps)
            if len(moving)>0.6 then S.facing=norm(S.facing+(norm(moving)-S.facing)*(8/60)) end
            -- AiAi teetering at an edge (ape state 2): a nervous word every half second
            if S.edge ~= nil and not frozen then
                S.teeter_frames += 1
                if S.teeter_frames % 30 == 1 then play_one(OCHISOU, 0.85) end
            else
                S.teeter_frames = 0
            end
        end
        -- At an edge? (func_80036EB8: four rays down round the ball) every few frames.
        if S.frames % 6 < steps then
            S.edge = if b.grounded and not S.fall then smb.teeter(b, cast, S.facing) else nil
        end
    end
    -- A reset/respawn cuts interpolation; it must never blend across the map.
    if S.previous and len(S.previous.ball.pos-b.pos)>5 then S.previous=nil end
    S.render_b,S.render_cam,S.render_facing=smb2_render.sample(S.previous,b,S.cam,S.facing,S.acc*60)
    camera(dt)
    reskate.input.capture(true)
    -- A fresh query at the interpolated ball, with the actual surface normal.
    local at=(S.render_b or b).pos
    -- Keep the last contact over a ray-budget gap, but never across a jump/teleport.
    if S.shadow and (now-(S.shadow.at or 0)>100 or len(at-S.shadow.ball)>0.6) then S.shadow=nil end
    if S.rays<RAY_LIMIT-7 then
        local hit=trace(at,at-UP*6)
        if hit.status=="hit" and hit.position and hit.normal and hit.normal.y>0.15 then
            S.shadow={point=hit.position,normal=hit.normal,at=now,ball=at}
        end
    end
    -- Visible surface samples let the renderer match the game's depth projection. Kept
    -- within the same ray budget as collision; physics has already had its allocation.
    -- These are static world points, reprojected by the renderer every frame.
    -- Refresh at 10 Hz so visibility rays have room on every intervening tick.
    if S.eye and S.axes and (not S.depth_at or now-S.depth_at>=100) then
        local samples={}
        S.depth_at=now
        for _,q in {{-.45,-.35},{.45,-.65},{0,-1.1}} do
            if S.rays>=RAY_LIMIT-5 then break end
            local direction=norm(S.axes.forward+S.axes.right*q[1]+S.axes.up*q[2])
            local point=cast(S.eye,S.eye+direction*100)
            if point then table.insert(samples,point) end
        end
        if #samples>=3 then S.depth_points=samples end
    end
    keep_skater(now)

    -- FALL OUT only where there's nothing to land on: skate.'s city lets you drop off anything and land,
    -- so a long fall is just a long fall. Out over water, or off the edge of the world, a ray straight
    -- down finds no ground at all (skate.'s water is no surface to roll on); a ball falling there, a few
    -- metres below where it left the ground, is out. Back at the last safe place after a moment.
    if b.grounded then S.left_y = b.pos.y end
    if b.air > 20 and not S.fall and S.rays < RAY_LIMIT and (b.air % 4 == 0 or S.void == nil) then
        local below = cast(b.pos, b.pos - UP * 80)
        S.void = below == nil
        S.below_y = if below then below.y else nil
    elseif b.grounded then
        S.void = nil
    end
    local out = S.void == true and b.air > 45 and b.pos.y < (S.left_y or b.pos.y) - 3
    if not S.fall and S.phase == "play" and now >= S.frozen_until and (out or b.pos.y < (S.left_y or b.pos.y) - 300) then
        S.fall = now + 2500
        S.said_go = true
        play("fall", 1, 0)
        play("fallout", 1, 0)
        banner("fallout", 150)
    end
    if b.grounded and not S.fall and now - S.safe_at > 1000 then
        S.safe, S.safe_at = b.pos, now
    end

    local fv = flat(b.mps)

    tend_bananas(b.pos, if len(fv) > 1 then norm(fv) else S.facing)
    if S.phase == "goal" and now >= (S.goal_until or 0) then next_floor() end
    -- the goal behind something? (it's drawn over the world: fainter then) one ray, now and then
    if g and g.goal and S.eye and S.frames % 10 == 0 and S.rays < RAY_LIMIT then
        local c = g.goal.pos + UP * 2.8
        local hit = cast(S.eye, c)
        g.goal.hidden = hit ~= nil and len(hit - c) > 3.5
    end
    -- the big words that are done
    for i = #S.banners, 1, -1 do
        local bn = S.banners[i]
        if (now - bn.at) / 16.667 > bn.n then table.remove(S.banners, i) end
    end
end

-- SMB2's own clip names, thresholds and playback rates from aiai_common.mal.
local function game_clip()
    local animations=appearance.get(S.monkey).animations
    local now=reskate.time.now()
    local b=S.b
    if now<S.frozen_until then return "APE_START",1,false end
    if S.fall then return "APE_BATA",1,true end
    if S.phase=="goal" then return "APE_WIN_03_MB2",1,false end
    if S.knock then
        local impact=S.knock.impact or 0
        if now-S.knock.at<300 then return if impact>.11*1.7 then "APE_CLASH" elseif impact>.11*1.3 then "APE_SHOCK" else "APE_COLLI",1,false end
        S.knock=nil
    end
    if b.vel.y < -.16203703 and not b.grounded then return "APE_FALL_DOWN",1,true end
    local speed=smb.ape_speed(b)
    if S.edge~=nil then
        local direction=({[0]=0,[1]=3,[2]=9,[3]=6})[S.edge]
        local index=direction+1
        for i=direction+3,direction+2,-1 do if speed>animations[4][i].threshold then index=i;break end end
        local row=animations[4][index]
        return row.name,row.rate,true
    end
    if speed<.06 then
        S.still_since=S.still_since or now
        local elapsed=(now-S.still_since)*60/1000
        local repeats={5,1,4,1,4,1,4}
        for i,row in animations[1] do
            local frames=(animations.lengths[row.name] or 60)*repeats[i]
            if elapsed<frames then return row.name,row.rate,true end
            elapsed-=frames
        end
        return "APE_SUSPEND_F",1,true
    end
    S.still_since=nil
    local chosen=animations[2][1]
    -- g_some_ape_anim_func1 searches source indices 11 down to 1, then defaults to zero.
    for i=#animations[2],2,-1 do if speed>animations[2][i].threshold then chosen=animations[2][i];break end end
    return chosen.name,chosen.rate,true
end
-- The 3D monkey: placed in the view inside the ball, upright in the world, facing the way it rolls, drawn
-- with the view's own field of view so he is the size the world is.
local function show_monkey()
    if not (S.b and S.axes and S.eye) then return false end
    if not model_ready() then return false end
    local A_ = S.axes
    local function view(p) return V(dot(p, A_.right), dot(p, A_.up), dot(p, A_.forward)) end
    -- AiAi at the game's own size, his origin 0.12 below the ball's centre (func_8003765C); the
    -- plugin's own monkey stands at the bottom of the ball.
    local origin=(S.render_b or S.b).pos-UP*(if ball_3d then 0.07 else 0.12)
    local feet = if game_clips then view(origin - S.eye) else view((S.render_b or S.b).pos - UP * (R - 0.05) - S.eye)
    if not game_clips and (math.abs(feet.x)>4.9 or math.abs(feet.y)>4.9 or math.abs(feet.z)>4.9 or feet.z<.3) then return false end
    local world_forward=norm(S.render_facing or S.facing)
    local world_right=cross(world_forward,UP)
    local f = norm(view(S.render_facing or S.facing))
    local u = view(UP)
    local yaw = math.atan2(f.x, f.z)
    local pitch = math.asin(math.clamp(f.y, -1, 1))
    local cy, sy, sp, cp = math.cos(yaw), math.sin(yaw), math.sin(pitch), math.cos(pitch)
    local u0 = V(-sy * sp, cp, -cy * sp)
    local r0 = V(cy, 0, -sy)
    local roll = math.atan2(-dot(u, r0), dot(u, u0))
    local speed = len(S.b.mps)
    local clip, rate = "idle", 1
    local loop = true
    if game_clips then
        clip, rate, loop = game_clip()
    elseif S.fall or S.b.air > 20 then clip = "flail"
    elseif speed > 0.7 then clip, rate = "run", math.clamp(speed / 2.6, 0.5, 4) end
    if clip ~= S.clip or math.abs(rate - S.clip_speed) > 0.001 then
        pcall(reskate.viewmodel.play, clip, {loop = loop, speed = rate, restart=false, fade = if game_clips then 10 / 60 else 0.2})
        S.clip, S.clip_speed = clip, rate
    end
    local transforms,opacities={},{}
    if ball_3d then
        local function local_vector(w)
            return V(dot(w,world_right),dot(w,UP),dot(w,world_forward))
        end
        local function matrix(x,y,z,p)
            return {x.x,y.x,z.x,p.x,x.y,y.y,z.y,p.y,x.z,y.z,z.z,p.z}
        end
        local av=local_vector((S.render_b or S.b).axis)
        av=norm(av)
        local axis=cross(V(0,0,1),av)
        local angle=math.acos(math.clamp(av.z,-1,1))
        axis=if len(axis)>.00001 then norm(axis) else V(1,0,0)
        local bx=rotate(V(1,0,0),axis,angle)
        local by=rotate(UP,axis,angle)
        local bz=rotate(V(0,0,1),axis,angle)
        transforms.Ball=matrix(bx,by,bz,V(0,.12,0)-by*.12)
        local hidden={0,0,0,0,0,0,0,0,0,0,0,0}
        for i=1,30 do transforms["Banana"..i]=hidden end
        for i=1,12 do transforms["Bunch"..i]=hidden end
        local singles,bunches=0,0
        for _,banana in S.bananas do
            if not banana.hidden and banana.seen_at and reskate.time.now()-banana.seen_at<200 and len(banana.position-S.eye)<45 then
                local slot
                if banana.bunch then bunches+=1;slot=if bunches<=12 then "Bunch"..bunches else nil
                else singles+=1;slot=if singles<=30 then "Banana"..singles else nil end
                if slot then
                    local a=(reskate.time.now()/1000*60*(if banana.bunch then 768 else 1024)*S16+banana.phase)%TAU
                    local c,t=math.cos(a),math.sin(a)
                    transforms[slot]=matrix(local_vector(V(c,0,-t)),local_vector(UP),local_vector(V(t,0,c)),local_vector(banana.position-origin))
                end
            end
        end
        transforms.Shadow=hidden
        if S.shadow then
            local sh=S.shadow
            local height=math.max(0,(S.render_b or S.b).pos.y-R-sh.point.y)
            local fade=math.clamp(1-height/5,0,1)
            local radius=R*(.95+.65*(1-fade))
            local e1=norm(cross(sh.normal,if math.abs(sh.normal.x)<.9 then V(1,0,0) else V(0,0,1)))
            local e2=cross(e1,sh.normal)
            transforms.Shadow=matrix(local_vector(e1*radius),local_vector(sh.normal),local_vector(e2*radius),local_vector(sh.point+sh.normal*.012-origin))
            opacities["Soft contact shadow"]=fade
        end
    end
    if not S.seen then
        for _,name in {"aiai","SMB2 inner shell","SMB2 clear shell","SMB2 coloured shell","SMB2 coloured inner shell","SMB2 equator rim"} do opacities[name]=0 end
    end
    return pcall(reskate.viewmodel.show, {
        material_colours=appearance.materials(appearance.colour(options)),
        pose_transform=if game_clips then ape_motion.pose((S.render_b or S.b).ape,world_forward) else nil,
        transforms=transforms,opacities=opacities,scene_depth=ball_3d,scene_clear=ball_3d and S.scene_clear,depth_points=S.depth_points or {},
        contact=if ball_3d and S.shadow then {position=S.shadow.point,normal=S.shadow.normal,margin=.08} else nil,
        world=if game_clips then {position=origin,forward=world_forward,up=UP,camera={position=S.eye,forward=S.axes.forward,up=S.axes.up,fov=60}} else nil,
        offset = if game_clips then ZERO else feet, yaw = math.deg(yaw), pitch = math.deg(pitch), roll = math.deg(roll), fov = math.clamp(S.fov, 20, 120),
        light = norm(V(0.3, 1, 0.2)), light_colour = V(.9,.85,.75), sky = V(.45,.52,.62),
        ground = V(.30,.28,.25), ambient = .5, brightness=.9,
    })
end

-- A look at the monkey without rolling: in front of the camera, facing you, playing one clip.
local preview = nil -- {clip}
local function show_preview()
    if not preview or S.playing or not model_ready() then return end
    if preview.started ~= preview.clip then
        pcall(reskate.viewmodel.play, preview.clip, {loop = true, speed = 1, fade = 0.15})
        preview.started = preview.clip
    end
    local got = reskate.camera.get()
    local transforms={Shadow={0,0,0,0,0,0,0,0,0,0,0,0}}
    for i=1,30 do transforms["Banana"..i]=transforms.Shadow end
    for i=1,12 do transforms["Bunch"..i]=transforms.Shadow end
    pcall(reskate.viewmodel.show, {material_colours=appearance.materials(appearance.colour(options)),transforms=transforms,offset = V(0, -0.1, 1.6), yaw = 180, fov = if got and got.fov and got.fov > 20 then math.min(got.fov, 120) else 60,
        light = norm(V(-0.3, 0.8, -0.6)), light_colour = V(1.05, 1.0, 0.92), sky = V(0.62, 0.7, 0.85),
        ground = V(0.35, 0.3, 0.25), ambient = 0.6})
end

reskate.on("tick", function()
    if cabinet then
        local ok,consumed=pcall(function() return cabinet:tick(S.playing) end)
        if not ok then reskate.log('SMB2 cabinet: '..tostring(consumed),'error');cabinet:clear()
        elseif consumed then return end
    end
    if stage_player and (stage_player.active or stage_player.pending_start) then
        local ok,why=pcall(function() stage_player:tick() end)
        if not ok then stage_player:stop("Stage stopped: "..tostring(why));reskate.log(tostring(why),"error") end
        return
    end
    show_preview()
    music_player:update(S.playing and not S.game and reskate.time.now()>=S.frozen_until)
    if not S.playing then rolling_player:stop();return end
    local ok, why = pcall(tick)
    if not ok then
        reskate.log("Monkey Ball stopped: " .. tostring(why), "error")
        stop("stopped, see the log")
    else refresh_rolling() end
end)
reskate.on("level_loaded", function() if cabinet then cabinet:clear() end;if stage_player then stage_player:stop() end;if S.playing then stop("a new level: press LB + RB to roll again") end end)
reskate.on("unload", function() if cabinet then cabinet:remove();cabinet:clear() end;if stage_player then stage_player:stop() end;stop() end)
reskate.on('message',function(from,payload)
    if cabinet then local ok,why=pcall(function()cabinet:receive(from,payload)end);if not ok then reskate.log('Ignored cabinet message: '..tostring(why),'warn') end end
end)
reskate.on('player_left',function(player)if cabinet then cabinet:player_left(player)end end)

local draw_collected -- (below)

-- ---- drawing --------------------------------------------------------------------------------------
local function frame_uv(index, cols, rows)
    local c, r = index % cols, math.floor(index / cols) % rows
    return {c / cols, r / rows, (c + 1) / cols, (r + 1) / rows}
end
-- One picture of a sheet of cells `cell` pixels across, `per_row` to a row, in 512 x 512.
local function cell_uv(index, cell, per_row, flip_x, flip_y)
    local c, r = index % per_row, math.floor(index / per_row)
    local u0, v0, u1, v1 = c * cell / 512, r * cell / 512, (c + 1) * cell / 512, (r + 1) * cell / 512
    if flip_x then u0, u1 = u1, u0 end
    if flip_y then v0, v1 = v1, v0 end
    return {u0, v0, u1, v1}
end

-- The game's ball, as it turns: the picture for how its coloured half points as seen from the camera.
local function draw_ball(d)
    local b = S.render_b or S.b
    local ax = S.axes
    local toward = norm(S.eye - b.pos)
    local a = b.axis
    local x, y, z = dot(a, ax.right), dot(a, ax.up), dot(a, toward)
    local theta = math.deg(math.acos(math.clamp(z, -1, 1)))
    local phi = math.deg(math.atan2(math.abs(y), math.abs(x)))
    local L = A.ball
    local ti = math.clamp(math.floor(theta / L.theta_step + 0.5), 0, L.thetas - 1)
    local pi = math.clamp(math.floor(phi / L.phi_step + 0.5), 0, L.phis - 1)
    if ti == 0 or ti == L.thetas - 1 then pi = 0 end
    local index = ti * L.phis + pi
    local per = L.per_row * L.per_row
    local sheet, cell = math.floor(index / per), index % per
    d:world_image("smb_assets/ball_" .. sheet .. ".png", b.pos, 2 * L.radius, {uv = cell_uv(cell, L.cell, L.per_row, x < 0, y < 0)})
    d:world_image("smb_assets/shine.png", b.pos, 2 * L.radius)
end

-- A collected banana (effects.lua): over the ball, in the world, then flown to the counter's icon,
-- shrinking to its size, as ET_GET_BANANA flies it.
draw_collected = function(d, p, at, size, K)
    local B = if A then A.banana else nil
    if not B then return end
    local frame = (p.turn * B.frames // 65536) % B.frames
    local stem = if p.bunch then "bunch_" else "banana_"
    local per = B.per_sheet or 16
    local file = "smb_assets/" .. stem .. (frame // per) .. ".png"
    local uv = cell_uv(frame % per, B.cell, B.per_row)
    local world = (if p.bunch then .8 else .56) * p.scale
    if at then
        d:world_image(file, at, world, {uv = uv})
        return
    end
    if not p.sx then
        local on = d:world_to_screen(p.from)
        local up = S.axes and d:world_to_screen(p.from + S.axes.up * world)
        if not (on and up) then p.done = p.frames return end
        p.sx, p.sy, p.spx = on.x, on.y, math.abs(on.y - up.y)
        if p.hud then p.spx=math.min(p.spx,48*K) end
    end
    local t = math.clamp(p.done / p.frames, 0, 1)
    local cx, cy, cpx = size.x - 222 * K, 66 * K, 80 * K
    if A and A.hud then cx, cy, cpx = hud.sx(525, "r"), hud.sy(34), hud.sy(24) end
    local x, y, px = p.sx + (cx - p.sx) * t, p.sy + (cy - p.sy) * t, p.spx + (cpx - p.spx) * t
    d:image(file, V(x - px / 2, y - px / 2, 0), V(x + px / 2, y + px / 2, 0), {uv = uv})
end

-- The ball's shadow on the ground under it (u_ball_shadow_something_2): dark, soft at its edge, wider
-- and fainter the higher the ball (gone 5 up). Drawn as discs one inside another, each faint, so it
-- darkens toward its middle with no seams between pieces; it shows through the ball's glass.
local SHADOW_DISCS = {1.0, 0.88, 0.76, 0.64, 0.52, 0.4}
local SHADOW_SEGMENTS = 32
local function draw_shadow(d)
    if ball_3d then return end
    local sh = S.shadow
    local b = S.render_b or S.b
    if not (sh and S.axes) then return end
    local f2 = 1 - (b.pos.y - R - sh.point.y) * 0.2
    if f2 <= 0 then return end
    f2 = math.min(1, f2)
    local radius = R * (0.95 + 1.2 * (1 - f2))
    local n = sh.normal
    local e1 = norm(cross(n, if math.abs(n.x) < 0.9 then V(1, 0, 0) else V(0, 0, 1)))
    local e2 = cross(n, e1)
    local centre = sh.point + n * 0.015
    local ring = {}
    for k = 0, SHADOW_SEGMENTS - 1 do
        local a = k / SHADOW_SEGMENTS * TAU
        ring[k + 1] = e1 * math.cos(a) + e2 * math.sin(a)
    end
    local alpha = math.floor(38 * f2)
    for _, r in SHADOW_DISCS do
        local flat = {}
        for _, dir in ring do
            local on = d:world_to_screen(centre + dir * (radius * r))
            if not on then return end
            table.insert(flat, V(on.x, on.y, 0))
        end
        d:poly(flat, {colour = 0x0A060C00 + alpha, fill = true})
    end
end

local function draw_bananas(d, now)
    if ball_3d then return end
    local B = if A then A.banana else nil
    -- Behind the ball (seen through its glass) a banana is fainter; the ball is drawn over the
    -- picture, so the picture does it.
    local ball_on, ball_r, ball_d = nil, 0, 0
    if S.b and S.eye and S.axes and not S.fall then
        ball_on = d:world_to_screen((S.render_b or S.b).pos)
        local top = d:world_to_screen((S.render_b or S.b).pos + S.axes.up * R)
        if ball_on and top then ball_r, ball_d = math.abs(top.y - ball_on.y), len((S.render_b or S.b).pos - S.eye) else ball_on = nil end
    end
    for _, b in S.bananas do
        b.tint = nil
        if ball_on and len(b.position - S.eye) > ball_d then
            local on = d:world_to_screen(b.position)
            if on then
                local dx, dy = on.x - ball_on.x, on.y - ball_on.y
                if dx * dx + dy * dy < (ball_r * 1.3) * (ball_r * 1.3) then b.tint = 0xFFFFFF55 end
            end
        end
        if not b.hidden and (not S.eye or len(b.position - S.eye) < 45) then
            if B then
                -- spinning as the game spins them (1024 a frame, a bunch 768), turned to face the camera
                local speed = if b.bunch then 768 else 1024
                local turn = (now / 1000 * 60 * speed * S16 + b.phase) % TAU
                local frame = math.floor(turn / TAU * B.frames) % B.frames
                local stem = if b.bunch then "bunch_" else "banana_"
                local per = B.per_sheet or 16
                d:world_image("smb_assets/" .. stem .. (frame // per) .. ".png", b.position,
                    if b.bunch then B.bunch_size else B.size, {uv = cell_uv(frame % per, B.cell, B.per_row), colour = b.tint})
            else
                d:world_image("art/banana.png", b.position, if b.bunch then 1.3 else 0.8)
            end
        end
    end
end

-- The floor's goal: the game's own gate, pictured from the side you see it from (16 turns of it).
local function draw_goal(d)
    local g = S.game and S.game.goal
    local G = A and A.goal
    if not (g and G and S.eye) then return end
    local centre = g.pos + UP * G.height
    local v = S.eye - centre
    if len(v) > 400 then return end
    -- its picture k is it seen from (-sin, cos) of k sixteenths of a turn, in its own x (the way
    -- through) and z (across: the world's -side)
    local a = math.atan2(-dot(v, g.facing), dot(v, -g.side))
    local frame = math.floor(a / TAU * G.spins + 0.5) % G.spins
    local sheet, cell = frame // G.per_sheet, frame % G.per_sheet
    d:world_image("smb_assets/goal_" .. sheet .. ".png", centre, G.size,
        {uv = cell_uv(cell, G.cell, G.per_row), colour = if g.hidden then 0xFFFFFF60 else nil})
end

reskate.on("draw", function(d)
    if cabinet then
        local ok,drawn=pcall(function()return cabinet:draw(d,S.playing)end)
        if not ok then
            cabinet.error=tostring(drawn);reskate.log('Cabinet drawing stopped: '..tostring(drawn),'warn')
            stage_player:stop_spectating();reskate.viewmodel.hide();return
        elseif drawn then return end
    end
    if stage_player and stage_player.active then
        local ok,why=pcall(function() stage_player:draw(d) end)
        if not ok then stage_player:stop("Stage stopped: "..tostring(why));reskate.log(tostring(why),"error") end
        return
    end
    if not S.playing then return end
    local now = reskate.time.now()
    local size = d:size()
    local K = size.y / 1080
    draw_goal(d)
    draw_bananas(d, now)
    if S.b and not S.fall and S.seen and S.eye then draw_shadow(d) end
    if S.b and not S.fall and S.eye then
        local shown = show_monkey()
        if not shown then
            if reskate.viewmodel then pcall(reskate.viewmodel.hide) end
            -- Only when there is no 3D monkey at all: a flat one.
            if not model_ok then
                local run = if len(S.b.mps) < 0.6 then 0 else 1 + math.floor(S.frames / 9) % 3
                d:world_image("art/monkey.png", (S.render_b or S.b).pos - UP * 0.1, R * 1.2, {uv = frame_uv(run, 4, 1)})
            end
        end
        if ball_3d and shown then
            -- the game's ball is in the 3D model round him
        elseif A then
            draw_ball(d)
        else
            local turn = math.floor(S.frames / 4) % 16
            d:world_image("art/ball.png", (S.render_b or S.b).pos, R * 2, {uv = frame_uv(turn, 4, 4)})
        end
    elseif reskate.viewmodel then
        pcall(reskate.viewmodel.hide)
    end
    if S.b and S.eye then effects.draw(S.fx, d, S.eye, A, (S.render_b or S.b).pos, function(d_, p, at) draw_collected(d_, p, at, size, K) end, if ball_3d and S.seen then .45 else nil) end

    local frame_count = math.floor(now / 16.667)
    if A and A.hud then
        hud.frame(d,options.hud_scale)
        hud.draw_hud(d, A, {score = S.score, lives = S.lives, monkey = S.monkey, bananas = S.hundred,
            speed = if S.b then len(S.b.vel) else 0, floor = S.game and S.game.floor,
            timer_frames = S.timer or math.min(999*60+59,math.max(0,S.frames-108)), limit_frames = S.limit,free=S.timer==nil,
            face=if S.fall then "head_cry" elseif S.phase=="goal" then "head_happy" elseif S.b and S.b.air>12 then "head_scared"
                elseif now<(S.face_until or 0) then "head_smile" else nil}, frame_count)
        local shown = {}
        for _, bn in S.banners do
            local t = (now - bn.at) / 16.667
            if t >= 0 then
                bn.t = math.floor(t)
                table.insert(shown, bn)
            end
        end
        hud.draw_banners(d, A, shown, frame_count)
    else
        -- without the game's pictures: plain words
        local white, yellow = 0xFFFFFFFF, 0xFFD21FFF
        d:text(V(size.x - 176 * K, 40 * K, 0), string.format("%d", S.hundred), {font = "title_large", size = 54, colour = yellow})
        d:text(V(48 * K, 40 * K, 0), string.format("SCORE %d", S.score), {font = "title", size = 40, colour = white})
        local speed = if S.b then len(S.b.vel) * 216 / 1.6093 else 0
        d:text(V(48 * K, size.y - 110 * K, 0), string.format("%d mph", math.min(999, math.floor(speed + 0.5))), {font = "title_large", size = 50, colour = white})
        if S.timer then
            d:text(V(size.x / 2, 30 * K, 0), string.format("%02d", math.ceil(S.timer / 60)), {font = "title_large", size = 72, colour = white, align = "centre"})
        end
        local WORDS = {ready = "READY", go = "GO!", fallout = "FALL OUT!", timeover = "TIME OVER", goal = "GOAL!!", perfect = "PERFECT",
            ["1up"] = "1UP", gameover = "GAME OVER"}
        for _, bn in S.banners do
            local t = (now - bn.at) / 16.667
            local word = WORDS[bn.kind] or (if bn.kind == "floor" then "FLOOR " .. tostring(bn.floor) else bn.text)
            if t >= 0 and word then
                d:text(V(size.x / 2, size.y * (if bn.kind == "text" then 0.6 else 0.38), 0), word, {font = "title_large", size = if bn.kind == "text" then 40 else 110, colour = yellow, align = "centre"})
            end
        end
    end
    if S.why then
        d:text(V(48 * K, 140 * K, 0), "Monkey Ball 2: " .. S.why, {font = "body", size = 18, colour = 0xFF8080FF})
    end
end)

-- ---- controls: a bind, the console, the menu page ----------------------------------------------------
reskate.input.bind("Roll (Monkey Ball 2)", "Pad.LB+Pad.RB")
reskate.input.bind('Play Monkey Ball cabinet','E')
reskate.on("action", function(name)
    if name=='Play Monkey Ball cabinet' and cabinet then cabinet:interact();return end
    if name == "Roll (Monkey Ball 2)" then
        if stage_player and (stage_player.active or stage_player.pending_start) then stage_player:stop() else toggle() end
    end
end)
local usage = "mb [on | off | stage <id> | retry | play | music on|off|next | music_volume 0–100 | rolling_volume 0–100 | volume 0–100 | announcer 0–100 | effects 0–100 | bananas on|off | sounds on|off | ground | model | look [clip|off]]"
reskate.console.command("mb", "Monkey Ball 2: roll round as a monkey in a ball", function(args)
    local function out(text) reskate.console.print("mb: " .. text) end
    local verb = args[1]
    if verb == nil then return out(if stage_player and stage_player.active then "original stage "..stage_player.sid elseif S.playing then "rolling" else "off") end
    if verb == "on" then start() return out(if S.playing then "rolling: the stick or WASD tilts the world" else "not started")
    elseif verb=="stage" then
        local sid=tonumber(args[2])
        if not (stage_player and stage_player.catalog and sid) then return out("Use mb stage <stage ID>") end
        for ci,course in stage_player.catalog.courses do for si,entry in course.stages do
            if entry.id==sid then stage_player:start(ci,si);return out("loading original stage "..sid) end
        end end
        return out("Unknown main-game stage")
    elseif verb=="retry" then if stage_player then stage_player:retry() end;return out("retry")
    elseif verb == "off" then if stage_player then stage_player:stop() end;stop() return out("off")
    elseif verb == "play" then
        if S.playing then stop() end
        start("floors")
        return out(if S.playing then "floor 1: get to the goal" else "not started")
    elseif verb == "bananas" then
        options.bananas = args[2] ~= "off"
        keep()
        if not options.bananas then S.bananas = {} end
        return out("bananas " .. (if options.bananas then "on" else "off"))
    elseif verb == "music" then
        if args[2]=="next" then music_player:next()
        else options.music=args[2]~="off";keep();if not options.music then music_player:stop() end end
        return out(if options.music then "free-roll music on" else "music off")
    elseif verb == "volume" or verb == "announcer" or verb == "effects" or verb=="music_volume" or verb=="rolling_volume" then
        local percent=tonumber(args[2])
        if not percent or percent<0 or percent>100 then return out("Use mb "..verb.." 0–100") end
        options[verb]=percent/100;keep();refresh_volume()
        return out(verb.." "..math.floor(percent).."%")
    elseif verb == "sounds" then
        options.sounds = args[2] ~= "off"
        keep(); refresh_volume()
        return out("sounds " .. (if options.sounds then "on" else "off") .. (if A then "" else " (there are none: smb_assets/ isn't made)"))
    elseif verb == "look" then
        local ready, info = model_ready()
        if not ready then return out("the 3D monkey isn't ready (mb model says why)") end
        if args[2] == "off" then
            preview = nil
            if reskate.viewmodel then pcall(reskate.viewmodel.hide) end
            return out("preview off")
        end
        local names = {}
        for _, c in info.clips or {} do table.insert(names, c.name) end
        if not args[2] then
            return out("clips: " .. table.concat(names, ", ") .. ". mb look <clip> shows one, mb look off stops")
        end
        local want = string.upper(args[2])
        for _, n in names do
            if string.upper(n) == want or string.upper(n) == "APE_" .. want then
                preview = {clip = n}
                return out("showing " .. n .. " (mb look off stops)")
            end
        end
        return out("no clip " .. args[2] .. ": mb look lists them")
    elseif verb == "ground" then
        -- what the rays find under the ball (or the skater): to see how water looks to them
        local at = if S.b then S.b.pos else (skater_feet() or ZERO) + UP
        S.rays = 0
        local hit = cast(at, at - UP * 80)
        return out(if hit then string.format("ground %.2f m below", at.y - hit.y) else "no ground within 80 m below (FALL OUT here)")
    elseif verb == "model" then
        local ready, info = model_ready()
        local assets = if A then "; the game's ball, bananas and sounds: yes" else "; the game's ball, bananas and sounds: no (smb_assets/)"
        if ready then return out("the 3D monkey is ready: " .. MODEL .. assets) end
        if not model_ok then return out("no 3D monkey: " .. tostring(model_why) .. assets) end
        return out("the 3D monkey: " .. (if info then tostring(info.status) .. " " .. tostring(info.why or "") else "not loaded") .. assets)
    end
    out(usage)
end)

reskate.menu.page("Monkey Ball 2", function(ui)
    ui:heading("Monkey Ball 2")
    ui:heading("Player")
    local selected=table.find(appearance.ids,options.monkey) or 1
    local picked=ui:dropdown("smb2_monkey","Monkey",appearance.labels,selected)
    if picked and picked~=selected then options.monkey=appearance.ids[picked] or options.monkey;keep() end
    local c=appearance.colour(options)
    local colour=ui:colour("smb2_ball_colour","Ball colour",{r=c.x,g=c.y,b=c.z})
    if colour and (colour.r~=c.x or colour.g~=c.y or colour.b~=c.z) then
        options.ball_r,options.ball_g,options.ball_b=colour.r,colour.g,colour.b;keep()
    end
    ui:note("Monkey changes apply to a new run. Ball colour changes apply immediately and are saved.")
    if cabinet then cabinet:menu(ui) end
    if stage_player then stage_player:menu(ui) end
    ui:heading("Roll around ReSkate")
    ui:note("Roll round the city as a monkey in a ball, as Super Monkey Ball rolls: the left stick or WASD tilts the world. LB + RB starts and stops it. Drop off anything and you land; roll out over water or off the world and it's FALL OUT.")
    ui:note("CITY GOAL RUN: a goal somewhere ahead, 60 seconds to reach it, three lives, and further each floor.")
    if ui:button("roll", if S.playing then "STOP" else "ROLL!", true) then toggle() end
    if ui:button("floors", "CITY GOAL RUN") then
        if S.playing then stop() end
        start("floors")
    end
    ui:info("Best floor", tostring(reskate.storage.get("best_floor") or 0))
    local bn = ui:toggle("bananas", "Bananas", options.bananas)
    if bn ~= options.bananas then options.bananas = bn; keep(); if not bn then S.bananas = {} end end
    local sn = ui:toggle("sounds", "Effects and voices", options.sounds)
    if sn ~= options.sounds then options.sounds = sn; keep();refresh_volume() end
    if last_audio_error then ui:warn('Last sound problem: '..last_audio_error) end
    ui:heading("HUD")
    local scale=ui:slider("hud_scale","HUD size",options.hud_scale*100,70,110,"%.0f%%")/100
    if math.abs(scale-options.hud_scale)>.001 then options.hud_scale=scale;keep() end
    ui:note("Free roll shows elapsed time. Floor mode counts down. Counters follow the screen edges.")
    local rumble = ui:toggle("rumble","Controller rumble in stages",options.rumble)
    if rumble~=options.rumble then options.rumble=rumble;keep() end
    ui:heading("Free-roll music")
    local music_on=ui:toggle("music","Random stage music",options.music)
    if music_on~=options.music then options.music=music_on;keep();if not music_on then music_player:stop() end end
    if ui:button("next_music","Next track",S.playing and not S.game) then music_player:next() end
    ui:info("Now playing",music_player.title or "Starts in free roll")
    if music_player.error then ui:warn("Music: "..music_player.error) end
    ui:heading("Sound volume")
    for _,control in {{"volume","Master volume"},{"announcer","Announcer"},{"effects","Effects and monkey"},{"rolling_volume","Rolling"},{"music_volume","Music"}} do
        local value=ui:slider(control[1],control[2],options[control[1]]*100,0,100,"%.0f%%")/100
        if math.abs(value-options[control[1]])>.001 then options[control[1]]=value;keep();refresh_volume() end
    end
    ui:note("Volume changes apply immediately and are saved. Console: mb volume 35")
    local ready = model_ready()
    local active_monkey=if stage_player and stage_player.active then stage_player.monkey else loaded_monkey
    ui:info("Monkey", if ready then appearance.labels[table.find(appearance.ids,active_monkey) or 1] elseif model_ok then "loading" else "flat (no viewmodels here)")
    if S.why then ui:warn("Last problem: " .. S.why) end
end)

-- Stage mode shares the same private avatar and sound settings. City state and
-- the native camera are released before a virtual course takes ownership.
stage_player=require("stage_mode").new(reskate,function() return options end,A,play,function() stop() end,function()
    game_clips=nil;ball_3d=false;choice=0;loaded_monkey=options.monkey;CHOICES={appearance.get(loaded_monkey).model};load_next()
end,keep,count_aloud)
cabinet=require('cabinet').new(reskate,stage_player,function() stop() end)
