-- SMB2 PC's default circular host stick -> GC octagon -> game's square/response curve.
-- References: smb2-pc/src/input/gc_stick.c and docs/stick.md (CC0).
local M = {}
local function float(v) return vector.create(v,0,0).x end
local CURVE = {
    0,0,0,0,0,0,0,0,0,0,0,0,0,1,1,1,1,1,1,2,2,2,2,3,3,3,4,4,4,5,5,5,6,6,7,7,7,8,8,9,
    9,10,10,11,11,12,12,13,14,14,15,15,16,17,17,18,19,19,20,21,22,22,23,24,25,25,26,27,28,29,
    29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51,52,54,55,56,57,58,60,
}
local GATE = {{84,0},{59,59},{0,84},{-59,59},{-84,0},{-59,-59},{0,-84},{59,-59}}
local SQUARE = {{105,0},{105,105},{0,105},{-105,105},{-105,0},{-105,-105},{0,-105},{105,-105}}
local function trunc(v) return if v < 0 then math.ceil(v) else math.floor(v) end
local function curve(v)
    local i = trunc(v)
    return math.sign(i) * CURVE[math.min(99, math.abs(i)) + 1] / 60
end
function M.game(x, y)
    for j = 1, 8 do
        local n = j % 8 + 1
        local p, q = GATE[j], GATE[n]
        local inv = float(1 / (p[1] * q[2] - q[1] * p[2]))
        local a = float(inv * (q[2] * x - q[1] * y))
        local b = float(inv * (-p[2] * x + p[1] * y))
        if a >= 0 and b >= 0 then
            return curve(float(float(a * SQUARE[j][1]) + float(b * SQUARE[n][1]))), curve(float(float(a * SQUARE[j][2]) + float(b * SQUARE[n][2])))
        end
    end
    return 0, 0
end
local function map_axis(v) return math.clamp(math.floor(v * 127 + 128 + 0.5), 1, 255) - 128 end
function M.host(x, y, deadzone)
    x,y=float(x),float(y)
    local angle = math.atan2(y, x)
    local distance = math.sqrt(x*x + y*y)
    local dz = deadzone or 0.05
    distance = if distance > dz then math.min(1, (distance - dz) / (1 - dz)) else 0
    local sector = angle % (math.pi / 4)
    local radius = 0.7937125 * math.sin(3 * math.pi / 8) / math.sin(5 * math.pi / 8 - sector)
    return M.game(map_axis(math.cos(angle) * distance * radius), map_axis(math.sin(angle) * distance * radius))
end
return M
