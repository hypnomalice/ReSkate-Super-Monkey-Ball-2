-- SMB2 ball_sounds_gameplay / SoundIcsReq: grounded speed drives RUN01/02/03.
-- The third source curve is zero; retain its asset without starting a silent voice.
local M={}
local HEADROOM=.6 -- two full-scale source layers must fit the direct output mix
function M.curves(kmh)
    if kmh<=10 then return {0,0,0},1 end
    local intensity=math.floor(math.min((kmh-10)*1.5,127))
    if intensity==0 then return {0,0,0},1 end
    local source_volume=math.floor(math.min((kmh-10)*15,80)*.85)
    local volume=math.floor(math.min(source_volume*1.5,127))
    local pitch=2^((4608+(15615-4608)*intensity/127-8192)/8192)
    return {math.floor(volume*intensity/127)/127,volume/127,0},pitch
end
function M.new(api,settings)
    local self={voices={},last_gains={0,0,0},pitch=1,retry=0}
    function self:stop()
        if api.audio then for _,id in self.voices do pcall(api.audio.stop,id) end end
        self.voices={};self.last_gains={0,0,0};self.started=nil;self.quiet_at=nil;self.last_update=nil;self.pitch=1;self.output_gains=nil;self.mix_at=nil
    end
    function self:update(active,ball)
        local options=settings()
        local master=(options.volume or 0)*(options.effects or 0)*(options.rolling_volume or 0)*HEADROOM
        if not (active and ball and api.audio and options.sounds and master>0) then self:stop();return end
        local now=api.time.now()
        local smoothing=math.clamp((now-(self.last_update or now-16.6667))/40,0,1);self.last_update=now
        local v=ball.vel
        local kmh=math.sqrt(v.x*v.x+v.y*v.y+v.z*v.z)*216
        local audible=(ball.collided or ball.grounded) and (kmh-10)*1.5>=1
        local gains,pitch
        if audible then
            if self.quiet_at then self.last_gains=self.output_gains or {0,0,0};self.started=now end
            if not self.mix_at or now-self.mix_at>=8000/60 or self.quiet_at then
                self.mix_gains,self.mix_pitch=M.curves(kmh);self.mix_at=now
            end
            gains=table.clone(self.mix_gains);pitch=self.mix_pitch
            for i=1,3 do gains[i]=self.last_gains[i]+(math.clamp(gains[i]*master,0,1)-self.last_gains[i])*smoothing end
            pitch=self.pitch+(pitch-self.pitch)*smoothing
            self.last_gains=gains;self.quiet_at=nil;self.pitch=pitch
        else
            if not next(self.voices) then return end
            self.quiet_at=self.quiet_at or now
            if now-self.quiet_at>=260 then self:stop();return end
            gains={0,0,0};pitch=self.pitch
        end
        self.output_gains=gains
        for i=1,2 do
            local id=self.voices[i]
            if id then
                local ok,playing=pcall(api.audio.playing,id)
                if not ok or not playing then self.voices[i]=nil;id=nil end
            end
            if not id and audible and now>=self.retry then
                local ok,voice=pcall(api.audio.play,"smb_assets/rolling"..i..".wav",{clear=true,loop=true,volume=0,pitch=pitch})
                if ok and voice then
                    if not self.started then self.started=now end
                    id=voice;self.voices[i]=id
                else self.retry=now+1000 end
            end
            if id then
                local fade=math.clamp((now-(self.started or now))/40,0,1)
                local ok,changed=pcall(api.audio.set,id,{volume=gains[i]*fade,pitch=pitch})
                if not ok or not changed then self.voices[i]=nil;self.retry=now+1000 end
            end
        end
    end
    return self
end
return M
