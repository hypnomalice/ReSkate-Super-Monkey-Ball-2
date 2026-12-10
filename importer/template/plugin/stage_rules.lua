-- Original Challenge rules; keep these independent of host presentation.
local M={bonus={[205]=true,[225]=true,[230]=true,[240]=true,[265]=true,[270]=true,[280]=true,[290]=true,[300]=true}}
function M.jump(sid,colour,value) return if sid==334 then value else colour+1 end
function M.score(timer,limit,colour,jump)
 local base=math.floor(timer*100/60)+(if colour==1 then 10000 elseif colour==2 then 20000 else 0)
 local multiplier=jump*(if timer>limit*.5 then 2 else 1)
 return base,multiplier,base*multiplier
end
function M.cheer(timer,limit,jump)
 return if timer<=limit*.5 then 'goal_voice1' elseif jump~=1 then 'goal_warp_voice' else 'goal_voice2'
end
function M.timeout_clip(lives) return if lives%2==1 then 'APE_LOSE_02_MB2' else 'APE_LOSE_01_MB2' end
function M.next_course(course,continues)
 if continues~=0 then return nil end
 return ({[1]=4,[2]=5,[3]=6,[6]=7,[7]=8})[course]
end
return M
