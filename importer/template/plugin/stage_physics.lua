local stage_goal=require("stage_goal")
-- Source: SMB2 stcoli.c. Source grid and triangle winding are retained; faces,
-- swept edges, corners and primitives resolve through the same ball plane solver.
local smb=require('smb_ball')
local mx=require('stage_math')
local primitive_rays=require('stage_primitive_rays')
local V=vector.create
local dot,cross,unit,len=smb.dot,smb.cross,smb.norm,smb.len
local ZERO=V(0,0,0)
local UP=V(0,1,0)
local EPS=1.1920929e-7
local R=smb.RADIUS
local M={}
local function f32(x) return V(x,0,0).x end
local function readv(blob,p)
    return V(buffer.readf32(blob,p),buffer.readf32(blob,p+4),buffer.readf32(blob,p+8))
end
local function inside(p,a,b,c,n)
    local s0=dot(cross(b-a,p-a),n)
    local s1=dot(cross(c-b,p-b),n)
    local s2=dot(cross(a-c,p-c),n)
    return (s0>=-EPS and s1>=-EPS and s2>=-EPS) or (s0<=EPS and s1<=EPS and s2<=EPS)
end
local function plane(b,p,n,flags)
    local old=b.hardest
    smb.collide_plane(b,p,n)
    if b.hardest<old then b.hard_normal=n;b.hard_point=p;b.hard_flags=flags end
end
local function corner(b,p)
    local d=b.pos-p;local sq=dot(d,d)
    if sq<=R*R and sq>EPS then plane(b,p,d/math.sqrt(sq)) end
end
local function edge(b,a,z,n)
    local axis=z-a;local length=len(axis)
    if length<1e-8 then return end
    axis/=length
    local old=b.prev-a;local now=b.pos-a
    local ox,nx=dot(old,axis),dot(now,axis)
    local previous=old-axis*ox;local current=now-axis*nx
    -- The game's motion-aligned edge frame points back towards the previous
    -- position. It uses the entry chord even if the ball began inside it.
    local motion=current-previous
    local back=if dot(motion,motion)>1e-16 then -unit(motion) else -n
    local before=dot(previous,back);local after=dot(current,back)
    local across=current-back*after
    local chord2=R*R-dot(across,across)
    if chord2<0 then return end
    local chord=math.sqrt(chord2)
    if math.abs(after)>chord then return end
    if before<0 then chord=-chord end
    local hit=nx
    if before>chord and after<chord then hit=ox+(nx-ox)*(chord-before)/(after-before) end
    if hit<0 or hit>length then return end
    plane(b,a,unit(across+back*chord))
end
local function triangle(b,a,z,c,n,pass,flags)
    if dot(b.prev-a,n)<0 or dot(b.pos-a,n)>R then return end
    if pass==1 then
        if inside(b.prev,a,z,c,n) or inside(b.pos,a,z,c,n) then plane(b,a,n,flags) end
    elseif pass==2 then
        edge(b,a,z,n);edge(b,z,c,n);edge(b,c,a,n)
    else corner(b,a);corner(b,z);corner(b,c) end
end
-- Use the stagedef's authored plane, boundary normals and fixed-angle edge axes.
local function source_triangle(b,t,pass)
    local original=t[6]
    if not original then triangle(b,t[1],t[2],t[3],t[4],pass,t[5]);return end
    local a,n=t[1],t[4]
    if dot(b.prev-a,n)<0 or dot(b.pos-a,n)>R then return end
    local matrix,verts,normals=original[1],original[2],original[3]
    local p=mx.inverse_point(matrix,b.pos)
    local prev=mx.inverse_point(matrix,b.prev)
    if pass==1 then
        local valid,old=true,true
        for i,v in verts do
            local normal=normals[i]
            if dot(p-v,normal)<-EPS then valid=false end
            if dot(prev-v,normal)<-EPS then old=false end
        end
        if valid or old then plane(b,a,n,t[5]) end
    elseif pass==2 then
        for i,v in verts do
            if dot(p-v,normals[i]) < -R and dot(prev-v,normals[i]) < -R then return end
        end
        edge(b,t[1],t[2],n);edge(b,t[2],t[3],n);edge(b,t[3],t[1],n)
    else
        for _,v in verts do
            local d=p-v;local sq=dot(d,d)
            if sq<=R*R and sq>EPS then plane(b,mx.point(matrix,v),mx.direction(matrix,d/math.sqrt(sq))) end
        end
    end
