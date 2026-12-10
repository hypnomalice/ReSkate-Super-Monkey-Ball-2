-- SMB2 font 3, original proportional widths, and original COM panel textures.
local A=require('pause_assets')
local appearance=require('monkey_appearance')
local V=vector.create
local M={}
function M.layout(d)
    local s=d:size();return {k=math.min(s.y/480,s.x/640),cx=s.x/2,cy=s.y/2}
end
local function point(l,x,y) return V(l.cx+(x-320)*l.k,l.cy+(y-240)*l.k,0) end
function M.picture(d,l,path,x,y,w,h,opacity,uv)
    d:image(path,point(l,x-w/2,y-h/2),point(l,x+w/2,y+h/2),{uv=uv,colour=0xFFFFFF00+math.floor(255*(opacity or 1))})
end
function M.panel(d,l,x,y,large,opacity)
    local name=if large then 'pause_panel_large' else 'pause_panel'
    local size=A[name];M.picture(d,l,'smb_assets/'..name..'.png',x,y,size[1],size[2],opacity)
end
function M.text(d,l,x,y,text,colour,scale,align,opacity)
    scale=scale or 1;colour=colour or 0xFFFFFFFF
    local width=0
    for i=1,#text do local c=text:sub(i,i);width+=(if c==' ' then 11 else (A.glyphs[c] and A.glyphs[c][4]) or 16)*scale end
    if align=='centre' then x-=width/2 elseif align=='right' then x-=width end
    local alpha=math.floor(255*(opacity or 1));local tint=bit32.band(colour,0xFFFFFF00)+alpha
    for i=1,#text do
        local c=text:sub(i,i);local g=A.glyphs[c]
        if c==' ' then x+=11*scale
        elseif g then
            local gx,gy,left,advance=g[1],g[2],g[3],g[4]
            local uv={(gx+.5)/512,(gy+.5)/256,(gx+23.5)/512,(gy+23.5)/256}
            local a=point(l,x-left*scale,y);local b=point(l,x+(24-left)*scale,y+24*scale)
            d:image('smb_assets/pause_font.png',a+V(l.k,l.k,0),b+V(l.k,l.k,0),{uv=uv,colour=alpha})
            d:image('smb_assets/pause_font.png',a,b,{uv=uv,colour=tint});x+=advance*scale
        else x+=16*scale end
    end
    return width
end
function M.portrait(d,l,id,frame,x,y,w,h,opacity)
    id=appearance.id(id);frame=math.clamp(frame or 0,0,5)
    M.picture(d,l,'smb_assets/heads_'..id..'.png',x,y,w,h,opacity,{(frame*64+.5)/384,.5/64,(frame*64+63.5)/384,63.5/64})
end
return M
