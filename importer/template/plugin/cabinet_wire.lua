-- Private, bounded state transport. No executable text crosses the lobby.
local M={MAX=60000}
local V=vector.create
local dictionary=string.split('sid limit view ui b cam facing collected timer phase phase_frame finish lose_clip ready drop_visible frame animation groups dynamic pos vel tilt rot_x rot_z axis ape air grounded normal spin spin_axis eye look lift_eye fall_tilt fall_point matrix previous jamabars bumpers scale rotation offset goals buttons nodes normals broken open pressed_at previous_offset press_velocity hit_at clip time loop previous_time run_index score score_shown lives failure_lives bananas clock_state banners outcome clear_at clear_score time_multiplier stage_score pickup_at pickup_bunch paused pause_menu continues continue_choice extra_course minimap goal_exit attempt replay total_elapsed at n kind text bounds radius centre size mode zoom velocity elapsed duration position forward up id occupant revision seq part count data owner return_choice choice page',' ')
local dictionary_ids={};for i,key in dictionary do dictionary_ids[key]=i end
function M.encode(value)
    local out=buffer.create(M.MAX);local at,nodes=0,0;local strings={};local count=0
    local function reserve(n) assert(at+n<=M.MAX,'Cabinet state is too large') end
    local function byte(n) reserve(1);buffer.writeu8(out,at,n);at+=1 end
    local function short(n) reserve(2);buffer.writeu16(out,at,n);at+=2 end
    local function float(n) assert(n==n and math.abs(n)<=1e12,'Non-finite cabinet state');reserve(4);buffer.writef32(out,at,n);at+=4 end
    local write
    write=function(v,depth)
        nodes+=1;assert(nodes<=12000 and depth<=24,'Cabinet state exceeds its bounds')
        local kind=typeof(v)
        if v==nil then byte(0)
        elseif kind=='boolean' then byte(if v then 2 else 1)
        elseif kind=='number' then
            if v%1==0 and v>=0 and v<=65535 then byte(3);short(v) else byte(4);float(v) end
        elseif kind=='vector' then byte(5);float(v.x);float(v.y);float(v.z)
        elseif kind=='string' then
            assert(#v<=3200,'Cabinet string is too long')
            if dictionary_ids[v] then byte(10);byte(dictionary_ids[v])
            elseif strings[v] then byte(6);short(strings[v])
            else byte(7);short(#v);reserve(#v);buffer.writestring(out,at,v);at+=#v;count+=1;strings[v]=count end
        elseif kind=='table' then
            local keys={};for key in v do assert(type(key)=='string' or type(key)=='number','Invalid state key');table.insert(keys,key) end
            assert(#keys<=4096,'Too many state fields')
            local array=#keys==#v
            if array then for _,key in keys do if type(key)~='number' or key%1~=0 or key<1 or key>#keys then array=false;break end end end
            byte(if array then 9 else 8);short(#keys)
            if array then for i=1,#keys do write(v[i],depth+1) end
            else for _,key in keys do write(key,depth+1);write(v[key],depth+1) end end
        else error('Unsupported cabinet state type: '..kind) end
    end
    write(value,0);local result=buffer.create(at);buffer.copy(result,0,out,0,at);return buffer.tostring(result)
end
function M.decode(text)
    if type(text)~='string' or #text>M.MAX then return nil end
    local ok,value=pcall(function()
        local input=buffer.fromstring(text);local at,nodes=0,0;local strings={}
        local function byte() local n=buffer.readu8(input,at);at+=1;return n end
        local function short() local n=buffer.readu16(input,at);at+=2;return n end
        local function float() local n=buffer.readf32(input,at);at+=4;assert(n==n and math.abs(n)<=1e12);return n end
        local read
        read=function(depth)
            nodes+=1;assert(nodes<=12000 and depth<=24);local tag=byte()
            if tag==0 then return nil elseif tag==1 then return false elseif tag==2 then return true
            elseif tag==3 then return short() elseif tag==4 then return float()
            elseif tag==5 then local x,y,z=float(),float(),float();return V(x,y,z)
            elseif tag==6 then return assert(strings[short()])
            elseif tag==10 then return assert(dictionary[byte()])
            elseif tag==7 then local n=short();assert(n<=3200);local s=buffer.readstring(input,at,n);at+=n;table.insert(strings,s);return s
            elseif tag==9 then local n=short();assert(n<=4096);local result={};for i=1,n do result[i]=read(depth+1) end;return result
            elseif tag==8 then
                local n=short();assert(n<=4096);local result={}
                for _=1,n do local key=read(depth+1);assert(type(key)=='string' or (type(key)=='number' and key==key));assert(result[key]==nil);result[key]=read(depth+1) end
                return result
            else error('Invalid cabinet packet') end
        end
        local result=read(0);assert(at==#text);return result
    end)
    return if ok then value else nil
end
return M
