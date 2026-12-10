-- One shared cabinet per lobby. The spawner arbitrates its seat; the occupant
-- owns gameplay. Spectators receive bounded presentation data, never input control.
local wire=require('cabinet_wire')
local delta=require('cabinet_delta')
local copy=require('stage_replay').copy
local smb=require('smb_ball')
local prompt_art=require('pause_art')
local V=vector.create
local UP=V(0,1,0)
local PREFIX='SMB2C1'
local M={}
function M.new(api,stage,stop_city)
    local self={sequence=0,last_send=-10000,next_hello=0,bytes=0,second=0,parts={}}
    local function now() return api.time.now() end
    local function me() local p=api.session.me();return if p then p.id else 'local' end
    local function online() return api.session.active() end
    local function send(to,packet)
        if not online() then return true end
        local bytes=PREFIX..wire.encode(packet)
        if now()-self.second>=1000 then self.bytes=0;self.second=now() end
        -- Leave room under the SDK's 16 KiB/s cap for transport headers.
        if self.bytes+#bytes+14>14000 or #bytes>4082 then return false end
        local ok,accepted=pcall(api.net.send,to,bytes)
        if ok and accepted then self.bytes+=#bytes+14;return true end
        return false
    end
    local function state()
        local c=self.cabinet
        return {kind='state',id=c.id,position=c.position,forward=c.forward,occupant=c.occupant,revision=c.revision}
    end
    local function announce(to) if self.cabinet and self.cabinet.owner==me() then send(to or 'all',state()) end end
    local function near()
        local c=self.cabinet;local s=api.skater.get()
        if not c or not s then return false end
        local front=c.position+c.forward*.9+UP
        return smb.len(s.position-front)<2.5
    end
    local native_id, body_ready, contact_ready, retry_at
    local object_root='world/custom/dingolevel_reskate_smb2_arcade_r19/'
    local function remove_native()
        if native_id and api.entities then
            api.entities.remove(1)
            api.entities.remove(2)
        end
        native_id,body_ready,contact_ready,retry_at=nil,false,false,0
    end
    local function place_native(c,time)
        if native_id~=c.id then remove_native();native_id=c.id end
        if body_ready and contact_ready then return end
        if time<retry_at or not api.entities or not api.entities.ready() then return end
        retry_at=time+500
        local f=c.forward
        local transform={position=c.position,up=UP,forward=f,right=V(f.z,0,-f.x)}
        if not body_ready then
            body_ready=api.entities.set(1,object_root..'meshes/arcade_0_0_bp',transform,false,nil,{solid=false})
        end
        if body_ready and not contact_ready then
            contact_ready=api.entities.set(2,object_root..'collision/arcade_solid_0_0.physics_bp',transform,false,nil,{solid=true})
        end
    end
    function self:clear()
        remove_native()
        if self.playing then stage:stop();self.playing=false end
        stage:stop_spectating();self.cabinet=nil;self.parts={};self.outgoing=nil;self.latest=nil
        self.pending_play=nil;self.previous_occupant=nil;self.send_base=nil;self.receive_base=nil;self.force_keyframe=true
        if api.viewmodel.display then api.viewmodel.display(nil) end
    end
    function self:spawn()
        if not api.viewmodel.display then return api.ui.toast('Cabinets need the supplied SMB2 runtime') end
        if self.cabinet then return api.ui.toast('This lobby already has a Monkey Ball cabinet') end
        if stage.active or stage.pending_start then return api.ui.toast('Leave Monkey Ball gameplay before spawning a cabinet') end
        local s=api.skater.get();if not s then return api.ui.toast('Load into the world first') end
        local angle=s.heading or 0
        local facing=V(math.sin(angle),0,math.cos(angle));local target=s.position+facing*2.5
        local hit=api.world.trace(target+UP*2,target-UP*8)
        if not hit or hit.status~='hit' or not hit.position or not hit.normal or hit.normal.y<.85 then return api.ui.toast('Find a clear, level spot for the cabinet') end
        self.sequence+=1
        self.cabinet={id=me()..':'..tostring(math.floor(now()))..':'..self.sequence,owner=me(),position=hit.position,forward=-facing,revision=0}
        self.owner_seen=now();announce();api.ui.toast('Monkey Ball cabinet spawned. Walk up and choose Play cabinet.')
    end
    function self:remove()
        if not self.cabinet or self.cabinet.owner~=me() then return end
        send('all',{kind='remove',id=self.cabinet.id});self:clear()
    end
    function self:play()
        local c=self.cabinet;if not c or c.occupant or not near() then return end
        self.pending_play=now()
        if c.owner==me() then c.occupant=me();c.revision+=1;self.seat_seen=now();announce()
        else send(c.owner,{kind='claim',id=c.id}) end
    end
    function self:release()
        local c=self.cabinet;if not c or c.occupant~=me() then return end
        if self.playing then stage:stop();self.playing=false end
        if c.owner==me() then c.occupant=nil;c.revision+=1;announce()
        else send(c.owner,{kind='release',id=c.id,revision=c.revision}) end
        self.pending_play=nil
    end
    function self:receive(from,payload)
        if type(payload)~='string' or payload:sub(1,#PREFIX)~=PREFIX or type(from)~='table' or type(from.id)~='string' then return end
        local packet=wire.decode(payload:sub(#PREFIX+1));if type(packet)~='table' then return end
        local c=self.cabinet;local kind=packet.kind
        if kind=='hello' then
            if c and c.occupant==me() and now()-(self.keyframe_at or -10000)>1000 then self.force_keyframe=true end
            if now()>=(self.next_announce or 0) then announce(from.id);self.next_announce=now()+400 end
        elseif kind=='state' then
            if type(packet.id)~='string' or #packet.id>100 or packet.id:sub(1,#from.id+1)~=from.id..':' then return end
            if typeof(packet.position)~='vector' or typeof(packet.forward)~='vector' or smb.len(packet.forward)<.9 or smb.len(packet.forward)>1.1 or math.abs(packet.forward.y)>.01 then return end
            if math.abs(packet.position.x)>1e7 or math.abs(packet.position.y)>1e7 or math.abs(packet.position.z)>1e7 then return end
            if type(packet.revision)~='number' or packet.revision%1~=0 or packet.revision<0 then return end
            if packet.occupant~=nil and (type(packet.occupant)~='string' or #packet.occupant>30) then return end
            if c and c.id~=packet.id and c.owner<from.id then return end
            if c and c.id==packet.id and (c.owner~=from.id or packet.revision<c.revision) then return end
            if c and c.id~=packet.id then self:clear() end
            self.cabinet={id=packet.id,owner=from.id,position=packet.position,forward=packet.forward,occupant=packet.occupant,revision=packet.revision}
            self.owner_seen=now()
        elseif c and packet.id==c.id then
            if kind=='remove' and from.id==c.owner then self:clear()
            elseif kind=='claim' and c.owner==me() and not c.occupant then
                c.occupant=from.id;c.revision+=1;self.seat_seen=now();announce()
            elseif kind=='release' and c.owner==me() and c.occupant==from.id and packet.revision==c.revision then
                c.occupant=nil;c.revision+=1;announce()
            elseif kind=='heartbeat' and c.occupant==from.id and packet.revision==c.revision then self.seat_seen=now()
            elseif kind=='frame' and c.occupant==from.id and from.id~=me() and packet.revision==c.revision then
                if self.busy or self.out_of_range or (stage.active and not stage.spectating) then return end
                if self.previous_occupant~=c.occupant then
                    stage:stop_spectating();self.previous_occupant=c.occupant;self.received_sequence=0;self.parts={};self.last_frame=nil
                end
                if type(packet.seq)~='number' or packet.seq%1~=0 or packet.seq<1 or type(packet.part)~='number' or type(packet.count)~='number' or
                    packet.part%1~=0 or packet.count%1~=0 or packet.part<1 or packet.part>packet.count or packet.count>20 or type(packet.data)~='string' or #packet.data>3200 then return end
                if packet.seq<=(self.received_sequence or 0) then return end
                if self.assembling_sequence~=packet.seq then self.parts={};self.assembling_sequence=packet.seq;self.assembling_count=packet.count;self.assembling_at=now() end
                if self.assembling_count~=packet.count then return end
                self.parts[packet.part]=packet.data
                for i=1,packet.count do if not self.parts[i] then return end end
                local envelope=wire.decode(table.concat(self.parts));self.parts={}
                if type(envelope)~='table' or type(packet.basis)~='number' then return end
                local snapshot
                if packet.basis==0 then
                    if type(envelope.state)~='table' then return end
                    self.receive_base=envelope.state;self.receive_basis=packet.seq;snapshot=copy(envelope.state)
                elseif self.receive_basis==packet.basis and self.receive_base then
                    local ok,result=pcall(delta.apply,self.receive_base,envelope.state)
                    if not ok then return end;snapshot=copy(result)
                else self.next_hello=0;return end
                snapshot.sounds=envelope.events
                local skater=api.skater.get()
                stage.spectator_gain=if skater then math.clamp(1-smb.len(skater.position-c.position)/12,0,1)*.65 else 0
                local ok,why=pcall(function() stage:receive_presentation(snapshot) end)
                if ok then self.received_sequence=packet.seq;self.last_frame=now();self.seat_seen=now()
                else self.error=tostring(why);stage:stop_spectating() end
            end
        end
    end
    function self:tick(external_busy)
        self.busy=external_busy==true
        local identity=me()
        if self.session_identity and self.session_identity~=identity then self:clear() end
        self.session_identity=identity
        local time=now();local c=self.cabinet
        if time>=self.next_hello then send('all',{kind='hello'});self.next_hello=time+3000 end
        if not c then remove_native();return false end
        place_native(c,time)
        local info=api.viewmodel.info and api.viewmodel.info()
        if info and info.display_status=='failed' then self.error=info.display_why or 'Cabinet model could not load' end
        if c.owner==me() then
            if c.occupant and c.occupant~=me() and time-(self.seat_seen or time)>6000 then c.occupant=nil;c.revision+=1;announce() end
            if time>=(self.next_state or 0) then announce();self.next_state=time+1500 end
        elseif not online() or time-(self.owner_seen or time)>10000 then self:clear();return false end
        if c.occupant~=self.previous_occupant then
            if self.playing and c.occupant~=me() then stage:stop();self.playing=false end
            stage:stop_spectating();self.latest=nil;self.parts={};self.received_sequence=0;self.outgoing=nil
            self.previous_occupant=c.occupant;self.last_frame=nil;self.last_send=-10000;self.send_base=nil;self.receive_base=nil;self.force_keyframe=true
        end
        if c.occupant==me() then
            if self.pending_play and not self.playing then
                stage:stop_spectating();stop_city();self.playing=true;self.pending_play=nil;stage:start(stage.course,stage.selected)
            end
            if self.playing and not stage.active and not stage.pending_start then self:release() end
            if time>=(self.next_heartbeat or 0) then send('all',{kind='heartbeat',id=c.id,revision=c.revision});self.next_heartbeat=time+1000 end
            api.viewmodel.display(nil)
            if self.playing and online() then
                if not self.outgoing and time>=(self.next_snapshot or 0) then
                    local snapshot=stage:export_presentation()
                    if snapshot then
                        local events=snapshot.sounds;snapshot.sounds=nil
                        local keyframe=not self.send_base or self.force_keyframe or time-(self.keyframe_at or 0)>5000
                        local state=if keyframe then snapshot else delta.diff(self.send_base,snapshot)
                        local ok,bytes=pcall(wire.encode,{state=state or {1,{},{}},events=events})
                        if ok then self.sequence+=1;self.outgoing={text=bytes,seq=self.sequence,part=1,count=math.ceil(#bytes/3000),basis=if keyframe then 0 else self.send_basis,base=if keyframe then snapshot else nil};self.last_send=time;self.next_snapshot=time+math.max(66,(#bytes+200)*.09)
                        else self.error=tostring(bytes);self.next_snapshot=time+1000 end
                    end
                end
                local pending=self.outgoing
                if pending then
                    local data=pending.text:sub((pending.part-1)*3000+1,pending.part*3000)
                    if send('all',{kind='frame',id=c.id,revision=c.revision,seq=pending.seq,part=pending.part,count=pending.count,basis=pending.basis,data=data}) then
                        pending.part+=1;if pending.part>pending.count then
                            if pending.base then self.send_base=pending.base;self.send_basis=pending.seq;self.force_keyframe=false;self.keyframe_at=time end
                            self.outgoing=nil
                        end
                    end
                end
            end
            return false
        end
        if self.pending_play and time-self.pending_play>4000 then self.pending_play=nil;api.ui.toast('Cabinet is busy or its owner is not responding') end
        if self.last_frame and time-self.last_frame>4000 then stage:stop_spectating();self.last_frame=nil end
        local spectator=api.skater.get()
        stage.spectator_gain=if spectator then math.clamp(1-smb.len(spectator.position-c.position)/12,0,1)*.65 else 0
        local outside=not spectator or smb.len(spectator.position-c.position)>35
        if self.out_of_range and not outside then self.receive_base=nil;self.receive_basis=nil;self.next_hello=0 end
        self.out_of_range=outside
        if outside then stage:stop_spectating();api.viewmodel.display(nil);return false end
        if external_busy or (stage.active and not stage.spectating) then api.viewmodel.display(nil);return false end
        if body_ready and not stage.spectating then
            self.screen_hidden=false
            api.viewmodel.display(nil)
            return false
        end
        if time>=(self.depth_at or 0) then
            self.depth_at=time+100;self.depth_points={};self.clear_view=false
            local camera=api.camera.get()
            local glass=c.position+c.forward*(-.022)+UP*1.209
            local normal=c.forward*.665615+UP*.746295
            self.behind_body=body_ready and camera and camera.position and vector.dot(camera.position-glass,normal)<0
            if camera and camera.position and camera.forward and camera.right and camera.up then
                for _,off in {V(-.6,-.5,0),V(0,-.5,0),V(.6,-.5,0),V(-.4,.1,0),V(.4,.1,0)} do
                    local direction=smb.norm(camera.forward+camera.right*off.x+camera.up*off.y)
                    local hit=api.world.trace(camera.position,camera.position+direction*80)
                    if hit.status=='hit' then table.insert(self.depth_points,hit.position) end
                end
                local hit=api.world.trace(camera.position,c.position+c.forward*.49+UP*1.4)
                self.clear_view=hit.status=='clear'
                self.obscured=hit.status=='hit' and smb.len(hit.position-(c.position+c.forward*.49+UP*1.4))>.6
            end
        end
        self.screen_hidden=self.behind_body or (self.obscured and #self.depth_points<3)
        if self.screen_hidden then api.viewmodel.hide();api.viewmodel.display(nil);return stage.spectating==true end
        api.viewmodel.display(if body_ready then 'cabinet/screen.rsvm' else 'cabinet/cabinet.rsvm',{position=c.position,forward=c.forward,up=UP,material='Screen',live=stage.spectating==true,
            scene_clear=self.clear_view==true,depth_points=self.depth_points or {}})
        return stage.spectating==true
    end
    function self:player_left(player)
        local c=self.cabinet;if not c then return end
        if player.id==c.owner then self:clear()
        elseif c.owner==me() and c.occupant==player.id then c.occupant=nil;c.revision+=1;announce() end
    end
    function self:interact()
        if self.cabinet and self.cabinet.occupant==me() then self:release()
        elseif near() then self:play() end
    end
    function self:draw(d,external_busy)
        if self.out_of_range then return false end
        if external_busy or (stage.active and not stage.spectating and not self.playing) then return false end
        local c=self.cabinet;if not c or c.occupant==me() then return false end
        if self.screen_hidden and stage.spectating then api.viewmodel.hide();return true end
        if stage.spectating then
            local proxy=setmetatable({size=function()return V(1024,768,0)end},{__index=function(_,key)
                return function(_,...)return d[key](d,...)end
            end})
            stage:draw_spectator(proxy)
        else
            api.viewmodel.hide()
            local anchor=d:world_to_screen(c.position+UP*1.98)
            if anchor and not c.occupant then
                local k=math.clamp(d:size().y/1080,.55,1.8)
                local w,h=96*k,84.8*k
                local left=V(anchor.x-w/2,anchor.y-h-23*k,0)
                d:image('cabinet/logo.png',left,left+V(w,h,0),{})
                local layout={cx=anchor.x,cy=anchor.y-21*k,k=k}
                prompt_art.text(d,layout,320,240,'E to play',0xFFDE35FF,.85,'centre')
            end
        end
        return true
    end
    function self:menu(ui)
        ui:heading('Monkey Ball arcade cabinet')
        local c=self.cabinet
        if not c then
            if ui:button('smb2_cabinet_spawn','Spawn monkey ball cabinet',not stage.active and not stage.pending_start) then self:spawn() end
        else
            ui:note(if c.occupant then (if c.occupant==me() then 'You are playing the cabinet.' else 'Another player is playing. The cabinet shows their game.') else 'Walk up to the cabinet and press Play. It uses the course and stage selected below.')
            if ui:button('smb2_cabinet_play',if c.occupant==me() then 'Leave cabinet' else 'Play cabinet',c.occupant==me() or (not c.occupant and near())) then
                if c.occupant==me() then self:release() else self:play() end
            end
            if c.owner==me() and ui:button('smb2_cabinet_remove','Remove cabinet',not c.occupant) then self:remove() end
        end
        if self.error then ui:warn('Cabinet: '..self.error) end
    end
    return self
end
return M