end
local function sphere(b,p,radius)
    local d=b.pos-p;local size=len(d)
    if size>1e-7 and size<=radius+R then local n=d/size;plane(b,p+n*radius,n) end
end
local function circle(b,radius,y,normal)
    local p=b.pos
    local radial=math.sqrt(p.x*p.x+p.z*p.z)
    if radial<radius then plane(b,V(0,y,0),V(0,normal,0))
    elseif radial<radius+R and radial>EPS then
        local at=V(p.x*radius/radial,y,p.z*radius/radial);corner(b,at)
    end
end
local function oriented(b,m,solve,previous_matrix)
    local position,previous,velocity,normal,point=b.pos,b.prev,b.vel,b.hard_normal,b.hard_point
    b.pos=mx.inverse_point(m,position);b.prev=mx.inverse_point(m,previous);b.vel=mx.inverse_direction(m,velocity)
    if previous_matrix then
        b.prev=mx.inverse_point(previous_matrix,previous)
        b.vel+=b.pos-b.prev-mx.inverse_direction(m,position-previous)
    end
    if b.normal then b.normal=mx.inverse_direction(m,b.normal) end
    b.hard_normal=if normal then mx.inverse_direction(m,normal) else nil
    b.hard_point=if point then mx.inverse_point(m,point) else nil
    local before=b.hardest
    local input_pos,input_vel=b.pos,b.vel
    solve(b)
    local unmoved=b.pos==input_pos and b.vel==input_vel
    local local_move=b.pos-b.prev
    local local_previous=b.prev
    b.pos=mx.point(m,b.pos);b.prev=previous;b.vel=mx.direction(m,b.vel)
    if previous_matrix then b.vel+=b.pos-mx.point(previous_matrix,local_previous)-mx.direction(m,local_move) end
    if b.normal then b.normal=mx.direction(m,b.normal) end
    b.hard_normal=if b.hard_normal then mx.direction(m,b.hard_normal) else nil
    b.hard_point=if b.hard_point then mx.point(m,b.hard_point) else nil
    if unmoved and not previous_matrix then b.pos=position;b.vel=velocity end
    return b.hardest<before
end
-- Relative velocity uses both group poses. Position and previous position must
-- travel together when passing from one moving group to the next.
local function shift_space(b,state,enter)
    local current,previous=state.matrix,state.physics_previous or state.previous
    local point=if enter then mx.inverse_point else mx.point
    local direction=if enter then mx.inverse_direction else mx.direction
    local movement=direction(current,b.pos-b.prev)
    b.pos=point(current,b.pos);b.prev=point(previous,b.prev)
    b.vel=direction(current,b.vel)+(b.pos-b.prev-movement)
end
local function cylinder(b,obj)
    local delta=b.pos-mx.vec(obj.pos)
    local radius=R+math.sqrt(obj.radius^2+obj.height^2)
    if dot(delta,delta)>radius^2 then return end
    local m=mx.transform(mx.vec(obj.pos),obj.rot,nil,{3,2,1})
    oriented(b,m,function(local_ball)
        local p=local_ball.pos;local half=obj.height*.5;local radius=obj.radius
        if p.y>half+R or p.y< -half-R then return end
        local radial=math.sqrt(p.x*p.x+p.z*p.z)
        if local_ball.prev.y>half then circle(local_ball,radius,half,1)
        elseif local_ball.prev.y< -half then circle(local_ball,radius,-half,-1)
        elseif radial>EPS and radial<radius+R then
            local n=V(p.x/radial,0,p.z/radial)
            plane(local_ball,V(n.x*radius,p.y,n.z*radius),n,obj.flags)
        end
    end)
