local M={}
function M.new(api,settings)
    local pause_gain=1;local previous_time=nil
    local theme=require('music').new(api,require('smb2_music'),function()
        local options=table.clone(settings());options.music_volume=(options.music_volume or .45)*pause_gain;return options
    end)
    local cues=require('smb2_event_music')
    local self={theme=theme,kind=nil,id=nil,title=nil,started=0,ended=false}
    function self:stop_voice()
        if self.id then pcall(api.audio.stop,self.id) end
        self.id=nil;self.title=nil
    end
    function self:stop()
        theme:stop();self:stop_voice();self.kind=nil;self.ended=false;self.pending=nil
    end
    function self:update(phase,timer,selected,paused)
        local now=api.time.now();local options=settings()
        local step=math.clamp((now-(previous_time or now))/1000,0,.1)*3;previous_time=now
        local target=if paused then .5 else 1
        pause_gain+=math.clamp(target-pause_gain,-step,step)
        local kind=if phase=='play' and timer<=659 then 'countdown'
            elseif phase=='timeover' then 'timeover' elseif phase=='continue' or phase=='continue_response' then 'continue'
            elseif phase=='gameover' then 'gameover' else nil
        if kind~=self.kind then
            local prior=self.kind
            self.kind=kind;self.ended=false;self.retry=0;self.pending=nil
            if kind=='timeover' and prior=='countdown' then
                -- smgr.c pulses at frameRate/1.2; time-over advances that
                -- pulse by five frames before switching 10MIN1 to 10MIN2.
                local beat=21.65999984741211/1.2*1000/60
                local elapsed=now-self.started+5000/60
                self.pending=now+(beat-elapsed%beat)%beat
            else self:stop_voice() end
        end
        local active=phase~='loading' and not kind
        theme:update(active,selected)
        if not kind then self.title=theme.title;return end
        if not (options.music and api.audio) then self:stop_voice();return end
        if self.pending then
            if now<self.pending then return end
            self:stop_voice();self.pending=nil
        end
        if self.id then
            local ok,playing=pcall(api.audio.playing,self.id)
            if not ok or not playing then self.id=nil;self.ended=true end
        end
        if not self.id and not self.ended and now>=(self.retry or 0) then
            local cue=cues[kind]
            local ok,id,why=pcall(api.audio.play,cue.file,{clear=true,stream=true,loop=kind=='countdown' or kind=='continue',volume=0})
            if ok and id then self.id=id;self.started=now;self.title=cue.title
            else
                self.retry=now+5000
                if api.log then api.log('SMB2 event music could not play: '..tostring(if ok then why else id),'warning') end
            end
        end
        if self.id then pcall(api.audio.set,self.id,{volume=math.clamp(options.volume*options.music_volume*pause_gain,0,1)}) end
    end
    return self
end
return M
