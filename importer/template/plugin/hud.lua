-- Super Monkey Ball's HUD and its big words, as the game draws them (hud.c: hud_show_normal_mode_info,
-- hud_show_bomb, the READY, GO, FLOOR, GOAL, FALL OUT, TIME OVER and PERFECT sprites), in the game's own
-- fonts and pictures (smb_assets/hud*.png, from your disc). The game lays its HUD out on a 640 x 480
-- screen; here that is scaled to the screen's height, with what the game puts on the left kept to the
-- left edge, what's on the right to the right edge, and the middle in the middle.
local V = vector.create
local M = {}

local S16 = math.pi / 32768
local function sin16(a) return math.sin(a * S16) end -- mathutil_sin, in the game's angles

-- ---- the screen -------------------------------------------------------------------------------------
-- Keep the original 480-line proportions; anchor counters to the actual screen edges.
local view = {K = 1, w = 1920, h = 1080, left = 0}
function M.frame(d, scale)
    local size = d:size()
    view.h, view.K = size.y, size.y / 480 * math.clamp(scale or 1,.7,1.1)
    view.w = size.x
    view.left = (size.x - view.w) / 2
end
-- The game's x into the screen's: by which third of the game's screen it's in.
local function sx(x, anchor)
    if anchor == "l" or (anchor == nil and x < 200) then return view.left + x * view.K end
    if anchor == "r" or (anchor == nil and x > 440) then return view.left + view.w - (640 - x) * view.K end
    return view.left + view.w / 2 + (x - 320) * view.K
end
local function sy(y)
    if y>=200 and y<=280 then return view.h/2+(y-240)*view.K end
    if y>280 then return view.h-(480-y)*view.K end
    return y*view.K
end
M.sx, M.sy = sx, sy

local function rgba(r, g, b, a)
    local function c(v) return math.clamp(math.floor(v + 0.5), 0, 255) end
    return c(r) * 0x1000000 + c(g) * 0x10000 + c(b) * 0x100 + c(a)
end