end
local function goal(b,obj)
    local delta=b.pos-mx.vec(obj.pos)
    if dot(delta,delta)>36 then return end
    local m=mx.transform(mx.vec(obj.pos),obj.rot,nil,{3,2,1})
    oriented(b,m,function(local_ball)
        for _,x in {-1.1,1.1} do cylinder(local_ball,{pos={x,.75,0},rot={0,0,0},height=1.5,radius=.2,flags=0}) end
        local p=local_ball.pos-V(0,3.2,0)
        local radial=math.sqrt(p.x*p.x+p.y*p.y)
        -- stcoli.c excludes the underside facing a low ball. A full torus here
        -- puts an invisible bar across the ribbon at ordinary rolling height.
        if radial>EPS and -p.y/math.max(len(p),EPS)<=.7732404444 then
            local at=V(p.x/radial*2.25,3.2+p.y/radial*2.25,0)
            local delta=local_ball.pos-at;local distance=len(delta)
            if distance<R+.1 and distance>EPS then
                local n=delta/distance;plane(local_ball,at+n*.1,n)
            end
        end
        -- The upper disc is solid; its lower edge stops at ring-local y=-.5.
        -- It must not become a bar across the ordinary tape opening below it.
        local previous=local_ball.prev-V(0,3.2,0)
        local closest=V((previous.x+p.x)*.5,math.max(-.5,(previous.y+p.y)*.5),0)
        local length=len(closest);if length>2.25 then closest*=2.25/length end
        local delta=p-closest;local distance=len(delta)
        if distance<R+.1 and distance>EPS then
            local n=unit(previous-closest)
            plane(local_ball,closest+V(0,3.2,0)+n*.1,n)
        end
    end)
end
local function jamabar(b,obj,state)
    local base=mx.transform(mx.vec(obj.pos),obj.rot,nil,{3,2,1})
    local m=mx.multiply(base,mx.translation(V(0,0,state.offset)))
    oriented(b,m,function(local_ball)
        local initial=local_ball.pos
        local rectangles={{V(0,.5,1.75),V(1,0,0),1,V(0,0,1)},
            {V(-.5,.5,0),V(0,0,1),3.5,V(-1,0,0)},
            {V(0,.5,-1.75),V(-1,0,0),1,V(0,0,-1)},
            {V(.5,.5,0),V(0,0,-1),3.5,V(1,0,0)}}
        for _,rect in rectangles do
            local p,x,width,n=rect[1],rect[2],rect[3],rect[4]
            local a=p-x*(width*.5)-V(0,.5,0)
            local z=p+x*(width*.5)-V(0,.5,0)
            local c=p+x*(width*.5)+V(0,.5,0)
            local d=p-x*(width*.5)+V(0,.5,0)
            for pass=1,3 do triangle(local_ball,a,z,c,n,pass,0);triangle(local_ball,a,c,d,n,pass,0) end
        end
        local dz=.75*(local_ball.pos.z-initial.z)
        state.offset=math.clamp(state.offset-dz,-2.5,0);local_ball.pos+=V(0,0,dz)
        if dz*state.velocity>0 then
            local previous=state.velocity;state.velocity*=.5
            local_ball.vel+=V(0,0,2.5*(previous-state.velocity))
        end
    end)
end
local function cone(b,obj)
    local m=mx.transform(mx.vec(obj.pos),obj.rot,nil,{3,2,1})
    oriented(b,m,function(local_ball)
        local p=local_ball.pos;local radius,height=obj.scale[1],obj.scale[2]
        if height<=EPS or radius<=EPS or p.y< -R or p.y>height+R then return end
        local radial=math.sqrt(p.x*p.x+p.z*p.z)
        if radial>radius+R then return end
        if p.y<0 then circle(local_ball,radius,0,-1);return end
        local denominator=radius*radius+height*height
        local t=math.clamp((radial*radius+(height-p.y)*height)/denominator,0,1)
        local at=V(if radial>EPS then p.x/radial*radius*t else 0,height*(1-t),if radial>EPS then p.z/radial*radius*t else 0)
        local d=p-at
        if len(d)<=R and len(d)>EPS then plane(local_ball,at,unit(d),obj.flags) end
    end)
