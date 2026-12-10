local M={}
local function equal(a,b)
    if typeof(a)~=typeof(b) then return false end
    if type(a)=='number' then return math.abs(a-b)<.00001 end
    if typeof(a)=='vector' then return vector.magnitude(a-b)<.00001 end
    return a==b
end
function M.diff(base,value)
    if equal(base,value) then return nil end
    if type(base)~='table' or type(value)~='table' then return {0,value} end
    local changes,removed={},{}
    for key,v in value do local patch=M.diff(base[key],v);if patch then changes[key]=patch end end
    for key in base do if value[key]==nil then table.insert(removed,key) end end
    if next(changes)==nil and #removed==0 then return nil end
    return {1,changes,removed}
end
function M.apply(base,patch,depth)
    depth=depth or 0;assert(depth<25 and type(patch)=='table')
    if patch[1]==0 then return patch[2] end
    assert(patch[1]==1 and type(base)=='table' and type(patch[2])=='table' and type(patch[3])=='table')
    local out=table.clone(base)
    for key,value in patch[2] do out[key]=M.apply(base[key],value,depth+1) end
    for _,key in patch[3] do assert(type(key)=='number' or type(key)=='string');out[key]=nil end
    return out
end
return M
