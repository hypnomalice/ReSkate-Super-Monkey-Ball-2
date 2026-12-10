-- Original SMB2 courses played as a virtual world inside the plugin. The city
-- actor remains at entry; all stage drawing and collision use the same source transforms.
local smb=require('smb_ball')
local mx=require('stage_math')
local physics=require('stage_physics')
local camera=require('smb2_camera')
local presentation=require('smb2_render')
local ape=require('ape_motion')
local input=require('smb2_input')
local hud=require('hud')
local appearance=require('monkey_appearance')
local stage_view=require('stage_view')
local goals=require('stage_goal')
local stage_fx=require('stage_effects')
local stage_light=require('stage_lighting')
local intro=require('stage_intro')
local minimap=require('stage_minimap')
local marker=require('stage_presentation_assets')
local replay=require('stage_replay')
local replay_camera=require('stage_replay_camera')
local rules=require('stage_rules')
local avatar=require('stage_avatar')
local result_camera=require('stage_result_camera')
local fruit_shadows=require('stage_fruit_shadows')
local environment=require('stage_environment')
local water=require('stage_water')
local pause_menu=require('stage_pause')
local V=vector.create
local UP,ZERO=V(0,1,0),V(0,0,0)
local norm,len,dot,cross=smb.norm,smb.len,smb.dot,smb.cross
local S16=math.pi/32768
local HIDDEN={0,0,0,0,0,0,0,0,0,0,0,0}
local M={}
local THEME_TRACK={[19]=1,[17]=2,[18]=3,[21]=4,[32]=5,[20]=6,[25]=7,[24]=8,[22]=9,[23]=10,[26]=11}
local function local_matrix(m,origin)
    -- The legacy avatar root's +X points left in world space. Convert the
    -- original stage's right-handed coordinates once, at the group skin row.
    return {-m[1],-m[2],-m[3],origin.x-m[4],m[5],m[6],m[7],m[8]-origin.y,m[9],m[10],m[11],m[12]-origin.z}
end
local function distance_to_segment(p,a,b)
    local d=b-a;local d2=dot(d,d)
    return len(p-(a+d*(if d2>1e-8 then math.clamp(dot(p-a,d)/d2,0,1) else 0)))
end
local function world_object(group,obj)
    return mx.multiply(group,mx.transform(mx.vec(obj.pos),obj.rot or {0,0,0},obj.scale,{3,2,1}))