end
function M.new(stage,blob)
    local self={stage=stage,blob=blob,groups={},triangles_checked=0,cache_slots={},next_slot=1}
    for i,g in stage.groups do
        self.groups[i]={matrix=mx.identity,previous=mx.identity,time=0,state=g.playback%8,angle=0,previous_angle=0,angular_velocity=0,cache={},jamabars={},bumpers={}}
        for j=1,#g.jamabars do self.groups[i].jamabars[j]={offset=0,velocity=0} end
        for j=1,#g.bumpers do self.groups[i].bumpers[j]={scale=1,rotation=0,speed=0,hit=0} end
    end
    function self:advance(ball,ready_clock)
        for i,g in self.stage.groups do
            local state=self.groups[i]
            state.previous=state.matrix
            for _,prop in state.bumpers do
                if prop.hit>0 then prop.hit-=1;prop.speed+=256;prop.scale+=(2-prop.scale)*.5
                else prop.speed+=math.floor((256-prop.speed)/64);prop.scale=math.max(1,prop.scale-1/15) end
                prop.rotation=(prop.rotation+prop.speed)%65536
            end
            local rate=({[0]=1,[1]=0,[2]=-1,[3]=2,[4]=-2})[state.state] or 0
            if ready_clock and rate~=0 and g.anim and next(g.anim) then
                state.time=(ready_clock-1)*rate/60
            end
            state.time+=rate/60
            if bit32.band(g.flags,1)~=0 then
                if state.time>g.loop[2] then state.time=g.loop[2];state.state=1 end
                if state.time<g.loop[1] then state.time=g.loop[1];state.state=1 end
            end
            if bit32.band(g.flags,2)~=0 then
                state.previous_angle=state.angle
                state.angular_velocity=f32(state.angular_velocity+(-2*g.seesaw[3])*f32(math.sin(math.modf(state.angle)*math.pi/32768)))
                state.angular_velocity=f32(state.angular_velocity*f32(1-.02*g.seesaw[2]))
                state.angle=f32(state.angle+state.angular_velocity)
            end
            state.matrix=mx.group(g,mx.loop(state.time,g.loop,bit32.band(g.flags,1)~=0),state.angle)
            -- Conveyor velocity enters the relative physics velocity, not the visible transform.
            state.physics_previous=table.clone(state.previous)
            state.physics_previous[4]-=g.conveyor[1];state.physics_previous[8]-=g.conveyor[2];state.physics_previous[12]-=g.conveyor[3]
            if ball then for j,obj in g.jamabars do
                local prop=state.jamabars[j]
                local m=mx.multiply(state.matrix,mx.transform(mx.vec(obj.pos),obj.rot,nil,{3,2,1}))
                local gravity=mx.inverse_direction(m,ball.tilt-UP)
                prop.velocity=(prop.velocity+gravity.z*.016)*.97;prop.offset+=prop.velocity
                if prop.offset< -2.5 then prop.offset=-2.5;if prop.velocity<0 then prop.velocity=-prop.velocity end end
                if prop.offset>0 then prop.offset=0;if prop.velocity>0 then prop.velocity=-prop.velocity end end
            end end
        end
    end
    function self:button(group_id,playback)
        for i,g in self.stage.groups do
            if g.anim_group==group_id then
                local state=self.groups[i]
                if bit32.band(g.flags,1)~=0 and state.state==1 and (playback==0 or playback==3) then state.time=g.loop[1] end
                state.state=playback
                if playback==1 then state.previous=state.matrix end
            end
        end
    end
    function self:cell(g,p)
        local grid=g.grid
        if grid.step[1]==0 or grid.step[2]==0 then return nil end
        local x=math.floor((p.x-grid.origin[1])/grid.step[1])
        local z=math.floor((p.z-grid.origin[2])/grid.step[2])
        if x<0 or z<0 or x>=grid.dims[1] or z>=grid.dims[2] then return nil end
        return buffer.readu32(self.blob,grid.offset+(z*grid.dims[1]+x)*4)
    end
    function self:read_triangle(g,state,index)
        local tri=state.cache[index]
        if tri then return tri end
        local p=g.triangle_offset+index*52
        tri={readv(self.blob,p),readv(self.blob,p+12),readv(self.blob,p+24),readv(self.blob,p+36),buffer.readu32(self.blob,p+48)}
        if g.original_planes then
            local at=g.original_planes+40*index
            local rot={buffer.readi16(self.blob,at),buffer.readi16(self.blob,at+2),buffer.readi16(self.blob,at+4)}
            local function xy(off) return V(buffer.readf32(self.blob,at+off),buffer.readf32(self.blob,at+off+4),0) end
            local verts={ZERO,xy(8),xy(16)}
            local normals={UP,xy(24),xy(32)}
            tri[6]={mx.transform(tri[1],rot),verts,normals}
        end
        -- Bound decoded triangle storage across all moving groups on large courses.
        local slot=self.next_slot
        local old=self.cache_slots[slot]
        if old then old.cache[old.index]=nil end
        self.cache_slots[slot]={cache=state.cache,index=index}
        self.next_slot=slot%512+1
        state.cache[index]=tri
        return tri
    end
    function self:collide(b)
        self.triangles_checked=0
        b.hard_group=nil;b.surface_motion=nil
        -- Native seesaws gather every group's contact before normal resolution.
        for i,g in self.stage.groups do
            if bit32.band(g.flags,2)==0 then continue end
            local state=self.groups[i]
            local q=table.clone(b);q.touched=false;q.hardest=0;q.hard_normal=nil;q.hard_point=nil
            oriented(q,state.matrix,function(local_ball)
                local cell=self:cell(g,local_ball.pos)
                if cell then
                    local at=cell;local index=buffer.readu16(self.blob,at)
                    while index~=65535 do
                        local t=self:read_triangle(g,state,index)
                        for pass=1,3 do source_triangle(local_ball,t,pass) end
                        at+=2;index=buffer.readu16(self.blob,at)
                    end
                end
                for _,obj in g.spheres do sphere(local_ball,mx.vec(obj.pos),obj.radius) end
                for _,obj in g.cylinders do cylinder(local_ball,obj) end
                for _,obj in g.cones do cone(local_ball,obj) end
                for _,obj in g.goals do goal(local_ball,obj) end
                if local_ball.touched and local_ball.hard_normal and local_ball.hardest<0 then
                    local inverse=state.seesaw_inverse
                    if not inverse then
                        inverse=mx.transform(ZERO,{-g.rot[1],-g.rot[2],-g.rot[3]},nil,{1,2,3})
                        local t=mx.point(inverse,-mx.vec(g.pos))
                        inverse[4],inverse[8],inverse[12]=t.x,t.y,t.z
                        state.seesaw_inverse=inverse
                    end
                    local at=mx.point(inverse,local_ball.pos)
                    local impulse=mx.direction(inverse,unit(local_ball.hard_normal)*local_ball.hardest)
                    local radius=f32(math.sqrt(at.x*at.x+at.y*at.y))
                    if radius>0 then
                        local axis=V(at.x,at.y,0)*f32(1/radius)
                        local tangent=V(impulse.x,impulse.y,0)-axis*dot(axis,impulse)
                        local magnitude=f32(len(tangent))
                        if axis.x*tangent.y-axis.y*tangent.x<0 then magnitude=-magnitude end
                        state.angular_velocity=f32(state.angular_velocity+f32(40*g.seesaw[1]*f32(radius*magnitude)))
                    end
                end
            end,state.physics_previous or state.previous)
        end
        local start,previous_world=b.pos,b.prev
        local bounds=self.stage.groups
        for i,state in self.groups do
            local sphere=bounds[i].collision_sphere
            state.in_range=true
            if sphere then
                local delta=mx.point(state.matrix,mx.vec(sphere))-start
                state.in_range=dot(delta,delta)<=(sphere[4]+R)^2
            end
        end
        local current=1
        local function switch(target)
            if target==current then return end
            if current~=1 then shift_space(b,self.groups[current],false) end
            if target~=1 then shift_space(b,self.groups[target],true) end
            current=target
        end
        for pass=1,3 do
            for i,g in self.stage.groups do
                local state=self.groups[i]
                if not state.in_range then continue end
                switch(i)
                local cell=self:cell(g,b.pos)
                if not cell then continue end
                local index=buffer.readu16(self.blob,cell)
                local before=b.hardest
                local prior_ground=b.grounded
                b.grounded=false
                while index~=65535 do
                    source_triangle(b,self:read_triangle(g,state,index),pass)
                    self.triangles_checked+=1
                    cell+=2;index=buffer.readu16(self.blob,cell)
                end
                if b.grounded then b.normal=mx.direction(state.matrix,b.normal) else b.grounded=prior_ground end
                if b.hardest<before then
                    local p=b.hard_point
                    b.hard_group=i;b.hard_normal=mx.direction(state.matrix,b.hard_normal)
                    b.hard_point=mx.point(state.matrix,p)
                    b.surface_motion=b.hard_point-mx.point(state.physics_previous or state.previous,p)
                end
            end
        end
        for i,g in self.stage.groups do
            local state=self.groups[i]
            if not state.in_range or #g.spheres+#g.cylinders+#g.cones+#g.goals==0 then continue end
            switch(i)
            local before=b.hardest
            local prior_ground=b.grounded
            b.grounded=false
            for _,obj in g.cones do cone(b,obj) end
            for _,obj in g.spheres do sphere(b,mx.vec(obj.pos),obj.radius) end
            for _,obj in g.cylinders do cylinder(b,obj) end
            for _,obj in g.goals do goal(b,obj) end
            if b.grounded then b.normal=mx.direction(state.matrix,b.normal) else b.grounded=prior_ground end
            if b.hardest<before then
                local contact=b.hard_point
                b.hard_group=i
                b.hard_normal=mx.direction(state.matrix,b.hard_normal)
                b.hard_point=mx.point(state.matrix,contact)
                b.surface_motion=b.hard_point-mx.point(state.physics_previous or state.previous,contact)
            end
        end
        switch(1)
        b.prev=previous_world
        for i,g in self.stage.groups do
            local state=self.groups[i]
            if #g.jamabars+#g.buttons+#g.bumpers==0 then continue end
            local before=b.hardest
            oriented(b,state.matrix,function(local_ball)
                for j,obj in g.jamabars do jamabar(local_ball,obj,state.jamabars[j]) end
                for _,obj in g.buttons do
                    local bounds=obj.model_bounds
                    if bounds then
                        local centre=mx.point(mx.transform(mx.vec(obj.pos),obj.rot,nil,{3,2,1}),mx.vec(bounds.centre)+UP*(obj.offset or 0))
                        local press=table.clone(local_ball);press.hardest=0
                        cylinder(press,{pos={centre.x,centre.y,centre.z},rot=obj.rot,height=.3,radius=math.sqrt(math.max(0,bounds.radius^2-.3^2)),flags=0})
                        if press.hardest<0 then
                            local local_normal=mx.inverse_direction(mx.transform(ZERO,obj.rot,nil,{3,2,1}),press.hard_normal)
                            obj.press_velocity=.5*press.hardest*local_normal.y;obj.contact=true
                            if math.abs(local_ball.hardest)<math.abs(press.hardest) then
                                for key,value in press do local_ball[key]=value end
                            end
                        end
                    end
                end
                for j,obj in g.bumpers do
                    local bounds=obj.model_bounds
                    if not bounds then continue end
                    local transform=mx.transform(mx.vec(obj.pos),obj.rot,nil,{3,2,1})
                    local centre=mx.point(transform,mx.vec(bounds.centre));local radius=.75*bounds.radius
                    local delta=local_ball.pos-centre;local old=local_ball.prev-centre;local motion=delta-old
                    local d2=dot(motion,motion);local r=radius+R
                    local t=nil;local projection=dot(old,motion);local c=dot(old,old)-r*r
                    if c<=0 then t=0 elseif d2>EPS then local disc=projection^2-d2*c
                        if disc>=0 then local entry=(-projection-math.sqrt(disc))/d2;if entry>=0 and entry<=1 then t=entry end end
                    end
                    if t then
                        local n=unit(old+motion*t)
                        if len(n)<=EPS then n=if len(delta)>EPS then unit(delta) else UP end
                        local speed=dot(n,local_ball.vel)
                        if speed<0 then local_ball.vel-=n*speed*1.5 end
                        local_ball.vel+=n*.05;local_ball.pos=centre+n*(radius+R+.01)
                        local_ball.touched=true;obj.hit_at=(obj.hit_at or 0)+1;state.bumpers[j].hit=7
                        self.bumper_hits=(self.bumper_hits or 0)+1
                    end
                end
            end,state.physics_previous or state.previous)
            if b.hardest<before and b.hard_point then
                b.hard_group=i
                local contact=mx.inverse_point(state.matrix,b.hard_point)
                b.surface_motion=mx.point(state.matrix,contact)-mx.point(state.physics_previous or state.previous,contact)
            end
        end
    end
    function self:item_motion(b,collected)
        local body={pos=b.pos,prev=b.prev,vel=b.vel}
        local current=1
        local function visit(i)
            if current==i then return end
            if current~=1 then shift_space(body,self.groups[current],false) end
            if i~=1 then shift_space(body,self.groups[i],true) end
            current=i
        end
        for i,g in self.stage.groups do
            if #g.goals+#g.bumpers+#g.jamabars+#g.buttons>0 then visit(i) end
            for _,obj in g.goals do stage_goal.collide_bag(obj.goal_state,body) end
        end
        for i,g in self.stage.groups do
            if current==i then continue end
            for j in g.bananas do
                if not collected[i..':'..j] then visit(i);break end
            end
        end
        visit(1)
        b.pos,b.vel=body.pos,body.vel
    end
    function self:ray(a,z,blend)
        local best,normal,group=nil,nil,nil
        local closest=1
        for i,g in self.stage.groups do
            local state=self.groups[i];local m=if blend then mx.mix(state.previous,state.matrix,blend) else state.matrix
            local inverse=if blend then mx.affine_inverse(m) else mx.inverse(m)
            local origin=mx.point(inverse,a);local destination=mx.point(inverse,z);local d=destination-origin
            primitive_rays.cast(g,origin,destination,function(t,n)
                if t>=0 and t<closest then closest=t;best=a+(z-a)*t;normal=unit(mx.inverse_direction(inverse,n));group=i end
            end)
            local grid=g.grid;local candidates={};local seen={}
            -- Traverse only crossed source grid cells. Vertical shadow rays visit one
            -- cell, and camera rays scale with their path rather than the whole stage.
            local enter,leave=0,1
            local coords={origin.x,origin.z};local delta={d.x,d.z}
            for axis=1,2 do
                local low=grid.origin[axis];local high=low+grid.step[axis]*grid.dims[axis]
                if grid.step[axis]<=0 then leave=-1;break end
                if math.abs(delta[axis])<1e-10 then
                    if coords[axis]<low or coords[axis]>=high then leave=-1;break end
                else
                    local t0,t1=(low-coords[axis])/delta[axis],(high-coords[axis])/delta[axis]
                    enter=math.max(enter,math.min(t0,t1));leave=math.min(leave,math.max(t0,t1))
                end
            end
            if leave<enter then continue end
            local at=math.min(leave,enter+1e-7)
            local x=math.clamp(math.floor((origin.x+d.x*at-grid.origin[1])/grid.step[1]),0,grid.dims[1]-1)
            local zcell=math.clamp(math.floor((origin.z+d.z*at-grid.origin[2])/grid.step[2]),0,grid.dims[2]-1)
            local sx=if d.x>=0 then 1 else -1;local sz=if d.z>=0 then 1 else -1
            local tx=if math.abs(d.x)>1e-10 then (grid.origin[1]+(x+(if sx>0 then 1 else 0))*grid.step[1]-origin.x)/d.x else math.huge
            local tz=if math.abs(d.z)>1e-10 then (grid.origin[2]+(zcell+(if sz>0 then 1 else 0))*grid.step[2]-origin.z)/d.z else math.huge
            while x>=0 and zcell>=0 and x<grid.dims[1] and zcell<grid.dims[2] and at<=leave do
                local cell=buffer.readu32(self.blob,grid.offset+(zcell*grid.dims[1]+x)*4)
                local index=buffer.readu16(self.blob,cell)
                while index~=65535 do
                    if not seen[index] then seen[index]=true;table.insert(candidates,index) end
                    cell+=2;index=buffer.readu16(self.blob,cell)
                end
                if tx==math.huge and tz==math.huge then break end
                if tx<tz then at=tx;tx+=grid.step[1]/math.abs(d.x);x+=sx
                else at=tz;tz+=grid.step[2]/math.abs(d.z);zcell+=sz end
            end
            for _,index in candidates do
                local tri=self:read_triangle(g,state,index);local n=tri[4]
                local denominator=dot(d,n)
                if denominator< -EPS then
                    local t=dot(tri[1]-origin,n)/denominator
                    if t>=0 and t<closest then
                        local hit=origin+d*t
                        if inside(hit,tri[1],tri[2],tri[3],n) then closest=t;best=mx.point(m,hit);normal=unit(mx.inverse_direction(inverse,n));group=i end
                    end
                end
            end
        end
        return best,normal,group
    end
    return self
end
M.inside=inside
M.triangle=triangle
M.sphere=sphere
M.cylinder=cylinder
M.cone=cone
return M