-- ---- text in the game's fonts -----------------------------------------------------------------------
-- opts: scale (or scale_x, scale_y), colour {r, g, b} (the game's mulColor: the font is white), opacity,
-- add (the game's addColor, a white flash 0..255), align ("cc", "lb", "lc", "rc", "cb", "ct", "lt"),
-- anchor ("l", "r", "c"), advance (instead of the font's)
function M.text(d, A, font_name, x, y, text, opts)
    local F = A.hud.fonts[font_name]
    if not F then return 0 end
    opts = opts or {}
    local k = view.K
    local scale_x = (opts.scale_x or opts.scale or 1) * k
    local scale_y = (opts.scale_y or opts.scale or 1) * k
    local advance = opts.advance or F.advance
    local width = 0
    for i = 1, #text do
        local c = string.sub(text, i, i)
        local a = advance
        if font_name == "big" then a = if c == " " then 18 elseif c == "I" then 30 else 72 end -- get_char_width
        width += a
    end
    local wpx, hpx = width * scale_x, F.h * scale_y
    local align = opts.align or "cc"
    local px = sx(x, opts.anchor)
    local py = sy(y)
    local h1, v1 = string.sub(align, 1, 1), string.sub(align, 2, 2)
    if h1 == "c" then px -= wpx / 2 elseif h1 == "r" then px -= wpx end
    if v1 == "c" then py -= hpx / 2 elseif v1 == "b" then py -= hpx end
    local col = opts.colour or {255, 255, 255}
    local alpha = 255 * (opts.opacity or 1)
    local tint = rgba(col[1], col[2], col[3], alpha)
    local flash = if opts.add and opts.add > 0 then rgba(255, 255, 255, alpha * opts.add / 255) else nil
    local file = "smb_assets/" .. F.file .. ".png"
    for i = 1, #text do
        local byte = string.byte(text, i)
        local c = string.char(byte)
        local a = advance
        if font_name == "big" then a = if c == " " then 18 elseif c == "I" then 30 else 72 end
        if c ~= " " and byte >= F.first and byte <= F.last then
            local index = byte - F.first
            local gx = F.x + (index % F.columns) * F.step_x
            local gy = F.y + (index // F.columns) * F.step_y
            -- Sample texel centres. The final row/column belong to the next
            -- glyph; a boundary UV blends those outlines into this rectangle.
            local end_inset = if font_name == 'big' or font_name == 'text' then 1.5 else .5
            local uv = {(gx + .5) / F.sheet_w, (gy + .5) / F.sheet_h,
                (gx + F.w - end_inset) / F.sheet_w, (gy + F.h - end_inset) / F.sheet_h}
            -- a narrow glyph (I) sits in the middle of its cell, as the game draws it
            local cell_x = px - (F.w - a) * scale_x / 2
            local tl, br = V(cell_x, py, 0), V(cell_x + F.w * scale_x, py + F.h * scale_y, 0)
            d:image(file, tl, br, {uv = uv, colour = tint})
            if flash then d:image(file, tl, br, {uv = uv, colour = flash}) end
        end
        px += a * scale_x
    end
    return wpx
end

-- A picture from the HUD sheet, centred on (x, y) in the game's screen, at its own size times scale.
function M.picture(d, A, name, x, y, scale, opts)
    local P = A.hud.pictures[name]
    if not P then return end
    opts = opts or {}
    local k = view.K * (scale or 1) * (opts.size or 1)
    local w, h = P[3] * k, P[4] * k
    if opts.sx then w *= opts.sx end
    if opts.sy then h *= opts.sy end
    local px, py = sx(x, opts.anchor), sy(y)
    if opts.align == "lt" then px += w / 2; py += h / 2 end
    local uv = {(P[1]+.5) / 512, (P[2]+.5) / 512, (P[1] + P[3]-.5) / 512, (P[2] + P[4]-.5) / 512}
    local alpha = 255 * (opts.opacity or 1)
    local col = opts.colour or {255, 255, 255}
    d:image("smb_assets/hud.png", V(px - w / 2, py - h / 2, 0), V(px + w / 2, py + h / 2, 0), {uv = uv, colour = rgba(col[1], col[2], col[3], alpha),rotation=(opts.rotation or 0)%360})
end

function M.step_clock(c,timer,phase)
    if not c then return end
    if phase=='goal' or phase=='timeover' then c.velocity=math.min(0,c.velocity+32)
    elseif phase=='play' and timer<600 then c.velocity-=4 end
    if phase=='play' or phase=='goal' or phase=='timeover' then c.rotation=(c.rotation+c.velocity)%65536 end
    if phase=='timeover' then c.red+=.02*(64-c.red);c.green*=.98
    elseif phase=='play' and timer<600 then
        c.pulse+=if c.pulse>16384 then c.pulse_step*6 else c.pulse_step
        c.pulse=math.clamp(c.pulse,0,32768)
        c.green=255-192*(1-sin16(c.pulse))
        if c.pulse==32768 then c.pulse=0;c.pulse_step+=68 end
    end
end

-- ---- the HUD ------------------------------------------------------------------------------------------
-- state: score, lives, monkey ("aiai", ...), bananas (the count toward 100), speed (game units a
-- frame), floor (a number, or nil), timer_frames and limit_frames (nil: no clock)
local HEADS = {aiai = "head_aiai", meemee = "head_meemee", baby = "head_baby", gongon = "head_gongon"}
-- Positions and texture choices follow SMB2 hud_ingame.c's normal game HUD.
function M.draw_hud(d,A,st,frame_count)
    M.picture(d,A,"score_plate",16,24,1,{anchor="l",align="lt"})
    M.picture(d,A,"score",16,24,1,{anchor="l",align="lt"})
    local score=string.format("%07d",math.floor(st.score or 0))
    M.text(d,A,"speed",80,25,score,{align="lt",anchor="l"})
    if st.timer_frames then
        M.picture(d,A,"clock",320,64,1,{anchor="c"})
        local hurry=not st.free and st.timer_frames<600
        local tint=if hurry then {255,125+math.floor(100*math.abs(math.sin(frame_count*.14))),125} else {255,255,255}
        if st.clock then tint={st.clock.red,st.clock.green,st.clock.green} end
        M.picture(d,A,"clock_ball",320,63,1,{anchor="c",colour=tint,rotation=if st.clock then st.clock.rotation*360/65536 else 0})
        M.picture(d,A,"time",320,28,1,{anchor="c"})
        M.text(d,A,"num24",320,63,string.format("%03d",math.max(0,st.timer_frames)//60),{align="cc",anchor="c"})
        M.text(d,A,"num22",315,95,string.format(":%02d",math.floor((st.timer_frames%60)*100/60)),{align="cc",anchor="c"})
    end
    M.picture(d,A,"banana_plate",515,24,1,{anchor="r",align="lt"})
    local duration=if st.pickup_bunch then 60 else 20
    local remaining=if st.pickup_age then math.max(0,duration-st.pickup_age) else 0
    M.picture(d,A,"banana_icon",513,22,1,{anchor="r",align="lt",rotation=45*sin16(remaining*0x0CCC)})
    M.text(d,A,"speed",538,25,string.format("%03d",st.bananas or 0),{align="lt",anchor="r"})
    -- hud_ingame.c: the face medallion, a colon, then a separate small lives medallion.
    M.picture(d,A,"life_plate",559,83,1,{anchor="r"})
    local face=st.face or (if frame_count%240<6 then "head_blink" else "head_aiai")
    if st.monkey then
        local id=require('monkey_appearance').id(st.monkey)
        local frame=({head_aiai=0,head_blink=1,head_smile=2,head_scared=3,head_happy=4,head_cry=5})[face] or 0
        local x,y=sx(559,'r'),sy(85);local w,h=32*view.K,20.8*view.K
        d:image('smb_assets/heads_'..id..'.png',V(x-w,y-h,0),V(x+w,y+h,0),
            {uv={(frame*64+.5)/384,.5/64,(frame*64+63.5)/384,63.5/64},colour=0xFFFFFFFF})
    else M.picture(d,A,face,559,85,1,{anchor="r",sy=.65}) end
    M.picture(d,A,"life_plate",607,59,.71428,{anchor="r"})
    M.text(d,A,"num12",584,66,":",{align="cc",anchor="r"})
    M.text(d,A,"num12",607,59,tostring(math.max(0,(st.lives or 3)-1)),{align="cc",anchor="r"})
    M.text(d,A,"white",16,410,string.format("%3.0f",math.min(999,(st.speed or 0)*(if st.floor then 134.2162 else 216))),{align="lt",anchor="l"})
    if st.floor then M.text(d,A,"text",66,410,"mph",{anchor="l",align="lt",scale=.56})
    else M.picture(d,A,"kmh",66,410,.75,{anchor="l",align="lt"}) end
    if st.title then
        local label=(if ((st.course or 0)>=4 and (st.course or 0)<=6) or st.course==8 then "EX " else "")..tostring(st.floor).." "..string.upper(st.title)
        local scale=math.min(.92,240/(#label*12))
        local width=math.max(80,32+#label*12*scale)
        -- The medallion stays round while the gold rule extends under the name.
        M.picture(d,A,"floor_plate",16,432,1,{anchor="l",align="lt"})
        local tile=A.hud.pictures.floor_plate
        local u,v=tile[1],tile[2]
        d:image("smb_assets/hud.png",V(sx(76,"l"),sy(444),0),V(sx(16+width,"l"),sy(464),0),
            {uv={(u+60.5)/512,(v+12.5)/512,(u+79.5)/512,(v+31.5)/512},colour=0xFFFFFFFF})
        local badges={"cloud","moon","star","cloud","moon","star","crown","crown"}
        M.picture(d,A,badges[st.course or 1] or "cloud",32,447,.78,{anchor="l"})
        M.text(d,A,"text",52,439,label,{align="lt",anchor="l",scale=scale,advance=12,colour={255,226,80}})
        return
    end
    M.text(d,A,"text",16,442,if st.floor then "FLOOR "..tostring(st.floor) else "FREE ROLL",{align="lt",anchor="l"})
end
-- ---- the big words ------------------------------------------------------------------------------------
-- Each is (kind, t: frames since it began, n: how long it lasts), drawn as its sprite in hud.c draws it.
local function centred(d, A, text, x, y, opts)
    opts.align = "cc"
    opts.anchor = "c"
    M.text(d, A, "big", x, y, text, opts)
end

-- ready_sprite_main: grows in from flat, settles with a bounce, squeezes away.
local function ready(d, A, t, n)
    local o, scale_x, scale_y = 1, 1, 1
    local left = n - t
    if t < 30 then
        o, scale_y = 0.03333 * t, sin16(t * 0x222)
    elseif t < 60 then
        scale_y = 1 - sin16((t - 30) * 0x444) * 0.2
    elseif left <= 15 then
        o, scale_x = 0.06666 * left, 0.06666 * left
    end
    centred(d, A, "READY", 320, 240, {colour = {255, 200, 0}, opacity = o, scale_x = scale_x, scale_y = scale_y})
end

-- go_sprite_main and go_sprite_draw: G and O fly in from either side, bounce, flash, and fly apart.
local function go(d, A, t, n, frame_count)
    -- go_sprite_main is a 60-frame effect. A longer banner lifetime used to
    -- drive its exit scale below zero, flipping stretched atlas rectangles.
    n=math.min(n,60)
    if t>=n then return end
    local left = n - t
    local o, add, scale_x, scale_y = 1, 0, 1, 1
    if t < 15 then
        o, scale_x, scale_y = t * 0.06666, 1 + (15 - t) * 0.1, 1 + (15 - t) * -0.04
    elseif t < 30 then
        local a = (t - 15) * 0x888
        add = ((frame_count // 2) % 2) * 192
        scale_x, scale_y = 1 - sin16(a) * 0.5, 1 + sin16(a)
    elseif t < 45 then
        local a = (t - 30) * 0x888
        add = ((frame_count // 2) % 2) * 192
        scale_x, scale_y = 1 + sin16(a) * 0.75, 1 - sin16(a) * 0.375
    else
        o, scale_x, scale_y = left * 0.06666, 1 + (15 - left) * -0.04, 1 + (15 - left) * 0.1
    end
    local half_w = 1.5 * 36 * scale_x
    for i = 0, 1 do
        local dx, dy = 0, 0
        if t < 15 then
            dx = (if i == 0 then -320 else 320) * sin16((15 - t) * 0x444)
        elseif t >= 45 then
            dy = (if i == 0 then -240 else 240) * sin16((15 - left) * 0x444)
        end
        M.text(d, A, "big", 320 + dx + (if i == 0 then -half_w else half_w), 240 + dy, if i == 0 then "G" else "O",
            {align = "cc", anchor = "c", colour = {0, 128, 255}, add = add, opacity = o, scale_x = 1.5 * scale_x, scale_y = 1.5 * scale_y})
    end
end

-- floor_intro_sprite_draw: FLOOR's letters slide in one by one, then the number; it fades out.
local function floor_intro(d, A, t, n, floor)
    local text = string.format("FLOOR %d", floor)
    local space = string.find(text, " ") - 1
    local fade = math.max(0, t - (n - 15))
    local opacity = if fade > 0 then 1 - fade / 15 else 1
    local centre_x = (#text * 57) / 2
    for i = 0, #text - 1 do
        local c = string.sub(text, i + 1, i + 1)
        local show = true
        if i == space then show = false
        elseif i > space then show = t >= 30 + space * 16
        elseif i > 0 then show = t >= 30 + (i - 1) * 16 end
        if show then
            local xo, yo = 0, 0
            if i == 0 and t < 30 then xo = (30 - t) * -5
            elseif i > 0 and i < space and t < 30 + i * 16 then xo = -3.6 * (30 + i * 16 - t)
            elseif i > space then xo = -28 end
            if fade > 0 then
                local sign = if (i % 2) == 1 then 1 else -1
                yo = fade * 8 * (if i < space then -sign else sign)
            end
            local o = opacity
            if i > space then o = math.min(0.0625 * (t - 30 - space * 16), opacity)
            elseif i > 0 then o = math.min(0.0625 * (t - 30 - (i - 1) * 16), opacity) end
            M.text(d, A, "big", 320 - centre_x + 14.4 + 57.6 * i + xo, 240 - 25.6 + yo, c,
                {align = "lt", anchor = "c", colour = {255, 255, 0}, opacity = math.clamp(o, 0, 1), scale_x = 0.79, scale_y = 0.8 + 0.01 * math.abs(yo)})
        end
    end
end

-- fall_out_sprite_main and time_over_sprite_main: drop in, bounce, (FALL OUT then shrinks into the corner).
local function drop(d, A, text, t, n, to_corner)
    local left = n - t
    local o, x, y, scale = 1, 320, 240, 1
    if t < 30 then o, y = 0.03333 * t, 240 - (30 - t) * 6
    elseif t < 60 then y = 240 - 32 * sin16((t - 30) * 0x444)
    elseif t < 90 then y = 240 - 8 * sin16((t - 60) * 0x444)
    elseif left <= 15 then o = 0.06666 * left end
    if to_corner then
        if t >= 120 then x, y, scale = 496, 420, 0.5
        elseif t >= 90 then
            local k = t - 90
            x, y, scale = 320 + k * 5.86666, 240 + k * 6, 1 - k * 0.01666
        end
    end
    centred(d, A, text, x, y, {colour = {255, 140, 0}, opacity = o, scale = scale})
end

-- goal_sprite_draw: GOAL!! (the game's own picture) comes together from four copies, flashes, and moves
-- to the corner.
local function goal(d, A, t, n)
    local left = n - t
    local o, flash = 1, 0
    if t < 30 then o = t * 0.016666
    elseif t < 45 then flash = sin16((t - 30) * 0x888) * 255
    elseif left <= 15 then o = left * 0.06666 end
    local x, y, scale = 320, 320, 1
    if t >= 210 then x, y, scale = 561, 420, 0.5
    elseif t >= 180 then
        local k = t - 180
        x, y, scale = 320 + k * 8.03333, 320 + k * 3.33333, 1 - k * 0.01666
    end
    if t < 30 then
        local spread = (30 - t) * 0.03333
        for _, c in {{-1, 1}, {1, 1}, {1, -1}, {-1, -1}} do
            M.picture(d, A, "goal", x + spread * 216 * c[1], y + spread * 192 * c[2], scale, {anchor = "c", opacity = o})
        end
    else
        M.picture(d, A, "goal", x, y, scale, {anchor = "c", opacity = o})
        if flash > 1 then M.picture(d, A, "goal", x, y, scale, {anchor = "c", opacity = o * flash / 255 * 0.6, colour = {255, 255, 255}}) end
    end
end

-- bonus_finish_sprite_main (PERFECT): pops in and stays a moment.
local function perfect(d, A, t, n)
    local left = n - t
    local scale = if t < 10 then 0.5 + 0.05 * t else 1
    local o = if left <= 15 then left / 15 else 1
    centred(d, A, "PERFECT", 320, 240, {colour = {255, 255, 255}, opacity = o, scale = scale})
end

local function gameover(d,A,t,n)
    local angle,velocity=0,0
    for f=0,math.floor(math.min(t,240)) do
        if f>=80 and f<150 then angle+=velocity;velocity=(velocity-4096-angle)*.9
        elseif f>=200 then angle+=velocity;velocity=(velocity-angle)*.85 end
    end
    for i,x in {57,129,201,273,367,439,511,583} do
        local age=t-(i-1)*4;local p=math.clamp(age/30,0,1)
        local y=if age>0 and age<30 then 240-200*math.sin(math.pi*p) else 240
        M.text(d,A,'big',x,y,string.sub('GAMEOVER',i,i),{anchor='c',scale=1,colour={255,128,0},
            opacity=math.clamp(p,0,1)*math.clamp((n-t)/60,0,1),rotation=angle*360/65536})
    end
end

-- banners: a list of {kind, t (frames since it began), n (frames it lasts), floor}
function M.draw_banners(d, A, banners, frame_count)
    for _, b in banners do
        local t, n = b.t, b.n
        if t >= 0 and t < n then
            if b.kind == "ready" then ready(d, A, t, n)
            elseif b.kind == "go" then go(d, A, t, n, frame_count)
            elseif b.kind == "floor" then floor_intro(d, A, t, n, b.floor or 1)
            elseif b.kind == "fallout" then drop(d, A, "FALL OUT", t, n, true)
            elseif b.kind == "timeover" then drop(d, A, "TIME OVER", t, n, false)
            elseif b.kind == "goal" then goal(d, A, t, n)
            elseif b.kind == "perfect" then perfect(d, A, t, n)
            elseif b.kind == "bonus_finish" then
                local k=math.clamp(t/30,0,1)
                centred(d,A,"BONUS FINISH",320,240,{scale=.8*k+5*(1-k),colour={255,128,0}})
            elseif b.kind == "1up" then
                if t>=30 then
                    local age=t-30
                    local edge=math.min(age,n-t,30)
                    local offset=if edge==30 then 0 else math.cos(edge*0x222*math.pi/32768)*320
                    local colours={{0,0,0},{255,0,0},{255,255,255},{255,255,0}}
                    M.text(d,A,"big",320+(if age<30 then offset else -offset),300,"1UP",
                        {align="cc",anchor="c",scale=.7,colour=colours[1+(age//2)%4],opacity=edge/30})
                end
            elseif b.kind == "hurry" then
                -- hurry_up_sprite_main: blinks every other frame, shaking, for half a second
                if t % 2 == 1 then
                    b.jx = (b.jx or 0) + 4 * (math.random() - 0.5)
                    b.jy = (b.jy or 0) + 2 * (math.random() - 0.5)
                    centred(d, A, "HURRY UP", 320 + b.jx, 240 + b.jy, {colour = {255, 128, 0}, scale = 0.5})
                end
            elseif b.kind == "gameover" then
                gameover(d,A,t,n)
            elseif b.kind == "text" then centred(d, A, b.text, 320, b.y or 300, {colour = b.colour or {255, 255, 255}, scale = b.scale or 0.4,
                opacity = math.clamp(math.min(t / 10, (n - t) / 15), 0, 1)})
            end
        end
    end
end

return M
