-- A bounded presentation history. Playback never runs physics or game events.
-- game_mode.c: goal replay rewinds 150..240 frames; ringout uses two shots.
local M={CAPACITY=360}
local function copy(value)
    if type(value)~='table' then return value end
    local out={}
    for k,v in value do out[k]=copy(v) end
    return out
end
M.copy=copy
local fields={'b','cam','facing','previous','collected','fx','timer','phase','phase_frame','finish','lose_clip','ready','drop_visible','frame','animation','replay_sounds'}
function M.capture(source,compact,packed)
    local out={groups={},dynamic={}}
    for _,key in fields do if not compact or (key~='fx' and key~='previous' and key~='replay_sounds') then out[key]=copy(source[key]) end end
    if packed then
        for _,state in source.collider.groups do
            if not state.previous or #state.matrix~=12 or #state.previous~=12 then packed=false;break end
        end
    end
    if packed then
        -- Replay needs exact visible matrices, not each group's physics table.
        -- Flat doubles preserve every value while avoiding hundreds of thousands
        -- of retained Lua tables on stages such as FIGHTERS (109 groups).
        out.group_buffer=buffer.create(#source.collider.groups*26*8)
        out.group_count=#source.collider.groups
    end
    for i,state in source.collider.groups do
        local group={}
        if packed then
            local at=(i-1)*26*8
            for axis=1,12 do
                buffer.writef64(out.group_buffer,at+(axis-1)*8,state.matrix[axis])
                buffer.writef64(out.group_buffer,at+(axis+11)*8,state.previous[axis])
            end
            buffer.writef64(out.group_buffer,at+24*8,state.time or 0)
            buffer.writef64(out.group_buffer,at+25*8,state.angle or 0)
            if #state.jamabars>0 then group.jamabars=copy(state.jamabars) end
            if #state.bumpers>0 then group.bumpers=copy(state.bumpers) end
        else
            for key,value in state do
                -- Triangle decode caches are immutable acceleration data, not replay state.
                if key~='cache' then group[key]=copy(value) end
            end
        end
        if not packed or next(group) then out.groups[i]=group end
    end
    for i,group in source.data.groups do
        local dynamic={goals={},buttons={},bumpers={}}
        for j,obj in group.goals do dynamic.goals[j]=copy(obj.goal_state) end
        for j,obj in group.buttons do dynamic.buttons[j]={offset=obj.offset,previous_offset=obj.previous_offset,
            press_velocity=obj.press_velocity,pressed_at=obj.pressed_at} end
        for j,obj in group.bumpers do dynamic.bumpers[j]={hit_at=obj.hit_at} end
        if not packed or #dynamic.goals>0 or #dynamic.buttons>0 or #dynamic.bumpers>0 then out.dynamic[i]=dynamic end
    end
    return out
end
function M.new()
    return {slots={},first=nil,last=nil,count=0}
end
function M.push(history,source)
    local frame=source.frame
    if history.last and frame<=history.last then return end
    local snapshot=M.capture(source,false,true)
    history.slots[frame%M.CAPACITY+1]=snapshot
    history.read_frame=nil;history.read=nil
    history.last=frame
    history.first=math.max(history.first or frame,frame-M.CAPACITY+1)
    history.count=math.min(M.CAPACITY,history.count+1)
end
function M.animation(history,frame,animation)
    local snapshot=history.slots[frame%M.CAPACITY+1]
    if snapshot and snapshot.frame==frame then
        snapshot.animation=copy(animation)
        if history.read_frame==frame then history.read.animation=snapshot.animation end
    end
end
function M.at(history,frame)
    if history.read_frame==frame then return history.read end
    local snapshot=history.slots[frame%M.CAPACITY+1]
    if not snapshot or snapshot.frame~=frame then return nil end
    if not snapshot.group_buffer then return snapshot end
    local decoded=table.clone(snapshot);decoded.groups={}
    for i=1,snapshot.group_count do
        local at=(i-1)*26*8
        local group=table.clone(snapshot.groups[i] or {})
        group.matrix={};group.previous={}
        for axis=1,12 do
            group.matrix[axis]=buffer.readf64(snapshot.group_buffer,at+(axis-1)*8)
            group.previous[axis]=buffer.readf64(snapshot.group_buffer,at+(axis+11)*8)
        end
        group.time=buffer.readf64(snapshot.group_buffer,at+24*8)
        group.angle=buffer.readf64(snapshot.group_buffer,at+25*8)
        group.jamabars=group.jamabars or {};group.bumpers=group.bumpers or {}
        decoded.groups[i]=group
    end
    history.read_frame=frame;history.read=decoded
    return decoded
end
function M.begin(history,kind,speed,result_frame)
    if not history.last then return nil end
    local duration=if kind=='goal' then math.clamp(math.floor(210+300*(speed or 0)),210,300) else 120
    local window=if kind=='goal' then duration-60 else 120
    local first=math.max(history.first,history.last-window+1)
    if kind=='goal' and result_frame then
        -- Keep the lead-in while consuming the extra frames recorded through lift-off.
        first=math.max(history.first,math.min(history.last,result_frame+60)-window+1)
        duration=math.min(duration,history.last-first+1)
    end
    return {kind=kind,elapsed=0,duration=duration,first=first,
        last=history.last,shot=1,acc=0,skip_held=true}
end
function M.current(history,playback)
    local frame=math.min(playback.last,playback.first+math.floor(playback.elapsed))
    return M.at(history,frame)
end
function M.view(snapshot,live,collider)
    local view=table.clone(live)
    -- These point at earlier presentation views. Carrying them into a clone
    -- retains every prior replay/spectator frame until the stage ends.
    view.presentation_source=nil;view.spectator_view=nil
    for _,key in fields do view[key]=snapshot[key] end
    view.acc=live.replay.acc
    view.replaying=true
    view.animation=snapshot.animation
    view.data=table.clone(live.data);view.data.groups={}
    for i,group in live.data.groups do
        local shown=table.clone(group)
        shown.goals={};shown.buttons={};shown.bumpers={}
        for j,obj in group.goals do
            local goal=table.clone(obj);goal.goal_state=snapshot.dynamic[i].goals[j];shown.goals[j]=goal
        end
        for j,obj in group.buttons do
            local button=table.clone(obj)
            for _,key in {'offset','previous_offset','press_velocity','pressed_at'} do button[key]=snapshot.dynamic[i].buttons[j][key] end
            shown.buttons[j]=button
        end
        for j,obj in group.bumpers do
            local bumper=table.clone(obj);bumper.hit_at=snapshot.dynamic[i].bumpers[j].hit_at;shown.bumpers[j]=bumper
        end
        view.data.groups[i]=shown
    end
    collider.groups={}
    for i,state in snapshot.groups do
        local group=table.clone(state);group.cache={};collider.groups[i]=group
    end
    view.collider=collider
    return view
end
return M
