local data=require('monkey_assets')
local V=vector.create
local M={ids={'aiai','meemee','baby','gongon'},labels={'AiAi','MeeMee','Baby','GonGon'}}
function M.id(value) return if type(value)=='string' and data[value] then value else 'aiai' end
function M.get(id) return data[M.id(id)] end
function M.colour(options)
    local function channel(value,default)
        return if type(value)=='number' and value==value then math.clamp(value,0,1) else default
    end
    return V(channel(options.ball_r,0),channel(options.ball_g,.8),channel(options.ball_b,0))
end
function M.materials(colour)
    return {['SMB2 coloured shell']=colour,['SMB2 coloured inner shell']=colour,['SMB2 equator rim']=colour}
end
function M.packet(id,colour) return {monkey=M.id(id),colour=colour} end
function M.validate(value)
    if value==nil then return 'aiai',V(0,.8,0) end -- older cabinet packets
    assert(type(value)=='table' and data[value.monkey],'Unknown spectator monkey')
    local c=value.colour
    assert(typeof(c)=='vector' and c.x>=0 and c.x<=1 and c.y>=0 and c.y<=1 and c.z>=0 and c.z<=1,'Invalid spectator ball colour')
    return value.monkey,c
end
return M
