local mx=require('stage_math')
local V=vector.create
local UP=V(0,1,0)
local M={}
local CAPACITY=48
function M.draw(cache,source,blend,ball_pos,parts,hidden,effects)
    local candidates={}
    for gi,g in source.data.groups do
        local state=source.collider.groups[gi]
        local transform=mx.mix(state.previous,state.matrix,blend)
        for j,obj in g.bananas do
            local key=gi..':'..j
            if not source.collected[key] then
                local position=mx.point(transform,mx.vec(obj.pos))
                local delta=position-ball_pos
                local distance=vector.dot(delta,delta)
                if distance<3600 then table.insert(candidates,{key=key,pos=position,distance=distance,bunch=obj.type%2==1}) end
            end
        end
    end
    table.sort(candidates,function(a,b)return a.distance<b.distance end)
    local casts=0
    for i=1,CAPACITY do
        local name='FruitShadow'..i
        local fruit=candidates[i]
        local hit=if fruit then cache[fruit.key] else nil
        local stamp=source.frame
        if fruit and casts<6 and (not hit or math.abs(stamp-hit.stamp)>12 or vector.magnitude(fruit.pos-hit.fruit)>.55) then
            local p,n,gi=source.collider:ray(fruit.pos+UP*.02,fruit.pos-UP*16,blend)
            hit={stamp=stamp,fruit=fruit.pos}
            if p and gi and n.y>.05 then
                local s=source.collider.groups[gi]
                local inv=mx.affine_inverse(mx.mix(s.previous,s.matrix,blend))
                hit.point=mx.point(inv,p);hit.normal=mx.direction(inv,n);hit.group=gi
            end
            cache[fruit.key]=hit;casts+=1
        end
        if not hit or not hit.group or math.abs(stamp-hit.stamp)>45 then table.insert(hidden,name);continue end
        local s=source.collider.groups[hit.group]
        local mat=mx.mix(s.previous,s.matrix,blend)
        local n=vector.normalize(mx.direction(mat,hit.normal))
        local surface=mx.point(mat,hit.point)
        local h=fruit.pos.y-surface.y
        if h<-.04 or h>=16 then table.insert(hidden,name);continue end
        local radius=(if fruit.bunch then .75 else .5)*(1+3*math.max(0,h)/16)
        local x=vector.normalize(vector.cross(if math.abs(n.z)<.9 then V(0,0,1) else V(1,0,0),n))*radius
        local z=vector.cross(x,n)
        local at=surface+n*.012
        parts[name]={x.x,n.x,z.x,at.x,x.y,n.y,z.y,at.y,x.z,n.z,z.z,at.z}
        effects[name]=V(math.clamp((16-h)/8,0,1),0,0)
    end
end
return M
