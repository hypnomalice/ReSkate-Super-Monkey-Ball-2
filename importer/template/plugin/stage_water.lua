-- Whale water uses generated scene textures in SMB2 (bg_whale.c), not the
-- placeholder pictures left in its GMA. Keep the source mesh and pattern maps.
local mx=require('stage_math')
local assets=require('water_assets')
local V=vector.create
local M={}
function M.attachments(sid)
    local paths={string.format('stages/models/%03d.rsvm',sid),'fx/models/scene.rsvm','presentation/models/scene.rsvm'}
    if assets.stages[sid] then table.insert(paths,'environment/models/whale_water.rsvm') end
    return paths
end
function M.show(data,frame,hidden)
    if data.theme~=32 then return nil end
    -- These volumes drive the original whale's water distortion. They are
    -- not visible scenery; drawing them covers the surface with solid shells.
    for _,obj in data.backgrounds do if string.sub(obj.name,1,10)=='WAVE_BALL_' then
        for _,name in data.part_names[obj.part] or {} do table.insert(hidden,name) end
    end end
    for _,obj in data.backgrounds do if obj.name=='WHA_WAVE_A_skin' then
        local scale,rot,pos=table.clone(obj.scale),table.clone(obj.rot),table.clone(obj.pos)
        if obj.anim then
            local anim=obj.anim;local time=mx.loop(frame/60,anim.loop,bit32.band(obj.anim_flags or 0,1)~=0)
            for i=1,3 do
                scale[i]=mx.key(anim.channels[i],time,scale[i]);rot[i]=mx.key(anim.channels[i+3],time,rot[i]*180/32768)*32768/180
                pos[i]=mx.key(anim.channels[i+6],time,pos[i])
            end
        end
        local matrix=mx.transform(mx.vec(pos),rot,scale,{3,2,1})
        for _,name in data.part_names[obj.part] or {} do table.insert(hidden,name) end
        local normal=vector.normalize(mx.direction(matrix,V(0,1,0)))
        return {position=mx.point(matrix,mx.vec(assets.centre)),normal=normal,parts={'WhaleWaterSurface/0'},
            time=frame/60,distortion=.009,strength=.72,texture_scale=1,tint=V(91/255,156/255,193/255)},matrix
    end end
    return nil
end
return M
