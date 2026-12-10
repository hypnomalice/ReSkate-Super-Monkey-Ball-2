local M={}
function M.new(api,tracks,settings)
    local self={id=nil,title=nil,bag={},last=nil,retry=0,started=0,error=nil}
    function self:stop()
        if self.id then pcall(api.audio.stop,self.id) end
        self.id=nil;self.title=nil
    end
    function self:next()
        self:stop();self.retry=0
    end
    function self:pick()
        if #self.bag==0 then
            for i=1,#tracks do self.bag[i]=i end
            for i=#self.bag,2,-1 do local j=math.random(i);self.bag[i],self.bag[j]=self.bag[j],self.bag[i] end
            if #self.bag>1 and self.bag[#self.bag]==self.last then self.bag[1],self.bag[#self.bag]=self.bag[#self.bag],self.bag[1] end
        end
        self.last=table.remove(self.bag)
        return tracks[self.last]
    end
    function self:update(free,selected)
        local options=settings()
        if self.selection~=selected then self:stop();self.selection=selected;self.retry=0 end
        if not (free and options.music and api.audio) then self:stop();return end
        local now=api.time.now()
        if self.id then
            local ok,playing=pcall(api.audio.playing,self.id)
            if not ok or not playing then self.id=nil;self.title=nil end
        end
        if not self.id and now>=self.retry and #tracks>0 then
            local track=if selected then tracks[selected] else self:pick()
            local ok,id,why=pcall(api.audio.play,track.file,{clear=true,stream=true,volume=0,loop=selected~=nil,loop_from=if selected then track.loop_from else nil,loop_length=if selected then track.loop_length else nil})
            if ok and id then self.id=id;self.title=track.title;self.started=now;self.error=nil
            else self.error=tostring(if ok then why else id);self.retry=now+5000 end
        end
        if self.id then
            local volume=math.clamp(options.volume*options.music_volume,0,1)*math.clamp((now-self.started)/500,0,1)
            pcall(api.audio.set,self.id,{volume=volume})
        end
    end
    return self
end
return M
