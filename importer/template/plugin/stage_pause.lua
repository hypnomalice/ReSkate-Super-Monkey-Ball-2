-- pause_menu.c: opening cooldown, native frame timer, and B -> Start buffering.
-- update runs exactly once per 60 Hz game frame, independently of host draw rate.
local art=require('pause_art')
local V=vector.create
local M={}
local rows={'Continue game','View stage','How to play','Exit game'}
function M.set(stage,paused,now)
 stage.paused=paused
 stage.pause_menu=if paused then {page='menu',choice=1,direction=0,y=-128,cursor=-66,clock=now,frames=0,opacity=.5} else nil
 if paused then stage.pause_cooldown=30 end
end
local function activate(stage,menu,now)
 local selected=menu.choice;menu.pending=nil
 if selected==4 then return 'exit'
 elseif selected==1 then M.set(stage,false,now);return 'activated'
 elseif selected==2 then
  menu.page='view';menu.return_choice=2
  menu.view={frame=0,yaw=0,pitch=-0x1600*math.pi/32768,zoom=.75,pan_x=0,pan_y=0}
 elseif selected==3 then menu.page='controls';menu.return_choice=3;menu.help=1
 end
 return 'activated'
end
-- Latch short button taps between 60 Hz frames. A tap is consumed once;
-- holding a key never synthesizes repeated pause presses.
function M.sample(stage,pad)
 local keys=pad.buttons or {};local held=stage.pause_raw or {};local edges=stage.pause_edges or {}
 for _,key in {'start','a','b','left','right','up','down'} do
  local value=keys[key] or false
  if stage.phase=='play' and value and not held[key] then edges[key]=true end
  held[key]=value
 end
 stage.pause_raw=held;stage.pause_edges=if stage.phase=='play' then edges else {}
end
function M.update(stage,pad,now)
 local keys=pad.buttons or {};local pressed=stage.pause_edges or {}
 stage.pause_edges={}
 if stage.pause_cooldown and stage.pause_cooldown>0 then stage.pause_cooldown-=1 end
 if stage.phase~='play' then return end
 if not stage.paused then
  if pressed.start and (stage.pause_cooldown or 0)==0 then M.set(stage,true,now);return 'open' end
  return
 end
 if not stage.pause_menu then M.set(stage,true,now) end
 local menu=stage.pause_menu;menu.frames=(menu.frames or 0)+1
 local target_y=if menu.choice==4 and menu.pending and menu.pending<=40 then 608 else 240
 menu.y=target_y+((menu.y or target_y)-target_y)*.925
 if menu.choice==4 and menu.pending then menu.opacity=math.min(1,(menu.opacity or .5)+.01) end
 local target=-66+36*(menu.choice-1)
 menu.cursor=target+((menu.cursor or target)-target)*.8
 if menu.pending then
  menu.pending-=1
  if menu.pending<=0 then return activate(stage,menu,now) end
  return
 end
 if menu.page=='view' or menu.page=='controls' then
  if pressed.a or pressed.b or pressed.start then
   menu.page='menu';menu.choice=menu.return_choice or 2;menu.view=nil;return 'back'
  end
  if menu.page=='view' then
   local view=menu.view;local S16=math.pi/32768
   view.frame+=1;view.yaw+=(pad.left_x or 0)*74*5*S16
   view.zoom=math.clamp(view.zoom-(pad.left_y or 0)*74*.0003,.5,1)
   view.pan_x+=(-(pad.right_x or 0)*74*192*S16-view.pan_x)/32
   view.pan_y+=((pad.right_y or 0)*74*64*S16-view.pan_y)/32
  elseif pressed.left or pressed.right then menu.help=3-(menu.help or 1);return 'move' end
  return
 end
 -- Native navigation evaluates before confirmation. B and Start then force
 -- Continue regardless of stick direction; this is essential to pause strats.
 local vertical=pad.left_y or 0
 local direction=if keys.up or vertical>.55 then -1 elseif keys.down or vertical<-.55 then 1 else 0
 local moved=false
 menu.repeat_frames=math.max(0,(menu.repeat_frames or 0)-1)
 local r=(pad.right_trigger or 0)>(if menu.r_held then 40/255 else 80/255)
 local changed=direction~=(menu.direction or 0) or r~=menu.r_held
 menu.held_frames=if changed then 0 else (menu.held_frames or 0)+1
 menu.direction=direction;menu.r_held=r
 local repeat_now=changed or r or (menu.held_frames>=20 and menu.held_frames%4==0)
 if direction~=0 and repeat_now and menu.repeat_frames==0 then
  menu.choice=(menu.choice-1+direction)%#rows+1;menu.repeat_frames=10;moved=true
 end
 if pressed.a or pressed.b or pressed.start then
  if pressed.b or pressed.start then menu.choice=1 end
  -- Native timer=2 is decremented on the selection frame itself: 1 remains.
  menu.pending=if menu.choice==4 then 59 else 1
  return 'select'
 end
 return if moved then 'move' else nil
end
function M.draw(d,menu,_hud,_assets,monkey)
 if not menu then return end
 local l=art.layout(d)
 if menu.page=='view' then
  art.text(d,l,24,24,'Stage Overview',0xFFFF00FF)
  art.text(d,l,24,400,'Left stick: rotate / zoom',nil,.65)
  art.text(d,l,24,424,'Right stick: look around',nil,.65)
  art.text(d,l,616,448,'A / B / Start: back',nil,.6,'right');return
 end
 local opacity=menu.opacity or .5
 d:rect(V(0,0,0),d:size(),{fill=true,colour=math.floor(opacity*255)})
 local y=menu.y or 240
 if menu.page=='controls' then
  art.panel(d,l,315,240,true,.8)
  art.text(d,l,320,149,'How to play',0xFFFF00FF,.85,'centre')
  local lines=if (menu.help or 1)==1 then {
   'Tilt the stage to roll your monkey.',
   'Reach the goal before time runs out.',
   'Collect bananas for points.',
   '100 bananas earn an extra life.',
   'Falling out costs one life.',
  } else {
   'Left stick / WASD: tilt the stage',
   'A: speed up the stage fly-in',
   'A: change the minimap zoom',
   'Start: pause / continue game',
   'LB + RB: return to ReSkate',
  }
  for i,line in lines do art.text(d,l,320,181+(i-1)*23,line,nil,.65,'centre') end
  art.text(d,l,320,302,'Left / right: page '..(menu.help or 1)..' / 2',0xFFFF00FF,.6,'centre')
  art.text(d,l,320,323,'A / B: back',nil,.6,'centre');return
 end
 art.panel(d,l,315,y,false,opacity)
 for i,label in rows do art.text(d,l,267,y-66+(i-1)*36,label,if i==menu.choice then (if menu.pending and math.floor((menu.frames or 0)/4)%2==1 then 0xFFFFFFFF else 0xFFFF00FF) else 0x808000FF) end
 local cy=y+(menu.cursor or -66)
 art.portrait(d,l,monkey,0,205,cy+12,32,20.8,opacity)
end
return M