end
function M.new(api,settings,assets,emit_sound,stop_city,reload_avatar,save_settings,count_aloud)
    count_aloud=count_aloud or function() end
    local catalog=api.package and api.package.read_json('stages/catalog.json') or nil
    local have_presentation,stage_presentation=pcall(function() return api.package and api.package.read_json('stages/presentation.json') end)
    if not have_presentation then stage_presentation=nil end
    local self={active=false,catalog=catalog,course=1,selected=1,continuous=true,paused=false}
    local original_settings=settings
    settings=function()
        local options=original_settings()
        if not self.spectating then return options end
        local copy=table.clone(options);copy.volume=(copy.volume or 0)*(self.spectator_gain or 0);return copy
    end
    local original_count=count_aloud
    count_aloud=function(n)
        original_count(n)
        self.stream_sounds=self.stream_sounds or {}
        if #self.stream_sounds<32 then table.insert(self.stream_sounds,{count=n}) end
    end
    local music=require('stage_music').new(api,settings)
    local rolling=require('rolling').new(api,settings)
    local replay_cues={goal_break=true,goal_open=true,finishfly=true,fall=true,last_fall=true,fall_nar=true,
        hit1=true,hit2=true,hit3=true,hit4=true,banana=true,bunch=true,bumper=true,button=true,warp=true,
        single_voice=true,goal_voice=true,goal_voice1=true,goal_voice2=true,goal_warp_voice=true,
        coli3=true,coli5=true,coli7=true}
    local function play(name,volume,gap)
        emit_sound(name,volume,gap)
        self.stream_sounds=self.stream_sounds or {}
        if #self.stream_sounds<32 then table.insert(self.stream_sounds,{name=name,volume=volume or 1}) end
        if self.replay_sounds and replay_cues[name] and #self.replay_sounds<32 and
            (self.phase=='play' or self.phase=='goal' or self.phase=='fallout') then
            self.replay_sounds[#self.replay_sounds+1]={name,volume}
        end
    end
    local function rumble(low,high,ms)
        if settings().rumble~=false and api.input.rumble then api.input.rumble(low,high,ms) end
    end
    function self:banner(kind,duration,text)
        table.insert(self.banners,{kind=kind,at=self.frame,n=duration,text=text})
    end
    function self:stop(reason)
        if self.spectating then return self:stop_spectating() end
        self.pending_start=nil;self.watch=nil;self.practice=false
        if self.prepared_sid and api.viewmodel.prepare then pcall(api.viewmodel.prepare,nil) end
        self.prepared_sid=nil
        if not self.active then return end
        self.active=false;self.stage_view_cache=nil;music:stop();rolling:stop()
        api.viewmodel.hide();api.input.capture(false)
        api.skater.freeze(false);api.skater.hide(false)
        if api.board then pcall(api.board.hide,false) end
        api.hud.hide(false);api.hud.corner(false)
        reload_avatar()
        self.data=nil;self.collider=nil;self.b=nil;self.previous=nil;self.collision_text=nil
        self.collected=nil;self.banners={};self.shadow=nil;self.fx=nil;self.history=nil;self.replay=nil;self.replay_collider=nil
        if reason then api.ui.toast(reason) end
    end
    function self:reset_run(retry)
        local watch=self.watch
        if watch then
            self.attempt=watch.attempt;retry=watch.short
            if watch.counters then
                self.score=watch.counters.score;self.score_shown=self.score
                self.lives=watch.counters.lives;self.bananas=watch.counters.bananas
            end
        end
        self.record_counters={score=self.score,lives=self.lives,bananas=self.bananas}
        self.recording={};self.record_short=retry==true;self.input_cursor=1
        self.b=smb.new(mx.vec(self.data.start.pos)+UP*intro.DROP_HEIGHT)
        -- Source start rotation describes the camera looking down local -Z.
        local heading=self.data.start.rot[2]*S16+math.pi
        self.facing=V(math.sin(heading),0,math.cos(heading))
        self.b.ape=ape.new(self.facing)
        self.intro=intro.new(self.data,stage_presentation and stage_presentation[tostring(self.sid)],self.sid,retry,self.attempt or 0)
        self.minimap=minimap.new(self.data,stage_presentation and stage_presentation[tostring(self.sid)])
        self.cam=intro.camera(self.intro,0)
        self.collider=physics.new(self.data,buffer.fromstring(self.collision_text))
        self.timer=self.limit;self.ready=self.intro.total;self.phase='ready';self.frame=0;self.acc=0;self.previous=nil
        self.stream_sounds={};self.presentation_source=nil
        self.drop_visible=false;self.history=replay.new();self.replay=nil;self.replay_collider=nil
        -- Goal anchors belong to this attempt, never to a later course or fall replay.
        self.goal_group,self.goal_index,self.goal_position,self.goal_type,self.goal_speed=nil,nil,nil,nil,nil
        self.replay_sounds={};self.goal_exit=nil;self.paused=false;self.pause_menu=nil;self.stage_view_cache=nil;self.pause_raw=nil;self.pause_edges={};self.pause_cooldown=0
        self.animator=avatar.new();self.animation=nil;self.record_until=nil;self.outcome=nil;self.clip_time=0;self.clip_at=0
        self.clock_state={rotation=0,velocity=-64,pulse=16384,pulse_step=136,green=255,red=255};self.stage_jump=1;self.goal_remaining=nil;self.last_life=false;self.pickup_at=nil;self.continue_response=nil
        self.collected={};self.banners={};self.shadow=nil;self.fx=stage_fx.new();self.last=api.time.now();self.phase_frame=0
        for _,g in self.data.groups do
            for _,obj in g.goals do obj.goal_state=goals.new(obj) end
            for _,obj in g.buttons do obj.pressed_at=nil;obj.offset=0;obj.previous_offset=0;obj.press_velocity=0;obj.contact=false;obj.startup=60 end
            for _,obj in g.bumpers do obj.hit_at=nil end
        end
        self.worm_cooldown=0;self.hit_cooldown=0;self.clip=nil;self.ready_announced=false;self.finish=nil;self.continue_choice=true;self.confirm_held=false
        self.fly_announced=false;self.goal_voice_announced=false;self.monkey_hit_cooldown=0
    end
    function self:prepare_stage(sid)
        if not api.viewmodel.prepare or self.prepared_sid==sid and self.prepared_monkey==(if self.active or self.pending_start then self.monkey else appearance.id(settings().monkey)) then return true end
        if api.time.now()<(self.prepare_retry or 0) then return false,self.prepare_error end
        local called,ok,why=pcall(api.viewmodel.prepare,appearance.get(if self.active or self.pending_start then self.monkey else settings().monkey).model,
            {append=water.attachments(sid)})
        if not called or ok==false then
            self.prepare_error=tostring(if called then why else ok);self.prepare_retry=api.time.now()+1000
            return false,self.prepare_error
        end
        self.prepared_sid=sid;self.prepared_monkey=appearance.id(if self.active or self.pending_start then self.monkey else settings().monkey);self.prepare_error=nil;return true
    end
    function self:load(sid,limit,prepared)
        local folder=string.format('stages/%03d/',sid)
        self.data=assert(api.package.read_json(folder..'stage.json'),'Missing stage data')
        self.collision_text=assert(api.package.read(folder..'collision.bin'),'Missing collision data')
        self.sid=sid;self.limit=limit or (if sid==30 then 1800 else 3600)
        self.attempt=0;self:reset_run();self.loading_at=api.time.now()
        if prepared then
            local ok,why=api.viewmodel.activate_prepared();assert(ok~=false,why)
            self.prepared_sid=nil;self.phase='ready';return
        end
        self.phase='loading'
        local ok,why=api.viewmodel.load(appearance.get(self.monkey).model,{append=water.attachments(sid)})
        assert(ok~=false,why)
    end
    function self:start(course,index)
        if self.spectating then self:stop_spectating() end
        if not self.catalog then return api.ui.toast('Original stage data is missing') end
        if not api.skater.get() then return api.ui.toast('Load into ReSkate before starting a stage') end
        course=math.clamp(course or self.course,1,#self.catalog.courses)
        index=math.clamp(index or self.selected,1,#self.catalog.courses[course].stages)
        if not self.active then self.monkey=appearance.id(if self.watch then self.watch.monkey else settings().monkey) end
        if api.viewmodel.prepare then
            local sid=self.catalog.courses[course].stages[index].id
            local info=api.viewmodel.info()
            if self.prepared_sid==sid and self.prepared_monkey==self.monkey and info and info.prepared_ready then return self:begin_stage(course,index,true) end
            self.pending_start={course=course,index=index,at=api.time.now()}
            rolling:stop()
            local ok,why=self:prepare_stage(sid)
            if not ok then self.pending_start=nil;api.ui.toast('Stage could not prepare: '..tostring(why)) end
            return
        end
        self:begin_stage(course,index,false)
    end
    function self:begin_stage(course,index,prepared)
        if not self.catalog then return api.ui.toast('Original stages have not been imported') end
        local skater=api.skater.get()
        if not skater then return api.ui.toast('Load into ReSkate before starting a stage') end
        if not self.active then
            self.monkey=appearance.id(self.monkey or settings().monkey)
            stop_city();self.active=true;self.score=0;self.score_shown=0;self.continues_used=0;self.lives=math.clamp(math.floor(settings().stage_lives or 3),1,99);self.bananas=0
            self.continues=math.clamp(math.floor(settings().stage_continues or 5),0,99)
            api.skater.freeze(true);api.skater.hide(true)
            if api.board then pcall(api.board.hide,true) end
            api.hud.hide(true);api.hud.corner(true);api.input.capture(true)
        end
        self.course=math.clamp(course or self.course,1,#self.catalog.courses)
        local route=self.catalog.courses[self.course]
        self.selected=math.clamp(index or self.selected,1,#route.stages)
        self.run_course,self.run_index=self.course,self.selected
        self.paused=false
        local entry=route.stages[self.selected]
        self.pending_start=nil
        local ok,why=pcall(function() self:load(entry.id,entry.limit,prepared) end)
        if not ok then self:stop('Stage could not load: '..tostring(why));api.log(tostring(why),'error') end
    end
    function self:retry()
        if self.active then
            self.pending_start=nil
            if self.prepared_sid and api.viewmodel.prepare then api.viewmodel.prepare(nil) end
            self.prepared_sid=nil;self.attempt=(self.attempt or 0)+1;self:reset_run(true);self.phase='ready'
        end
    end
    function self:fail(kind)
        if self.phase~='play' then return end
        self.phase=kind;self.phase_frame=self.frame;self.last_life=self.lives==1 and not self.practice and (self.run_course or 1)<9
        self.failure_lives=self.lives
        if not self.practice and (self.run_course or 1)<9 and not rules.bonus[self.sid] then self.lives-=1 end
        result_camera.begin(self.cam,self.previous and self.previous.camera)
        self.outcome=kind;self.record_until=self.frame+30
        if kind=='timeover' then
            self.lose_clip=if rules.bonus[self.sid] then 'APE_BLOSE_01_MB2' else rules.timeout_clip(self.failure_lives)
            self.b.ape=ape.new(self.facing)
            self.b.vel=ZERO;self.b.sound_hit=nil
            play('timeover_voice',1,0)
        end
        self:banner(if rules.bonus[self.sid] then 'bonus_finish' else kind,if kind=='timeover' then 120 else 270)
        if kind=='timeover' and not rules.bonus[self.sid] then play('timeover',1,0) end
        if kind=='fallout' then
            self.cam.fall_point=self.b.pos;self.cam.fall_tilt=V(self.b.rot_x,self.b.rot_z,0)
            play(if self.last_life then 'last_fall' else 'fall',1,0);play('fall_nar',1,0)
            rumble(.25,.38,115)
        end
    end
    function self:goal(obj,bag_position)
        if self.phase~='play' then return end
        self.phase='goal';self.phase_frame=self.frame
        self.outcome='goal';self.record_until=self.frame+121
        self.goal_speed=len(self.b.vel);self.goal_remaining=360;self.clear_at=self.frame
        result_camera.begin(self.cam,self.previous and self.previous.camera)
        self.goal_position=bag_position or self.b.pos
        self.goal_group,self.goal_index=nil,nil
        for gi,group in self.data.groups do for j,goal in group.goals do
            if goal==obj then self.goal_group,self.goal_index=gi,j end
        end end
        self.goal_type=obj.type
        local next_index=self:next_stage()
        local jump=self.stage_jump or 1
        self.clear_score,self.time_multiplier,self.stage_score=rules.score(self.timer,self.limit,obj.type,jump)
        self.goal_cheer=rules.cheer(self.timer,self.limit,jump)
        if self.goal_group then
            local state=self.collider.groups[self.goal_group]
            local object=world_object(state.matrix,obj)
            local prior=world_object(state.previous,obj)
            self.goal_speed=len(self.b.vel-(mx.point(object,ZERO)-mx.point(prior,ZERO)))
        end
        if self.continuous and not self.practice and not self.watch and next_index then self:prepare_stage(self.catalog.courses[self.run_course].stages[next_index].id) end
        self.finish=goals.finish(self.timer,self.limit,self.monkey)
        self.b.goal_gravity=0;self.b.ape=ape.new(self.facing)
        self:banner('goal',360);play(self.goal_cheer,1,0);self.goal_voice_announced=true;play('goal_break',1,0);play('goal_open',1,0)
        rumble(.34,.62,150)
        local paper_origin=bag_position or self.b.pos+UP*3.55
        local paper_velocity=self.b.vel
        if self.goal_group then
            local group=self.collider.groups[self.goal_group]
            local goal=world_object(group.matrix,obj)
            local previous=world_object(group.previous,obj)
            local bag=obj.goal_state
            local centre=V(0,3.55,0)+(bag.bag_down or -UP)*.75
            local old=V(0,3.55,0)+(bag.previous_bag_down or bag.bag_down or -UP)*.75
            paper_origin=mx.point(goal,centre)
            paper_velocity+=paper_origin-mx.point(previous,old)
        end
        self.paper_origin,self.paper_velocity=paper_origin,paper_velocity
        stage_fx.finish(self.fx,paper_origin,paper_velocity)
    end
    function self:next_stage()
        local route=self.catalog.courses[self.run_course]
        local entry=route.stages[self.run_index]
        local jump=1
        for _,rule in entry.rules or {} do
            local matches=true
            for _,condition in rule.conditions do
                if condition.kind=='IF_GOAL_TYPE' and self.goal_type~=condition.value then matches=false end
            end
            if matches then
                if rule.kind=='THEN_JUMP_FLOOR' then jump=rules.jump(self.sid,self.goal_type,rule.value);break
                else return nil end
            end
        end
        self.stage_jump=jump
        local index=self.run_index+jump
        return if index<=#route.stages then index else nil
    end
    function self:after_outcome()
        if self.watch then return self:stop('Saved replay finished') end
        if self.practice then return self:retry() end
        if self.outcome=='goal' or rules.bonus[self.sid] then
            if self.outcome~='goal' then self.goal_type=0 end
            local next_index=self:next_stage()
            if self.continuous and next_index then
                self:start(self.run_course,next_index)
                if self.pending_start and self.outcome=='goal' then self:begin_goal_exit() end
            elseif self.continuous and rules.next_course(self.run_course,self.continues_used) then
                self.replay=nil;self.replay_collider=nil;self.phase='extra';self.phase_frame=self.frame
                self.extra_course=rules.next_course(self.run_course,self.continues_used);self.extra_remaining=600;self.ui_acc=0
                self:prepare_stage(self.catalog.courses[self.extra_course].stages[1].id)
            else self.replay=nil;self.replay_collider=nil;self.clip=nil;self.clip_rate=nil;self.phase='complete';self:banner('text',360,'COURSE CLEAR') end
        elseif self.lives>0 then self:retry()
        else
            self.replay=nil;self.replay_collider=nil;self.clip=nil;self.clip_rate=nil
            self.phase='continue';self.phase_frame=self.frame;self.continue_choice=self.continues>0
            self.confirm_held=true;self.continue_at=api.time.now();self.b.vel=ZERO;self.continue_response=nil
            self.b.pos=mx.vec(self.data.start.pos);self.b.prev=self.b.pos;self.b.goal_gravity=nil
            self.ui_acc=0;self.animation=nil;self.animator=avatar.new()
            play('continue',1,0);self.b.ape=ape.new(self.facing);self.previous=nil
            self.cam.eye=self.b.pos+self.facing*3+UP*.8;self.cam.look=self.b.pos+UP*.1
        end
    end
    function self:begin_goal_exit()
        local p=self.replay
        if not p or p.kind~='goal' then return end
        local sample=replay.current(self.history,p)
        -- Continue from the frame actually displayed while the next scene loads.
        self.b=table.clone(sample.b);self.animation=sample.animation
        self.cam=table.clone(p.camera);self.previous=nil;self.acc=0
        self.goal_exit={elapsed=0,last=api.time.now()};self.phase='goal_exit'
    end
    function self:tick_goal_exit(now)
        local exit=self.goal_exit
        if not exit then return end
        local dt=math.clamp((now-exit.last)/1000,0,.1)
        exit.last=now
        if exit.elapsed>=1.2 then return end
        exit.elapsed+=dt
        local up=math.max(.025,self.b.vel.y)
        self.b.vel=V(self.b.vel.x,math.min(.40,up+dt*.8),self.b.vel.z)
        self.b.pos+=(self.b.vel+V(0,up-self.b.vel.y,0)*.5)*(dt*60)
        if self.animation then
            local animation=table.clone(self.animation)
            animation.clip=self.finish.fly;animation.loop=true;animation.previous_time=nil
            animation.time=if self.animation.clip==animation.clip then animation.time+dt else 0
            self.animation=animation
        end
        result_camera.lift(self.cam,self.b.pos)
    end
    function self:begin_replay(kind)
        if kind=='goal' then self.score+=self.stage_score end
        self.replay=replay.begin(self.history,kind,self.goal_speed,self.phase_frame)
        if not self.replay then return self:after_outcome() end
        self.replay.total_elapsed=0
        self.replay_collider=physics.new(self.data,buffer.fromstring(self.collision_text))
        self.phase='replay';self:replay_shot(1)
    end
    function self:replay_shot(shot)
        local p=self.replay;p.shot=shot;p.elapsed=0
        if shot==2 then p.first=math.max(self.history.first,p.last-89);p.duration=150 end
        p.camera=replay_camera.new(self.history,p,self.goal_position,self.sid*65537+self.phase_frame+shot,if p.kind=='goal' and self.goal_group then world_object(self.collider.groups[self.goal_group].matrix,self.data.groups[self.goal_group].goals[self.goal_index]) else nil)
        p.previous_camera=table.clone(p.camera)
        p.sound_frame=nil
    end
    function self:replay_sound(p,sample)
        if p.sound_frame==sample.frame then return end
        p.sound_frame=sample.frame
        for _,cue in sample.replay_sounds or {} do play(cue[1],cue[2],0) end
    end
    function self:replay_tick(dt,pad)
        local p=self.replay;local keys=pad.buttons or {}
        local start=keys.start and not p.start_held;p.start_held=keys.start
        local confirm=keys.a and not p.a_held;p.a_held=keys.a
        if p.save_menu then
            local direction=keys.up or keys.down or math.abs(pad.left_y or 0)>.55
            if direction and not p.dir_held then p.save_choice=3-p.save_choice end
            p.dir_held=direction
            if start or keys.b then p.save_menu=false
            elseif confirm then
                if p.save_choice==2 then
                    local saved={format=1,course=self.run_course,floor=self.run_index,sid=self.sid,attempt=self.attempt,short=self.record_short,counters=self.record_counters,colour=appearance.colour(settings()),inputs=table.concat(self.recording),monkey=self.monkey}
                    local ok,result=pcall(api.storage.set,'goal_replay_r20',saved)
                    api.ui.toast(if ok and result~=false then 'Replay saved' else 'Could not save replay')
                end
                p.save_menu=false
            end
            p.skip_held=true
            return
        end
        if start and p.kind=='goal' and not self.watch then
            p.save_menu=true;p.save_choice=1;p.dir_held=false;return
        end
        local pressed=keys.a or (p.kind~='goal' and keys.start)
        if pressed and not p.skip_held and p.total_elapsed>=30 and (p.kind~='fallout' or (not self.last_life and not rules.bonus[self.sid])) then return self:after_outcome() end
        p.skip_held=pressed or false
        if self.paused then return end
        self:replay_sound(p,replay.current(self.history,p))
        p.acc+=dt;local count=math.min(6,math.floor(p.acc*60+1e-8));p.acc-=count/60
        for _=1,count do
            p.elapsed+=1;p.total_elapsed+=1
            if p.kind=='fallout' and p.total_elapsed==60 then play('fallout',1,0) end
            self.score_shown=(self.score_shown or self.score)+.1*(self.score+1-(self.score_shown or self.score))
            minimap.step(self.minimap,self.b,'replay',0,false)
            local sample=replay.current(self.history,p)
            self:replay_sound(p,sample)
            p.previous_camera=table.clone(p.camera)
            local goal=self.goal_position;local goal_matrix=nil
            if p.kind=='goal' and self.goal_group then
                local object=self.data.groups[self.goal_group].goals[self.goal_index]
                goal_matrix=world_object(sample.groups[self.goal_group].matrix,object)
                goal=mx.point(goal_matrix,ZERO)
            end
            replay_camera.step(p.camera,sample.b,goal,goal_matrix)
            if p.kind=='fallout' and p.shot==1 and p.elapsed>=90 then self:replay_shot(2)
            elseif p.elapsed>=p.duration then self:after_outcome();break end
        end
    end
    function self:objects()
        local ball=self.b
        for gi,g in self.data.groups do
            local state=self.collider.groups[gi]
            local p=mx.inverse_point(state.matrix,ball.pos)
            local prev=mx.inverse_point(state.previous,ball.prev)
            for i,obj in g.bananas do
                local key=gi..':'..i
                if not self.collected[key] and distance_to_segment(mx.vec(obj.pos),prev,p)<(if obj.type%2==1 then 1.25 else 1) then
                    self.collected[key]=true
                    local count=if obj.type%2==1 then 10 else 1
                    self.bananas+=count;self.score+=count*100;play(if count==10 then 'bunch' else 'banana',1,0)
                    play(if count==10 then 'goal_voice' else 'single_voice',.9,0)
                    self.pickup_at=self.frame;self.pickup_bunch=count==10
                    stage_fx.collect(self.fx,obj,mx.point(state.matrix,mx.vec(obj.pos)),ball,count==10)
                    if self.bananas>=100 then self.bananas-=100;self.lives+=1;self:banner('1up',150) end
                end
            end
            for _,obj in g.goals do
                local m=mx.transform(mx.vec(obj.pos),obj.rot,nil,{3,2,1})
                local a,z=mx.inverse_point(m,prev),mx.inverse_point(m,p)
                if a.z*z.z<=0 then
                    local hit=if z.z-a.z>1.1920929e-7 then a+(z-a)*(a.z/(a.z-z.z)) else a
                    if math.abs(hit.x)<=1.5 and hit.y>=0 and hit.y<=3 then
                        goals.break_tape(obj.goal_state,hit,mx.inverse_direction(m,mx.inverse_direction(state.matrix,ball.vel)))
                        self:goal(obj,mx.point(state.matrix,mx.point(m,V(0,3.55,0))))
                    end
                end
            end
            for _,obj in g.fallout do
                local m=mx.transform(mx.vec(obj.pos),obj.rot,nil,{3,2,1});local q=mx.inverse_point(m,p)
                if math.abs(q.x)<obj.scale[1]*.5 and math.abs(q.y)<obj.scale[2]*.5 and math.abs(q.z)<obj.scale[3]*.5 then self:fail('fallout') end
            end
            if self.frame>=self.worm_cooldown then
                for _,obj in g.wormholes do
                    local m=mx.transform(mx.vec(obj.pos),obj.rot,nil,{3,2,1})
                    local a,z=mx.inverse_point(m,prev),mx.inverse_point(m,p)
                    if a.z*z.z<=0 then
                        local hit=if z.z-a.z>1.1920929e-7 then a+(z-a)*(a.z/(a.z-z.z)) else a
                        if math.abs(hit.x)<=2 and hit.y>=0 and hit.y<=4 then
                            self:teleport(obj,world_object(state.matrix,obj));return
                        end
                    end
                end
            end
        end
    end
    function self:teleport(source,source_world)
        for gi,g in self.data.groups do for _,obj in g.wormholes do
            if obj.source_offset~=source.destination_offset then continue end
            local destination=world_object(self.collider.groups[gi].matrix,obj)
            source_world=mx.multiply(source_world,mx.translation(UP*2.2))
            destination=mx.multiply(destination,mx.translation(UP*2.2))
            local tf=mx.multiply(mx.multiply(destination,mx.rotation(2,math.pi)),mx.inverse(source_world))
            self.b.pos=mx.point(tf,self.b.pos);self.b.prev=mx.point(tf,self.b.prev);self.b.vel=mx.direction(tf,self.b.vel)
            self.b.mps=self.b.vel*60;self.b.axis=mx.direction(tf,self.b.axis)
            self.facing=norm(mx.direction(tf,self.facing));self.b.ape=ape.transform(self.b.ape,tf)
            for _,key in {'eye','look','tail'} do self.cam[key]=mx.point(tf,self.cam[key]) end
            self.cam.yaw=math.atan2(self.cam.eye.x-self.cam.look.x,self.cam.eye.z-self.cam.look.z)/S16
            local tail=self.cam.tail-self.cam.look
            self.cam.pitch=math.atan2(-tail.y,math.sqrt(tail.x^2+tail.z^2))/S16
            self.previous=presentation.capture(self.b,self.cam,self.facing)
            self.worm_cooldown=self.frame+1;play('warp',1,0);return
        end end
    end
    function self:step(x,y)
        self.frame+=1
        self.score_shown=(self.score_shown or self.score)+.1*(self.score+1-(self.score_shown or self.score))
        self.previous=presentation.capture(self.b,self.cam,self.facing)
        if self.phase=='ready' or self.phase=='play' then
            if self.watch then
                local frame=self.input_cursor
                local pair=tonumber(string.sub(self.watch.inputs,frame,frame+3),16)
                if not pair then return self:stop('Saved replay ended before the goal') end
                self.input_cursor=frame+4
                if self.phase=='ready' then self.fast_intro=pair==1
                else x=(math.floor(pair/256)-60)/60;y=(pair%256-60)/60 end
            elseif self.phase=='ready' then table.insert(self.recording,if self.fast_intro then '0001' else '0000')
            else table.insert(self.recording,string.format('%02x%02x',math.round(x*60)+60,math.round(y*60)+60)) end
        end
        local ready_step=if self.fast_intro and self.ready>120 then 2 else 1
        local ready_clock=if self.phase=='ready' then 360-self.ready+ready_step+1 else nil
        self.collider:advance(self.b,ready_clock)
        for _,banner in self.banners do
            if banner.kind=='1up' and self.frame-banner.at==30 then play('1up',1,0) end
        end
        -- stobj_button_tick: spring towards the animation group's current
        -- control state; a selected button stays down until that state changes.
        for _,g in self.data.groups do for _,obj in g.buttons do
            local selected=false
            for i,target in self.data.groups do
                if target.anim_group==obj.group then
                    if self.collider.groups[i].state~=obj.type then selected=false;break end
                    selected=true
                end
            end
            obj.startup=math.max(0,(obj.startup or 60)-1)
            if obj.contact and obj.offset<-.025 and not selected then
                self.collider:button(obj.group,obj.type);selected=true;obj.contact=false
                if obj.startup==0 then play('button',1,80) end
            end
            obj.previous_offset=obj.offset
            obj.press_velocity=(obj.press_velocity+.1*((if selected then -.1 else 0)-obj.offset))*(if selected then .9 else .95)
            obj.offset+=obj.press_velocity
            local upper=if selected then 0 else .1
            if obj.offset<-.1 then obj.offset=-.1;if obj.press_velocity<0 then obj.press_velocity*=-.8 end end
            if obj.offset>upper then obj.offset=upper;if obj.press_velocity>0 then obj.press_velocity*=-.8 end end
        end end
        local front=norm(V(self.cam.look.x-self.cam.eye.x,0,self.cam.look.z-self.cam.eye.z))
        if self.phase=='ready' then
            self.ready-=ready_step
            if self.ready<=120 and not self.ready_announced then
                play('ready',1,0);self:banner('ready',120);self.ready_announced=true
            end
            if self.ready<intro.DROP_FRAMES and not self.drop_visible then
                self.drop_visible=true
                local remaining=math.max(self.ready,1)
                self.b.vel=UP*((self.data.start.pos[2]-self.b.pos.y)/remaining+.5*smb.GRAVITY*remaining)
                self.b.air=0
                play('drop',.8,0)
            end
            smb.input(self.b,0,0,front,V(-front.z,0,front.x))
            if self.ready<=0 then self.phase='play';self:banner('go',90);play('go',1,0) end
        elseif self.phase=='play' then
            smb.input(self.b,x,y,front,V(-front.z,0,front.x),true)
            -- INFO resolves the final ball motion/goal before decrementing the clock.
            if self.timer==659 then self:banner('hurry',30);play('hurry',1,0) end
            if self.timer%60==59 then
                play('tick',if self.timer<=600 then 1 else .5,0)
                if self.timer<=600 then count_aloud(self.timer//60) end
            end
            if (self.timer<=300 and self.timer%60==43) or (self.timer<=600 and self.timer%60==51) then play('tick',1,0) end

        elseif self.phase=='goal' then
            local elapsed=self.frame-self.phase_frame
            if elapsed==30 then play('goal',1,0) end
            if self.goal_remaining<240 and self.goal_remaining>60 and elapsed>self.finish.length then self.goal_remaining=60 end
            self.goal_remaining-=1
            if elapsed>=self.finish.length and not self.fly_announced then play('finishfly',1,0);self.fly_announced=true end
            self.b.goal_gravity=if elapsed>=self.finish.length then 1 else 0
            self.b.tilt=ZERO;self.b.rot_x=0;self.b.rot_z=0
            if elapsed<self.finish.length then self.b.vel*=.95 end
        else self.b.vel*=.98 end
        if self.phase~='timeover' and (self.phase~='ready' or self.drop_visible) then
            smb.frame(self.b,front,function(b_) self.collider:collide(b_) end)
        end
        if self.phase=='goal' then
            local angle=math.max(0,self.frame-self.phase_frame-self.finish.length)*0xE38*S16
            local f=V(self.facing.x*math.cos(angle)+self.facing.z*math.sin(angle),0,self.facing.z*math.cos(angle)-self.facing.x*math.sin(angle))
            self.b.ape=ape.new(f)
        elseif self.phase~='timeover' then ape.step(self.b,self.facing) end
        stage_fx.step(self.fx,self.b,self.collider,self.phase=='play',self.cam)
        if self.phase=='goal' then stage_fx.sparkle(self.fx,self.b,self.frame-self.phase_frame>=self.finish.length) end
        for gi,g in self.data.groups do for _,obj in g.goals do goals.step(obj.goal_state,obj,self.collider.groups[gi],self.b) end end
        if self.phase=='play' or self.phase=='ready' then self.collider:item_motion(self.b,self.collected) end
        if self.phase=='play' then
            self:objects()
            if self.b.pos.y<self.data.fallout_y then self:fail('fallout') end
            if self.phase=='play' then self.timer-=1;if self.timer<=0 then self:fail('timeover') end end
        end
        if rules.bonus[self.sid] and (self.phase=='fallout' or self.phase=='timeover') and self.frame-self.phase_frame==29 then play('bonus_finish',1,0) end
        if (self.collider.bumper_hits or 0)>0 then
            if self.phase=='play' then rumble(.48,.57,135) end
            play('bumper',1,0);play('bumper_voice'..(self.frame%8+1),.9,0);self.collider.bumper_hits=0
        end
        if self.b.sound_hit and self.frame>=self.hit_cooldown then
            local h=self.b.sound_hit
            local sound=if self.frame<240 then 'land' elseif h>.187 then 'hit4' elseif h>.143 then 'hit3' elseif h>.099 then 'hit2' else 'hit1'
            play(sound,.7,0);self.hit_cooldown=self.frame+8
        end
        if self.phase=='play' and self.b.hardest<-.11 then
            local strength=math.clamp((-self.b.hardest-.035)*3,.09,.65)
            rumble(strength*.72,strength,55+math.floor(strength*85))
        end
        if self.phase=='play' and self.b.hit and self.frame>=self.monkey_hit_cooldown then
            local kmh=len(self.b.vel)*216
            play(if kmh>=35 then 'coli7' elseif kmh>=20 then 'coli3' else 'coli5',.9,300);self.monkey_hit_cooldown=self.frame+18
        end
        local moving=V(self.b.vel.x,0,self.b.vel.z)
        if len(moving)>.01 then self.facing=norm(self.facing+(norm(moving)-self.facing)*(8/60)) end
        if self.phase=='ready' then self.cam=intro.camera(self.intro,self.intro.total-self.ready)
        elseif self.phase=='goal' or self.phase=='timeover' or self.phase=='fallout' then result_camera.step(self.cam,self.b,self.phase,self.frame-self.phase_frame)
        else
            local face=ape.rotate(self.b.ape,V(0,0,1))
            camera.frame(self.cam,self.b,face,len(self.b.vel)<.00027777777,self.sid)
        end
        self.animation=avatar.step(self.animator,self)
        if self.phase=='play' and (self.animator.edge_frames or 0)%30==1 then
            play(({'ochisou1','ochisou2','ochisou3','ochisou5','ochisou7','ochisou8','ochisou9','ochisou10'})[math.random(1,8)],.9,0)
        end
        hud.step_clock(self.clock_state,self.timer,self.phase)
        minimap.step(self.minimap,self.b,self.phase,self.ready,self.zoom_map)
        if self.phase=='play' or ((self.phase=='goal' or self.phase=='fallout') and self.frame<=self.record_until) then replay.push(self.history,self) end
        self.replay_sounds={}
        if self.phase=='timeover' and self.frame-self.phase_frame>=120 then self:after_outcome()
        elseif self.phase=='fallout' and rules.bonus[self.sid] and self.frame-self.phase_frame>=120 then self:after_outcome()
        elseif self.phase=='fallout' and not rules.bonus[self.sid] and self.frame-self.phase_frame>=30 then self:begin_replay('fallout')
        elseif self.phase=='goal' and self.goal_remaining<=0 then self:begin_replay('goal') end
    end
    function self:continue_run(accept)
        if self.phase~='continue' then return end
        self.continue_choice=accept and self.continues>0
        self.phase='continue_response';self.response_at=api.time.now();self.response_frame=self.frame;self.ui_acc=0
        self.response_frames=if self.continue_choice then 90 else 60
        self.animation=nil;self.animator=avatar.new()
        play(if self.continue_choice then 'continue_yes' else 'continue_no',1,0)
        if self.continue_choice then play('continue_confirm',1,0) end
    end
    function self:tick()
        if self.spectating then return end
        if self.pending_start then
            if self.active then api.input.capture(true) end
            local pending=self.pending_start;local info=api.viewmodel.info()
            if info and info.prepared_ready then self:begin_stage(pending.course,pending.index,true)
            elseif info and info.prepared_status=='failed' then
                self.pending_start=nil;self.prepared_sid=nil;api.viewmodel.prepare(nil)
                api.ui.toast('Stage could not prepare: '..tostring(info.prepared_why))
                if self.active and self.outcome=='goal' then self.continuous=false;self:after_outcome() end
                return
            elseif api.time.now()-pending.at>60000 then
                self.pending_start=nil;self.prepared_sid=nil;api.viewmodel.prepare(nil)
                api.ui.toast('Stage preparation timed out')
                if self.active and self.outcome=='goal' then self.continuous=false;self:after_outcome() end
                return
            else self:tick_goal_exit(api.time.now());return end
        end
        if not self.active then return end
        api.input.capture(true)
        local now=api.time.now();local dt=math.clamp((now-(self.last or now))/1000,0,.1);self.last=now
        local pad_state=api.input.gamepad() or {}
        local keys=pad_state.buttons or {}
        pause_menu.sample(self,pad_state)
        if self.phase=='loading' then
            local info=api.viewmodel.info()
            if not info or type(info.render_ready)~='boolean' then return self:stop('Original stages need the supplied ReSkate runtime. Reinstall this test build.') end
            if info.status=='failed' then return self:stop('Stage could not draw: '..tostring(info.why)) end
            if info.render_ready then self.phase='ready';self.last=now
            elseif now-self.loading_at>60000 then return self:stop('Stage loading timed out') end
        elseif self.phase=='replay' then
            self:replay_tick(dt,api.input.gamepad() or {})
            if not self.active then return end
        elseif self.phase=='extra' then
            if self.extra_remaining>60 and self.extra_remaining<480 and keys.a then self.extra_remaining=60 end
            self.ui_acc=(self.ui_acc or 0)+dt
            local count=math.min(6,math.floor(self.ui_acc*60+1e-8));self.ui_acc-=count/60
            self.frame+=count;self.extra_remaining-=count
            if self.extra_remaining<=0 then self:start(self.extra_course,1) end
        elseif self.phase=='continue_response' then
            self.ui_acc=(self.ui_acc or 0)+dt
            local count=math.min(6,math.floor(self.ui_acc*60+1e-8));self.ui_acc-=count/60
            for _=1,count do self.frame+=1;self.animation=avatar.step(self.animator,self) end
            if self.frame-self.response_frame>=self.response_frames then
                if self.continue_choice then
                    self.continues-=1;self.continues_used+=1;self.lives=math.clamp(math.floor(settings().stage_lives or 3),1,99)
                    self.score=0;self.score_shown=0;self.bananas=0;self:retry()
                else self.phase='gameover';self.phase_frame=self.frame;self.banners={};self:banner('gameover',300);play('gameover',1,0) end
            end
        elseif self.phase=='continue' then
            local pad=api.input.gamepad() or {};local buttons=pad.buttons or {}
            local keys=api.input.flight() or {};local horizontal=(pad.left_x or 0)+(keys.right or 0)
            if horizontal<-.5 or buttons.left then self.continue_choice=self.continues>0 elseif horizontal>.5 or buttons.right then self.continue_choice=false end
            local confirm=buttons.a or buttons.start or (keys.up or 0)>.5
            local cancel=buttons.b
            if (confirm or cancel) and not self.confirm_held then self:continue_run(not cancel and self.continue_choice);self.confirm_held=true;return end
            self.confirm_held=confirm or cancel or false
            self.ui_acc=(self.ui_acc or 0)+dt
            local count=math.min(6,math.floor(self.ui_acc*60+1e-8));self.ui_acc-=count/60
            for _=1,count do self.frame+=1;self.animation=avatar.step(self.animator,self) end
            self.last=now
        elseif self.phase=='gameover' then
            self.frame+=dt*60
            if self.frame-self.phase_frame>=240 then self:stop('Course ended. Choose a stage in the Monkey Ball 2 plugin to play again.');return end
        elseif self.phase~='complete' then
            local pad=api.input.gamepad() or {};local x,y=input.host(pad.left_x or 0,pad.left_y or 0)
            self.fast_intro=(pad.buttons and pad.buttons.a) or false
            self.zoom_map=pad.buttons and pad.buttons.a or false
            if x*x+y*y<.001 then local keys=api.input.flight();if keys then x,y=input.host(keys.right or 0,keys.forward or 0) end end
            self.acc+=dt
            local count=math.min(6,math.floor(self.acc*60+1e-8));self.acc=math.max(0,self.acc-count/60)
            for _=1,count do
                local command=pause_menu.update(self,pad,now)
                if command and command~='activated' and command~='exit' then
                    play(if command=='open' or command=='back' then 'menu_open' elseif command=='move' then 'menu_move' else 'menu_select',1,0)
                end
                if command=='exit' then return self:stop() end
                -- The native menu updates before the game events. The frame
                -- completing resume runs physics with the current stick input.
                if not self.paused then self:step(x,y) end
                if not self.active then return end
                if self.phase=='loading' or self.phase=='replay' then break end
            end
        end
        music:update(self.phase,self.timer,THEME_TRACK[self.data.theme] or 1,self.paused)
        local replay_ball=if self.phase=='replay' then replay.current(self.history,self.replay) else nil
        rolling:update(not self.paused and (self.phase=='play' or self.phase=='replay'),if replay_ball then replay_ball.b else self.b)
    end
    local function wormhole_views(source,blend,eye,forward,up)
        local g=source.data.groups[1]
        if #g.wormholes~=2 then return nil end
        local state=source.collider.groups[1]
        local group=mx.mix(state.previous,state.matrix,blend)
        local ends={}
        for i,obj in g.wormholes do
            local names=source.data.part_names['Worm0_'..(i-1)..'WORM_SURFACE']
            if not names or #names~=1 then return nil end
            ends[i]={surface=names[1],matrix=mx.multiply(world_object(group,obj),mx.translation(UP*2.2))}
        end
        local capture={parts={},portal_views={}}
        for i,entry in ends do
            local exit=ends[3-i].matrix
            local transfer=mx.multiply(mx.multiply(exit,mx.rotation(2,math.pi)),mx.inverse(entry.matrix))
            local pos=mx.point(transfer,eye)
            local plane=mx.point(exit,ZERO);local normal=mx.direction(exit,V(0,0,1))
            if dot(normal,pos-plane)>0 then normal=-normal end
            capture.parts[i]=entry.surface
            capture.portal_views[i]={eye=pos,forward=norm(mx.direction(transfer,forward)),
                up=norm(mx.direction(transfer,up)),exit=plane,normal=norm(normal)}
        end
        return capture
    end
    function self:show(size)
        size=size or V(640,480,0)
        local live=self
        local self=self.spectator_view or self
        if live.phase=='replay' and not live.spectating then
            local sample=replay.current(live.history,live.replay)
            if sample then
                self=replay.view(sample,live,live.replay_collider)
                self.cam=table.clone(sample.cam)
                self.cam.eye=live.replay.camera.eye;self.cam.look=live.replay.camera.look
                self.cam.lift_eye=live.replay.camera.lift_eye
                if self.previous then
                    self.previous=table.clone(self.previous);self.previous.camera=table.clone(self.previous.camera)
                    self.previous.camera.eye=live.replay.previous_camera.eye;self.previous.camera.look=live.replay.previous_camera.look
                end
            end
        end
        if not live.spectating then self=stage_view.presentation(self) end
        live.presentation_source=self
        local blend=if self.paused then 1 else math.clamp(self.acc*60,0,1)
        local clock=if self.paused then self.frame else self.frame+self.acc*60
        local ball,cam,facing=presentation.sample(self.previous,self.b,self.cam,self.facing,blend)
        live.shown_ball=ball
        local origin=ball.pos-UP*.07
        local transforms={}
        transforms.Ball=HIDDEN;transforms.Shadow=HIDDEN
        transforms.StageFX=local_matrix(mx.identity,origin)
        transforms.StagePresentation=local_matrix(mx.multiply(mx.translation(mx.vec(self.data.start.pos)),mx.rotation(2,-self.frame*512*S16)),origin)
        for i=1,30 do transforms['Banana'..i]=HIDDEN end
        for i=1,12 do transforms['Bunch'..i]=HIDDEN end
        local axis=norm(ball.axis);local rotate_axis=cross(V(0,0,1),V(-axis.x,axis.y,axis.z))
        local angle=math.acos(math.clamp(axis.z,-1,1))
        rotate_axis=if len(rotate_axis)>1e-8 then norm(rotate_axis) else V(1,0,0)
        local function rotate(v)
            return v*math.cos(angle)+cross(rotate_axis,v)*math.sin(angle)+rotate_axis*dot(rotate_axis,v)*(1-math.cos(angle))
        end
        local x,y,z=rotate(V(1,0,0)),rotate(UP),rotate(V(0,0,1));local p=V(0,.12,0)-y*.12
        transforms.Ball={x.x,y.x,z.x,p.x,x.y,y.y,z.y,p.y,x.z,y.z,z.z,p.z}
        local parts,hidden,effects={},{},{}
        transforms.FruitShadows=local_matrix(mx.identity,origin)
        if live.fruit_shadow_stage~=self.sid then
            live.fruit_shadow_cache={};live.fruit_shadow_stage=self.sid
        end
        fruit_shadows.draw(live.fruit_shadow_cache,self,blend,ball.pos,parts,hidden,effects)
        local marker_alpha=if self.viewing_stage then 1 elseif self.phase~='ready' then 0 elseif (self.attempt or 0)==0 then math.clamp((self.ready-60)/60,0,1) else math.clamp((self.ready-45)/30,0,1)
        for _,name in marker.start_parts do
            if marker_alpha<=0 then table.insert(hidden,name) else effects[name]=V(marker_alpha,0,0) end
        end
        local function hide(prefix,count) for i=0,count-1 do table.insert(hidden,prefix..'/'..i) end end
        -- Named parts may have several materials; the exporter lists their exact names.
        local function hide_object(prefix)
            for _,name in self.data.part_names[prefix] or {} do table.insert(hidden,name) end
        end
        local function move_object(prefix,m)
            for _,name in self.data.part_names[prefix] or {} do parts[name]=m end
        end
        for gi,g in self.data.groups do
            local state=self.collider.groups[gi]
            local m=mx.mix(state.previous,state.matrix,blend)
            transforms['StageGroup'..(gi-1)]=local_matrix(m,origin)
            for _,obj in g.goals do goals.show(obj.goal_state,obj,self.timer,blend,move_object,hide_object) end
            for i,obj in g.bananas do
                if self.collected[gi..':'..i] then hide_object(obj.part)
                else
                    local rotation={0,(clock)*(if obj.type==1 then 768 else 1024),(if obj.type>=2 then -128 else 0)*(clock)}
                    local scale=obj.draw_scale or 1
                    move_object(obj.part,mx.transform(mx.vec(obj.pos),rotation,{scale,scale,scale}))
                end
            end
            for _,obj in g.buttons do
                local down=(obj.previous_offset or 0)+((obj.offset or 0)-(obj.previous_offset or 0))*blend
                local glow=math.clamp(7.5*(-.02-down)+.1*math.sin(clock*math.pi/32),0,1)*(255/256)
                for _,name in self.data.part_names[obj.part] or {} do effects[name]=V(1,glow,0) end
                move_object(obj.part,mx.multiply(mx.transform(mx.vec(obj.pos),obj.rot,nil,{3,2,1}),mx.translation(UP*down)))
            end
            for j,obj in g.bumpers do
                local prop=state.bumpers[j]
                move_object(obj.part,mx.multiply(mx.transform(mx.vec(obj.pos),obj.rot,obj.scale,{3,2,1}),
                    mx.transform(ZERO,{0,prop.rotation,0},{prop.scale,1,prop.scale})))
            end
            local scroll=g.scroll or {0,0}
            for mi,_ in g.models do
                for _,name in self.data.part_names['Group'..(gi-1)..'Model'..(mi-1)] or {} do
                    effects[name]=V(1,scroll[1]*(clock)/60,scroll[2]*(clock)/60)
                end
            end
            for j,obj in g.jamabars do
                local prop=state.jamabars[j]
                move_object(obj.part,mx.multiply(mx.transform(mx.vec(obj.pos),obj.rot,obj.scale,{3,2,1}),mx.translation(V(0,0,prop.offset))))
            end
        end
        transforms.StageBackground=local_matrix(mx.identity,origin)
        for _,kind in {'backgrounds','foregrounds'} do for _,obj in self.data[kind] do
            local opacity=obj.opacity
            local t=(clock)/60
            if obj.anim then
                local anim=obj.anim;local t=mx.loop((clock)/60,anim.loop,bit32.band(obj.anim_flags or 0,1)~=0)
                local scale,rot,pos=table.clone(obj.scale),table.clone(obj.rot),table.clone(obj.pos)
                for i=1,3 do
                    scale[i]=mx.key(anim.channels[i],t,scale[i])
                    rot[i]=mx.key(anim.channels[i+3],t,rot[i]*180/32768)*32768/180
                    pos[i]=mx.key(anim.channels[i+6],t,pos[i])
                end
                opacity=1-mx.key(anim.channels[11],t,1-obj.opacity)
                if mx.key(anim.channels[10],t,1)<.5 or opacity<=0 then hide_object(obj.part)
                else move_object(obj.part,mx.transform(mx.vec(pos),rot,scale,{3,2,1})) end
            end
            local scroll=obj.effect and obj.effect.scroll or {0,0}
            for _,name in self.data.part_names[obj.part] or {} do effects[name]=V(math.clamp(opacity,0,1),(scroll[1] or 0)*t,(scroll[2] or 0)*t) end
        end end
        local eye,look=cam.eye,cam.look
        local live_fallout=self.phase=='fallout' and not self.replaying
        local held_tilt=if live_fallout then cam.fall_tilt else nil
        local tilt=mx.multiply(mx.rotation(3,-(if held_tilt then held_tilt.y else ball.rot_z)*.6),
            mx.rotation(1,-(if held_tilt then held_tilt.x else ball.rot_x)*.6))
        local up=cam.up or UP
        if not cam.lift_eye then
            local pivot=if live_fallout then cam.fall_point or ball.pos else ball.pos
            eye=pivot+mx.direction(tilt,eye-pivot);look=pivot+mx.direction(tilt,look-pivot)
            up=mx.direction(tilt,UP)
        end
        local forward=norm(look-eye)
        self.fx.viewport={width=math.max(1,size.x),height=math.max(1,size.y),k=math.max(1,size.y)/480*(settings().hud_scale or 1)}
        if self.viewing_stage then transforms.StageFX=HIDDEN
        else stage_fx.show(self.fx,blend,eye,parts,hidden,effects,{eye=eye,look=look}) end
        local animation=self.animation or {clip='APE_KAMAE',time=0,loop=true}
        local clip=animation.clip
        if clip~=live.clip then
            assert(api.viewmodel.play(clip,{loop=animation.loop,speed=0,restart=true,fade=10/60})~=false,'Rig clip unavailable: '..clip)
            live.clip=clip
        end
        local seconds=animation.time
        if animation.previous_time and not self.paused then
            seconds=animation.previous_time+(animation.time-animation.previous_time)*blend
        end
        assert(api.viewmodel.seek(seconds)~=false,'Rig pose seek failed')
        -- Use exactly the ball and platform poses being drawn this frame.
        local point,normal=self.collider:ray(ball.pos,ball.pos-UP*30,blend)
        self.shadow=if point then {point=point,normal=normal} else nil
        if self.shadow then
            local shadow=self.shadow;local normal=shadow.normal
            local x=norm(cross(normal,if math.abs(normal.x)<.9 then V(1,0,0) else V(0,0,1)))*.5
            local z=cross(x,normal);local p=shadow.point+normal*.01-origin
            transforms.Shadow={-x.x,-normal.x,-z.x,-p.x,x.y,normal.y,z.y,p.y,x.z,normal.z,z.z,p.z}
        end
        local lighting=stage_light(self.data.theme,self.sid)
        local fog,fog_colour=environment.fog(self.data,clock)
        local opacities={}
        if self.viewing_stage or ((self.phase=='ready' or self.phase=='loading') and not self.drop_visible) or
            (self.phase=='goal_exit' and self.goal_exit.elapsed>=1.2) then
            for _,name in {'aiai','SMB2 inner shell','SMB2 clear shell','SMB2 coloured shell','SMB2 coloured inner shell','SMB2 equator rim','Soft contact shadow'} do opacities[name]=0 end
        end
        if self.phase=='continue' or self.phase=='continue_response' or self.phase=='gameover' then
            for _,name in {'SMB2 inner shell','SMB2 clear shell','SMB2 coloured shell','SMB2 coloured inner shell','SMB2 equator rim'} do opacities[name]=0 end
        end
        local inset=nil
        live.map_layout=nil
        if size and not self.viewing_stage then
            inset,live.map_layout=minimap.view(self.minimap,ball,cam,size,settings().hud_scale)
        end
        local reflection,water_matrix=water.show(self.data,clock,hidden)
        if water_matrix then
            transforms.WhaleWater=local_matrix(water_matrix,origin)
            if inset then table.insert(inset.hidden_bones,'WhaleWater') end
        end
        if not reflection then reflection=wormhole_views(self,blend,eye,forward,up) end
        local shown=api.viewmodel.show({world={position=origin,forward=V(0,0,1),up=UP,camera={position=eye,forward=forward,up=up,fov=60}},
            reflection=reflection,material_colours=appearance.materials(self.ball_colour or (self.watch and self.watch.colour) or appearance.colour(settings())), 
            inset=inset,
            transforms=transforms,opacities=opacities,pose_transform=ape.pose(ball.ape,V(0,0,1)),part_transforms=parts,hidden_parts=hidden,part_effects=effects,
            backdrop=if self.data.theme==19 then V(.46,.67,.82) else V(.10,.16,.24),scene_depth=false,light=lighting.direction,light_colour=lighting.colour,
            sky=lighting.ambient,ground=lighting.ambient,ambient=1,brightness=1,fog=fog,fog_colour=fog_colour,fog_exempt_parts=self.data.fog_exempt_parts or {}})
        if shown~=false and not live.spectating then api.input.capture(true) end
    end
    function self:export_presentation()
        local source=self.presentation_source
        if not self.active or not source or source.sid~=self.sid or self.phase=='loading' then return nil end
        local out={sid=self.sid,limit=self.limit,appearance=appearance.packet(self.monkey,appearance.colour(settings())),view=replay.capture(source,true),ui={},sounds=self.stream_sounds or {}}
        self.stream_sounds={}
        local ball={};for _,key in {'pos','vel','tilt','rot_x','rot_z','axis','ape','air','grounded','normal','spin','spin_axis','collided','touch_normal'} do ball[key]=source.b[key] end
        out.view.b=ball
        local cam={};for _,key in {'eye','look','up','lift_eye','fall_tilt','fall_point'} do cam[key]=source.cam[key] end
        out.view.cam=cam
        -- Share the source animation clock rather than sending two 3x4
        -- matrices for every authored moving group (one stage has 109).
        local clocks,common,most={},0,0
        for _,group in source.collider.groups do
            local key=math.floor(group.time*6000+.5);clocks[key]=(clocks[key] or 0)+1
            if clocks[key]>most then common=group.time;most=clocks[key] end
        end
        out.view.group_clock=common;out.view.groups={}
        for i,group in source.collider.groups do
            local extra={}
            if math.abs(group.time-common)>.00001 then extra.time=group.time end
            if group.angle~=0 then extra.angle=group.angle end
            if #group.bumpers>0 then extra.bumpers=replay.copy(group.bumpers) end
            if #group.jamabars>0 then extra.jamabars=replay.copy(group.jamabars) end
            if next(extra) then out.view.groups[i]=extra end
        end
        for i,group in out.view.dynamic do
            for _,goal in group.goals do goal.velocity=nil;goal.previous=goal.nodes;goal.open_velocity=nil end
            if #group.goals==0 and #group.buttons==0 and #group.bumpers==0 then out.view.dynamic[i]=nil end
        end
        for _,key in {'phase','frame','timer','ready','run_index','run_course','score','score_shown','lives','failure_lives','bananas','clock_state',
            'banners','outcome','clear_at','clear_score','time_multiplier','stage_score','pickup_at','pickup_bunch','paused','pause_menu',
            'continues','continue_choice','extra_course','minimap','goal_exit','attempt'} do out.ui[key]=replay.copy(self[key]) end
        if self.phase=='goal' then out.ui.paper_origin=self.paper_origin;out.ui.paper_velocity=self.paper_velocity end
        out.ui.replay=if self.phase=='replay' then {total_elapsed=self.replay.total_elapsed} else nil
        return out
    end
    function self:receive_presentation(packet)
        assert(type(packet)=='table' and type(packet.sid)=='number' and packet.sid%1==0 and packet.sid>=1 and packet.sid<=999)
        assert(type(packet.view)=='table' and type(packet.ui)=='table')
        local monkey,colour=appearance.validate(packet.appearance)
        if not self.spectating or self.sid~=packet.sid or self.monkey~=monkey then
            self.monkey=monkey
            self.spectating=true;self.active=true;self:load(packet.sid,packet.limit);self.spectating=true
            self.spectator_view=nil;self.stream_fx=stage_fx.new()
        end
        local previous=self.spectator_view
        local previous_phase=if previous then previous.phase else nil
        local view=table.clone(packet.view);view.groups={};view.dynamic=table.clone(packet.view.dynamic)
        assert(type(view.b)=='table' and typeof(view.b.pos)=='vector' and type(view.cam)=='table')
        assert(type(view.group_clock)=='number')
        for i,g in self.data.groups do
            local extra=packet.view.groups[i] or {}
            local time=extra.time or view.group_clock
            local matrix=if view.frame==0 then mx.identity else mx.group(g,mx.loop(time,g.loop,bit32.band(g.flags,1)~=0),extra.angle or 0)
            view.groups[i]={matrix=matrix,previous=matrix,bumpers=extra.bumpers or {},jamabars=extra.jamabars or {}}
            view.dynamic[i]=view.dynamic[i] or {goals={},buttons={},bumpers={}}
            assert(#view.dynamic[i].goals==#g.goals and #view.dynamic[i].buttons==#g.buttons and #view.dynamic[i].bumpers==#g.bumpers)
        end
        -- The packet is presentation only. This collider is used for the local
        -- contact shadow and particles, never to advance the sender's physics.
        local base=table.clone(self);base.replay={acc=1/60}
        local remote=replay.view(view,base,table.clone(self.collider))
        remote.monkey=monkey;remote.ball_colour=colour;remote.paused=packet.ui.paused==true;remote.viewing_stage=packet.ui.paused and packet.ui.pause_menu and packet.ui.pause_menu.page=="view"
        remote.minimap=packet.ui.minimap;remote.goal_exit=packet.ui.goal_exit
        remote.replaying=packet.ui.phase=='replay';remote.acc=1/60;remote.previous=nil
        remote.fx=self.stream_fx
        if previous and view.frame<previous.frame then self.stream_fx=stage_fx.new();remote.fx=self.stream_fx end
        if remote.phase=='goal' and previous_phase~='goal' then stage_fx.finish(remote.fx,packet.ui.paper_origin or remote.b.pos,packet.ui.paper_velocity or remote.b.vel) end
        if previous then
            remote.previous=presentation.capture(previous.b,previous.cam,previous.facing)
            for i,state in remote.collider.groups do state.previous=previous.collider.groups[i].matrix end
            for i,group in remote.data.groups do for j,goal in group.goals do goal.goal_state.previous=previous.data.groups[i].goals[j].goal_state.nodes end end
        end
        for key,value in packet.ui do self[key]=value end
        self.replay=packet.ui.replay;self.goal_exit=packet.ui.goal_exit
        self.spectator_view=remote;self.b=remote.b;self.cam=remote.cam;self.facing=remote.facing
        self.collected=remote.collected;self.animation=remote.animation;self.spectator_at=api.time.now()
        self.spectator_interval=math.clamp(self.spectator_at-(self.stream_previous_at or self.spectator_at-100),33,1000)
        self.stream_previous_at=self.spectator_at
        local gain=math.clamp(self.spectator_gain or 0,0,1)
        for i,event in packet.sounds or {} do
            if i>32 then break end
            if type(event)=='table' then
                if type(event.name)=='string' and assets.sounds[event.name] then
                    if gain>0 then emit_sound(event.name,math.clamp(event.volume or 1,0,1)*gain,0) end
                    if event.name:sub(1,3)=='hit' then
                        local ball=table.clone(remote.b);ball.collided=true;ball.touch_normal=ball.normal or UP;ball.impact=.12
                        require('effects').ball_frame(remote.fx.particles,ball,smb.RADIUS)
                    end
                elseif type(event.count)=='number' and event.count%1==0 and event.count>=0 and event.count<=9 and gain>0 then original_count(event.count,gain) end
            end
        end
    end
    function self:draw_spectator(d)
        if not self.spectating or not self.spectator_view then return end
        local remote=self.spectator_view
        local info=api.viewmodel.info()
        if not info or info.status~='ready' then
            if info and info.status=='failed' then error('Spectator stage could not load: '..tostring(info.why)) end
            -- Keep the source routed to the cabinet while its model uploads;
            -- animation calls are valid only after the CPU model is ready.
            api.viewmodel.show({world={position=remote.b.pos,forward=V(0,0,1),up=UP,
                camera={position=remote.cam.eye,forward=norm(remote.cam.look-remote.cam.eye),up=UP,fov=60}},
                backdrop=V(0,0,0),scene_depth=false})
            return
        end
        remote.acc=math.clamp((api.time.now()-self.spectator_at)/self.spectator_interval,0,1)/60
        local time=api.time.now();self.stream_acc=(self.stream_acc or 0)+math.clamp((time-(self.stream_fx_at or time))/1000,0,.1);self.stream_fx_at=time
        local ball,cam=presentation.sample(remote.previous,remote.b,remote.cam,remote.facing,remote.acc*60)
        for _=1,math.min(6,math.floor(self.stream_acc*60)) do
            self.stream_acc-=1/60
            stage_fx.step(remote.fx,ball,remote.collider,remote.phase=='play' and not self.paused,cam)
            if remote.phase=='goal' then stage_fx.sparkle(remote.fx,ball,true) end
        end
        music:update(self.phase,self.timer,THEME_TRACK[self.data.theme] or 1,self.paused)
        rolling:update(not self.paused and (self.phase=='play' or self.phase=='replay'),ball)
        self:draw(d)
    end
    function self:stop_spectating()
        if not self.spectating then return end
        self.spectating=false;self.active=false;self.spectator_view=nil;self.presentation_source=nil
        music:stop();rolling:stop();self.stream_acc=0;self.stream_fx_at=nil;self.stream_previous_at=nil
        api.viewmodel.hide();reload_avatar()
    end
    function self:draw(d)
        if not self.active then return end
        self:show(d:size())
        if self.phase=='loading' then
            -- Keep the host world covered through CPU loading AND texture
            -- upload. Ready starts only after the replacement scene drew.
            d:rect(V(0,0,0),d:size(),{fill=true,colour=0x000000FF})
            d:text(V(d:size().x*.5,80,0),'Loading original SMB2 stageâ€¦',{font='title',size=30,colour=0xFFFFFFFF});return
        end
        hud.frame(d,settings().hud_scale)
        if self.paused and self.pause_menu and self.pause_menu.page=='view' then
            pause_menu.draw(d,self.pause_menu,hud,assets,self.monkey)
            return
        end
        local ui_frame=self.frame+(if self.phase=='replay' then self.replay.total_elapsed else 0)
        hud.draw_hud(d,assets,{clock=self.clock_state,score=math.min(self.score,math.floor(self.score_shown or self.score)),lives=if self.outcome~='goal' and (self.phase=='fallout' or self.phase=='timeover' or self.phase=='replay') then self.failure_lives else self.lives,monkey=self.monkey,bananas=self.bananas,speed=len((self.shown_ball or self.b).vel),
            floor=self.run_index,course=self.run_course,title=self.catalog.names[tostring(self.sid)],timer_frames=self.timer,limit_frames=self.limit,
            pickup_age=if self.pickup_at then ui_frame-self.pickup_at else nil,pickup_bunch=self.pickup_bunch,
            face=if self.phase=='goal' then 'head_happy' elseif self.phase=='fallout' then 'head_cry' elseif self.b.air>12 then 'head_scared' else nil},ui_frame)
        local banners={}
        for _,banner in self.banners do
            local t=ui_frame-banner.at
            if t>=0 and t<banner.n then local shown=table.clone(banner);shown.t=t;table.insert(banners,shown) end
        end
        hud.draw_banners(d,assets,banners,ui_frame)
        minimap.draw(d,assets,self.map_layout,self.monkey)
        if self.phase=='ready' and self.ready>120 then
            local title=self.catalog.names[tostring(self.sid)] or ('STAGE '..self.sid)
            hud.text(d,assets,'big',320,210,'FLOOR '..self.run_index,{align='cc',anchor='c',scale=.65,colour={255,230,0}})
            hud.text(d,assets,'big',320,255,'~ '..title..' ~',{align='cc',anchor='c',scale=.4,colour={255,230,0}})
        end
        if self.phase=='replay' then
            hud.text(d,assets,'big',620,448,'REPLAY',{align='rc',anchor='r',scale=.3})

        end
        if self.outcome=='goal' and (self.phase=='goal' or self.phase=='replay') then
            local age=ui_frame-self.clear_at
            local time_bonus=if self.timer>self.limit*.5 then 2 else 1
            local warp=self.time_multiplier/time_bonus
            local lines={{'CLEAR SCORE',tostring(self.clear_score),0}}
            if warp>1 then table.insert(lines,{'WARP BONUS','X '..warp,10}) end
            if time_bonus>1 then table.insert(lines,{'TIME BONUS','X 2',20}) end
            table.insert(lines,{'STAGE SCORE',tostring(self.stage_score),60})
            for i,line in lines do
                local t=age-line[3];local fade=math.clamp((360-age)/30,0,1)
                local label=math.clamp((t-60)/30,0,1)*fade;local value=math.clamp((t-120)/30,0,1)*fade
                hud.text(d,assets,'big',32,120+i*21,line[1],{align='lc',anchor='l',scale=.22,opacity=label,colour=if line[1]=='WARP BONUS' then {0,192,255} elseif line[1]=='TIME BONUS' then {255,235,0} else {255,255,255}})
                hud.text(d,assets,'big',300,120+i*21,line[2],{anchor='l',scale=.22,align='rc',opacity=value})
            end
        end
        if self.phase=='continue' then
            hud.text(d,assets,'big',320,180,'CONTINUE?',{align='cc',anchor='c',scale=.7,colour={255,200,0}})

            hud.text(d,assets,'big',245,315,'YES',{align='cc',anchor='c',scale=.5,colour=if self.continue_choice then {255,220,0} else {150,150,150}})
            hud.text(d,assets,'big',405,315,'NO',{align='cc',anchor='c',scale=.5,colour=if not self.continue_choice then {255,220,0} else {150,150,150}})
            hud.text(d,assets,'big',320,365,'CONTINUES '..tostring(self.continues),{align='cc',anchor='c',scale=.25})
            d:text(V(d:size().x*.5,d:size().y*.84,0),'Left stick / A D to choose   A / Start / E to confirm   B to end',{font='body',align='center',size=20,colour=0xFFFFFFFF})
        end
        if self.phase=='extra' then
            d:rect(V(d:size().x*.1,d:size().y*.25,0),V(d:size().x*.9,d:size().y*.7,0),{fill=true,colour=0x101020C0})
            hud.text(d,assets,'big',320,190,'NO CONTINUES USED!',{align='cc',anchor='c',scale=.4,colour={255,230,0}})
            local destination=if self.extra_course==7 then 'MASTER' elseif self.extra_course==8 then 'MASTER EXTRA' else 'EXTRA'
            hud.text(d,assets,'big',320,260,'GO TO '..destination..' STAGES',{align='cc',anchor='c',scale=.45})
        end
        if self.phase=='replay' and self.replay.save_menu then
            local art=require('pause_art');local l=art.layout(d)
            art.panel(d,l,315,240,false,.85)
            for i,label in {'Continue replay','Save replay'} do
                art.text(d,l,320,191+36*i,label,if self.replay.save_choice==i then 0xFFFF00FF else 0xFFFFFFFF,.85,'centre')
            end
        end
        if self.paused then
            pause_menu.draw(d,self.pause_menu,hud,assets,self.monkey)
        end
    end
    function self:menu(ui)
        if not self.catalog then ui:warn('Original stage data is missing');return end
        ui:heading('Original SMB2 stages')
        local courses={};for _,course in self.catalog.courses do table.insert(courses,course.name) end
        local course=ui:dropdown('smb2_course','Course',courses,self.course)
        if course~=self.course then self.course=course;self.selected=1 end
        local route=self.catalog.courses[self.course];local names={}
        for i,entry in route.stages do table.insert(names,string.format('%02d  %s',i,self.catalog.names[tostring(entry.id)] or ('Stage '..entry.id))) end
        self.selected=ui:list('smb2_stage','Stage',names,self.selected,8)
        if self.selected==0 then self.selected=1 end
        if not self.active and not self.pending_start and api.viewmodel.prepare then self:prepare_stage(route.stages[self.selected].id) end
        if api.viewmodel.prepare then
            local info=api.viewmodel.info()
            ui:info('Stage',if info and info.prepared_ready then 'Ready to play' else 'Preparing in the background')
            if self.pending_start and ui:button('smb2_cancel_prepare','CANCEL START',true) then self:stop() end
        end
        self.continuous=ui:toggle('smb2_continue','Continue through course',self.continuous)
        for _,control in {{'stage_lives','Starting lives',3,1,99},{'stage_continues','Continues',5,0,99}} do
            local options=settings();local current=options[control[1]] or control[3]
            local value=math.floor(ui:slider(control[1],control[2],current,control[4],control[5],'%.0f')+.5)
            if value~=current then options[control[1]]=value;if save_settings then save_settings() end end
        end
        ui:note('Lives and continues are saved and apply to a new run. Continuing restores your chosen lives on the current stage.')
        if ui:button('smb2_start','PLAY SELECTED STAGE',true) then self.watch=nil;self.practice=false;self:start(self.course,self.selected) end
        if ui:button('smb2_practice','PRACTISE SELECTED FLOOR') then self.watch=nil;self.practice=true;self:start(self.course,self.selected) end
        if not self.active and not self.pending_start and ui:button('smb2_watch','WATCH SAVED REPLAY') then
            local saved=api.storage.get('goal_replay_r20')
            local route=type(saved)=='table' and self.catalog.courses[saved.course]
            local entry=route and route.stages[saved.floor]
            if entry and saved.format==1 and entry.id==saved.sid and type(saved.inputs)=='string' and #saved.inputs>0 and #saved.inputs%4==0 and #saved.inputs<100000 and not saved.inputs:find('[^0-9a-f]') then
                self.watch=saved;self.practice=false;self:start(saved.course,saved.floor)
            else api.ui.toast('No saved goal replay') end
        end
        if self.active then
            if self.phase=='continue' then
                if self.continues>0 and ui:button('smb2_use_continue','CONTINUE ('..self.continues..' LEFT)',true) then self:continue_run(true) end
                if ui:button('smb2_end_run','END RUN') then self:continue_run(false) end
            end
            if ui:button('smb2_retry','RETRY STAGE') then self:retry() end
            if self.phase=='play' and ui:button('smb2_pause',if self.paused then 'RESUME' else 'PAUSE') then
                pause_menu.set(self,not self.paused,api.time.now());play(if self.paused then 'menu_open' else 'menu_select',1,0)
            end
            if ui:button('smb2_exit','RETURN TO RESKATE') then self:stop() end
            ui:info('Stage',self.catalog.names[tostring(self.sid)] or tostring(self.sid))
            ui:info('Now playing',music.title or 'Loading')
        end
        ui:note('Original levels run inside Monkey Ball 2. Select a course and stage, then play. The left stick or WASD tilts; LB + RB returns to ReSkate.')
        ui:note('Hold A to speed up the course fly-in. A changes minimap zoom during play. Press A to skip a replay. Start opens the goal replay menu.')
    end
    return self
end
return M
