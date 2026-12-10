-- View Stage owns a separate preview clock; closing it restores the untouched run.
local mx=require('stage_math')
local physics=require('stage_physics')
local goals=require('stage_goal')
local V=vector.create
local M={}
function M.presentation(live)
 local menu=live.pause_menu
 if not live.paused or not menu or menu.page~='view' or not menu.view then return live end
 local view=menu.view;local shown=table.clone(live)
 shown.presentation_source=nil;shown.viewing_stage=true;shown.previous=nil;shown.acc=0;shown.frame=view.frame
 local cache=live.stage_view_cache
 if not cache or cache.view~=view then
  local data=table.clone(live.data);data.groups={}
  for i,group in live.data.groups do
   local g=table.clone(group);g.goals={};g.buttons={};g.bumpers={}
   for j,obj in group.goals do local o=table.clone(obj);o.goal_state=goals.new(obj);g.goals[j]=o end
   for j,obj in group.buttons do local o=table.clone(obj);o.offset=0;o.previous_offset=0;g.buttons[j]=o end
   for j,obj in group.bumpers do local o=table.clone(obj);o.hit_at=nil;g.bumpers[j]=o end
   data.groups[i]=g
  end
  cache={view=view,data=data,collider=physics.new(data,live.collider.blob),frame=0}
  live.stage_view_cache=cache
 end
 for _=cache.frame+1,math.floor(view.frame) do cache.collider:advance(nil) end
 cache.frame=math.floor(view.frame);shown.data=cache.data;shown.collider=cache.collider
 shown.collected={} -- View Stage shows every authored banana, including collected ones.
 local info=live.intro;local m=mx.translation(info.centre)
 for _,step in {
  mx.rotation(2,view.yaw),mx.rotation(1,view.pitch),mx.translation(V(0,0,1.1313*info.radius*view.zoom)),
  mx.rotation(1,-view.pitch),mx.rotation(2,view.pan_x),mx.rotation(1,view.pitch),mx.rotation(1,view.pan_y),
 } do m=mx.multiply(m,step) end
 shown.cam={eye=mx.point(m,V(0,0,0)),look=mx.point(m,V(0,0,-10)),up=mx.direction(m,V(0,1,0)),lift_eye=true}
 return shown
end
return M
